import Testing
import Foundation
@testable import CaptionNotes

@MainActor
struct SynthesisTests {
    private let lecture = Note(title: "Lecture 9: Cell energy",
                               body: "Intro.\n\nMitochondria fold their inner membrane into cristae. #class/bio/energy")

    private func store() -> NoteStore { NoteStore(fileURL: nil, seed: [lecture]) }

    @Test func oneSynthesisPerTagMadeOnDemand() {
        let s = store()
        #expect(s.synthesis(for: "#class/bio/energy") == nil)
        let id = s.synthesisID(for: "#class/bio/energy")
        #expect(s.synthesisID(for: "#Class/Bio/Energy") == id)
        #expect(s.note(id)?.title == "Energy · synthesis")
        #expect(s.note(id)?.synthesisOf == "#class/bio/energy")
    }

    @Test func quotingAddsTheTextWithoutTagsAndItsSource() throws {
        let s = store()
        let passage = try #require(s.passages(taggedWithin: "#class/bio/energy").first?.passages.first)
        let id = s.quote(passage, from: lecture, inSynthesisOf: "#class/bio/energy")
        s.quote(passage, from: lecture, inSynthesisOf: "#class/bio/energy")
        let body = try #require(s.note(id)?.body)
        #expect(body.hasPrefix("> “Mitochondria fold their inner membrane into cristae.”\n> — Lecture 9: Cell energy\n\n"))
        #expect(body.components(separatedBy: "> —").count == 3)
        // Quotes never re-file the synthesis under the tag.
        #expect(s.note(id)?.tags.isEmpty == true)
        #expect(NoteMarkup.quoteBlocks(in: body).count == 2)
    }

    @Test func listAndHeadingMarkersAreDroppedFromQuotes() {
        let note = Note(title: "N", body: "## Cells #bio\n- membranes\n- transport")
        let passage = PassageParser.passages(in: note)[0]
        #expect(Synthesis.quote(passage, from: note) == "> “Cells membranes transport”\n> — N\n\n")
    }

    @Test func onlyYourOwnWordsMakeTheTagFlower() {
        let s = store()
        let passage = s.passages(taggedWithin: "#class/bio/energy")[0].passages[0]
        let id = s.quote(passage, from: lecture, inSynthesisOf: "#class/bio/energy")
        func flowering() -> Bool { s.garden.plants.first { $0.tag == "#class/bio/energy" }?.hasSynthesis ?? false }
        #expect(!flowering())
        s.update(id) { $0.body += "Cristae are surface area: more folds, more ATP." }
        #expect(flowering())
        s.moveToTrash(id)
        #expect(!flowering())
    }

    @Test func synthesisNotesStayOutOfUntagged() {
        let s = store()
        let id = s.synthesisID(for: "#class/bio/energy")
        #expect(!s.notes(in: .untagged).contains { $0.id == id })
        #expect(s.notes(in: .all).contains { $0.id == id })
    }

    @Test func synthesisSurvivesSaveAndReload() throws {
        var note = Note(title: "Energy · synthesis", body: "Mine.")
        note.synthesisOf = "#class/bio/energy"
        let back = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))
        #expect(back.synthesisOf == "#class/bio/energy")
        // Libraries saved before synthesis existed still load.
        let old = #"{"id":"\#(UUID().uuidString)","title":"T","body":"B","kind":{"note":{}},"created":0,"modified":0}"#
        #expect(try JSONDecoder().decode(Note.self, from: Data(old.utf8)).synthesisOf == nil)
    }
}
