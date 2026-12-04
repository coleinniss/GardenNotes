//  CloudFiles.swift
//  The files notes hold (PDFs, pictures, recordings), in your private iCloud storage beside the notes.
//  A file never changes once it's saved, so it's sent once. Pictures come down by themselves; PDFs and recordings
//  when you open them. Files leave only through Settings › Storage (StorageCare): a copy here once iCloud has
//  confirmed it holds the whole file, or a recording from both places once it's past "Keep 30 days".

import CloudKit
import Foundation
import Observation

extension Notification.Name {
    /// A file came down from iCloud (the object is its name).
    static let cnFileArrived = Notification.Name("cnFileArrived")
}

@MainActor @Observable
final class CloudFiles {
    enum Phase: Equatable { case downloading(Double), failed(String) }

    /// Downloads going on or that failed, by file name.
    private(set) var phases: [String: Phase] = [:]
    /// Changes whenever a file arrives.
    private(set) var arrivals = 0
    private(set) var uploadsLeft = 0
    private(set) var problem: String?

    @ObservationIgnored private weak var store: NoteStore?
    @ObservationIgnored private let database = CKContainer(identifier: CloudSync.container).privateCloudDatabase
    @ObservationIgnored let zoneID: CKRecordZone.ID
    @ObservationIgnored private let stateURL: URL
    /// Known to be in iCloud.
    @ObservationIgnored private var inCloud: Set<String>
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var again = false
    /// Pictures that weren't in iCloud yet: not asked for again until then.
    @ObservationIgnored private var tryAfter: [String: Date] = [:]
    @ObservationIgnored private let log: (String) -> Void

    init(store: NoteStore, libraryURL: URL, zoneName: String, log: @escaping (String) -> Void) {
        self.store = store
        self.log = log
        zoneID = CKRecordZone.ID(zoneName: zoneName)
        stateURL = libraryURL.deletingPathExtension().appendingPathExtension("files.json")
        inCloud = (try? Data(contentsOf: stateURL)).flatMap { try? JSONDecoder().decode(Set<String>.self, from: $0) } ?? []
    }

    // MARK: Names

