//  WidgetSnapshot.swift
//  What the app shares with its widgets (Figma 09 Widgets), and what the widgets send back.
//  The app writes `snapshot.json` (+ a PDF thumbnail) whenever the library changes; a widget that checks off
//  a to-do updates the snapshot right away and appends to `actions.json`, which the app applies to the note.
//
//  Where the files live:
//  - iPadOS: the shared App Group container.
//  - macOS: the widget extension's own sandbox container. The app isn't sandboxed, so it can write there,
//    and this works without a signing team (unsigned App Groups aren't trusted on macOS).

import Foundation

public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public var todos: [WidgetTodo]
    /// Unchecked to-dos in all notes.
    public var openCount: Int
    public var recentPDF: WidgetPDF?
    public var updated: Date

    public init(todos: [WidgetTodo], openCount: Int, recentPDF: WidgetPDF?, updated: Date = .now) {
        self.todos = todos
        self.openCount = openCount
        self.recentPDF = recentPDF
        self.updated = updated
    }

    public static let empty = WidgetSnapshot(todos: [], openCount: 0, recentPDF: nil)

    public static let sample = WidgetSnapshot(
        todos: [
            WidgetTodo(noteID: UUID(), occurrence: 0, text: "Email Dr. Kim re: ch. 2", checked: false, noteTitle: "Chapter 2 outline"),
            WidgetTodo(noteID: UUID(), occurrence: 0, text: "Return library books", checked: false, noteTitle: "Errands"),
            WidgetTodo(noteID: UUID(), occurrence: 0, text: "Pick up prescription", checked: true, noteTitle: "Errands"),
        ],
        openCount: 4,
        recentPDF: WidgetPDF(noteID: UUID(), attachmentID: UUID(), title: "Ch. 7 Cellular respiration",
                             added: .now, pageCount: 34, thumbnailFile: nil))
}

public struct WidgetTodo: Codable, Hashable, Identifiable, Sendable {
    public var noteID: UUID
    /// Which line with this same text in the note (0 for the first).
    public var occurrence: Int
    /// The line's text as written (to find it again in the note).
    public var text: String
    /// The text without formatting marks, as the widget shows it.
    public var label: String
    public var checked: Bool
    public var noteTitle: String

    public var id: String { "\(noteID.uuidString)|\(occurrence)|\(text)" }

    public init(noteID: UUID, occurrence: Int, text: String, label: String? = nil, checked: Bool, noteTitle: String) {
        self.noteID = noteID
        self.occurrence = occurrence
        self.text = text
        self.label = label ?? text
        self.checked = checked
        self.noteTitle = noteTitle
    }
}

public struct WidgetPDF: Codable, Hashable, Sendable {
    public var noteID: UUID
    public var attachmentID: UUID
    public var title: String
    public var added: Date
    public var pageCount: Int
    /// A PNG of the first page, next to snapshot.json.
    public var thumbnailFile: String?

    public init(noteID: UUID, attachmentID: UUID, title: String, added: Date, pageCount: Int, thumbnailFile: String?) {
        self.noteID = noteID
        self.attachmentID = attachmentID
        self.title = title
        self.added = added
        self.pageCount = pageCount
        self.thumbnailFile = thumbnailFile
    }
}

/// Something done in a widget, for the app to apply to the library.
public struct WidgetAction: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case setChecked }
    public var kind: Kind
    public var todo: WidgetTodo
    public var checked: Bool
    public var date: Date

    public init(kind: Kind, todo: WidgetTodo, checked: Bool, date: Date = .now) {
        self.kind = kind
        self.todo = todo
        self.checked = checked
        self.date = date
    }
}

/// Links from widgets into the app ("captionnotes://…").
public enum WidgetLink {
    public static let scheme = "captionnotes"
    public static let newNote = URL(string: "captionnotes://new")!
    public static let todos = URL(string: "captionnotes://todos")!
    public static let newTodo = URL(string: "captionnotes://todo/new")!
    public static let pdfs = URL(string: "captionnotes://pdfs")!
    public static func note(_ id: UUID) -> URL { URL(string: "captionnotes://note/\(id.uuidString)")! }
    public static func openPDF(_ pdf: WidgetPDF) -> URL {
        URL(string: "captionnotes://pdf/\(pdf.noteID.uuidString)/\(pdf.attachmentID.uuidString)")!
    }
    public static func addPDFToNote(_ pdf: WidgetPDF) -> URL {
        URL(string: "captionnotes://pdf-add/\(pdf.noteID.uuidString)/\(pdf.attachmentID.uuidString)")!
    }
}

