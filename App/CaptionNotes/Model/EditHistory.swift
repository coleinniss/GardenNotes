//  EditHistory.swift
//  Undo and redo for the note being edited.
//
//  The editor keeps its own history instead of the text view's: toolbar edits (Bold, Heading, checkboxes)
//  replace the whole text, which empties the system's undo stack on iPad. Every change, typed or not, lands here.
//  The text view is handed a `HistoryUndoManager`, so ⌘Z, the keyboard's undo key and shake-to-undo use it too.
//
//  The title is part of each snapshot, so ⌘Z in the title steps through the same history.
//  Typing is grouped: changes less than a second apart are one step, and a new line starts a new step.
//  Toolbar edits are always their own step.

import Foundation

struct EditHistory: Equatable {
    struct Snapshot: Equatable {
        var text: String
        /// UTF-16, where the caret goes when this state comes back.
        var selection: NSRange
        /// The note's title: title edits are undone in the same history.
        var title = ""
    }

    private(set) var undoStack: [Snapshot] = []
    private(set) var redoStack: [Snapshot] = []
    private(set) var current: Snapshot?
    private var lastChange: Date?

    static let groupInterval: TimeInterval = 1
    static let limit = 300

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// The text changed (typed, pasted or a toolbar edit). `newStep` keeps it out of the typing group before it.
    mutating func record(_ new: Snapshot, at now: Date = .now, newStep: Bool = false) {
        guard let old = current else { current = new; return }
        guard new.text != old.text || new.title != old.title else { current?.selection = new.selection; return }
        let grouped = !newStep
            && lastChange.map { now.timeIntervalSince($0) < Self.groupInterval } == true
            && Self.lines(new.text) == Self.lines(old.text)
        if !grouped {
            undoStack.append(old)
            if undoStack.count > Self.limit { undoStack.removeFirst() }
        }
        redoStack.removeAll()
        current = new
        lastChange = newStep ? nil : now
    }

    /// The state before the last step, or nil if there's nothing to undo.
    mutating func undo() -> Snapshot? {
        guard let previous = undoStack.popLast(), let now = current else { return nil }
        redoStack.append(now)
        current = previous
        lastChange = nil
        return previous
    }

    mutating func redo() -> Snapshot? {
        guard let next = redoStack.popLast(), let now = current else { return nil }
        undoStack.append(now)
        current = next
        lastChange = nil
        return next
    }

    private static func lines(_ text: String) -> Int { text.utf16.reduce(0) { $0 + ($1 == 10 ? 1 : 0) } }
}

/// One note's history while it's open, shared by the editor's buttons and the text view.
@MainActor @Observable
final class NoteHistory {
    private(set) var state = EditHistory()
    /// Puts a snapshot back into the note (set by the editor).
    @ObservationIgnored var apply: ((EditHistory.Snapshot) -> Void)?
    @ObservationIgnored private(set) lazy var undoManager = HistoryUndoManager(history: self)

    var canUndo: Bool { state.canUndo }
    var canRedo: Bool { state.canRedo }

    func record(_ text: String, selection: NSRange, title: String = "", newStep: Bool = false) {
        state.record(.init(text: text, selection: selection, title: title), newStep: newStep)
    }

    func undo() { if let s = state.undo() { apply?(s) } }
    func redo() { if let s = state.redo() { apply?(s) } }
}

/// The text view's undo manager: it records nothing itself and runs the note's history instead.
final class HistoryUndoManager: UndoManager {
    private weak var history: NoteHistory?

    @MainActor init(history: NoteHistory) {
        self.history = history
        super.init()
        // The text view's own registrations are ignored; NoteHistory already has every change.
        disableUndoRegistration()
    }

    override var canUndo: Bool { MainActor.assumeIsolated { history?.canUndo ?? false } }
    override var canRedo: Bool { MainActor.assumeIsolated { history?.canRedo ?? false } }
    override func undo() { MainActor.assumeIsolated { history?.undo() } }
    override func redo() { MainActor.assumeIsolated { history?.redo() } }
    override var undoActionName: String { "Typing" }
    override var redoActionName: String { "Typing" }
    override var undoMenuItemTitle: String { "Undo" }
    override var redoMenuItemTitle: String { "Redo" }
}
