//  Shortcuts.swift
//  Customizable keyboard shortcuts. Every command the app offers a shortcut for is a `ShortcutAction`
//  with a default key combo. People can change, clear or reset them in Settings › Keyboard Shortcuts.
//  A combo can only do one thing: one that's used by another command, or by the system, is refused.

import SwiftUI
import Observation

/// A key plus modifiers, e.g. ⇧⌘L.
struct KeyCombo: Codable, Hashable, Sendable {
    enum Key: Codable, Hashable, Sendable {
        /// A printable key, stored lowercased ("b", "1", ",").
        case char(String)
        case `return`, escape, tab, delete, space, up, down, left, right
    }

    var key: Key
    var command = false
    var shift = false
    var option = false
    var control = false

    init(_ key: Key, command: Bool = false, shift: Bool = false, option: Bool = false, control: Bool = false) {
        self.key = key
        self.command = command
        self.shift = shift
        self.option = option
        self.control = control
    }

    /// ⌘ + a character, the most common form.
    static func cmd(_ c: String, shift: Bool = false, option: Bool = false, control: Bool = false) -> KeyCombo {
        KeyCombo(.char(c), command: true, shift: shift, option: option, control: control)
    }

    // MARK: Display

    /// "⇧⌘L" — modifiers in the standard Apple order (⌃⌥⇧⌘), then the key.
    var display: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "") + keySymbol
    }

    var keySymbol: String {
        switch key {
        case .char(let c): c.uppercased()
        case .return: "↩"
        case .escape: "esc"
        case .tab: "⇥"
        case .delete: "⌫"
        case .space: "Space"
        case .up: "↑"
        case .down: "↓"
        case .left: "←"
        case .right: "→"
        }
    }

    /// "Shift Command L", for VoiceOver.
    var spokenName: String {
        var parts: [String] = []
        if control { parts.append("Control") }
        if option { parts.append("Option") }
        if shift { parts.append("Shift") }
        if command { parts.append("Command") }
        switch key {
        case .char(let c): parts.append(c.uppercased())
        case .return: parts.append("Return")
        case .escape: parts.append("Escape")
        case .tab: parts.append("Tab")
        case .delete: parts.append("Delete")
        case .space: parts.append("Space")
        case .up: parts.append("Up Arrow")
        case .down: parts.append("Down Arrow")
        case .left: parts.append("Left Arrow")
        case .right: parts.append("Right Arrow")
        }
        return parts.joined(separator: " ")
    }

    // MARK: SwiftUI

    var keyboardShortcut: KeyboardShortcut {
        let equivalent: KeyEquivalent = switch key {
        case .char(let c): KeyEquivalent(Character(c))
        case .return: .return
        case .escape: .escape
        case .tab: .tab
        case .delete: .delete
        case .space: .space
        case .up: .upArrow
        case .down: .downArrow
        case .left: .leftArrow
        case .right: .rightArrow
        }
        var modifiers: EventModifiers = []
        if command { modifiers.insert(.command) }
        if shift { modifiers.insert(.shift) }
        if option { modifiers.insert(.option) }
        if control { modifiers.insert(.control) }
        return KeyboardShortcut(equivalent, modifiers: modifiers)
    }

    /// A key press while recording a new shortcut (iPad hardware keyboard).
    init?(_ press: KeyPress) {
        let k = press.key
        let key: Key
        if k == .return { key = .return }
        else if k == .escape { key = .escape }
        else if k == .tab { key = .tab }
        else if k == .delete || k == .deleteForward { key = .delete }
        else if k == .space { key = .space }
        else if k == .upArrow { key = .up }
        else if k == .downArrow { key = .down }
        else if k == .leftArrow { key = .left }
        else if k == .rightArrow { key = .right }
        else {
            let c = k.character
            guard c.isLetter || c.isNumber || c.isPunctuation || c.isSymbol else { return nil }
            key = .char(String(c).lowercased())
        }
        self.init(key, command: press.modifiers.contains(.command), shift: press.modifiers.contains(.shift),
                  option: press.modifiers.contains(.option), control: press.modifiers.contains(.control))
    }
}

#if os(macOS)
import AppKit