/// Reading and writing the shared files. Both sides use NSFileCoordinator so a widget tap and an app save don't collide.
public enum WidgetShared {
    /// iPad only.
    public static let appGroup = "group.com.slowgarden.notes"
    /// Mac only: the iPad app has its own IDs (com.slowgarden.notes), set in the Xcode project.
    public static let widgetBundleID = "com.captionnotes.CaptionNotes.Widgets"
    public static let widgetKind = (newNote: "NewNoteWidget", todo: "TodoWidget", recentPDF: "RecentPDFWidget")

    /// The shared folder, or nil if it can't be reached yet (on macOS, before the widget has run once).
    public static var directory: URL? {
        #if os(macOS)
        let isWidget = Bundle.main.bundleIdentifier == widgetBundleID
        let base: URL
        if isWidget {
            // Inside the sandbox, Application Support is already the widget's container.
            guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
            base = support
        } else {
            let container = URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Library/Containers/\(widgetBundleID)/Data", isDirectory: true)
            // Never create the container ourselves: the system makes it the first time the widget runs.
            guard FileManager.default.fileExists(atPath: container.path) else { return nil }
            base = container.appendingPathComponent("Library/Application Support", isDirectory: true)
        }
        let dir = base.appendingPathComponent("CaptionNotesWidgets", isDirectory: true)
        #else
        guard let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else { return nil }
        let dir = group.appendingPathComponent("CaptionNotesWidgets", isDirectory: true)
        #endif
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var snapshotURL: URL? { directory?.appendingPathComponent("snapshot.json") }
    static var actionsURL: URL? { directory?.appendingPathComponent("actions.json") }

    public static func thumbnailURL(_ name: String) -> URL? { directory?.appendingPathComponent(name) }

    public static func readSnapshot() -> WidgetSnapshot? {
        guard let url = snapshotURL else { return nil }
        return coordinatedRead(url).flatMap { try? decoder.decode(WidgetSnapshot.self, from: $0) }
    }

    /// Writes the snapshot if it changed (ignoring `updated`). Returns true when it wrote.
    @discardableResult
    public static func writeSnapshot(_ snapshot: WidgetSnapshot) -> Bool {
        guard let url = snapshotURL else { return false }
        // Compare as saved (dates keep whole seconds), ignoring when it was made.
        if let old = readSnapshot() {
            var candidate = snapshot
            candidate.updated = old.updated
            if let a = try? encoder.encode(candidate), let b = try? encoder.encode(old), a == b { return false }
        }
        guard let data = try? encoder.encode(snapshot) else { return false }
        coordinatedWrite(url, data)
        return true
    }

    public static func readActions() -> [WidgetAction] {
        guard let url = actionsURL, let data = coordinatedRead(url) else { return [] }
        return (try? decoder.decode([WidgetAction].self, from: data)) ?? []
    }

    /// When actions.json last changed (cheap check for the app's watcher).
    public static var actionsModified: Date? {
        guard let url = actionsURL else { return nil }
        return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Widget side: check a to-do off (or on). Updates the snapshot now so the widget redraws, and queues it for the app.
    public static func setChecked(_ todoID: String, _ checked: Bool) {
        guard let actionsURL, let snapshotURL else { return }
        var snapshot = readSnapshot() ?? .empty
        guard let i = snapshot.todos.firstIndex(where: { $0.id == todoID }) else { return }
        let todo = snapshot.todos[i]
        snapshot.todos[i].checked = checked
        if todo.checked != checked { snapshot.openCount = max(0, snapshot.openCount + (checked ? -1 : 1)) }
        if let data = try? encoder.encode(snapshot) { coordinatedWrite(snapshotURL, data) }
        var error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: actionsURL, options: [], error: &error) { url in
            var actions = (try? Data(contentsOf: url)).flatMap { try? decoder.decode([WidgetAction].self, from: $0) } ?? []
            actions.append(WidgetAction(kind: .setChecked, todo: todo, checked: checked))
            if let data = try? encoder.encode(actions) { try? data.write(to: url, options: .atomic) }
        }
    }

    /// App side: take the queued actions (and clear the queue) in one step.
    public static func takeActions() -> [WidgetAction] {
        guard let url = actionsURL, FileManager.default.fileExists(atPath: url.path) else { return [] }
        var taken: [WidgetAction] = []
        var error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &error) { url in
            taken = (try? Data(contentsOf: url)).flatMap { try? decoder.decode([WidgetAction].self, from: $0) } ?? []
            try? FileManager.default.removeItem(at: url)
        }
        return taken
    }

    private static func coordinatedRead(_ url: URL) -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        var data: Data?
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { data = try? Data(contentsOf: $0) }
        return data
    }

    private static func coordinatedWrite(_ url: URL, _ data: Data) {
        var error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &error) {
            try? data.write(to: $0, options: .atomic)
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = .sortedKeys; return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }()
}
