import Testing
import Foundation
@testable import CaptionNotes

/// File › Import from Zotero: search by words and #tags.
struct ZoteroPickerTests {
    private func paper(_ title: String, authors: String = "Hall et al.", year: String = "2021", tags: [String]) -> ZoteroPaper {
        ZoteroPaper(itemKey: nil, attachmentKey: title, title: title, authors: authors, year: year,
                    citation: "", reference: "", annotationCount: 0, tags: tags)
    }
    private var library: [ZoteroPaper] {
        [paper("Captioning in class", tags: ["#leaf", "#methods/survey"]),
         paper("Note-taking tools", authors: "Smith", year: "2019", tags: ["#methods"]),
         paper("Sensemaking", year: "2023", tags: ["#hci", "#leaf"])]
    }

    @Test func aTagKeepsPapersWithItOrATagUnderIt() {
        #expect(ZoteroPicker.filter(library, "#methods").map(\.title) == ["Captioning in class", "Note-taking tools"])
        #expect(ZoteroPicker.filter(library, "#leaf").count == 2)
        #expect(ZoteroPicker.filter(library, "#meth").isEmpty) // whole tags only (suggestions cover partial ones)
    }

    @Test func tagsAndWordsMustAllMatch() {
        #expect(ZoteroPicker.filter(library, "#leaf 2023").map(\.title) == ["Sensemaking"])
        #expect(ZoteroPicker.filter(library, "#leaf #methods").map(\.title) == ["Captioning in class"])
        #expect(ZoteroPicker.filter(library, "smith").map(\.title) == ["Note-taking tools"])
        #expect(ZoteroPicker.filter(library, "  ").count == 3)
    }

    @Test func tagsAreListedMostUsedFirst() {
        let tags = ZoteroPicker.allTags(library)
        #expect(tags.first?.tag == "#leaf" && tags.first?.count == 2)
        #expect(tags.map(\.tag).contains("#methods/survey"))
    }

    @Test func clickingATagAddsOrRemovesIt() {
        #expect(ZoteroPicker.toggling("#leaf", in: "smith") == "smith #leaf ")
        #expect(ZoteroPicker.toggling("#leaf", in: "smith #leaf ") == "smith ")
        #expect(ZoteroPicker.toggling("#leaf", in: "") == "#leaf ")
    }

    @Test func typingAHashtagSuggestsTags() {
        #expect(ZoteroPicker.suggestions(for: "#me", in: library) == ["#methods", "#methods/survey"])
        #expect(ZoteroPicker.suggestions(for: "#me ", in: library).isEmpty)
        #expect(ZoteroPicker.suggestions(for: "smith", in: library).isEmpty)
    }

    @Test func zoteroTagsBecomeTidyHashtags() {
        #expect(ZoteroConvert.tag("Plant cells & light") == "#plant-cells-and-light")
        #expect(ZoteroConvert.tag("  Garden plants: shade-lovers ") == "#garden-plants-shade-lovers")
        #expect(ZoteroConvert.tag("Methods / Survey") == "#methods/survey")
        #expect(ZoteroConvert.tag("--") == nil)
        #expect(ZoteroConvert.tag("snake_case") == "#snake_case")
    }

    @Test func importedPapersGetTheChosenGardenTagsOnce() {
        let p = paper("Captioning in class", tags: ["#leaf"])
        #expect(ZoteroPicker.noteTags(for: p, adding: ["#class/bio", "#LEAF"]) == ["#zotero", "#leaf", "#class/bio"])
        #expect(ZoteroPicker.gardenTag("Class/Bio") == "#class/bio")
        #expect(ZoteroPicker.gardenTag("#bio101") == "#bio101")
    }

    @MainActor @Test func aChosenTagShowsUpInTheLibrarysTags() {
        let p = paper("Captioning in class", tags: ["#leaf"])
        let body = "Reference.\n\n" + ZoteroPicker.noteTags(for: p, adding: ["#bio101/week-3"]).joined(separator: " ")
        let store = NoteStore(fileURL: nil, seed: [Note(title: p.title, body: body)])
        #expect(store.allTags.contains("#bio101/week-3"))
        #expect(store.allTags.contains("#bio101"))
        #expect(store.notes(in: .tag("#bio101")).count == 1)
    }
}
