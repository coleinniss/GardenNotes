import Testing
import Foundation
@testable import CaptionNotes

/// Settings › Storage: which recordings and PDFs the rules let go of, and never anything else.
struct StorageCareTests {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    var old: Date { now.addingTimeInterval(-40 * 86_400) }
    var recent: Date { now.addingTimeInterval(-5 * 86_400) }

    func session(_ file: String, created: Date, pdf: String? = nil) -> Note {
        var note = Note(title: file, body: "", kind: .liveSession(minutes: 50), created: created, modified: created)
        note.recording = SessionRecording(fileName: file, duration: 3000)
        if let pdf { note.attachments = [Attachment(title: "Slides", fileName: pdf, pageCount: 10)] }
        return note
    }

    func plan(_ notes: [Note], _ recordings: RecordingKeep, _ pdfs: PDFKeep = .device, cloudOn: Bool = true,
              used: [String: Date] = [:], here: Set<String>? = nil, inCloud: Set<String>? = nil) -> StorageCare.Plan {
        let all = Set(notes.flatMap(CloudFiles.all))
        return StorageCare.plan(notes: notes, recordings: recordings, pdfs: pdfs, cloudOn: cloudOn, now: now,
                                lastUsed: { used[$0] }, isHere: { (here ?? all).contains($0) },
                                inCloud: { (inCloud ?? all).contains($0) })
    }

    @Test func foreverKeepsEverything() {
        let notes = [session("Session-a.m4a", created: old, pdf: "a.pdf")]
        #expect(plan(notes, .forever, used: ["Session-a.m4a": old, "a.pdf": old]).isEmpty)
    }

    @Test func thirtyDaysDeletesOnlyOlderAudio() {
        let a = session("Session-a.m4a", created: old), b = session("Session-b.m4a", created: recent)
        let p = plan([a, b], .days30)
        #expect(p.expiredRecordings == [a.id: "Session-a.m4a"])
        #expect(p.cloudOnly.isEmpty)
    }

    @Test func thirtyDaysWorksWithoutICloud() {
        let a = session("Session-a.m4a", created: old)
        #expect(plan([a], .days30, cloudOn: false).expiredRecordings.count == 1)
    }

    @Test func iCloudLetsGoOfCopiesNotUsedFor30Days() {
        let a = session("Session-a.m4a", created: old), b = session("Session-b.m4a", created: old)
        let p = plan([a, b], .iCloud, used: ["Session-a.m4a": old, "Session-b.m4a": recent])
        #expect(p.cloudOnly == ["Session-a.m4a"])
        #expect(p.expiredRecordings.isEmpty)
    }

    @Test func neverWithoutICloudSyncOrACopyThere() {
        let a = session("Session-a.m4a", created: old, pdf: "a.pdf")
        #expect(plan([a], .iCloud, .iCloud, cloudOn: false).isEmpty)
        #expect(plan([a], .iCloud, .iCloud, inCloud: []).isEmpty)
        // Already only in iCloud: nothing to remove.
        #expect(plan([a], .iCloud, .iCloud, here: []).isEmpty)
    }

    @Test func neverUsedMeansCountFromWhenItWasMade() {
        // lastUsed nil = no date known at all: old enough.
        let a = session("Session-a.m4a", created: old)
        #expect(plan([a], .iCloud).cloudOnly == ["Session-a.m4a"])
    }

    @Test func pdfsFollowTheirOwnSetting() {
        let a = session("Session-a.m4a", created: old, pdf: "a.pdf")
        #expect(plan([a], .forever, .iCloud, used: ["a.pdf": old]).cloudOnly == ["a.pdf"])
        #expect(plan([a], .iCloud, .device, used: ["a.pdf": old, "Session-a.m4a": recent]).cloudOnly.isEmpty)
    }

    @Test func aSharedPDFIsListedOnce() {
        let a = session("Session-a.m4a", created: old, pdf: "same.pdf"), b = session("Session-b.m4a", created: old, pdf: "same.pdf")
        #expect(plan([a, b], .forever, .iCloud).cloudOnly == ["same.pdf"])
    }

    @Test func picturesAlwaysStay() {
        var note = Note(title: "Pic", body: "![](image-\(UUID().uuidString).jpg)", created: old, modified: old)
        note.kind = .note
        #expect(plan([note], .iCloud, .iCloud).isEmpty)
    }

    @Test func samePDFBytesHashTheSame() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bytes = Data((0..<3_000_000).map { UInt8($0 % 251) }) // more than one 1 MB piece
        let a = dir.appendingPathComponent("a.pdf"), b = dir.appendingPathComponent("b.pdf"), c = dir.appendingPathComponent("c.pdf")
        try bytes.write(to: a)
        try bytes.write(to: b)
        var changed = bytes
        changed[2_500_000] ^= 1
        try changed.write(to: c)
        #expect(AttachmentStore.hash(of: a) == AttachmentStore.hash(of: b))
        #expect(AttachmentStore.hash(of: a) != AttachmentStore.hash(of: c))
    }

    @Test func recordingsAreMonoAt32kbps() {
        let s = SessionRecording.fileSettings(sampleRate: 48_000)
        #expect(s["AVNumberOfChannelsKey"] as? Int == 1)
        #expect(s["AVEncoderBitRateKey"] as? Int == 32_000)
    }
}
