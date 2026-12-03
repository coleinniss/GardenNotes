//  CloudSync.swift
//  Keeps the library the same on your devices, through your own private iCloud storage (CKSyncEngine).
//  Off until it's turned on in Settings › iCloud. Each note is one record; its contents are encrypted fields.
//  Nothing is ever deleted here because sync was turned off, the account changed, or iCloud was emptied.
//  Files (PDFs, pictures, recordings) are CloudFiles' job.

import CloudKit
import Foundation
import Observation

/// What this device and iCloud last agreed on. Saved beside the library.
private struct SyncState: Codable {
    struct Item: Codable {
        /// The record's system fields (its change tag).
        var fields: Data?
        var base: Note?
        /// Written by a newer Garden: left alone.
        var blocked = false
    }
    var engine: CKSyncEngine.State.Serialization?
    var items: [UUID: Item] = [:]
    /// How far this device has read the zone.
    var zoneToken: Data?
    var colorFields: Data?
    var colors: [String: TagColor] = [:]
    /// Deleted here, not yet deleted in iCloud.
    var deleted: Set<UUID> = []
}

@MainActor @Observable
final class CloudSync: CKSyncEngineDelegate {
    enum Status: Equatable { case off, noAccount, syncing, synced(Date), failed(String) }

    static let container = "iCloud.com.slowgarden.notes"
    static let enabledKey = "icloud.sync"
    /// Raised when a note's saved form changes in a way an older Garden would lose.
    nonisolated private static let format = 1
    nonisolated private static let inlineLimit = 300_000

    private(set) var status: Status = .off
    private(set) var isOn: Bool

    let files: CloudFiles

    @ObservationIgnored private weak var store: NoteStore?
    @ObservationIgnored private var state = SyncState()
    @ObservationIgnored private var engine: CKSyncEngine?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var syncing = false
    @ObservationIgnored private var poll: Task<Void, Never>?
    @ObservationIgnored private let stateURL: URL
    @ObservationIgnored private let libraryURL: URL
    @ObservationIgnored private let zoneID: CKRecordZone.ID
    /// Tests keep their own zone and don't touch the setting.
    @ObservationIgnored private let isTest: Bool

