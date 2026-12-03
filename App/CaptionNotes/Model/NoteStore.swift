//  NoteStore.swift
//  In-memory store saved as JSON in Application Support.
//  Stand-in for the Core Data + CloudKit layer: views only use this API, so the backing store can be swapped.

import Foundation
import Observation

@MainActor @Observable
final class NoteStore {
    private(set) var notes: [Note] = []
    /// Tag colors keyed by lowercased tag ("#class/bio").
    private(set) var tagColors: [String: TagColor] = [:]
    /// Who each shared space is shared with (Sharing.swift).
    private(set) var spaceSharing: [String: SpaceSharing] = [:]
    /// Where this library saves. A library that couldn't be read is left alone, and saving goes to a recovery file.
    private(set) var fileURL: URL?
    /// The saved library couldn't be read at launch (RootView says so).
    private(set) var couldNotReadLibrary = false
    @ObservationIgnored private let writer = LibraryWriter()
    private var saveTask: Task<Void, Never>?
    /// Keeps the widgets current (the real library; in a demo, the made-up notes take their place).
    @ObservationIgnored private(set) lazy var widgets: WidgetSync? = fileURL == NoteStore.defaultURL || DemoMode.isOn ? WidgetSync(store: self) : nil
    /// Two-way sync with Apple Reminders when it's turned on in Settings (real library only).
    @ObservationIgnored private(set) lazy var reminders: RemindersSync? = fileURL == NoteStore.defaultURL ? RemindersSync(store: self) : nil

    /// Your notes on your other devices, through iCloud, when it's turned on in Settings (real library only).
    @ObservationIgnored private(set) lazy var cloud: CloudSync? = {
        guard let fileURL, !couldNotReadLibrary else { return nil }
        if fileURL == NoteStore.defaultURL { return CloudSync(store: self, libraryURL: fileURL) }
        #if DEBUG
        if isSyncTest { return CloudSync(store: self, libraryURL: fileURL, isTest: true) }
        #endif
        return nil
    }()
    #if DEBUG
    /// Known before the library loads: clearing old Trash then already asks for `cloud`.
    @ObservationIgnored private let isSyncTest: Bool
    #endif

    /// - Parameter fileURL: where to persist. `nil` keeps everything in memory (previews, tests).
    init(fileURL: URL? = NoteStore.defaultURL, seed: [Note] = SampleData.notes(), isSyncTest: Bool = false) {
        #if DEBUG
        self.isSyncTest = isSyncTest
        #endif
        self.fileURL = fileURL
        notes = seed
        spaceSharing = SampleData.sharing.filter { name, _ in seed.contains { $0.space == name } }
        guard let mainURL = fileURL, FileManager.default.fileExists(atPath: mainURL.path) else { return }
        var saved = SavedLibrary.read(mainURL)
        if saved == nil {
            // Never save over a library that couldn't be read. Changes go to a recovery file beside it, which also
            // keeps the widgets and Reminders from seeing an empty library (they'd delete every synced reminder).
            couldNotReadLibrary = true
            var recovery = Self.recoveryURL(for: mainURL)
            saved = SavedLibrary.read(recovery)
            if saved == nil, FileManager.default.fileExists(atPath: recovery.path) {
                recovery = recovery.deletingPathExtension().appendingPathExtension("\(UUID().uuidString).json")
            }
            self.fileURL = recovery
        }
        notes = saved?.notes ?? []
        tagColors = saved?.tagColors ?? [:]
        spaceSharing = saved?.spaceSharing ?? [:]
        guard !couldNotReadLibrary else { return }
        // A new note that was never written in (app quit or killed while it was open) isn't kept.
        let loaded = Set(notes.map(\.id))
        notes.removeAll(where: \.isEmpty)
        purgeOldTrash()
        CloudSync.remember(deleted: loaded.subtracting(notes.map(\.id)), libraryURL: mainURL)
        // Libraries saved before PDFs existed: give the sample PDF note its file (once, so removing it sticks).
        let backfillKey = "CNSamplePDFBackfilled"
        if !UserDefaults.standard.bool(forKey: backfillKey) {
            UserDefaults.standard.set(true, forKey: backfillKey)
            if let i = notes.firstIndex(where: { $0.title == SamplePDF.noteTitle && $0.attachments.isEmpty }),
               case .pdf = notes[i].kind, let sample = SamplePDF.attachment() {
                notes[i].attachments = [sample]
                scheduleSave()
            }
        }
        // Libraries saved before sharing: the sample spaces get their sample people (once).
        let sharingKey = "CNSampleSharingAdded"
        if !UserDefaults.standard.bool(forKey: sharingKey) {
            UserDefaults.standard.set(true, forKey: sharingKey)
            for (name, info) in SampleData.sharing where spaceSharing[name] == nil && notes.contains(where: { $0.space == name }) {
                spaceSharing[name] = info
            }
            scheduleSave()
        }
        // Libraries saved before the PDF Reader: give the sample PDF its sample annotations (once).
        let annotationsKey = "CNSampleAnnotationsAdded"
        if !UserDefaults.standard.bool(forKey: annotationsKey) {
            UserDefaults.standard.set(true, forKey: annotationsKey)
            for i in notes.indices {
                for j in notes[i].attachments.indices
                where notes[i].attachments[j].fileName == SamplePDF.fileName && notes[i].attachments[j].annotations.isEmpty {
                    notes[i].attachments[j].annotations = SamplePDF.annotations
                    saveNow() // the flag is already set, so don't risk losing this to a quit before a delayed save
                }
            }
        }
    }

