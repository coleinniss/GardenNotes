//  WidgetSync.swift
//  Keeps the widgets (Figma 09) and the library in step, both ways:
//  - App → widgets: after every change, write a small snapshot (to-dos, latest PDF + thumbnail) and reload timelines.
//  - Widgets → app: to-dos checked in a widget are queued in actions.json; the app applies them to the notes
//    when it becomes active, and every couple of seconds while it's running.

import Foundation
import PDFKit
import WidgetKit
import CaptionNotesUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
final class WidgetSync {
    private weak var store: NoteStore?
    private var pending: Task<Void, Never>?
    private var watcher: Timer?
    private var lastActions: Date?

    /// How many to-dos the widgets can show (medium shows 3; keep a few spare for checking in place).
    static let todoLimit = 6

    init(store: NoteStore) {
        self.store = store
    }

    /// Start watching for widget actions and write the first snapshot.
    func start() {
        applyWidgetActions()
        write(force: true)
        watcher?.invalidate()
        watcher = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    /// The library changed: refresh the widgets shortly (changes while typing are batched).
    func libraryChanged() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.write(force: false)
        }
    }

    private func poll() {
        // macOS: the shared folder appears once the widget has run; fill it right away.
        if WidgetShared.readSnapshot() == nil, WidgetShared.directory != nil { write(force: true) }
        let modified = WidgetShared.actionsModified
        guard modified != nil, modified != lastActions else { return }
        lastActions = modified
        applyWidgetActions()
    }

    // MARK: Widgets → app

    /// Apply to-dos checked or unchecked in a widget to their notes.
    func applyWidgetActions() {
        // In a demo, checks made in a widget wait for your own library (made-up to-dos aren't in it, so those are dropped).
        guard !DemoMode.isOn, let store else { return }
        let actions = WidgetShared.takeActions()
        guard !actions.isEmpty else { return }
        for action in actions {
            switch action.kind {
            case .setChecked: Self.setChecked(action.todo, action.checked, in: store)
            }
        }
        write(force: true)
    }

    static func setChecked(_ todo: WidgetTodo, _ checked: Bool, in store: NoteStore) {
        guard let note = store.note(todo.noteID) else { return }
        let ns = note.body as NSString
        let matches = NoteMarkup.checkboxes(in: note.body).filter { text(of: $0, in: ns) == todo.text }
        guard todo.occurrence < matches.count else { return }
        let box = matches[todo.occurrence]
        guard box.checked != checked else { return }
        store.update(todo.noteID) { n in
            n.body = (n.body as NSString).replacingCharacters(in: NSRange(location: box.marker.location + 3, length: 1),
                                                              with: checked ? "x" : " ")
        }
    }

    /// The item's raw text (used to find the line again when a widget checks it).
    nonisolated static func text(of box: NoteMarkup.Checkbox, in ns: NSString) -> String {
        let line = ns.substring(with: box.line)
        return line.count > 6 ? String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces) : ""
    }

    /// How the item reads in a widget: "**Privacy:** see [[Ch. 2]]" → "Privacy: see Ch. 2".
    nonisolated static func plain(_ text: String) -> String {
        var s = text.replacingOccurrences(of: "**", with: "")
        s = s.replacingOccurrences(of: #"\[\[([^\[\]]*)\]\]"#, with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?<![\w])_(\S(?:.*?\S)?)_(?![\w])"#, with: "$1", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespaces)
    }

    // MARK: App → widgets

    static func snapshot(of notes: [Note]) -> WidgetSnapshot {
        var open: [WidgetTodo] = []
        var done: [WidgetTodo] = []
        var openCount = 0
        for note in notes where note.trashed == nil {
            let ns = note.body as NSString
            var seen: [String: Int] = [:]
            for box in NoteMarkup.checkboxes(in: note.body) {
                let text = text(of: box, in: ns)
                let occurrence = seen[text, default: 0]
                seen[text] = occurrence + 1
                guard !text.isEmpty else { continue }
                let todo = WidgetTodo(noteID: note.id, occurrence: occurrence, text: text, label: plain(text), checked: box.checked,
                                      noteTitle: note.displayTitle)
                if box.checked { done.append(todo) } else { open.append(todo); openCount += 1 }
            }
        }
        // Most recently edited notes first, keeping each note's own order.
        let order = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0.modified) })
        let byRecent: (WidgetTodo, WidgetTodo) -> Bool = { (order[$0.noteID] ?? .distantPast) > (order[$1.noteID] ?? .distantPast) }
        let todos = Array((stableSorted(open, by: byRecent) + stableSorted(done, by: byRecent)).prefix(todoLimit))

        let latest = notes.filter { $0.trashed == nil }
            .flatMap { note in note.attachments.map { (note, $0) } }
            .max { $0.1.added < $1.1.added }
        let pdf = latest.map { note, a in
            WidgetPDF(noteID: note.id, attachmentID: a.id, title: a.title,
                      added: Date(timeIntervalSince1970: a.added.timeIntervalSince1970.rounded(.down)),
                      pageCount: a.pageCount, thumbnailFile: "thumb-\(a.id.uuidString).png")
        }
        return WidgetSnapshot(todos: todos, openCount: openCount, recentPDF: pdf)
    }

    private static func stableSorted(_ items: [WidgetTodo], by less: (WidgetTodo, WidgetTodo) -> Bool) -> [WidgetTodo] {
        items.enumerated().sorted { a, b in
            if less(a.element, b.element) { return true }
            if less(b.element, a.element) { return false }
            return a.offset < b.offset
        }.map(\.element)
    }

    private func write(force: Bool) {
        guard let store else { return }
        let snapshot = Self.snapshot(of: store.notes)
        if let pdf = snapshot.recentPDF { Self.writeThumbnail(for: pdf, in: store) }
        if WidgetShared.writeSnapshot(snapshot) || force {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// First page of the latest PDF as a small PNG for the "Most recent" widget (widgets can't open the library).
    private static func writeThumbnail(for pdf: WidgetPDF, in store: NoteStore) {
        guard let name = pdf.thumbnailFile, let url = WidgetShared.thumbnailURL(name),
              !FileManager.default.fileExists(atPath: url.path),
              let attachment = store.note(pdf.noteID)?.attachments.first(where: { $0.id == pdf.attachmentID }),
              let file = attachment.fileURL, let page = PDFDocument(url: file)?.page(at: 0) else { return }
        // Old thumbnails go; only the latest is shown.
        if let dir = WidgetShared.directory,
           let old = try? FileManager.default.contentsOfDirectory(atPath: dir.path) {
            for f in old where f.hasPrefix("thumb-") { try? FileManager.default.removeItem(at: dir.appendingPathComponent(f)) }
        }
        let image = page.thumbnail(of: CGSize(width: 240, height: 320), for: .mediaBox)
        #if os(macOS)
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        #else
        guard let png = image.pngData() else { return }
        #endif
        try? png.write(to: url, options: .atomic)
    }
}
