import Foundation
import Testing
@testable import CaptionNotes

struct SyncMergeTests {
    private let base = Note(title: "T", body: "one")
    private func edit(_ n: Note, _ f: (inout Note) -> Void) -> Note { var c = n; f(&c); return c }

    @Test func eachSidesChangesAreKept() {
        let local = edit(base) { $0.body = "two" }, remote = edit(base) { $0.title = "U" }
        let r = SyncMerge.merge(base: base, local: local, remote: remote)
        #expect(r.note.title == "U" && r.note.body == "two" && r.copy == nil)
    }

    @Test func sameTextChangedOnBothKeepsBoth() {
        let r = SyncMerge.merge(base: base, local: edit(base) { $0.body = "mine" }, remote: edit(base) { $0.body = "theirs" })
        #expect(r.note.body == "theirs" && r.copy?.body == "mine")
        #expect(r.copy?.id != base.id)
    }

    @Test func noCommonVersionKeepsBoth() {
        let r = SyncMerge.merge(base: nil, local: edit(base) { $0.body = "mine" }, remote: base)
        #expect(r.note.body == "one" && r.copy?.body == "mine")
    }

    @Test func unchangedHereTakesTheOtherSide() {
        let remote = edit(base) { $0.body = "new"; $0.trashed = .now }
        let r = SyncMerge.merge(base: base, local: base, remote: remote)
        #expect(r.note == remote && r.copy == nil)
    }

    @Test func annotationsFromBothDevicesAreCombined() {
        func mark(_ q: String) -> ReaderAnnotation { ReaderAnnotation(kind: .highlight, page: 0, quote: q) }
        let a = mark("a"), b = mark("b"), c = mark("c")
        var pdf = Attachment(title: "P", fileName: "p.pdf", pageCount: 1)
        pdf.annotations = [a]
        let base = edit(self.base) { $0.attachments = [pdf] }
        let local = edit(base) { $0.attachments[0].annotations = [a, b] }
        let remote = edit(base) { $0.attachments[0].annotations = [c] } // removed a, added c
        let quotes = SyncMerge.merge(base: base, local: local, remote: remote).note.attachments[0].annotations.map(\.quote)
        #expect(quotes == ["c", "b"])
        let commented = edit(base) { $0.attachments[0].annotations[0].comment = "hi" }
        #expect(SyncMerge.merge(base: base, local: commented, remote: base).note.attachments[0].annotations[0].comment == "hi")
        #expect(SyncMerge.merge(base: base, local: commented, remote: remote).note.attachments[0].annotations.map(\.quote) == ["c", "a"])
    }

    @Test func editedThereAndTrashedHereStays() {
        let r = SyncMerge.merge(base: base, local: edit(base) { $0.trashed = .now }, remote: edit(base) { $0.body = "new" })
        #expect(r.note.trashed == nil && r.note.body == "new")
        let s = SyncMerge.merge(base: base, local: edit(base) { $0.body = "new" }, remote: edit(base) { $0.trashed = .now })
        #expect(s.note.trashed == nil && s.note.body == "new" && s.copy == nil)
    }

    @Test func colorsMergeByTag() {
        let out = SyncMerge.colors(base: ["#a": .red, "#b": .red], local: ["#a": .blue], remote: ["#a": .red, "#b": .red, "#c": .teal])
        #expect(out == ["#a": .blue, "#c": .teal])
    }

    @Test func twinsMustBeBare() {
        let twin = Note(title: "T", body: "one")
        #expect(SyncMerge.isSameText(base, twin))
        #expect(!SyncMerge.isSameText(base, edit(twin) { $0.captionMarks = [CaptionMark(kind: .moment, lineID: UUID(), time: 0, color: .blue)] }))
    }
}

struct CloudFilesTests {
    @Test func namesNeverLeaveTheFolder() {
        for bad in ["", ".hidden", "../x.pdf", "a/b.pdf", "_x", "a b.pdf", "é.pdf"] { #expect(!CloudFiles.isSafe(bad)) }
        #expect(CloudFiles.isSafe("image-6A7D0E52-3C1B-4B52-9C55-0F4B6B1E7A01.jpg"))
    }

    @Test func everyFileOfANoteIsFound() {
        var note = Note(title: "T", body: "hi\n![](image-1.png)\nbye")
        note.attachments = [Attachment(title: "P", fileName: "p.pdf", pageCount: 1)]
        note.recording = SessionRecording(fileName: "s.m4a", duration: 1)
        #expect(CloudFiles.all(of: note) == ["image-1.png", "p.pdf", "s.m4a"])
        #expect(CloudFiles.pictures(of: note) == ["image-1.png"])
    }
}