    init(store: NoteStore, libraryURL: URL, isTest: Bool = false) {
        self.store = store
        self.isTest = isTest
        self.libraryURL = libraryURL
        stateURL = Self.stateURL(for: libraryURL)
        zoneID = CKRecordZone.ID(zoneName: isTest ? "GardenTest" : "Garden")
        files = CloudFiles(store: store, libraryURL: libraryURL, zoneName: isTest ? "GardenTestFiles" : "GardenFiles") { text in
            #if DEBUG
            if isTest { FileHandle.standardError.write(Data("CloudFiles \(text)\n".utf8)) }
            #endif
        }
        isOn = isTest || UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    // MARK: On and off

    func start() {
        guard isOn, engine == nil, let store else { return }
        #if DEBUG
        // `-CNSyncTestErase`: removes the test zone and the test library, then quits. Never the real ones.
        if isTest, zoneID.zoneName == "GardenTest", libraryURL != NoteStore.defaultURL,
           CommandLine.arguments.contains("-CNSyncTestErase") {
            Task {
                do {
                    _ = try await CKContainer(identifier: Self.container).privateCloudDatabase.deleteRecordZone(withID: zoneID)
                    log("erased test zone")
                } catch { log("erase: \(error)") }
                await files.eraseTest()
                try? FileManager.default.removeItem(at: stateURL)
                try? FileManager.default.removeItem(at: libraryURL)
                exit(0)
            }
            return
        }
        #endif
        if let data = try? Data(contentsOf: stateURL) {
            state = (try? JSONDecoder().decode(SyncState.self, from: data)) ?? SyncState()
        }
        // Notes this device should have but doesn't. Ones deleted here are in `deleted`.
        // Any others were lost with the library, so everything is fetched again (and combined with what's here).
        let here = Set(store.notes.map(\.id))
        #if DEBUG
        if isTest {
            let missing = state.items.keys.filter { !here.contains($0) }
            log("start: \(here.count) notes, \(state.items.count) known, \(missing.count) missing, \(state.deleted.count) waiting to be deleted, token \(state.zoneToken != nil), engine \(state.engine != nil)")
        }
        #endif
        for (id, item) in state.items where !here.contains(id) && !state.deleted.contains(id) && !item.blocked {
            state.items[id] = nil
            state.engine = nil
            state.zoneToken = nil
        }
        status = .syncing
        var config = CKSyncEngine.Configuration(database: CKContainer(identifier: Self.container).privateCloudDatabase,
                                                stateSerialization: state.engine, delegate: self)
        config.automaticallySync = true
        let engine = CKSyncEngine(config)
        self.engine = engine
        poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                self?.syncNow()
            }
        }
        syncNow()
    }

    func setOn(_ on: Bool) async {
        guard !isTest else { return }
        if on {
            let account = try? await CKContainer(identifier: Self.container).accountStatus()
            guard account == .available else { status = .noAccount; return }
            UserDefaults.standard.set(true, forKey: Self.enabledKey)
            isOn = true
            start()
        } else {
            turnOff()
        }
    }

    private func turnOff(_ status: Status = .off) {
        pending?.cancel()
        poll?.cancel()
        files.stop()
        if !isTest { UserDefaults.standard.set(false, forKey: Self.enabledKey) }
        isOn = false
        self.status = status
        let old = engine
        engine = nil
        if let old { Task { await old.cancelOperations() } }
    }

    /// Turned off and forgotten: the next time it's on, both sides are combined again.
    private func reset(_ status: Status) {
        turnOff(status)
        files.forget()
        state = SyncState()
        try? FileManager.default.removeItem(at: stateURL)
    }

    // MARK: Changes made here

    /// The library changed: send it shortly (typing is batched).
    func libraryChanged() {
        guard engine != nil else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.queueChanges()
            self?.files.sync()
        }
    }

    func noteDeleted(_ id: UUID) {
        guard engine != nil else { Self.remember(deleted: [id], libraryURL: libraryURL); return }
        guard state.items[id] != nil else { return }
        state.deleted.insert(id)
        saveState()
        libraryChanged()
    }

    /// Written down at once, even while sync isn't running, so the notes don't come back when it is.
    static func remember(deleted ids: Set<UUID>, libraryURL: URL) {
        let url = stateURL(for: libraryURL)
        guard !ids.isEmpty, let data = try? Data(contentsOf: url),
              var saved = try? JSONDecoder().decode(SyncState.self, from: data) else { return }
        let known = ids.filter { saved.items[$0] != nil }
        guard !known.isEmpty else { return }
        saved.deleted.formUnion(known)
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: url, options: .atomic) }
    }

    static func stateURL(for libraryURL: URL) -> URL {
        libraryURL.deletingPathExtension().appendingPathExtension("sync.json")
    }

    /// A deleted note was put back (Undo).
    func noteRestored(_ id: UUID) {
        if engine == nil, let data = try? Data(contentsOf: stateURL), let saved = try? JSONDecoder().decode(SyncState.self, from: data) { state = saved }
        guard state.deleted.remove(id) != nil else { return }
        saveState()
        engine?.state.remove(pendingRecordZoneChanges: [.deleteRecord(recordID(id))])
    }

    func syncNow() {
        guard let engine, !syncing else { return }
        syncing = true
        status = .syncing
        Task {
            defer { syncing = false }
            do {
                try await fetchZone(for: engine)
                guard self.engine === engine else { return }
                queueChanges()
                try await engine.sendChanges()
                if status == .syncing { status = .synced(.now) }
                files.sync()
            } catch {
                fail(error)
            }
        }
    }

    /// Reads what's new in Garden's zone. CKSyncEngine's own check missed changes in testing, so it isn't relied on.
    private func fetchZone(for engine: CKSyncEngine) async throws {
        let database = CKContainer(identifier: Self.container).privateCloudDatabase
        var token = state.zoneToken.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        var more = true
        while more {
            do {
                let page = try await database.recordZoneChanges(inZoneWith: zoneID, since: token)
                guard self.engine === engine else { return }
                #if DEBUG
                if isTest { log("zone: \(page.modificationResultsByID.count) changed, \(page.deletions.count) deleted, more \(page.moreComing)") }
                #endif
                // One that couldn't be read: the bookmark stays, so it's read again next time.
                for result in page.modificationResultsByID.values { received(try result.get().record) }
                for deletion in page.deletions { receivedDeletion(deletion.recordID) }
                token = page.changeToken
                state.zoneToken = try? NSKeyedArchiver.archivedData(withRootObject: page.changeToken, requiringSecureCoding: true)
                more = page.moreComing
                save()
            } catch let error as CKError where error.code == .changeTokenExpired && token != nil {
                // The zone was made again elsewhere, or it's been long: everything is combined afresh.
                token = nil
                state.items = [:]
                state.colorFields = nil
                state.colors = [:]
            } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
                guard self.engine === engine else { return }
                if state.zoneToken != nil {
                    reset(.failed("Garden’s notes were removed from iCloud. The notes on this device are safe. Turn sync on to send them again."))
                    return
                }
                // First time.
                let made = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
                for result in made.saveResults.values { _ = try result.get() }
                more = false
            }
        }
    }

    /// A record this device already has, or has a newer version of.
    private func isOld(_ record: CKRecord, than fields: Data?) -> Bool {
        guard let fields else { return false }
        let mine = Self.record(fields, type: record.recordType, id: record.recordID)
        guard let tag = mine.recordChangeTag else { return false }
        if tag == record.recordChangeTag { return true }
        guard let a = mine.modificationDate, let b = record.modificationDate else { return false }
        return a > b
    }

    private func queueChanges() {
        guard let engine, let store else { return }
        #if DEBUG
        if isTest { log("queue: \(state.deleted.count) deleted, \(store.notes.filter(needsSending).count) to send, pending \(engine.state.pendingRecordZoneChanges.count)") }
        #endif
        var changes: [CKSyncEngine.PendingRecordZoneChange] = state.deleted.map { .deleteRecord(recordID($0)) }
        for note in store.notes where needsSending(note) { changes.append(.saveRecord(recordID(note.id))) }
        if store.tagColors != state.colors { changes.append(.saveRecord(colorsID)) }
        if !changes.isEmpty {
            status = .syncing
            engine.state.add(pendingRecordZoneChanges: changes)
        }
    }

    private func needsSending(_ note: Note) -> Bool {
        guard let item = state.items[note.id] else { return !note.isEmpty }
        return !item.blocked && !note.isEmpty && item.base != Self.canonical(note)
    }

    // MARK: Records

    private func recordID(_ id: UUID) -> CKRecord.ID { CKRecord.ID(recordName: id.uuidString, zoneID: zoneID) }
    private var colorsID: CKRecord.ID { CKRecord.ID(recordName: "tagColors", zoneID: zoneID) }

    /// As it reads after being saved and loaded, so comparing is exact.
    private static func canonical(_ note: Note) -> Note {
        (try? JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))) ?? note
    }

    private static func fields(of record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    private static func record(_ fields: Data?, type: String, id: CKRecord.ID) -> CKRecord {
        if let fields, let coder = try? NSKeyedUnarchiver(forReadingFrom: fields) {
            coder.requiresSecureCoding = true
            if let record = CKRecord(coder: coder), record.recordID == id { return record }
        }
        return CKRecord(recordType: type, recordID: id)
    }

    private static func setPayload<T: Encodable>(_ value: T, on record: CKRecord) throws {
        let data = try (try JSONEncoder().encode(value) as NSData).compressed(using: .zlib) as Data
        record["format"] = format
        if data.count <= inlineLimit {
            record.encryptedValues["payload"] = data
            record["file"] = nil
        } else {
            // Too big for a field: a long session's captions. Files are encrypted by iCloud as well.
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("sync-\(UUID().uuidString)")
            try data.write(to: url)
            record.encryptedValues["payload"] = nil as Data?
            record["file"] = CKAsset(fileURL: url)
        }
    }

    private enum Payload<T> { case value(T), newer, unreadable }

    private static func payload<T: Decodable>(_ type: T.Type, in record: CKRecord) -> Payload<T> {
        if let f = record["format"] as? Int, f > format { return .newer }
        let data = record.encryptedValues["payload"] as? Data
            ?? (record["file"] as? CKAsset)?.fileURL.flatMap { try? Data(contentsOf: $0) }
        guard let data, let json = try? (data as NSData).decompressed(using: .zlib) as Data,
              let value = try? JSONDecoder().decode(type, from: json) else { return .unreadable }
        return .value(value)
    }

    private func recordToSend(_ id: CKRecord.ID) -> CKRecord? {
        guard let store else { return nil }
        if id == colorsID {
            let record = Self.record(state.colorFields, type: "TagColors", id: id)
            return (try? Self.setPayload(store.tagColors, on: record)) == nil ? nil : record
        }
        guard let uuid = UUID(uuidString: id.recordName), let note = store.note(uuid), !note.isEmpty,
              state.items[uuid]?.blocked != true else { return nil }
        let record = Self.record(state.items[uuid]?.fields, type: "Note", id: id)
        return (try? Self.setPayload(note, on: record)) == nil ? nil : record
    }

    // MARK: Changes from iCloud

    private func received(_ record: CKRecord) {
        guard let store else { return }
        if record.recordID == colorsID {
            guard !isOld(record, than: state.colorFields) else { return }
            guard case .value(let remote) = Self.payload([String: TagColor].self, in: record) else { return }
            let merged = SyncMerge.colors(base: state.colors, local: store.tagColors, remote: remote)
            state.colorFields = Self.fields(of: record)
            state.colors = remote
            store.applySynced(colors: merged)
            return
        }
        guard let id = UUID(uuidString: record.recordID.recordName) else { return }
        var item = state.items[id] ?? .init()
        guard !isOld(record, than: item.fields) || item.blocked else { return }
        item.fields = Self.fields(of: record)
        guard case .value(let remote) = Self.payload(Note.self, in: record), remote.id == id else {
            item.blocked = true
            state.items[id] = item
            return
        }
        item.blocked = false
        let local = store.note(id).map(Self.canonical)
        if let local {
            let result = SyncMerge.merge(base: item.base, local: local, remote: remote)
            store.applySynced(result.note)
            if let copy = result.copy { store.applySynced(copy) }
        } else if state.deleted.contains(id) {
            // Deleted here. If it changed on the other device since, it comes back instead.
            if let base = item.base, base != remote {
                state.deleted.remove(id)
                engine?.state.remove(pendingRecordZoneChanges: [.deleteRecord(record.recordID)])
                store.applySynced(remote)
            }
        } else {
            // The same note made on both devices before they were connected.
            if let twin = store.notes.first(where: { state.items[$0.id] == nil && SyncMerge.isSameText($0, remote) }) {
                store.removeSynced(twin.id)
            }
            store.applySynced(remote)
        }
        item.base = remote
        state.items[id] = item
    }

    private func receivedDeletion(_ recordID: CKRecord.ID) {
        guard let store, let id = UUID(uuidString: recordID.recordName) else { return }
        let base = state.items.removeValue(forKey: id)?.base
        state.deleted.remove(id)
        guard let local = store.note(id) else { return }
        // Edited here since: it stays, and is sent again as a new record.
        if let base, Self.canonical(local) == base { store.removeSynced(id) }
    }

    // MARK: CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        #if DEBUG
        // Test libraries only: never the titles or text of notes.
        if isTest {
            switch event {
            case .fetchedRecordZoneChanges(let e): log("fetched \(e.modifications.count) changed, \(e.deletions.count) deleted")
            case .sentRecordZoneChanges(let e):
                log("sent \(e.savedRecords.count) saved, \(e.deletedRecordIDs.count) deleted, failed \(e.failedRecordSaves.map(\.error.code.rawValue)) \(e.failedRecordDeletes.values.map(\.code.rawValue))")
            default: log(String(String(describing: event).prefix(60)))
            }
        }
        #endif
        guard syncEngine === engine else { return }
        switch event {
        case .stateUpdate(let e):
            state.engine = e.stateSerialization
            save()
        case .accountChange(let e):
            switch e.changeType {
            case .signIn: break
            case .signOut: reset(.noAccount)
            case .switchAccounts: reset(.off)
            @unknown default: break
            }
        case .fetchedRecordZoneChanges(let e):
            for m in e.modifications where m.record.recordID.zoneID == zoneID { received(m.record) }
            for d in e.deletions where d.recordID.zoneID == zoneID { receivedDeletion(d.recordID) }
            save()
            queueChanges()
        case .sentRecordZoneChanges(let e):
            sent(e)
        case .didFetchChanges, .didSendChanges:
            if status == .syncing, syncEngine.state.pendingRecordZoneChanges.isEmpty { status = .synced(.now) }
        // A zone deletion reported here can be an old one, from before this device joined: fetchZone decides.
        case .fetchedDatabaseChanges, .willFetchChanges, .willSendChanges, .sentDatabaseChanges, .willFetchRecordZoneChanges, .didFetchRecordZoneChanges:
            break
        @unknown default:
            break
        }
    }

    private func sent(_ e: CKSyncEngine.Event.SentRecordZoneChanges) {
        for record in e.savedRecords {
            if record.recordID == colorsID {
                state.colorFields = Self.fields(of: record)
                if case .value(let colors) = Self.payload([String: TagColor].self, in: record) { state.colors = colors }
            } else if let id = UUID(uuidString: record.recordID.recordName),
                      case .value(let note) = Self.payload(Note.self, in: record) {
                state.items[id] = .init(fields: Self.fields(of: record), base: note)
            }
            Self.removeTemporaryFile(of: record)
        }
        for id in e.deletedRecordIDs.compactMap({ UUID(uuidString: $0.recordName) }) {
            state.deleted.remove(id)
            state.items[id] = nil
        }
        for failure in e.failedRecordSaves {
            let id = failure.record.recordID
            Self.removeTemporaryFile(of: failure.record)
            switch failure.error.code {
            case .serverRecordChanged:
                if let server = failure.error.serverRecord { received(server) }
            case .zoneNotFound, .userDeletedZone:
                engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                forgetFields(id)
            case .unknownItem:
                forgetFields(id)
            case .quotaExceeded:
                status = .failed("Your iCloud storage is full. Your notes are still saved on this device.")
                continue
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .notAuthenticated,
                 .operationCancelled, .requestRateLimited, .batchRequestFailed:
                break // sent again by itself, or by the next change
            default:
                fail(failure.error)
                continue
            }
            engine?.state.add(pendingRecordZoneChanges: [.saveRecord(id)])
        }
        for (id, error) in e.failedRecordDeletes {
            if error.code == .unknownItem || error.code == .zoneNotFound, let uuid = UUID(uuidString: id.recordName) {
                state.deleted.remove(uuid)
                state.items[uuid] = nil
            }
        }
        save()
    }

    /// The record isn't in iCloud any more: the next save makes a new one.
    private func forgetFields(_ id: CKRecord.ID) {
        if id == colorsID { state.colorFields = nil }
        else if let uuid = UUID(uuidString: id.recordName) { state.items[uuid]?.fields = nil }
    }

    private static func removeTemporaryFile(of record: CKRecord) {
        guard let url = (record["file"] as? CKAsset)?.fileURL, url.lastPathComponent.hasPrefix("sync-") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Only the notes' zone: fetching the files' zone would bring every file down.
    func nextFetchChangesOptions(_ context: CKSyncEngine.FetchChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.FetchChangesOptions {
        CKSyncEngine.FetchChangesOptions(scope: .zoneIDs([zoneID]))
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard syncEngine === engine else { return nil }
        let scope = context.options.scope
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        var records: [CKRecord.ID: CKRecord] = [:]
        for case .saveRecord(let id) in changes.prefix(200) {
            if let record = recordToSend(id) { records[id] = record }
            else { syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)]) }
        }
        let ready = records
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: Array(changes.prefix(200))) { ready[$0] }
    }

    // MARK: Saving

    /// The library first: if this stopped halfway, changes are fetched again rather than missed.
    private func save() {
        store?.saveNow()
        saveState()
    }

    #if DEBUG
    private func log(_ text: String) {
        FileHandle.standardError.write(Data("\(Date.now.formatted(date: .omitted, time: .standard)) CloudSync \(text)\n".utf8))
    }
    #endif

    private func saveState() {
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: stateURL, options: .atomic) }
    }

    private func fail(_ error: Error) {
        let code = (error as? CKError)?.code
        status = switch code {
        case .notAuthenticated: .noAccount
        case .networkUnavailable, .networkFailure: .failed("No internet right now. Garden will sync when it’s back.")
        case .quotaExceeded: .failed("Your iCloud storage is full. Your notes are still saved on this device.")
        default: .failed(error.localizedDescription)
        }
        #if DEBUG
        if isTest { log("failed \(error)") }
        #endif
    }
}
