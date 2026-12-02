//  RemindersSync.swift
//  Figma T7 "Sync with Apple Reminders": two-way, completed items too, into a Reminders list named "Garden".
//  - Every checkbox in a note becomes a reminder (linking back to its note).
//  - Checking one off in either app checks it off in the other; renaming one in Reminders renames the line.
//  - Removing the line (or trashing its note) removes the reminder. Deleting the reminder leaves the line alone
//    and stops syncing it.
//  - Reminders added to the "Garden" list in the Reminders app go into a note called "From Reminders".
//  The matching is plain data (RemindersPlan) so it's testable; RemindersSync applies it with EventKit.

import Foundation
import EventKit
import CaptionNotesUI

// MARK: - Plan (no EventKit)

/// A checkbox line in a note.
struct SyncTodo: Hashable, Sendable {
    var noteID: UUID
    /// Position among the note's to-dos (finds the line again after its text changes).
    var ordinal: Int
    /// The line's text as written.
    var text: String
    var checked: Bool
    var noteTitle: String
    var title: String { WidgetSync.plain(text) }
}

/// A reminder in the Caption Notes list.
struct SyncReminder: Hashable, Sendable {
    var id: String
    var title: String
    var completed: Bool
}

/// What was true the last time a to-do and its reminder were in step.
struct ReminderLink: Codable, Hashable, Sendable {
    /// nil: the reminder was deleted in Reminders, so this line isn't synced any more.
    var reminderID: String?
    var noteID: UUID
    var text: String
    var ordinal: Int
    var checked: Bool
    var title: String
}

enum RemindersPlan {
    enum Action: Hashable {
        case create(SyncTodo)
        case update(reminderID: String, title: String?, completed: Bool?, todo: SyncTodo)
        case delete(reminderID: String)
        case setChecked(SyncTodo, Bool)
        case rename(SyncTodo, to: String)
        /// A reminder added in the Reminders app: add it to the "From Reminders" note.
        case adopt(SyncReminder)
    }

    /// Everything to do to bring both sides in step, and the links to keep for the to-dos that stay as they are
    /// (create / adopt add their own links once they've run).
    static func make(todos: [SyncTodo], reminders: [SyncReminder], links: [ReminderLink]) -> (actions: [Action], links: [ReminderLink]) {
        let remote = Dictionary(reminders.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var free = todos
        var matched: [(ReminderLink, SyncTodo?)] = []

        // 1. Same note, same text (closest position first). 2. Same note, same position: the line was edited.
        var unmatched: [ReminderLink] = []
        for link in links {
            let candidates = free.indices.filter { free[$0].noteID == link.noteID && free[$0].text == link.text }
            if let i = candidates.min(by: { abs(free[$0].ordinal - link.ordinal) < abs(free[$1].ordinal - link.ordinal) }) {
                matched.append((link, free.remove(at: i)))
            } else {
                unmatched.append(link)
            }
        }
        for link in unmatched {
            if let i = free.firstIndex(where: { $0.noteID == link.noteID && $0.ordinal == link.ordinal }),
               !links.contains(where: { $0.noteID == link.noteID && $0.text == free[i].text }) {
                matched.append((link, free.remove(at: i)))
            } else {
                matched.append((link, nil))
            }
        }

        var actions: [Action] = []
        var kept: [ReminderLink] = []
        for (link, todo) in matched {
            guard let todo else {
                // The line is gone (or its note is in the Trash).
                if let id = link.reminderID, remote[id] != nil { actions.append(.delete(reminderID: id)) }
                continue
            }
            guard let id = link.reminderID else {
                // Deleted in Reminders earlier: keep ignoring this line.
                kept.append(ReminderLink(reminderID: nil, noteID: todo.noteID, text: todo.text, ordinal: todo.ordinal,
                                         checked: todo.checked, title: todo.title))
                continue
            }
            guard let reminder = remote[id] else {
                kept.append(ReminderLink(reminderID: nil, noteID: todo.noteID, text: todo.text, ordinal: todo.ordinal,
                                         checked: todo.checked, title: todo.title))
                continue
            }
            // Completion: whichever side changed since last time wins (Reminders first if both did).
            var checked = todo.checked
            var setCompleted: Bool?
            if reminder.completed != link.checked {
                checked = reminder.completed
                if todo.checked != checked { actions.append(.setChecked(todo, checked)) }
            } else if todo.checked != link.checked {
                setCompleted = todo.checked
            }
            // Title the same way.
            var text = todo.text
            var setTitle: String?
            let reminderTitle = reminder.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if reminderTitle != link.title, !reminderTitle.isEmpty {
                if reminderTitle != todo.title {
                    actions.append(.rename(todo, to: reminderTitle))
                    text = reminderTitle
                }
            } else if todo.title != link.title || todo.title != reminderTitle {
                setTitle = todo.title
            }
            if setTitle != nil || setCompleted != nil {
                actions.append(.update(reminderID: id, title: setTitle, completed: setCompleted, todo: todo))
            }
            let title = setTitle ?? (reminderTitle.isEmpty ? todo.title : reminderTitle)
            kept.append(ReminderLink(reminderID: id, noteID: todo.noteID, text: text, ordinal: todo.ordinal, checked: checked, title: title))
        }

        actions += free.map(Action.create)
        let known = Set(links.compactMap(\.reminderID))
        actions += reminders.filter { !known.contains($0.id) && !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }.map(Action.adopt)
        return (actions, kept)
    }

    /// The to-dos in a library, in note order.
    static func todos(in notes: [Note]) -> [SyncTodo] {
        notes.filter { $0.trashed == nil }.flatMap { note -> [SyncTodo] in
            let ns = note.body as NSString
            return NoteMarkup.checkboxes(in: note.body)
                .map { (WidgetSync.text(of: $0, in: ns), $0.checked) }
                .filter { !$0.0.isEmpty }
                .enumerated()
                .map { SyncTodo(noteID: note.id, ordinal: $0.offset, text: $0.element.0, checked: $0.element.1, noteTitle: note.displayTitle) }
        }
    }
}

// MARK: - Applying it (EventKit)

@MainActor @Observable
final class RemindersSync {
    enum Status: Equatable { case off, needsAccess, denied, syncing, synced(Date), failed(String) }

