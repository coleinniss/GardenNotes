import Testing
import Foundation
import CaptionNotesUI
@testable import CaptionNotes

@MainActor
struct QuickMarkTests {
    private func setup() -> (NoteStore, CaptionAnnotator, Note) {
        var note = Note(title: "Lecture")
        note.transcript = [CaptionLine(start: 10, text: "Light hits photosystem two first"),
                           CaptionLine(start: 20, text: "Then the electrons move")]
        let store = NoteStore(fileURL: nil, seed: [note])
        let annotator = CaptionAnnotator(noteID: note.id)
        annotator.store = store
        return (store, annotator, note)
    }

    @Test func pressingTwiceMakesTwoMarks() {
        let (store, annotator, note) = setup()
        let line = note.transcript[0]
        annotator.markMoment(.yellow, lineID: line.id, time: line.start, inline: true)
        annotator.markMoment(.yellow, lineID: line.id, time: line.start, inline: true)
        #expect(store.note(note.id)?.captionMarks.count == 2)
        #expect(annotator.lastMark != nil)
    }

    @Test func markWithNothingSelectedIsLeftToTheCaller() {
        let (_, annotator, _) = setup()
        #expect(annotator.markSelection(.yellow) == false)
    }

    @Test func markingAPastLineOrItsWords() {
        let (store, annotator, note) = setup()
        let line = note.transcript[0]
        annotator.select(line.id)
        #expect(annotator.markSelection(.peach))
        var marks = store.note(note.id)!.captionMarks
        #expect(marks.count == 1 && marks[0].kind == .moment && marks[0].lineID == line.id && marks[0].time == 10)
        #expect(annotator.selectedLineID == nil)

        annotator.select(line.id)
        annotator.chooseWords(NSRange(location: 13, length: 4), in: line.text) // "otos" inside "photosystem"
        #expect(annotator.wordRange == NSRange(location: 11, length: 11)) // whole word "photosystem"
        annotator.markSelection(.yellow)
        marks = store.note(note.id)!.captionMarks
        #expect(marks.last?.kind == .highlight)
        #expect(marks.last?.range == CaptionMark.CharRange(location: 11, length: 11))
        #expect(marks.last?.tags == [HighlightColor.yellow.defaultTag])
    }

    @Test func choosingTheWholeLineMeansTheLine() {
        let text = "Then the electrons move"
        let (_, annotator, _) = setup()
        annotator.chooseWords(NSRange(location: 0, length: 23), in: text)
        #expect(annotator.wordRange == nil)
        #expect(CaptionAnnotator.wholeWords(NSRange(location: 4, length: 3), in: text) == NSRange(location: 5, length: 3)) // " th" → "the"
    }
}
