//  StorageCare.swift
//  Settings › Storage: what Garden's files take up on this device, and the rules that keep that down.
//  Recordings: Keep 30 days (then the audio is deleted, here and in iCloud; captions, marks and notes stay),
//  Forever, or Save in iCloud (not played on this device for 30 days → kept only in iCloud, downloads when opened).
//  PDFs: Keep on this device, or Save in iCloud (the same 30-day rule). A copy here is removed only while iCloud sync
//  is on and iCloud confirms it holds the whole file. Pictures always stay. The same PDF added twice shares one file
//  (AttachmentStore.copyAlreadyHere). Each device has its own settings.

import Foundation

enum RecordingKeep: String, CaseIterable, Identifiable {
    case days30, forever, iCloud
    var id: String { rawValue }
    var label: String {
        switch self {
        case .days30: "Keep 30 days"
        case .forever: "Forever"
        case .iCloud: "Save in iCloud"
        }
    }
}

enum PDFKeep: String, CaseIterable, Identifiable {
    case device, iCloud
    var id: String { rawValue }
    var label: String {
        switch self {
        case .device: "Keep on this device"
        case .iCloud: "Save in iCloud"
        }
    }
}

/// How much one kind of file takes up here.
struct StorageBucket: Equatable {
    var count = 0
    var bytes: Int64 = 0
    mutating func add(_ size: Int64) { count += 1; bytes += size }
}

struct StorageUsage: Equatable {
    var recordings = StorageBucket()
    var pdfs = StorageBucket()
    var pictures = StorageBucket()
    /// Files no note uses any more (left behind by notes deleted from the Trash).
    var unused = StorageBucket()
    var unusedNames: [String] = []
    /// Files notes use that are only in iCloud right now (sizes aren't known until they come down).
    var onlyInCloud: [String] = []
    var notes: Int64 = 0
    var models: Int64 = 0

    var total: Int64 { recordings.bytes + pdfs.bytes + pictures.bytes + unused.bytes + notes + models }
}

enum StorageCare {
    static let recordingsKey = "storage.recordings"
    static let pdfsKey = "storage.pdfs"
    static let lastUsedKey = "storage.lastUsed"
    /// Recordings past "Keep 30 days" that still have to be deleted from iCloud (sync was off then).
    static let cloudDeletesKey = "storage.cloudDeletes"
    static let days = 30

    static var recordings: RecordingKeep {
        RecordingKeep(rawValue: UserDefaults.standard.string(forKey: recordingsKey) ?? "") ?? .forever
    }
    static var pdfs: PDFKeep {
        PDFKeep(rawValue: UserDefaults.standard.string(forKey: pdfsKey) ?? "") ?? .device
    }

