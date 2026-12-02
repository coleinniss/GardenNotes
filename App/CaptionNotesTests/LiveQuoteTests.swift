import Testing
import Foundation
import CaptionNotesUI
@testable import CaptionNotes

/// The live redesign, step 4: coding a highlight sends it to the notes at the cursor, with Undo.
@MainActor
struct LiveQuoteTests {
    private let finding = Code(name: "Finding", tag: "finding", color: .green)
    private var quote: String { LiveQuote.quote("make ATP", stamp: "12:03", code: finding) }

    @Test func theQuoteCarriesItsTimeAndCode() {
        #expect(quote == "> “make ATP”\n> — Live, 12:03 · #finding")
    }

    @Test func intoAnEmptyNoteTheCursorLandsRightUnderTheQuote() {
        let put = LiveQuote.insert(quote, into: "", at: 0)
        #expect(put.body == quote + "\n")
        #expect(put.cursor == (put.body as NSString).length)
    }

    @Test func afterAParagraphItStartsAParagraphOfItsOwn() {
        let put = LiveQuote.insert(quote, into: "My notes", at: 8)
        #expect(put.body == "My notes\n\n" + quote + "\n")
    }

    @Test func inTheMiddleTheRestMovesDownPastABlankLine() {
        let body = "First\n\nSecond"
        let put = LiveQuote.insert(quote, into: body, at: 7) // the start of "Second"
        #expect(put.body == "First\n\n" + quote + "\n\n\nSecond")
        // The cursor is on the empty line under the quote, before the blank line and "Second".
        #expect((put.body as NSString).substring(from: put.cursor) == "\n\nSecond")
    }

    @Test func aboveATagLineAtTheTopOfANewSessionNote() {
        let body = "\n\n#class/bio #exam"
        let put = LiveQuote.insert(quote, into: body, at: 0)
        #expect(put.body == quote + "\n" + body)
        #expect(put.cursor == (quote as NSString).length + 1)
    }

    @Test func typingUnderTheQuoteFilesItWithTheQuote() {
        let put = LiveQuote.insert(quote, into: "", at: 0)
        let body = (put.body as NSString).replacingCharacters(in: NSRange(location: put.cursor, length: 0),
                                                              with: "This is the electron transport chain")
        let passages = PassageParser.passages(in: Note(body: body))
        let filed = passages.first { $0.tags.contains("#finding") }
        #expect(filed?.text.contains("electron transport chain") == true)
    }

    @Test func undoTakesOutExactlyWhatWentIn() throws {
        let body = "First\n\nSecond"
        let put = LiveQuote.insert(quote, into: body, at: 7)
        #expect(LiveQuote.remove(put, from: put.body) == body)
        // Typing above it moves it; Undo still finds it.
        let shifted = "New line\n" + put.body
        #expect(LiveQuote.remove(put, from: shifted) == "New line\n" + body)
        // Edited away: nothing to undo.
        #expect(LiveQuote.remove(put, from: "First") == nil)
    }

    @Test func clickingAQuoteFindsTheCaptionItCameFrom() {
        let lines = [CaptionLine(start: 122, text: "Okay, first thing"),
                     CaptionLine(start: 122.5, text: "everything happens in the chloroplast"),
                     CaptionLine(start: 300, text: "Later")]
        let link = Synthesis.citationLink(title: "Live, 2:02", quote: "happens in the chloroplast")
        #expect(LiveQuote.line(forLink: link, in: lines)?.id == lines[1].id)
        // Words edited since: still the first line said at that time.
        let edited = Synthesis.citationLink(title: "Live, 2:02", quote: "rewritten")
        #expect(LiveQuote.line(forLink: edited, in: lines)?.id == lines[0].id)
        // Not a live quote.
        #expect(LiveQuote.line(forLink: Synthesis.citationLink(title: "Paper", quote: "x"), in: lines) == nil)
    }

    @Test func aCodedQuoteCantBeEditedButCanBeRemovedWhole() {
        let put = LiveQuote.insert(quote, into: "Before\n\nAfter", at: 8) // the start of "After"
        let body = put.body
        let card = try! #require(LiveQuote.lockedRanges(in: body).first)
        #expect((body as NSString).substring(with: card) == quote)
        // Typing inside it, deleting a letter of it, or joining the line under it: refused.
        #expect(!LiveQuote.allowsEdit(NSRange(location: card.location + 4, length: 0), with: "x", in: body))
        #expect(!LiveQuote.allowsEdit(NSRange(location: card.location + 4, length: 1), with: "", in: body))
        #expect(!LiveQuote.allowsEdit(NSRange(location: NSMaxRange(card), length: 0), with: "x", in: body))
        #expect(!LiveQuote.allowsEdit(NSRange(location: NSMaxRange(card), length: 1), with: "", in: body))
        // Typing on the line under it, a new line above it, or removing all of it: fine.
        #expect(LiveQuote.allowsEdit(NSRange(location: put.cursor, length: 0), with: "My thought", in: body))
        #expect(LiveQuote.allowsEdit(NSRange(location: card.location, length: 0), with: "Above\n", in: body))
        #expect(LiveQuote.allowsEdit(NSRange(location: card.location, length: card.length + 1), with: "", in: body))
        // Other quotes (from a PDF) stay editable.
        #expect(LiveQuote.lockedRanges(in: "> “words”\n> — Paper, p. 3").isEmpty)
    }

