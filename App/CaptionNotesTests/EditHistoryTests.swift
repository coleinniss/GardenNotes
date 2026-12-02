import Testing
import Foundation
@testable import CaptionNotes

struct EditHistoryTests {
    private func snap(_ text: String) -> EditHistory.Snapshot {
        .init(text: text, selection: NSRange(location: (text as NSString).length, length: 0))
    }

    @Test func quickTypingIsOneStep() {
        var h = EditHistory()
        let t0 = Date(timeIntervalSince1970: 0)
        h.record(snap(""), at: t0)
        h.record(snap("A"), at: t0)
        h.record(snap("AT"), at: t0 + 0.3)
        h.record(snap("ATP"), at: t0 + 0.6)
        #expect(h.undo()?.text == "")
        #expect(!h.canUndo)
        #expect(h.redo()?.text == "ATP")
    }

    @Test func aPauseOrANewLineStartsANewStep() {
        var h = EditHistory()
        let t0 = Date(timeIntervalSince1970: 0)
        h.record(snap(""), at: t0)
        h.record(snap("Cells"), at: t0)
        h.record(snap("Cells are"), at: t0 + 5)          // paused
        h.record(snap("Cells are\n"), at: t0 + 5.2)      // new line
        h.record(snap("Cells are\nsmall"), at: t0 + 5.4)
        #expect(h.undo()?.text == "Cells are")
        #expect(h.undo()?.text == "Cells")
        #expect(h.undo()?.text == "")
    }

    @Test func toolbarEditsAreTheirOwnStep() {
        var h = EditHistory()
        let t0 = Date(timeIntervalSince1970: 0)
        h.record(snap(""), at: t0)
        h.record(snap("ATP"), at: t0)
        h.record(snap("**ATP**"), at: t0 + 0.1, newStep: true)
        h.record(snap("**ATP** x"), at: t0 + 0.2)
        #expect(h.undo()?.text == "**ATP**")
        #expect(h.undo()?.text == "ATP")
    }

    @Test func aNewEditClearsRedo() {
        var h = EditHistory()
        h.record(snap("a"))
        h.record(snap("ab"), newStep: true)
        _ = h.undo()
        #expect(h.canRedo)
        h.record(snap("ac"), newStep: true)
        #expect(!h.canRedo)
    }

    @Test func selectionOnlyChangesDontAddSteps() {
        var h = EditHistory()
        h.record(snap("abc"))
        h.record(.init(text: "abc", selection: NSRange(location: 1, length: 0)))
        #expect(!h.canUndo)
        #expect(h.current?.selection.location == 1)
    }

    @MainActor @Test func theTextViewsUndoManagerRunsTheNoteHistory() {
        let history = NoteHistory()
        var applied: [String] = []
        history.apply = { applied.append($0.text) }
        history.record("one", selection: NSRange(location: 3, length: 0))
        history.record("one two", selection: NSRange(location: 7, length: 0), newStep: true)
        let manager = history.undoManager
        #expect(manager.canUndo && !manager.canRedo)
        manager.undo()
        #expect(applied == ["one"])
        #expect(manager.canRedo)
        manager.redo()
        #expect(applied == ["one", "one two"])
    }
}

@MainActor
struct UndoShortcutTests {
    @Test func commandZGoesToTheOpenNotesHistory() {
        let note = Note(title: "N", body: "x")
        let store = NoteStore(fileURL: nil, seed: [note])
        let router = Router()
        router.open(note.id, store: store)
        #expect(router.isEditingNote)
        router.undo()
        #expect(router.editorCommand?.tool == .undo)
        router.undo(redo: true)
        #expect(router.editorCommand?.tool == .redo)
    }

    @Test func outsideTheEditorTheSystemUndoIsUsed() {
        let router = Router()
        #expect(!router.isEditingNote)
        router.undo()
        #expect(router.editorCommand == nil)
    }
}
