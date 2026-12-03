import Testing
import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif
@testable import CaptionNotes

struct PasteMarkdownTests {
    @Test func titlePasteKeepsOnlyTheFirstLine() {
        let split = PasteMarkdown.splitTitle("\n# Cell biology\n\nCells make ATP.\nSecond line.")
        #expect(split.title == "Cell biology")
        #expect(split.rest == "Cells make ATP.\nSecond line.")
    }

    @Test func titlePasteStartingWithATableLeavesTheTitleEmpty() {
        let split = PasteMarkdown.splitTitle("| a | b |\n| --- | --- |\n| 1 | 2 |")
        #expect(split.title == "")
        #expect(split.rest.hasPrefix("| a | b |"))
    }

    @Test func tabSeparatedRowsBecomeATable() {
        let out = PasteMarkdown.tableize("Intro\nName\tScore\t\nAda\t10\t\nBo\t7\t\nAfter")
        #expect(out == "Intro\n| Name | Score |\n| --- | --- |\n| Ada | 10 |\n| Bo | 7 |\nAfter")
    }

    @Test func aSingleTabbedLineIsNotATable() {
        #expect(PasteMarkdown.tableize("a\tb\nplain") == "a\tb\nplain")
    }

    @Test func pipesInCellsDontSplitThem() {
        #expect(PasteMarkdown.table([["a|b", "c"]]).first == "| a∣b | c |")
    }

    @Test func richTextBecomesHeadingsAndBody() {
        let attr = NSMutableAttributedString()
        attr.append(NSAttributedString(string: "Big title\n", attributes: [.font: PlatformFont.boldSystemFont(ofSize: 28)]))
        attr.append(NSAttributedString(string: "Section\n", attributes: [.font: PlatformFont.boldSystemFont(ofSize: 19)]))
        attr.append(NSAttributedString(string: "Plain body text that is the bulk of the paste.\n", attributes: [.font: PlatformFont.systemFont(ofSize: 13)]))
        attr.append(NSAttributedString(string: "Some ", attributes: [.font: PlatformFont.systemFont(ofSize: 13)]))
        attr.append(NSAttributedString(string: "bold", attributes: [.font: PlatformFont.boldSystemFont(ofSize: 13)]))
        attr.append(NSAttributedString(string: " words.", attributes: [.font: PlatformFont.systemFont(ofSize: 13)]))
        let md = PasteMarkdown.markdown(from: attr)
        #expect(md == "# Big title\n## Section\nPlain body text that is the bulk of the paste.\nSome **bold** words.")
    }

    @Test func htmlTableBecomesAMarkdownTable() throws {
        let html = "<h1>Results</h1><p>Some text for the body of the page here.</p><table><tr><th>Name</th><th>Score</th></tr><tr><td>Ada</td><td>10</td></tr></table>"
        let attr = try PasteMarkdown.attributed(html: html)
        let md = PasteMarkdown.markdown(from: attr)
        #expect(md.hasPrefix("# Results"))
        #expect(PasteMarkdown.containsTable(md), "got: \(md)")
        #expect(md.contains("| Ada | 10 |"), "got: \(md)")
    }

    @Test func tableBlocksAreFound() {
        let text = "Intro\n| a | b |\n| --- | --- |\n| 1 | 2 |\nAfter\n| lone |"
        let blocks = NoteTable.blocks(in: text)
        #expect(blocks.count == 1)
        #expect(blocks[0].lines.count == 3)
        #expect(blocks[0].separator == 1)
    }

    @Test func repeatedHeadingMarksLeaveTheTitle() {
        #expect(PasteMarkdown.splitTitle("# # BIO101 Lab\nBody").title == "BIO101 Lab")
    }

    @Test(arguments: ["|a|b|\n|:-:|-|\n|1|2|", "a | b\n--- | ---\n1 | 2", "| a | b |\r\n| - | - |\r\n| 1 | 2 |"])
    func otherAppsTablesBecomeNoteTables(source: String) {
        #expect(PasteMarkdown.hasMarkdownTable(source))
        #expect(PasteMarkdown.normalizeTables(source) == "| a | b |\n| --- | --- |\n| 1 | 2 |")
    }

    @Test func escapedBarsAndLineBreaksStayInTheirCell() {
        let out = PasteMarkdown.normalizeTables(#"""
        | a | b |
        | --- | --- |
        | x \| y | one<br>two |
        """#)
        #expect(out.hasSuffix("| x ∣ y | one two |"))
    }

    @Test func barsInPlainTextAndCodeAreNotTables() {
        for text in ["this | that\nplain", "Title\n---\nbody", "```\na | b\n- | -\n```"] {
            #expect(PasteMarkdown.normalizeTables(text) == text)
        }
    }

    @Test func rowCellsAreTrimmed() {
        #expect(NoteTable.cells(in: "| a | b c |") == ["a", "b c"])
    }

    @Test func aTagInATableRowFilesThatRowWithColumnNames() {
        let body = "Intro\n\n| Tag | Use for |\n| --- | --- |\n| #school/lab1 | Everything from this lab |\n| #school/lab2 | Evidence |"
        let p = Note(title: "", body: body).passages(taggedWithin: "#school/lab1")
        #expect(p.count == 1)
        #expect(p[0].scope == .tableRow)
        #expect(p[0].readableText == "Use for: Everything from this lab")
    }

    @MainActor @Test func aQuotedTableRowLeadsBackToItsRow() {
        let store = NoteStore(fileURL: nil, seed: [])
        let id = store.create()
        let body = "| Tag | Use for |\n| --- | --- |\n| #school/lab1 | Everything from this lab |"
        store.update(id) { $0.title = "Lab list"; $0.body = body }
        let note = store.note(id)!
        let passage = note.passages(taggedWithin: "#school/lab1")[0]
        let quoted = Synthesis.quotedText(passage, from: note)
        #expect(quoted == "Use for: Everything from this lab")
        let source = Synthesis.source(ofQuote: quoted, citation: "Lab list", in: store)
        #expect(source?.note == id)
        #expect(source?.range == passage.range)
        #expect(Synthesis.parseCitationLink(Synthesis.citationLink(title: "Lab list", quote: quoted))?.quote == quoted)
    }
}
