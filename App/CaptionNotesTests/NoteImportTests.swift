import Foundation
import Testing
@testable import CaptionNotes

@MainActor
struct NoteImportTests {
    private let merged = """
    # Hub
    * [[A]]
    * [[B|bee]]
    | **x** | y |
    |:-:|:-:|
    | 1 | *two* |

    # A
    ⠀Back to [[Hub]]
    # Just a heading
    text
    # B
    Back to [[Hub/Top]]
    """

    @Test func joinedNotesComeApartAndLinkToEachOther() {
        let notes = NoteImport.notes(from: [.init(name: "file", text: merged)])
        #expect(notes.map(\.title) == ["Hub", "A", "B"])
        #expect(notes[0].body == "- [[A]]\n- [[B|bee]]\n| **x** | y |\n| --- | --- |\n| 1 | _two_ |")
        #expect(notes[1].body == "Back to [[Hub]]\n# Just a heading\ntext")
        let store = NoteStore(fileURL: nil, seed: [])
        #expect(store.importNotes(notes).added.count == 3)
        let hub = store.notes.first { $0.title == "Hub" }!, b = store.notes.first { $0.title == "B" }!
        #expect(store.backlinks(to: hub.id).count == 2)
        #expect(store.backlinks(to: b.id).count == 1)
        #expect(store.importNotes(notes).skipped == 3)
        #expect(store.notes.count == 3)
    }

    @Test func aTitleOnlyNoteIsFilled() {
        let store = NoteStore(fileURL: nil, seed: [Note(title: "a")])
        let result = store.importNotes([ImportedNote(title: "A", body: "text")])
        #expect(result.filled.count == 1 && store.notes.count == 1 && store.notes[0].body == "text")
    }

    @Test func fileWithoutATitleUsesItsNameAndCodeIsKept() {
        let notes = NoteImport.notes(from: [.init(name: "file", text: "hello\n```\n# no\n* x\n```")])
        #expect(notes == [ImportedNote(title: "file", body: "hello\n```\n# no\n* x\n```")])
    }

    @Test func picturesGetTheirOwnLine() {
        let notes = NoteImport.notes(from: [.init(name: "n", text: "a ![](assets/p%201.png) b ![](gone.png)",
                                                  images: ["assets/p 1.png": Data([1])])]) { _ in "image-1.png" }
        #expect(notes[0].body == "a\n![](image-1.png)\n b ![](gone.png)")
    }

    @Test func renamingKeepsNicknamesAndHeadings() {
        #expect(Backlinks.renaming("A", to: "B", in: "[[A|x]] [[A/h]] [[AB]]") == "[[B|x]] [[B/h]] [[AB]]")
    }

    @Test func linkNicknameInATableStaysInItsCell() {
        #expect(PasteMarkdown.normalizeTables("|a|b|\n|-|-|\n|[[T|n]]|2|").hasSuffix("| [[T∣n]] | 2 |"))
        #expect(NoteMarkup.linkTitle("T∣n") == "T")
    }

    @Test func linksOutsideTheEditorShowTheirTitle() {
        let text = LinkedText.attributed("**See [[A & B?|nick]]** and [[C/d]]", markdown: true)
        #expect(String(text.characters) == "See nick and C/d")
        let titles = text.runs.compactMap { $0.link.flatMap(LinkedText.title(in:)) }
        #expect(titles == ["A & B?|nick", "C/d"])
        #expect(LinkedText.title(in: URL(string: "https://example.com?title=x")!) == nil)
    }

    @Test func previewsShowNoBrackets() {
        #expect(Note(title: "t", body: "- See [[A|bee]] and **[[C]]**").snippet == "See bee and C")
        #expect(Backlinks.readable("- See [[A|bee]]") == "See bee")
    }

    @Test func tableDividers() {
        #expect(NoteTable.isSeparator("|:-:|-:|"))
        #expect(!NoteTable.isSeparator("| - | - |"))
    }

    @Test func zips() throws {
        // "n.textbundle/text.md" holding "hi", stored; then garbage.
        let zip = Data(base64Encoded: "UEsDBBQAAAAAAAAAIQCsKpPYAgAAAAIAAAAEAAAAdC5tZGhpUEsBAhQDFAAAAAAAAAAhAKwqk9gCAAAAAgAAAAQAAAAAAAAAAAAAAIABAAAAAHQubWRQSwUGAAAAAAEAAQAyAAAAJAAAAAAA")!
        #expect(ZipReader.files(in: zip)?["t.md"] == Data("hi".utf8))
        #expect(ZipReader.files(in: Data("not a zip, not a zip, no".utf8)) == nil)
        #expect(ZipReader.files(in: zip.dropFirst(5)) == nil)
    }
}
