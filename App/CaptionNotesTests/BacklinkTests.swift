import Testing
import Foundation
@testable import CaptionNotes

@MainActor
struct BacklinkTests {
    private let target = Note(title: "Ch. 7 Cellular respiration", body: "Glycolysis first.")
    private let linker = Note(title: "Exam prep", body: "# Review\n- [ ] Reread **[[ch. 7 cellular respiration]]** #exam\nOther line.")
    private let synthesis = Note(title: "Energy · synthesis",
                                 body: "> “Glycolysis first.”\n> — Ch. 7 Cellular respiration\n\nMy own words.")
    private let unrelated = Note(title: "Stats", body: "See [[Something else]].")

    private func store() -> NoteStore { NoteStore(fileURL: nil, seed: [target, linker, synthesis, unrelated]) }

    @Test func findsLinksAndQuotesIgnoringCase() throws {
        let s = store()
        let links = s.backlinks(to: target.id)
        #expect(Set(links.map(\.noteID)) == [linker.id, synthesis.id])
        let link = try #require(links.first { $0.noteID == linker.id })
        #expect(link.kind == .link)
        #expect(link.context == "Reread ch. 7 cellular respiration #exam")
        let body = linker.body as NSString
        #expect(body.substring(with: link.range) == "- [ ] Reread **[[ch. 7 cellular respiration]]** #exam")
        let quote = try #require(links.first { $0.noteID == synthesis.id })
        #expect(quote.kind == .quote)
        #expect(quote.context == "“Glycolysis first.”")
    }

    @Test func untitledAndTrashedNotesDontCount() {
        let s = store()
        let empty = s.create()
        #expect(s.backlinks(to: empty).isEmpty)
        s.moveToTrash(linker.id)
        #expect(s.backlinks(to: target.id).map(\.noteID) == [synthesis.id])
    }

    @Test func renamingRewritesLinksAndQuoteSources() {
        let s = store()
        let changed = s.renameLinks(from: "Ch. 7 Cellular respiration", to: "Ch. 7 Respiration", except: target.id)
        #expect(changed == 2)
        #expect(s.note(linker.id)?.body.contains("**[[Ch. 7 Respiration]]**") == true)
        #expect(s.note(synthesis.id)?.body.contains("> — Ch. 7 Respiration\n") == true)
        #expect(s.note(unrelated.id)?.body == unrelated.body)
        // Not marked as edited by the person.
        #expect(s.note(linker.id)?.modified == linker.modified)
    }

    @Test func renamingLeavesOtherTextAlone() {
        #expect(Backlinks.renaming("A", to: "B", in: "[[AB]] and [[ A ]] and A") == "[[AB]] and [[B]] and A")
        #expect(Backlinks.renaming("A", to: "A", in: "[[A]]") == nil)
        #expect(Backlinks.renaming("A", to: "B", in: "nothing here") == nil)
    }

    @Test func routerRenamesOnLeavingTheNote() {
        let s = store()
        let router = Router()
        router.open(target.id, store: s)
        s.update(target.id) { $0.title = "Respiration" }
        router.closeNote()
        #expect(s.note(linker.id)?.body.contains("[[Respiration]]") == true)
    }

    @Test func routerKeepsLinksWhenAnotherNoteHasTheOldTitle() {
        let twin = Note(title: "Ch. 7 Cellular respiration", body: "")
        let s = NoteStore(fileURL: nil, seed: [target, twin, linker])
        let router = Router()
        router.open(target.id, store: s)
        s.update(target.id) { $0.title = "Respiration" }
        router.closeNote()
        #expect(s.note(linker.id)?.body == linker.body)
    }
}