    static func cutoff(_ now: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: -days, to: now) ?? now
    }

    // MARK: Last used

    /// A PDF or recording was opened (or added) on this device. UserDefaults is safe from any thread.
    nonisolated static func markUsed(_ name: String, at date: Date = .now) {
        var used = UserDefaults.standard.dictionary(forKey: lastUsedKey) as? [String: Double] ?? [:]
        used[name] = date.timeIntervalSinceReferenceDate
        UserDefaults.standard.set(used, forKey: lastUsedKey)
    }

    /// When it was last opened here, or else when the copy here was made (added, recorded or downloaded).
    static func lastUsed(_ name: String) -> Date? {
        let used = (UserDefaults.standard.dictionary(forKey: lastUsedKey) as? [String: Double])?[name]
            .map(Date.init(timeIntervalSinceReferenceDate:))
        let url = AttachmentStore.directory?.appendingPathComponent(name)
        let made = url.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.creationDate] as? Date }
        return [used, made].compactMap { $0 }.max()
    }

    // MARK: The rules

    struct Plan: Equatable {
        /// Notes whose recording is past "Keep 30 days", with the recording's file.
        var expiredRecordings: [Note.ID: String] = [:]
        /// Copies here that can go, because they're kept in iCloud.
        var cloudOnly: [String] = []
        var isEmpty: Bool { expiredRecordings.isEmpty && cloudOnly.isEmpty }
    }

    /// What the settings say to do now. Pure, so it can be tested.
    static func plan(notes: [Note], recordings: RecordingKeep, pdfs: PDFKeep, cloudOn: Bool, now: Date,
                     lastUsed: (String) -> Date?, isHere: (String) -> Bool, inCloud: (String) -> Bool) -> Plan {
        let cutoff = cutoff(now)
        var plan = Plan()
        if recordings == .days30 {
            for note in notes where note.created < cutoff {
                if let name = note.recording?.fileName { plan.expiredRecordings[note.id] = name }
            }
        }
        guard cloudOn else { return plan }
        var candidates: [String] = []
        if recordings == .iCloud { candidates += notes.compactMap(\.recording?.fileName) }
        if pdfs == .iCloud { candidates += notes.flatMap(\.attachments).map(\.fileName) }
        var seen = Set<String>()
        for name in candidates where seen.insert(name).inserted && CloudFiles.isSafe(name) {
            guard isHere(name), inCloud(name), (lastUsed(name) ?? .distantPast) < cutoff else { continue }
            plan.cloudOnly.append(name)
        }
        return plan
    }

    // MARK: Doing it

    @MainActor private static var running = false

    /// Applies the settings: at launch and whenever they change. Never in a demo or on a library that couldn't be read.
    @MainActor static func tidy(_ store: NoteStore) async {
        // `cloud` is there only for the real library (read without trouble) and sync tests.
        guard !running, !DemoMode.isOn, let cloud = store.cloud else { return }
        running = true
        defer { running = false }
        let plan = plan(notes: store.notes, recordings: recordings, pdfs: pdfs, cloudOn: cloud.isOn, now: .now,
                        lastUsed: lastUsed, isHere: CloudFiles.isHere, inCloud: cloud.files.isInCloud)

        // Keep 30 days: the audio goes; everything written about it stays.
        if !plan.expiredRecordings.isEmpty {
            for (id, name) in plan.expiredRecordings {
                store.update(id, touch: false) { $0.recording = nil }
                removeHere(name)
            }
            var pending = Set(UserDefaults.standard.stringArray(forKey: cloudDeletesKey) ?? [])
            pending.formUnion(plan.expiredRecordings.values)
            UserDefaults.standard.set(Array(pending).sorted(), forKey: cloudDeletesKey)
        }
        if cloud.isOn, let pending = UserDefaults.standard.stringArray(forKey: cloudDeletesKey), !pending.isEmpty {
            // Unless a note uses it again (a version kept from the other device).
            let used = Set(store.notes.compactMap(\.recording?.fileName))
            await cloud.files.deleteFromCloud(pending.filter { !used.contains($0) })
            // Ones that couldn't be deleted (no connection) are tried again next time.
            let left = pending.filter { !used.contains($0) && cloud.files.isInCloud($0) }
            UserDefaults.standard.set(left, forKey: cloudDeletesKey)
        }

        // Save in iCloud: only after iCloud says it has the whole file, and only if it still hasn't been opened.
        for name in plan.cloudOnly {
            guard cloud.isOn, await cloud.files.confirmInCloud(name),
                  (lastUsed(name) ?? .distantPast) < cutoff(.now) else { continue }
            removeHere(name)
        }
    }

    private static func removeHere(_ name: String) {
        guard CloudFiles.isSafe(name), let url = AttachmentStore.directory?.appendingPathComponent(name) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Settings › Storage › Remove: files no note uses, at least a day old (so a PDF being added right now is safe).
    /// Only the copies here; iCloud keeps its own.
    @MainActor static func removeUnused(_ names: [String], store: NoteStore) {
        let used = Set(store.notes.flatMap(CloudFiles.all))
        let dayAgo = Date.now.addingTimeInterval(-86_400)
        for name in names where !used.contains(name) {
            guard let url = AttachmentStore.directory?.appendingPathComponent(name),
                  let made = try? FileManager.default.attributesOfItem(atPath: url.path)[.creationDate] as? Date,
                  made < dayAgo else { continue }
            removeHere(name)
        }
    }

    // MARK: Measuring

    /// What's here, by kind. Reads the folder off the main thread.
    @MainActor static func measure(_ store: NoteStore) async -> StorageUsage {
        let notes = store.notes
        let libraryURL = store.fileURL
        return await Task.detached(priority: .utility) { measure(notes: notes, libraryURL: libraryURL) }.value
    }

    nonisolated static func measure(notes: [Note], libraryURL: URL?) -> StorageUsage {
        var usage = StorageUsage()
        let fm = FileManager.default
        let directory = AttachmentStore.directory
        let recordings = Set(notes.compactMap(\.recording?.fileName))
        let pdfs = Set(notes.flatMap(\.attachments).map(\.fileName))
        let pictures = Set(notes.flatMap(CloudFiles.pictures))
        let used = recordings.union(pdfs).union(pictures)

        var here = Set<String>()
        if let directory, let names = try? fm.contentsOfDirectory(atPath: directory.path) {
            for name in names where !name.hasPrefix(".") {
                let size = Int64(AttachmentStore.fileSize(directory.appendingPathComponent(name)) ?? 0)
                here.insert(name)
                if recordings.contains(name) { usage.recordings.add(size) }
                else if pdfs.contains(name) { usage.pdfs.add(size) }
                else if pictures.contains(name) { usage.pictures.add(size) }
                else if CloudFiles.isSafe(name) { usage.unused.add(size); usage.unusedNames.append(name) }
            }
        }
        usage.onlyInCloud = used.filter { CloudFiles.isSafe($0) && !here.contains($0) }.sorted()
        if let libraryURL { usage.notes = Int64(AttachmentStore.fileSize(libraryURL) ?? 0) }
        if let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            usage.models = folderSize(support.appendingPathComponent("FluidAudio"))
        }
        return usage
    }

    nonisolated static func folderSize(_ url: URL) -> Int64 {
        guard let items = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let item as URL in items {
            let values = try? item.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true { total += Int64(values?.totalFileAllocatedSize ?? 0) }
        }
        return total
    }
}