extension KeyCombo {
    /// A key press while recording a new shortcut (Mac). Uses the key's unshifted character, so ⇧⌘3 is "3" + Shift.
    init?(_ event: NSEvent) {
        let key: Key
        switch event.keyCode {
        case 36, 76: key = .return
        case 53: key = .escape
        case 48: key = .tab
        case 51, 117: key = .delete
        case 49: key = .space
        case 123: key = .left
        case 124: key = .right
        case 125: key = .down
        case 126: key = .up
        default:
            guard let s = event.characters(byApplyingModifiers: []), s.count == 1, let c = s.first,
                  c.isLetter || c.isNumber || c.isPunctuation || c.isSymbol else { return nil }
            key = .char(s.lowercased())
        }
        let f = event.modifierFlags
        self.init(key, command: f.contains(.command), shift: f.contains(.shift),
                  option: f.contains(.option), control: f.contains(.control))
    }
}
#endif

/// Everything that has a keyboard shortcut, grouped the way Settings lists them.
enum ShortcutAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case newNote, search, addPDF, deleteNote, back, startLiveSession
    case toggleSidebar, toggleToolbar
    case goToday, goAll, goUntagged, goTodos, goLiveSessions, goPDFs, goAnnotations
    case bold, italic, heading1, heading2, heading3, heading4, checklist, toggleCheckbox, tag, link, table
    case readerNotes, previousAnnotation, nextAnnotation, zoomIn, zoomOut

    var id: String { rawValue }

    enum Section: String, CaseIterable, Identifiable {
        case notes = "Notes", view = "View", navigation = "Go to", formatting = "Formatting", reader = "PDF Reader"
        var id: String { rawValue }
        var actions: [ShortcutAction] { ShortcutAction.allCases.filter { $0.section == self } }
    }

    var section: Section {
        switch self {
        case .newNote, .search, .addPDF, .deleteNote, .back, .startLiveSession: .notes
        case .toggleSidebar, .toggleToolbar: .view
        case .goToday, .goAll, .goUntagged, .goTodos, .goLiveSessions, .goPDFs, .goAnnotations: .navigation
        case .readerNotes, .previousAnnotation, .nextAnnotation, .zoomIn, .zoomOut: .reader
        default: .formatting
        }
    }

    var title: String {
        switch self {
        case .newNote: "New Note"
        case .startLiveSession: "Start Live Session…"
        case .search: "Search Notes"
        case .addPDF: "Add PDF…"
        case .deleteNote: "Move to Trash"
        case .back: "Back"
        case .toggleSidebar: "Show or Hide Sidebar"
        case .toggleToolbar: "Show or Hide Formatting Toolbar"
        case .goToday: "Today"
        case .goAll: "All Notes"
        case .goUntagged: "Untagged"
        case .goTodos: "To-dos"
        case .goLiveSessions: "Live Sessions"
        case .goPDFs: "PDFs"
        case .goAnnotations: "Annotations"
        case .bold: "Bold"
        case .italic: "Italic"
        case .heading1: "Heading 1"
        case .heading2: "Heading 2"
        case .heading3: "Heading 3"
        case .heading4: "Heading 4"
        case .checklist: "Checklist"
        case .toggleCheckbox: "Check or Uncheck Item"
        case .tag: "Add Tag"
        case .link: "Link to a Note"
        case .table: "Insert Table"
        case .readerNotes: "Show or Hide Reading Notes"
        case .previousAnnotation: "Previous Annotation"
        case .nextAnnotation: "Next Annotation"
        case .zoomIn: "Zoom In"
        case .zoomOut: "Zoom Out"
        }
    }

    var symbol: String {
        switch self {
        case .newNote: "square.and.pencil"
        case .startLiveSession: "mic"
        case .search: "magnifyingglass"
        case .addPDF: "doc.badge.plus"
        case .deleteNote: "trash"
        case .back: "chevron.backward"
        case .toggleSidebar: "sidebar.left"
        case .toggleToolbar: "textformat"
        case .goToday: LibraryFilter.today.symbol
        case .goAll: LibraryFilter.all.symbol
        case .goUntagged: LibraryFilter.untagged.symbol
        case .goTodos: LibraryFilter.todos.symbol
        case .goLiveSessions: LibraryFilter.liveSessions.symbol
        case .goPDFs: LibraryFilter.pdfs.symbol
        case .goAnnotations: LibraryFilter.annotations.symbol
        case .bold: "bold"
        case .italic: "italic"
        case .heading1, .heading2, .heading3, .heading4: "textformat.size"
        case .checklist: "checklist"
        case .toggleCheckbox: "checkmark.square"
        case .tag: "number"
        case .link: "link"
        case .table: "tablecells"
        case .readerNotes: "sidebar.right"
        case .previousAnnotation: "chevron.up"
        case .nextAnnotation: "chevron.down"
        case .zoomIn: "plus.magnifyingglass"
        case .zoomOut: "minus.magnifyingglass"
        }
    }

    var defaultCombo: KeyCombo? {
        switch self {
        case .newNote: .cmd("n")
        case .startLiveSession: .cmd("l", option: true)
        case .search: .cmd("f")
        case .addPDF: .cmd("a", shift: true)
        case .deleteNote: KeyCombo(.delete, command: true, shift: true)
        case .back: KeyCombo(.escape)
        case .toggleSidebar: .cmd("s", control: true)
        case .toggleToolbar: .cmd("t", control: true)
        case .goToday: .cmd("1")
        case .goAll: .cmd("2")
        case .goUntagged: .cmd("3")
        case .goTodos: .cmd("4")
        case .goLiveSessions: .cmd("5")
        case .goPDFs: .cmd("6")
        case .goAnnotations: .cmd("7")
        case .bold: .cmd("b")
        case .italic: .cmd("i")
        case .heading1: .cmd("1", option: true)
        case .heading2: .cmd("2", option: true)
        case .heading3: .cmd("3", option: true)
        case .heading4: .cmd("4", option: true)
        case .checklist: .cmd("l", shift: true)
        case .toggleCheckbox: KeyCombo(.return, command: true)
        case .tag: .cmd("t", shift: true)
        case .link: .cmd("k")
        case .table: .cmd("t", option: true)
        case .readerNotes: .cmd("n", option: true)
        case .previousAnnotation: .cmd("[")
        case .nextAnnotation: .cmd("]")
        case .zoomIn: .cmd("=")
        case .zoomOut: .cmd("-")
        }
    }

    /// Commands that only make sense while a PDF is open in the reader.
    var needsPDF: Bool { section == .reader }

    /// Commands that only make sense while a note is open.
    var needsOpenNote: Bool {
        switch section {
        case .formatting, .reader: true
        default: self == .addPDF || self == .deleteNote || self == .toggleToolbar
        }
    }

    var filter: LibraryFilter? {
        switch self {
        case .goToday: .today
        case .goAll: .all
        case .goUntagged: .untagged
        case .goTodos: .todos
        case .goLiveSessions: .liveSessions
        case .goPDFs: .pdfs
        case .goAnnotations: .annotations
        default: nil
        }
    }

    var editorTool: EditorTool? {
        switch self {
        case .bold: .bold
        case .italic: .italic
        case .heading1: .heading(1)
        case .heading2: .heading(2)
        case .heading3: .heading(3)
        case .heading4: .heading(4)
        case .checklist: .checklist
        case .toggleCheckbox: .toggleCheckbox
        case .tag: .tag
        case .link: .link
        case .table: .table
        case .addPDF: .pdf
        case .toggleToolbar: .toggleToolbar
        default: nil
        }
    }
}