    /// The store for this launch. The "Garden (Empty)" scheme passes `-CNEmptyLibrary`
    /// to start with no sample notes, saved in a separate file so it never mixes with the demo library.
    static func forLaunch(arguments: [String] = ProcessInfo.processInfo.arguments) -> NoteStore {
        #if DEBUG
        if let mock = MockLibrary.store(arguments: arguments) { return mock }
        if DemoMode.isOn { return DemoMode.makeStore() }
        #endif
        if arguments.contains("-CNEmptyLibrary") {
            return NoteStore(fileURL: url(named: "CaptionNotes-Empty.json"), seed: [])
        }
        #if DEBUG
        // `-CNSyncTest <path>` syncs the made-up library at that path in a test area of iCloud.
        if let i = arguments.firstIndex(of: "-CNSyncTest"), i + 1 < arguments.count {
            // A bare name is a file beside the real library (iPad).
            let path = arguments[i + 1]
            let store = NoteStore(fileURL: path.contains("/") ? URL(fileURLWithPath: path) : url(named: path), seed: [], isSyncTest: true)
            return store
        }
        // `-CNSampleNotes` fills a new library with the example notes.
        if arguments.contains("-CNSampleNotes") { return NoteStore() }
        #endif
        return NoteStore(seed: WelcomeNote.notes())
    }

    nonisolated static var defaultURL: URL? { url(named: "CaptionNotes.json") }

