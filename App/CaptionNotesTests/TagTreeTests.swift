import Testing
import Foundation
@testable import CaptionNotes
import CaptionNotesUI

/// The sidebar's tag tree: long groups show 5 tags, then "Show N more".
struct TagTreeTests {
    private let kids = ["apples", "birds", "clouds", "dunes", "elms", "ferns", "gulls", "herbs"]
    private var tags: [String] { ["#school", "#school/topic"] + kids.map { "#school/topic/\($0)" } + ["#work"] }

    @Test func longTagsAreShownShort() {
        #expect(TagLabel.short("#edu/introductoryseminar00101/survey") == "#…/…/survey")
        #expect(TagLabel.short("#class/bio") == "#class/bio")
        #expect(TagLabel.short("#class/bio", within: "#Class") == "#…/bio")
        #expect(TagLabel.short("#classes/bio", within: "#class") == "#classes/bio")
        #expect(TagLabel.short("+3 more") == "+3 more")
        #expect(NoteMarkup.foldedParts(ofTag: "#edu/introductoryseminar00101/survey")
            == [NSRange(location: 1, length: 3), NSRange(location: 5, length: 24)])
        #expect(NoteMarkup.foldedParts(ofTag: "#class/bio").isEmpty)
    }

    @Test func longGroupShowsFiveThenMore() {
        let items = TagTree.items(tags, expanded: [])
        #expect(items == [.tag("#school"), .tag("#school/topic")]
                + kids.prefix(5).map { .tag("#school/topic/\($0)") }
                + [.more(parent: "#school/topic", hidden: 3), .tag("#work")])
    }

    @Test func openedGroupShowsAllThenLess() {
        let items = TagTree.items(tags, expanded: ["#school/topic"])
        #expect(items.count == 2 + kids.count + 2)
        #expect(items[items.count - 2] == .less(parent: "#school/topic"))
        #expect(items.last == .tag("#work"))
    }

    @Test func sixOrFewerShowWhole() {
        let six = ["#a"] + (1...6).map { "#a/t\($0)" }
        #expect(TagTree.items(six, expanded: []) == six.map { .tag($0) })
    }

    @Test func leftOutTagTakesItsChildren() {
        let t = tags + []
        var withChild = t
        withChild.insert("#school/topic/herbs/mint", at: withChild.firstIndex(of: "#work")!)
        let items = TagTree.items(withChild, expanded: [])
        #expect(!items.contains(.tag("#school/topic/herbs/mint")))
    }

    @Test func openTagIsKept() {
        let items = TagTree.items(tags, expanded: [], keep: "#school/topic/herbs")
        #expect(items.contains(.tag("#school/topic/herbs")))
        #expect(!items.contains { if case .more = $0 { true } else { false } })
        #expect(!items.contains { if case .less = $0 { true } else { false } })
    }
}

/// A note row with many tags shows 4, then "+N more".
struct NoteCellTagsTests {
    @Test func manyTagsShowFour() {
        let tags = (1...20).map { "#t\($0)" }
        let shown = NoteCell.shownTags(tags, all: false)
        #expect(shown.tags == Array(tags.prefix(4)))
        #expect(shown.hidden == 16)
        #expect(NoteCell.shownTags(tags, all: true).tags == tags)
    }

    @Test func fewTagsShowAll() {
        let six = (1...6).map { "#t\($0)" }
        #expect(NoteCell.shownTags(six, all: false) == (six, 0))
    }
}