/// Why a shortcut can't be used.
enum ShortcutProblem: Equatable {
    case inUse(by: ShortcutAction)
    case reserved(String)
    case needsModifier
}

@MainActor @Observable
final class ShortcutStore {
    /// Changed shortcuts; a `nil` value means the person removed the shortcut.
    private(set) var overrides: [ShortcutAction: KeyCombo?] = [:]
    /// While Settings is recording a new shortcut, the app's own shortcuts are switched off
    /// so the keys reach the recorder instead of running a command.
    var isRecording = false

    private let defaults: UserDefaults?
    private static let storageKey = "CNKeyboardShortcuts"

    /// Shortcuts the system or standard editing commands own. They can't be assigned.
    static let reserved: [KeyCombo: String] = [
        .cmd("q"): "Quit", .cmd("w"): "Close Window", .cmd("h"): "Hide Garden",
        .cmd("h", option: true): "Hide Others", .cmd("m"): "Minimize", .cmd(","): "Settings",
        .cmd("c"): "Copy", .cmd("x"): "Cut", .cmd("v"): "Paste", .cmd("z"): "Undo",
        .cmd("z", shift: true): "Redo", .cmd("a"): "Select All", .cmd("`"): "Next Window",
        .cmd("f", control: true): "Full Screen", .cmd("q", control: true): "Lock Screen",
        KeyCombo(.delete, command: true): "Delete to Start of Line",
        KeyCombo(.left, command: true): "Move to Start of Line", KeyCombo(.right, command: true): "Move to End of Line",
        KeyCombo(.up, command: true): "Move to Top", KeyCombo(.down, command: true): "Move to Bottom",
        .cmd("3", shift: true): "Screenshot", .cmd("4", shift: true): "Screenshot",
        .cmd("5", shift: true): "Screenshot",
        KeyCombo(.tab, command: true): "Switch Apps", KeyCombo(.space, command: true): "Spotlight",
        KeyCombo(.space, control: true): "Switch Input Source",
    ]

