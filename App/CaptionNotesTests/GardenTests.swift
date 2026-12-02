import Testing
import Foundation
@testable import CaptionNotes

struct GardenTests {
    private let notes = [
        Note(title: "Bio", body: "Cells are small #class/bio\n\nMitochondria #class/bio/energy\n\nRibosomes #class/bio/cells\n\nGolgi #class/bio/cells"),
        Note(title: "Essay", body: "Narrator #class/english"),
        Note(title: "Prep", body: "Mitosis order #exam"),
    ]

    @Test func eachTopLevelTagIsABedSizedByEverythingUnderIt() {
        let g = Garden(notes: notes)
        #expect(g.beds.map(\.tag) == ["#class", "#exam"])
        #expect(g.beds.map(\.passages) == [5, 1])
        #expect(g.totalPassages == 6)
        // The bigger bed gets the bigger wedge, and together they make the whole circle.
        let spans = g.beds.map { $0.endAngle - $0.startAngle }
        #expect(spans[0] > spans[1])
        #expect(abs(spans.reduce(0, +) - 2 * .pi) < 1e-9)
        #expect(abs(g.beds[0].startAngle + .pi / 2) < 1e-9)
    }

    @Test func aTagGroupsGardenPlantsOnlyThatGroupWithItsTagsAsBeds() {
        let g = Garden(notes: notes, within: "#class")
        // #class has no passages of its own, so its nested tags are the beds; #exam isn't planted.
        #expect(g.beds.map(\.tag) == ["#class/bio", "#class/english"])
        #expect(g.beds.map(\.passages) == [4, 1])
        #expect(g.totalPassages == 5)
        let byTag = Dictionary(uniqueKeysWithValues: g.plants.map { ($0.tag, $0) })
        #expect(byTag["#exam"] == nil)
        #expect(byTag["#class/bio"]?.ring == 0)
        #expect(byTag["#class/bio/cells"]?.ring == 1)
        #expect(g.ringCount == 2)
        let spans = g.beds.map { $0.endAngle - $0.startAngle }
        #expect(abs(spans.reduce(0, +) - 2 * .pi) < 1e-9)
    }

    @Test func aTagGroupsOwnPassagesGetABedOfTheirOwn() {
        let withOwn = notes + [Note(title: "Syllabus", body: "Office hours Tue #class")]
        let g = Garden(notes: withOwn, within: "#class")
        #expect(Set(g.beds.map(\.tag)) == ["#class", "#class/bio", "#class/english"])
        #expect(g.beds.first { $0.tag == "#class" }?.passages == 1)
        #expect(g.plants.first { $0.tag == "#class" }?.ring == 0)
        // A nested group works the same way.
        let bio = Garden(notes: notes, within: "#class/bio")
        #expect(Set(bio.beds.map(\.tag)) == ["#class/bio", "#class/bio/cells", "#class/bio/energy"])
        #expect(Garden(notes: notes, within: "#nothing").isEmpty)
    }

    @Test func plantsAreTagsWithTheirOwnPassagesAndDepthIsTheRing() {
        let g = Garden(notes: notes)
        let byTag = Dictionary(uniqueKeysWithValues: g.plants.map { ($0.tag, $0) })
        // #class has no passages of its own, so it's a bed but not a plant.
        #expect(byTag["#class"] == nil)
        #expect(byTag["#exam"]?.ring == 0)
        #expect(byTag["#class/bio"]?.ring == 1)
        #expect(byTag["#class/bio/cells"]?.ring == 2)
        #expect(byTag["#class/bio/cells"]?.passages == 2)
        #expect(g.ringCount == 3)
    }

    @Test func nestedTagsSitInsideTheirParentsSlice() {
        let g = Garden(notes: notes)
        let bed = g.beds[0]
        for plant in bed.plants { #expect(plant.angle > bed.startAngle && plant.angle < bed.endAngle) }
        let bio = bed.plants.first { $0.tag == "#class/bio" }!.angle
        let english = bed.plants.first { $0.tag == "#class/english" }!.angle
        let cells = bed.plants.first { $0.tag == "#class/bio/cells" }!.angle
        // bio's slice comes first (alphabetical) and holds its children.
        #expect(bio < english)
        #expect(cells < english)
    }

    @Test func smallBedsStillGetAUsableShare() {
        let many = (0..<50).map { Note(body: "fact \($0) #big") } + [Note(body: "one #tiny")]
        let g = Garden(notes: many)
        let tiny = g.beds.first { $0.tag == "#tiny" }!
        #expect(tiny.endAngle - tiny.startAngle >= 2 * .pi * Garden.minBedShare * 0.9)
    }

    @Test func trashedNotesAndUntaggedNotesPlantNothing() {
        var trashed = Note(body: "gone #old"); trashed.trashed = .now
        let g = Garden(notes: [trashed, Note(body: "plain text")])
        #expect(g.isEmpty && g.ringCount == 0 && g.totalPassages == 0)
    }

    @Test func plantsFadeWhenNotAddedToForTwoWeeks() {
        var old = Note(body: "x #stale"); old.modified = .now.addingTimeInterval(-20 * 86_400)
        let g = Garden(notes: [old, Note(body: "y #fresh")])
        #expect(g.plants.first { $0.tag == "#stale" }!.isFaded())
        #expect(!g.plants.first { $0.tag == "#fresh" }!.isFaded())
    }
}
