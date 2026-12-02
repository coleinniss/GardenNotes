import Testing
import Foundation
import CaptionNotesUI
@testable import CaptionNotes

/// The live redesign, step 2: drag across words on any line, or click a line for all of it.
@MainActor
struct LiveHighlightTests {
    /// The annotator holds its store weakly, so the test keeps the store alive by holding it too.
    private func setupWithStore() -> (NoteStore, CaptionAnnotator, Note) {
        var note = Note(title: "Lecture")
        note.transcript = [CaptionLine(start: 10, text: "mitochondria make ATP through respiration"),
                           CaptionLine(start: 20, text: "Then the electrons move")]
        let store = NoteStore(fileURL: nil, seed: [note])
        let annotator = CaptionAnnotator(noteID: note.id)
        annotator.store = store
        return (store, annotator, note)
    }

    /// Selection only: no store needed.
    private func setup() -> (CaptionAnnotator, Note) {
        let (_, annotator, note) = setupWithStore()
        return (annotator, note)
    }

    @Test func draggingWordsSelectsThemWithoutTappingFirst() {
        let (annotator, note) = setup()
        let line = note.transcript[0]
        // "ake AT" → snaps out to "make ATP"
        annotator.highlightWords(NSRange(location: 14, length: 6), lineID: line.id, in: line.text)
        #expect(annotator.selectedLineID == line.id)
        #expect(annotator.wordRange == NSRange(location: 13, length: 8))
    }

    @Test func draggingOnAnotherLineMovesTheHighlight() {
        let (annotator, note) = setup()
        annotator.highlightWords(NSRange(location: 0, length: 4), lineID: note.transcript[0].id, in: note.transcript[0].text)
        annotator.highlightWords(NSRange(location: 9, length: 9), lineID: note.transcript[1].id, in: note.transcript[1].text)
        #expect(annotator.selectedLineID == note.transcript[1].id)
        #expect(annotator.wordRange == NSRange(location: 9, length: 9)) // "electrons"
    }

    @Test func anEmptyDragChangesNothing() {
        let (annotator, note) = setup()
        let line = note.transcript[0]
        annotator.highlightWords(nil, lineID: line.id, in: line.text)
        annotator.highlightWords(NSRange(location: 3, length: 0), lineID: line.id, in: line.text)
        #expect(annotator.selectedLineID == nil)
    }

    @Test func clickingALineTakesAllOfItAndClickingAgainLetsGo() {
        let (annotator, note) = setup()
        let line = note.transcript[0]
        annotator.highlightLine(line.id)
        #expect(annotator.selectedLineID == line.id && annotator.wordRange == nil)
        annotator.highlightLine(line.id)
        #expect(annotator.selectedLineID == nil)
    }

    @Test func clickingAfterChoosingWordsWidensToTheWholeLine() {
        let (annotator, note) = setup()
        let line = note.transcript[0]
        annotator.highlightWords(NSRange(location: 13, length: 8), lineID: line.id, in: line.text)
        annotator.highlightLine(line.id)
        #expect(annotator.selectedLineID == line.id && annotator.wordRange == nil)
    }

    // Step 3: the code toolbar.

    @Test func theDefaultCodebookIsTheSixColorsAndTheirTags() {
        let codes = Codebook.sixColors.codes
        #expect(codes.count == 6)
        #expect(codes.map(\.tag) == HighlightColor.allCases.map(\.defaultTag))
        #expect(codes.first?.name == "Question")
    }

    @Test func codingWordsMakesAColoredTaggedHighlightAndLetsGo() throws {
        let (store, annotator, note) = setupWithStore()
        let line = note.transcript[0]
        annotator.highlightWords(NSRange(location: 13, length: 8), lineID: line.id, in: line.text)
        let code = Code(name: "Finding", tag: "finding", color: .green)
        let mark = try #require(annotator.applyCode(code))
        #expect(mark.kind == .highlight && mark.color == .green && mark.tags == ["#finding"])
        #expect(mark.text(in: line) == "make ATP")
        #expect(store.note(note.id)?.captionMarks.count == 1)
        #expect(annotator.selectedLineID == nil)
    }

    @Test func codingAWholeLineCoversAllOfIt() throws {
        let (store, annotator, note) = setupWithStore()
        let line = note.transcript[1]
        annotator.highlightLine(line.id)
        let mark = try #require(annotator.applyCode(Codebook.sixColors.codes[0]))
        #expect(mark.range == nil && mark.text(in: line) == line.text && mark.time == 20)
        #expect(store.note(note.id)?.captionMarks == [mark])
    }

    @Test func codingWithNothingHighlightedDoesNothing() {
        let (store, annotator, note) = setupWithStore()
        #expect(annotator.applyCode(Codebook.sixColors.codes[0]) == nil)
        #expect(store.note(note.id)?.captionMarks.isEmpty == true)
    }
}