    /// Only our own file names: never a path that leaves the Attachments folder.
    nonisolated static func isSafe(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 200 && !name.hasPrefix(".") && !name.hasPrefix("_")
            && name.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "-_.".unicodeScalars.contains($0)) }
    }

    nonisolated static func pictures(of note: Note) -> [String] { NoteImages.images(in: note.body).map(\.fileName).filter(isSafe) }

    nonisolated static func all(of note: Note) -> [String] {
        (pictures(of: note) + note.attachments.map(\.fileName) + [note.recording?.fileName].compactMap { $0 }).filter(isSafe)
    }

    static func isHere(_ name: String) -> Bool {
        guard let url = AttachmentStore.directory?.appendingPathComponent(name) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    // MARK: Sending, and fetching pictures

    func sync() {
        guard running == nil else { again = true; return }
        running = Task { [weak self] in
            await self?.run()
            guard let self else { return }
            running = nil
            if again, !Task.isCancelled { again = false; sync() }
        }
    }

    func stop() {
        running?.cancel()
        again = false
    }

    /// Another account, or iCloud was emptied: everything has to be sent again.
    func forget() {
        stop()
        inCloud = []
        try? FileManager.default.removeItem(at: stateURL)
    }

    private func run() async {
        guard let store else { return }
        let toSend = Set(store.notes.flatMap(Self.all)).filter { !inCloud.contains($0) && Self.isHere($0) }.sorted()
        uploadsLeft = toSend.count
        defer { uploadsLeft = 0 }
        problem = nil
        for name in toSend {
            guard !Task.isCancelled else { return }
            do {
                try await upload(name)
            } catch {
                log("upload: \(error)")
                problem = Self.message(error)
                break
            }
            uploadsLeft -= 1
        }
        let now = Date.now
        for name in Set(store.liveNotes.flatMap(Self.pictures)).sorted()
        where !Self.isHere(name) && (tryAfter[name] ?? .distantPast) < now {
            guard !Task.isCancelled else { return }
            await download(name)
            if !Self.isHere(name) { tryAfter[name] = now.addingTimeInterval(60) }
        }
    }

    private func upload(_ name: String, madeZone: Bool = false) async throws {
        guard let url = AttachmentStore.directory?.appendingPathComponent(name),
              let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int, size > 0 else { return }
        let record = CKRecord(recordType: "File", recordID: .init(recordName: name, zoneID: zoneID))
        record["size"] = size
        record["file"] = CKAsset(fileURL: url)
        do {
            let (saves, _) = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
            for result in saves.values { _ = try result.get() }
            log("file sent")
        } catch let error as CKError {
            let code = (error.partialErrorsByItemID?.values.first as? CKError)?.code ?? error.code
            switch code {
            case .serverRecordChanged: break // already there
            case .zoneNotFound where !madeZone:
                _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
                return try await upload(name, madeZone: true)
            default: throw error
            }
        }
        guard !Task.isCancelled else { return }
        inCloud.insert(name)
        saveState()
    }

    // MARK: Storage

    /// Sent from here, or came down from iCloud.
    func isInCloud(_ name: String) -> Bool { inCloud.contains(name) }

    /// Asks iCloud whether it holds the whole file (the same size as the copy here). Only then may this device
    /// remove its copy. Any doubt (no connection, not found, a different size) is a no.
    func confirmInCloud(_ name: String) async -> Bool {
        guard Self.isSafe(name), inCloud.contains(name),
              let url = AttachmentStore.directory?.appendingPathComponent(name),
              let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int, size > 0 else { return false }
        let id = CKRecord.ID(recordName: name, zoneID: zoneID)
        guard let found = try? await database.records(for: [id], desiredKeys: ["size"])[id],
              let record = try? found.get() else { return false }
        return record["size"] as? Int == size
    }

    /// Deletes files from iCloud for good (recordings past "Keep 30 days"). Ones that are already gone count as deleted.
    func deleteFromCloud(_ names: [String]) async {
        let names = names.filter(Self.isSafe)
        guard !names.isEmpty else { return }
        let ids = names.map { CKRecord.ID(recordName: $0, zoneID: zoneID) }
        do {
            let (_, deletes) = try await database.modifyRecords(saving: [], deleting: ids)
            for (id, result) in deletes {
                if case .failure(let error) = result, (error as? CKError)?.code != .unknownItem { continue }
                inCloud.remove(id.recordName)
            }
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            names.forEach { inCloud.remove($0) }
        } catch {
            log("delete: \(error)")
        }
        saveState()
    }

    // MARK: Opening

    /// Get a file that isn't on this device.
    func download(_ name: String) async {
        guard Self.isSafe(name), !Self.isHere(name), let directory = AttachmentStore.directory else { return }
        if case .downloading = phases[name] { return }
        phases[name] = .downloading(0)
        do {
            let record = try await fetch(name)
            guard let asset = (record["file"] as? CKAsset)?.fileURL else { throw CKError(.assetFileNotFound) }
            // Checked, then moved in whole: a half-written file is never opened.
            let partial = directory.appendingPathComponent(".\(UUID().uuidString).partial")
            defer { try? FileManager.default.removeItem(at: partial) }
            try FileManager.default.copyItem(at: asset, to: partial)
            let size = try FileManager.default.attributesOfItem(atPath: partial.path)[.size] as? Int
            guard size == record["size"] as? Int else { throw CKError(.assetFileModified) }
            if !Self.isHere(name) { try FileManager.default.moveItem(at: partial, to: directory.appendingPathComponent(name)) }
            phases[name] = nil
            inCloud.insert(name)
            saveState()
            arrivals += 1
            log("file arrived")
            NotificationCenter.default.post(name: .cnFileArrived, object: name)
        } catch {
            log("download: \(error)")
            phases[name] = .failed(Self.message(error))
        }
    }

    private func fetch(_ name: String) async throws -> CKRecord {
        let id = CKRecord.ID(recordName: name, zoneID: zoneID)
        let operation = CKFetchRecordsOperation(recordIDs: [id])
        operation.qualityOfService = .userInitiated
        return try await withCheckedThrowingContinuation { done in
            var found: Result<CKRecord, Error> = .failure(CKError(.unknownItem))
            operation.perRecordProgressBlock = { [weak self] _, progress in
                Task { @MainActor in
                    guard let self, case .downloading = self.phases[name] else { return }
                    self.phases[name] = .downloading(progress)
                }
            }
            operation.perRecordResultBlock = { _, result in found = result }
            operation.fetchRecordsResultBlock = { result in
                if case .failure(let error) = result, (error as? CKError)?.code != .partialFailure { done.resume(throwing: error) }
                else { done.resume(with: found) }
            }
            database.add(operation)
        }
    }

    private func saveState() {
        if let data = try? JSONEncoder().encode(inCloud) { try? data.write(to: stateURL, options: .atomic) }
    }

    private static func message(_ error: Error) -> String {
        switch (error as? CKError)?.code {
        case .unknownItem, .zoneNotFound, .userDeletedZone:
            "This file isn’t in iCloud yet. Open Garden on the device that has it."
        case .networkUnavailable, .networkFailure: "No internet right now. Try again when it’s back."
        case .quotaExceeded: "Your iCloud storage is full. Your files are still on this device."
        case .notAuthenticated: "Sign in to iCloud in your device’s settings first."
        default: error.localizedDescription
        }
    }

    #if DEBUG
    /// Tests only: the test zone, the folder of test files and what's remembered about them.
    func eraseTest() async {
        guard zoneID.zoneName == "GardenTestFiles", let directory = AttachmentStore.testDirectory else { return }
        do { _ = try await database.deleteRecordZone(withID: zoneID); log("erased test files zone") } catch { log("erase: \(error)") }
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.removeItem(at: stateURL)
    }
    #endif
}
