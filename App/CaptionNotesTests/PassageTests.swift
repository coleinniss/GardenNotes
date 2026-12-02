import Testing
import Foundation
@testable import CaptionNotes

struct PassageTests {
    private func passages(_ body: String, title: String = "", tag: String) -> [Passage] {
        Note(title: title, body: body).passages(taggedWithin: tag)
    }

    @Test func inlineTagFilesItsParagraphOnly() {
        let body = "Intro paragraph.\n\nMitochondria make ATP #bio and\nthis line is the same paragraph.\n\nUnrelated."
        let p = passages(body, tag: "#bio")
        #expect(p.count == 1)
        #expect(p[0].scope == .paragraph)
        #expect(p[0].text == "Mitochondria make ATP #bio and\nthis line is the same paragraph.")
    }

    @Test func headingTagFilesTheSectionUntilTheNextPeerHeading() {
        let body = "## Cells #bio\nIntro.\n\n### Organelles\nDetail.\n\n## Exams\nNot this."
        let p = passages(body, tag: "#bio")
        #expect(p.map(\.scope) == [.section])
        #expect(p[0].text == "## Cells #bio\nIntro.\n\n### Organelles\nDetail.")
    }

    @Test func listItemTakesItsIndentedChildren() {
        let body = "- Glycolysis #bio\n  - in the cytoplasm\n  - makes 2 ATP\n- Something else\n"
        let p = passages(body, tag: "#bio")
        #expect(p.map(\.scope) == [.listItem])
        #expect(p[0].text == "- Glycolysis #bio\n  - in the cytoplasm\n  - makes 2 ATP")
    }

    @Test func checklistItemsAreListItems() {
        let p = passages("- [ ] Read chapter 4 #bio\n- [ ] Laundry", tag: "#bio")
        #expect(p.map(\.text) == ["- [ ] Read chapter 4 #bio"])
    }

    @Test func titleOrStandaloneTagLineFilesTheWholeNote() {
        #expect(passages("Body text.", title: "Lecture #bio", tag: "#bio").map(\.scope) == [.note])
        let p = passages("#thesis/ch2\n\n## Argument\nAccess is a practice.", tag: "#thesis")
        #expect(p.map(\.scope) == [.note])
        #expect(p[0].text == "#thesis/ch2\n\n## Argument\nAccess is a practice.")
    }

    @Test func tagLineAboveAHeadingFilesThatSection() {
        let p = passages("Intro.\n\n#bio\n## Cells\nText.\n## Other\nNo.", tag: "#bio")
        #expect(p.map(\.text) == ["## Cells\nText."])
    }

    @Test func nestedTagsRollUpToEveryParent() {
        let body = "Krebs cycle #class/bio/cells\n\nEssay plan #class/english"
        #expect(passages(body, tag: "#class").count == 2)
        #expect(passages(body, tag: "#class/bio").map(\.text) == ["Krebs cycle #class/bio/cells"])
        #expect(passages(body, tag: "#class/bio/cells").count == 1)
        #expect(passages(body, tag: "#classic").isEmpty)
    }

    @Test func passagesInsideAMatchingSectionAreNotRepeated() {
        let body = "## Cells #bio\nATP #bio/energy\n\nMore."
        let p = passages(body, tag: "#bio")
        #expect(p.map(\.scope) == [.section])
        // Asked for the narrower tag, only the paragraph shows.
        #expect(passages(body, tag: "#bio/energy").map(\.text) == ["ATP #bio/energy"])
    }

    @Test func aPassageWithTwoTagsAppearsOnceWithBoth() {
        let all = PassageParser.passages(in: Note(body: "ATP #bio #exam"))
        #expect(all.count == 1)
        #expect(all[0].tags == ["#bio", "#exam"])
    }

    @Test func headingsAreNotTagsAndUntaggedNotesHaveNoPassages() {
        #expect(PassageParser.passages(in: Note(body: "# Heading\n\nPlain text.")).isEmpty)
    }

    @Test func rangesAreUTF16OffsetsIntoTheBody() {
        let body = "🌱 first\n\nsecond #bio"
        let p = passages(body, tag: "#bio")
        #expect((body as NSString).substring(with: p[0].range) == "second #bio")
    }

    @MainActor @Test func storeGroupsPassagesByNote() {
        let a = Note(title: "A", body: "x #bio\n\ny")
        let b = Note(title: "B", body: "nothing here")
        let c = Note(title: "C", body: "- item #bio/cells")
        let store = NoteStore(fileURL: nil, seed: [a, b, c])
        let groups = store.passages(taggedWithin: "#bio")
        #expect(Set(groups.map(\.note.id)) == [a.id, c.id])
        #expect(groups.allSatisfy { $0.passages.count == 1 })
    }
}

@MainActor
struct PassageRevealTests {
    @Test func openingAPassageAsksTheEditorToShowIt() {
        let note = Note(title: "Bio", body: "Intro\n\nATP #bio")
        let store = NoteStore(fileURL: nil, seed: [note])
        let router = Router()
        let passage = store.passages(taggedWithin: "#bio")[0].passages[0]
        router.open(note.id, store: store, revealing: passage.range)
        #expect(router.openNoteID == note.id)
        #expect(router.reveal?.noteID == note.id)
        #expect((note.body as NSString).substring(with: router.reveal!.range) == "ATP #bio")
    }

    @Test func gardenStaysUnderTheNoteItOpened() {
        let note = Note(title: "Bio", body: "ATP #bio")
        let store = NoteStore(fileURL: nil, seed: [note])
        let router = Router()
        router.showGarden()
        router.open(note.id, store: store)
        router.closeNote()
        #expect(router.showsGarden)
        router.go(to: .all)
        #expect(!router.showsGarden)
    }

}

/// A line of tags right under a list or table files that block.
struct TagLineBlockTests {
    private func passages(_ body: String, tag: String) -> [Passage] {
        Note(title: "", body: body).passages(taggedWithin: tag)
    }

    @Test func tagLineUnderAListFilesTheListAndItsHeading() {
        let body = "## Spring\n\nIntro.\n\n### A-01 Water the ferns\n\n* **Change:** Water them daily.\n* **Test:** Is the soil wet?\n#plants #ferns\n\n### A-02 Pots\n\n* **Change:** Pots."
        let p = passages(body, tag: "#plants")
        #expect(p.map(\.scope) == [.section])
        #expect(p[0].text == "### A-01 Water the ferns\n\n* **Change:** Water them daily.\n* **Test:** Is the soil wet?\n#plants #ferns")
        #expect(p[0].cardMarkdown == "**A-01 Water the ferns**\n•  **Change:** Water them daily.\n•  **Test:** Is the soil wet?")
    }

    @Test func tagLineUnderATableFilesTheTable() {
        let body = "Intro.\n\n| Code | Name |\n|---|---|\n| B-07 | Moss |\n#moss\n\nAfter."
        let p = passages(body, tag: "#moss")
        #expect(p.count == 1)
        #expect(p[0].text == "| Code | Name |\n|---|---|\n| B-07 | Moss |\n#moss")
    }
}
