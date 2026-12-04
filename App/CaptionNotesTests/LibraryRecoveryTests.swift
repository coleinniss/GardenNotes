import Testing
import Foundation
@testable import CaptionNotes

@MainActor struct LibraryRecoveryTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func aDamagedLibraryIsNeverSavedOver() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("Library.json")
        let damaged = Data("{ not a library".utf8)
        try damaged.write(to: url)

        let store = NoteStore(fileURL: url)
        #expect(store.couldNotReadLibrary)
        #expect(store.notes.isEmpty) // not the sample notes
        let id = store.create()
        store.update(id) { $0.title = "Written meanwhile" }
        store.saveNow()
        #expect(try Data(contentsOf: url) == damaged)

        let again = NoteStore(fileURL: url)
        #expect(again.notes.map(\.title) == ["Written meanwhile"])
        #expect(try Data(contentsOf: url) == damaged)
    }

    @Test func aSavedLibraryOpensAgain() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("Library.json")
        let store = NoteStore(fileURL: url, seed: [])
        let id = store.create()
        store.update(id) { $0.title = "Kept" }
        store.saveNow()
        let again = NoteStore(fileURL: url)
        #expect(!again.couldNotReadLibrary)
        #expect(again.notes.map(\.title) == ["Kept"])
    }

    @Test func undoingAMoveKeepsLaterTyping() {
        let store = NoteStore(fileURL: nil, seed: [])
        let router = Router()
        let id = store.create()
        store.update(id) { $0.title = "A"; $0.space = "Lab" }
        router.move(id, to: .all, in: store)
        store.update(id) { $0.body = "typed after" }
        router.runToastAction()
        #expect(store.note(id)?.space == "Lab")
        #expect(store.note(id)?.body == "typed after")
    }

    @Test func aNewLibraryStartsWithTheSixIntroNotes() {
        let notes = WelcomeNote.notes()
        #expect(notes.map(\.title) == ["Welcome to Garden", "Get started with Garden", "Live captions in Garden",
                                        "Read PDFs in Garden", "Organize and find in Garden", "Work faster with Garden"])
        #expect(notes[0].id == WelcomeNote.id)
        #expect(WelcomeNote.notes().map(\.id) == notes.map(\.id)) // the same on every device
        #expect(notes.allSatisfy { $0.tags.contains("#garden/welcome") && !$0.body.hasPrefix("# ") })
        // Newest first: Welcome is on top.
        #expect(notes.map(\.modified) == notes.map(\.modified).sorted(by: >))
        // Every [[link]] in Welcome points at one of the six.
        let titles = Set(notes.map(\.title))
        let body = notes[0].body as NSString
        let targets = NoteMarkup.links(in: notes[0].body).map {
            body.substring(with: $0.inner).components(separatedBy: CharacterSet(charactersIn: "/|")).first ?? ""
        }
        #expect(!targets.isEmpty)
        #expect(targets.allSatisfy(titles.contains))
    }
}