    /// - Parameter defaults: where changes are saved. `nil` keeps them in memory (tests, previews).
    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        guard let data = defaults?.data(forKey: Self.storageKey),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        for (raw, combo) in saved.combos { if let a = ShortcutAction(rawValue: raw) { overrides[a] = .some(combo) } }
        for raw in saved.cleared { if let a = ShortcutAction(rawValue: raw) { overrides[a] = .some(nil) } }
    }

    // MARK: Reading

    func combo(for action: ShortcutAction) -> KeyCombo? {
        if let override = overrides[action] { return override }
        return action.defaultCombo
    }

    /// The shortcut to attach to a button: none while a new one is being recorded.
    func shortcut(for action: ShortcutAction) -> KeyboardShortcut? {
        isRecording ? nil : combo(for: action)?.keyboardShortcut
    }

    func isCustomized(_ action: ShortcutAction) -> Bool { overrides[action] != nil }

    /// The other command already using `combo`, if any.
    func action(using combo: KeyCombo, except action: ShortcutAction? = nil) -> ShortcutAction? {
        ShortcutAction.allCases.first { $0 != action && self.combo(for: $0) == combo }
    }

    func problem(with combo: KeyCombo, for action: ShortcutAction) -> ShortcutProblem? {
        if let owner = Self.reserved[combo] { return .reserved(owner) }
        // Letters, numbers and most keys type text, so they need ⌘ or ⌃. Escape can stand alone.
        if combo.key != .escape, !combo.command, !combo.control { return .needsModifier }
        if let other = self.action(using: combo, except: action) { return .inUse(by: other) }
        return nil
    }

    func message(for problem: ShortcutProblem, combo: KeyCombo) -> String {
        switch problem {
        case .inUse(let other):
            "\(combo.display) is already used for “\(other.title)”. Choose another shortcut, or change that one first."
        case .reserved(let owner):
            "\(combo.display) is used by the system for \(owner), so it can’t be used here."
        case .needsModifier:
            "Add ⌘ or ⌃ to \(combo.keySymbol) so the shortcut doesn’t get in the way of typing."
        }
    }

    // MARK: Changing

    /// Use `combo` for `action`. Returns the problem instead when it can't be used; nothing changes then.
    @discardableResult
    func set(_ combo: KeyCombo, for action: ShortcutAction) -> ShortcutProblem? {
        if let problem = problem(with: combo, for: action) { return problem }
        overrides[action] = combo == action.defaultCombo ? nil : .some(combo)
        save()
        return nil
    }

    /// Remove the shortcut from `action`.
    func clear(_ action: ShortcutAction) {
        overrides[action] = action.defaultCombo == nil ? nil : .some(nil)
        save()
    }

    /// Back to the default. Refused if another command has taken the default in the meantime.
    @discardableResult
    func reset(_ action: ShortcutAction) -> ShortcutProblem? {
        guard let combo = action.defaultCombo else {
            overrides[action] = nil
            save()
            return nil
        }
        if let other = self.action(using: combo, except: action) { return .inUse(by: other) }
        overrides[action] = nil
        save()
        return nil
    }

    func resetAll() {
        overrides = [:]
        save()
    }

    // MARK: Saving

    private struct Saved: Codable {
        var combos: [String: KeyCombo] = [:]
        var cleared: [String] = []
    }

    private func save() {
        guard let defaults else { return }
        var saved = Saved()
        for (action, combo) in overrides {
            if let combo { saved.combos[action.rawValue] = combo } else { saved.cleared.append(action.rawValue) }
        }
        if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: Self.storageKey) }
    }
}