    static let enabledKey = "reminders.sync"
    static let listName = "Garden"
    static let inboxTitle = "From Reminders"
    private static let linksKey = "reminders.links"
    private static let listKey = "reminders.list"

    private(set) var status: Status = .off
    private weak var store: NoteStore?
    @ObservationIgnored private let events = EKEventStore()
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var observer: NSObjectProtocol?

    init(store: NoteStore) {
        self.store = store
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: events, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedule(after: .seconds(1)) }
        }
    }

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static var hasAccess: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    /// Turn sync on (asking for Reminders access the first time) or off.
    func setEnabled(_ on: Bool) async {
        if !on {
            UserDefaults.standard.set(false, forKey: Self.enabledKey)
            status = .off
            return
        }
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: break
        case .notDetermined:
            let granted = (try? await events.requestFullAccessToReminders()) ?? false
            guard granted else { status = .denied; UserDefaults.standard.set(false, forKey: Self.enabledKey); return }
        default:
            status = .denied
            UserDefaults.standard.set(false, forKey: Self.enabledKey)
            return
        }
        UserDefaults.standard.set(true, forKey: Self.enabledKey)
        await syncNow()
    }

    /// The library or Reminders changed: sync shortly (edits while typing are batched).
    func schedule(after delay: Duration = .seconds(2)) {
        guard Self.isEnabled else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    func syncNow() async {
        guard Self.isEnabled else { status = .off; return }
        guard Self.hasAccess else { status = EKEventStore.authorizationStatus(for: .reminder) == .notDetermined ? .needsAccess : .denied; return }
        guard !running else { again = true; return }
        running = true
        defer {
            running = false
            if again { again = false; schedule(after: .milliseconds(300)) }
        }
        guard let store else { return }
        status = .syncing
        do {
            let list = try calendar()
            let items = try await fetch(in: list)
            let byID = Dictionary(items.map { ($0.calendarItemIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
            let reminders = items.map { SyncReminder(id: $0.calendarItemIdentifier, title: $0.title ?? "", completed: $0.isCompleted) }
            let plan = RemindersPlan.make(todos: RemindersPlan.todos(in: store.notes), reminders: reminders, links: loadLinks())
            var links = plan.links
            var dirty = false

            for action in plan.actions {
                switch action {
                case .create(let todo):
                    let r = EKReminder(eventStore: events)
                    r.calendar = list
                    fill(r, from: todo)
                    r.isCompleted = todo.checked
                    try events.save(r, commit: false)
                    dirty = true
                    links.append(ReminderLink(reminderID: r.calendarItemIdentifier, noteID: todo.noteID, text: todo.text,
                                              ordinal: todo.ordinal, checked: todo.checked, title: todo.title))
                case .update(let id, let title, let completed, let todo):
                    guard let r = byID[id] else { continue }
                    if let title { r.title = title }
                    if let completed { r.isCompleted = completed }
                    fill(r, from: todo, titleToo: false)
                    try events.save(r, commit: false)
                    dirty = true
                case .delete(let id):
                    if let r = byID[id] { try events.remove(r, commit: false); dirty = true }
                case .setChecked(let todo, let checked):
                    Self.setChecked(todo, checked, in: store)
                case .rename(let todo, let title):
                    Self.rename(todo, to: title, in: store)
                case .adopt(let reminder):
                    let todo = Self.addToInbox(reminder, in: store)
                    links.append(ReminderLink(reminderID: reminder.id, noteID: todo.noteID, text: todo.text, ordinal: todo.ordinal,
                                              checked: reminder.completed, title: todo.title))
                    if let r = byID[reminder.id] { fill(r, from: todo, titleToo: false); try events.save(r, commit: false); dirty = true }
                }
            }
            if dirty { try events.commit() }
            saveLinks(links)
            status = .synced(.now)
        } catch {
            events.reset()
            status = .failed(error.localizedDescription)
        }
    }

    // MARK: EventKit helpers

    private func fill(_ r: EKReminder, from todo: SyncTodo, titleToo: Bool = true) {
        if titleToo { r.title = todo.title }
        r.url = WidgetLink.note(todo.noteID)
        r.notes = "From “\(todo.noteTitle)” in Garden"
    }

    /// The "Garden" list, made the first time (in the same account as the default Reminders list).
    private func calendar() throws -> EKCalendar {
        if let id = UserDefaults.standard.string(forKey: Self.listKey), let c = events.calendar(withIdentifier: id) { return c }
        if let c = events.calendars(for: .reminder).first(where: { $0.title == Self.listName }) {
            UserDefaults.standard.set(c.calendarIdentifier, forKey: Self.listKey)
            return c
        }
        let c = EKCalendar(for: .reminder, eventStore: events)
        c.title = Self.listName
        guard let source = events.defaultCalendarForNewReminders()?.source
                ?? events.sources.first(where: { $0.sourceType == .local || $0.sourceType == .calDAV }) else {
            throw NSError(domain: "CaptionNotes", code: 1, userInfo: [NSLocalizedDescriptionKey: "No Reminders account on this device."])
        }
        c.source = source
        try events.saveCalendar(c, commit: true)
        UserDefaults.standard.set(c.calendarIdentifier, forKey: Self.listKey)
        return c
    }

    private func fetch(in list: EKCalendar) async throws -> [EKReminder] {
        let predicate = events.predicateForReminders(in: [list])
        let ids: [String]? = await withCheckedContinuation { cont in
            events.fetchReminders(matching: predicate) { cont.resume(returning: $0?.map(\.calendarItemIdentifier)) }
        }
        // No answer isn't an empty list: treating it as one would unlink every to-do.
        guard let ids else {
            throw NSError(domain: "CaptionNotes", code: 2, userInfo: [NSLocalizedDescriptionKey: "Reminders couldn’t be read. Garden will try again."])
        }
        // Look them up again on the main actor (EKReminder isn't Sendable).
        return ids.compactMap { events.calendarItem(withIdentifier: $0) as? EKReminder }
    }

    private func loadLinks() -> [ReminderLink] {
        guard let data = UserDefaults.standard.data(forKey: Self.linksKey) else { return [] }
        return (try? JSONDecoder().decode([ReminderLink].self, from: data)) ?? []
    }

    private func saveLinks(_ links: [ReminderLink]) {
        if let data = try? JSONEncoder().encode(links) { UserDefaults.standard.set(data, forKey: Self.linksKey) }
    }

    // MARK: Changing notes

    private static func box(for todo: SyncTodo, in note: Note) -> NoteMarkup.Checkbox? {
        let ns = note.body as NSString
        let boxes = NoteMarkup.checkboxes(in: note.body).filter { !WidgetSync.text(of: $0, in: ns).isEmpty }
        if todo.ordinal < boxes.count, WidgetSync.text(of: boxes[todo.ordinal], in: ns) == todo.text { return boxes[todo.ordinal] }
        return boxes.first { WidgetSync.text(of: $0, in: ns) == todo.text }
    }

    static func setChecked(_ todo: SyncTodo, _ checked: Bool, in store: NoteStore) {
        guard let note = store.note(todo.noteID), let box = box(for: todo, in: note), box.checked != checked else { return }
        store.update(todo.noteID) { n in
            n.body = (n.body as NSString).replacingCharacters(in: NSRange(location: box.marker.location + 3, length: 1), with: checked ? "x" : " ")
        }
    }

    static func rename(_ todo: SyncTodo, to title: String, in store: NoteStore) {
        guard let note = store.note(todo.noteID), let box = box(for: todo, in: note) else { return }
        let line = (note.body as NSString).substring(with: box.line)
        let prefix = String(line.prefix(6)) // "- [ ] "
        store.update(todo.noteID) { n in
            n.body = (n.body as NSString).replacingCharacters(in: box.line, with: prefix + title.replacingOccurrences(of: "\n", with: " "))
        }
    }

    /// Add a reminder made in the Reminders app to the "From Reminders" note.
    static func addToInbox(_ reminder: SyncReminder, in store: NoteStore) -> SyncTodo {
        let title = reminder.title.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        let id = store.notes.first { $0.trashed == nil && $0.title == inboxTitle }?.id ?? {
            let id = store.create()
            store.update(id) { $0.title = inboxTitle }
            return id
        }()
        store.update(id) { n in
            let body = n.body.trimmingCharacters(in: .newlines)
            n.body = (body.isEmpty ? "" : body + "\n") + "- [\(reminder.completed ? "x" : " ")] " + title
        }
        let todos = RemindersPlan.todos(in: [store.note(id)!])
        return todos.last ?? SyncTodo(noteID: id, ordinal: 0, text: title, checked: reminder.completed, noteTitle: inboxTitle)
    }
}