    @Test func theCaretStepsOverACard() throws {
        let put = LiveQuote.insert(quote, into: "Before\n\nAfter", at: 8)
        let body = put.body
        let card = try #require(LiveQuote.lockedRanges(in: body).first)
        // Moving down into it: on to the line under it.
        #expect(LiveQuote.caretOutsideCards(card.location + 3, movingBack: false, in: body)?.location == NSMaxRange(card) + 1)
        // Moving up into it: back to the end of the line above.
        #expect(LiveQuote.caretOutsideCards(NSMaxRange(card), movingBack: true, in: body)?.location == card.location - 1)
        // Outside it: left alone.
        #expect(LiveQuote.caretOutsideCards(2, movingBack: false, in: body) == nil)
    }

    @Test func upFromACardAtTheTopGoesToTheTitle() throws {
        let body = LiveQuote.insert(quote, into: "", at: 0).body
        let out = try #require(LiveQuote.caretOutsideCards(0, movingBack: true, in: body))
        #expect(out.atTop)
        #expect(out.location == (body as NSString).length) // the line under the card
    }

    @Test func codingSendsAndUndoTakesBackBoth() throws {
        var note = Note(title: "Lecture")
        note.transcript = [CaptionLine(start: 183, text: "mitochondria make ATP through respiration")]
        let store = NoteStore(fileURL: nil, seed: [note])
        let annotator = CaptionAnnotator(noteID: note.id)
        annotator.store = store
        var sent: [String] = []
        var unsent = 0
        annotator.sendCoded = { mark, code in
            sent.append("\(mark.text(in: store.note(note.id)?.captionLine(mark.lineID))) \(code.tag)")
            return { unsent += 1 }
        }
        let line = note.transcript[0]
        annotator.highlightWords(NSRange(location: 13, length: 8), lineID: line.id, in: line.text)
        try #require(annotator.applyCode(finding) != nil)
        #expect(sent == ["make ATP #finding"])
        #expect(store.note(note.id)?.captionMarks.count == 1)
    }

    @Test func aCodedPDFQuoteCitesThePageAndIsLockedLikeALiveOne() {
        let code = Code(name: "Finding", tag: "#finding", color: .green)
        let quote = LiveQuote.quote("make\nATP", source: "Cell Biology, Ch. 9, p. 12", code: code)
        #expect(quote == "> “make ATP”\n> — Cell Biology, Ch. 9, p. 12 · #finding")
        let body = "Intro\n\n" + quote + "\nMy thought"
        let locked = LiveQuote.lockedRanges(in: body)
        #expect(locked.count == 1)
        #expect((body as NSString).substring(with: locked[0]) == quote)
        // An ordinary (uncoded) annotation quote stays editable.
        #expect(LiveQuote.lockedRanges(in: "> “words”\n> — Cell Biology, p. 3").isEmpty)
    }

    @Test func aCodedPDFQuotesLinkGivesItsSourceAndPage() {
        let link = Synthesis.citationLink(title: "Cell Biology, Ch. 9, p. 12", quote: "make ATP")
        let place = LiveQuote.page(forLink: link)
        #expect(place?.source == "Cell Biology, Ch. 9")
        #expect(place?.page == 11)
        #expect(place?.quote == "make ATP")
        #expect(LiveQuote.page(forLink: Synthesis.citationLink(title: "Live, 2:02", quote: "x")) == nil)
    }

    @Test func anOlderAnnotationBecomesACodedCardInTheNotes() {
        let pdf = Attachment(title: "Cell Biology", fileName: "x.pdf", pageCount: 3)
        let highlight = ReaderAnnotation(kind: .highlight, color: .green, page: 2, quote: "proton gradient")
        #expect(LiveQuote.card(for: highlight, in: pdf) == "> “proton gradient”\n> — Cell Biology, p. 3 · \(HighlightColor.green.defaultTag)")
        var tagged = highlight
        tagged.tags = ["#mine", HighlightColor.peach.defaultTag]
        #expect(LiveQuote.card(for: tagged, in: pdf)?.hasSuffix("· \(HighlightColor.peach.defaultTag)") == true)
        let drawing = ReaderAnnotation(kind: .ink, color: .blue, page: 0, quote: "")
        #expect(LiveQuote.card(for: drawing, in: pdf) == nil)
    }
}