    nonisolated static func url(named name: String) -> URL? {
        guard let dir = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true) else { return nil }
        return dir.appendingPathComponent(name)
    }

    nonisolated static func recoveryURL(for url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("recovery.json")
    }

    // MARK: Reading

    func note(_ id: Note.ID) -> Note? { notes.first { $0.id == id } }

    /// Newest first.
    func notes(in filter: LibraryFilter, matching query: String = "", tags: Set<String> = []) -> [Note] {
        notes.filter { note in
            filter.includes(note) && note.matches(query)
                && tags.allSatisfy { t in note.tags.contains { TagParser.tag($0, isWithin: t) } }
        }
        .sorted { $0.modified > $1.modified }
    }

    func count(_ filter: LibraryFilter) -> Int { notes.lazy.filter(filter.includes).count }

    /// Every tag in use, with nested parents implied (#class/bio also lists #class), sorted.
    var allTags: [String] {
        var byKey: [String: String] = [:]
        for tag in liveNotes.flatMap(\.tags) {
            let parts = tag.dropFirst().split(separator: "/")
            for i in parts.indices {
                let t = "#" + parts[...i].joined(separator: "/")
                byKey[t.lowercased()] = byKey[t.lowercased()] ?? t
            }
        }
        return byKey.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var spaces: [String] { Array(Set(liveNotes.compactMap(\.space))).sorted() }

    /// Notes that aren't in the Trash.
    var liveNotes: [Note] { notes.filter { $0.trashed == nil } }

    /// The tag's own color, or the nearest parent's (#class/bio inherits #class).
    func color(for tag: String) -> TagColor? {
        var parts = tag.lowercased().dropFirst().split(separator: "/").map(String.init)
        while !parts.isEmpty {
            if let c = tagColors["#" + parts.joined(separator: "/")] { return c }
            parts.removeLast()
        }
        return nil
    }

    /// The color set on this tag itself (not inherited).
    func ownColor(for tag: String) -> TagColor? { tagColors[tag.lowercased()] }

    // MARK: Writing

    @discardableResult
    func create(in filter: LibraryFilter? = nil) -> Note.ID {
        var note = Note()
        switch filter {
        case .tag(let tag)?: note.body = "\n\n\(tag)"
        case .space(let name)?: note.space = name
        default: break
        }
        notes.append(note)
        scheduleSave()
        return note.id
    }

    /// - Parameter touch: bump the modified date (false for moving to/from the Trash, which isn't an edit).
    func update(_ id: Note.ID, touch: Bool = true, _ change: (inout Note) -> Void) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        var copy = notes[i]
        change(&copy)
        guard copy != notes[i] else { return }
        if touch { copy.modified = .now }
        notes[i] = copy
        scheduleSave()
    }

    func addTag(_ tag: String, to id: Note.ID) {
        update(id) { note in
            let trimmed = note.body.trimmingCharacters(in: .whitespacesAndNewlines)
            note.body = trimmed.isEmpty ? tag : trimmed + "\n\n" + tag
        }
    }

    /// Add PDFs to a note, after any it already has.
    func attach(_ attachments: [Attachment], to id: Note.ID) {
        update(id) { $0.attachments.append(contentsOf: attachments) }
    }

    /// New note for a PDF dropped on the library: titled after the PDF.
    @discardableResult
    func createNote(with attachment: Attachment, in filter: LibraryFilter? = nil) -> Note.ID {
        let id = create(in: filter)
        update(id) {
            $0.title = attachment.title
            $0.kind = .pdf(highlights: 0)
            $0.attachments = [attachment]
        }
        return id
    }

    func setDisplay(_ display: Attachment.Display, for attachmentID: Attachment.ID, in id: Note.ID) {
        update(id) { note in
            if let i = note.attachments.firstIndex(where: { $0.id == attachmentID }) { note.attachments[i].display = display }
        }
    }

    /// Removes the attachment and returns it with its position for Undo. The file stays on disk.
    func removeAttachment(_ attachmentID: Attachment.ID, from id: Note.ID) -> (Attachment, Int)? {
        var removed: (Attachment, Int)?
        update(id) { note in
            if let i = note.attachments.firstIndex(where: { $0.id == attachmentID }) {
                removed = (note.attachments.remove(at: i), i)
            }
        }
        return removed
    }

    func restoreAttachment(_ attachment: Attachment, at index: Int, in id: Note.ID) {
        update(id) { note in
            guard !note.attachments.contains(where: { $0.id == attachment.id }) else { return }
            note.attachments.insert(attachment, at: min(index, note.attachments.count))
        }
    }

    func setSharing(_ sharing: SpaceSharing?, for space: String) {
        spaceSharing[space] = sharing
        scheduleSave()
    }

    func setColor(_ color: TagColor?, for tag: String) {
        tagColors[tag.lowercased()] = color
        scheduleSave()
    }

    // MARK: Trash

    static let trashDays = 30

    func moveToTrash(_ id: Note.ID) { update(id, touch: false) { $0.trashed = .now } }
    func putBack(_ id: Note.ID) { update(id, touch: false) { $0.trashed = nil } }

    /// Deletes everything in the Trash. Returns what was removed so it can be undone.
    @discardableResult
    func emptyTrash() -> [Note] {
        let removed = notes.filter { $0.trashed != nil }
        notes.removeAll { $0.trashed != nil }
        for note in removed { cloud?.noteDeleted(note.id) }
        scheduleSave()
        return removed
    }

    /// Notes trashed more than 30 days ago are deleted for good (runs at launch).
    func purgeOldTrash(now: Date = .now) {
        let cutoff = Calendar.current.date(byAdding: .day, value: -Self.trashDays, to: now) ?? now
        let before = notes.count
        notes.removeAll { ($0.trashed ?? .distantFuture) < cutoff }
        if notes.count != before { scheduleSave() }
    }

    /// Removes the note and returns it so the caller can offer Undo.
    @discardableResult
    func delete(_ id: Note.ID) -> Note? {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = notes.remove(at: i)
        cloud?.noteDeleted(id)
        scheduleSave()
        return removed
    }

    func restore(_ note: Note) {
        guard self.note(note.id) == nil else { return }
        cloud?.noteRestored(note.id)
        notes.append(note)
        scheduleSave()
    }

    /// Drop a note that was opened but never written in (N1: every launch opens a new note).
    func discardIfEmpty(_ id: Note.ID) {
        if let note = note(id), note.isEmpty { delete(id) }
    }

    // MARK: From iCloud

    /// A note as it is on another device (added, or in place of the one here).
    func applySynced(_ note: Note) {
        if let i = notes.firstIndex(where: { $0.id == note.id }) {
            guard notes[i] != note else { return }
            notes[i] = note
        } else {
            notes.append(note)
        }
        scheduleSave()
    }

    /// Deleted on another device.
    func removeSynced(_ id: Note.ID) {
        notes.removeAll { $0.id == id }
        scheduleSave()
    }

    func applySynced(colors: [String: TagColor]) {
        guard colors != tagColors else { return }
        tagColors = colors
        scheduleSave()
    }

    // MARK: Persistence

    private var snapshot: SavedLibrary { SavedLibrary(notes: notes, tagColors: tagColors, spaceSharing: spaceSharing) }

    private func scheduleSave() {
        widgets?.libraryChanged()
        cloud?.libraryChanged()
        if RemindersSync.isEnabled { reminders?.schedule() }
        guard let fileURL else { return }
        saveTask?.cancel()
        let snapshot = self.snapshot
        let writer = self.writer
        let number = writer.next()
        saveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let data = try? JSONEncoder().encode(snapshot) else { return }
            writer.write(data, to: fileURL, number: number)
        }
    }

    func saveNow() {
        guard let fileURL, let data = try? JSONEncoder().encode(snapshot) else { return }
        saveTask?.cancel()
        writer.write(data, to: fileURL, number: writer.next())
    }
}

/// On-disk format.
private struct SavedLibrary: Codable, Sendable {
    var notes: [Note]
    var tagColors: [String: TagColor]
    /// Missing in libraries saved before sharing.
    var spaceSharing: [String: SpaceSharing]?

    static func read(_ url: URL) -> SavedLibrary? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let saved = try? JSONDecoder().decode(SavedLibrary.self, from: data) { return saved }
        // The first build saved a bare array of notes.
        return (try? JSONDecoder().decode([Note].self, from: data)).map { SavedLibrary(notes: $0, tagColors: [:]) }
    }
}

/// Writes saves in order: an older save that finishes late never replaces a newer one.
private final class LibraryWriter: @unchecked Sendable {
    private let lock = NSLock()
    private var issued = 0
    private var written = 0

    func next() -> Int { lock.lock(); defer { lock.unlock() }; issued += 1; return issued }

    func write(_ data: Data, to url: URL, number: Int) {
        lock.lock(); defer { lock.unlock() }
        guard number > written else { return }
        if (try? data.write(to: url, options: .atomic)) != nil { written = number }
    }
}
