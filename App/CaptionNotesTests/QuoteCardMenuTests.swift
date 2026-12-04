import Testing
import Foundation
@testable import CaptionNotes

/// The reader's notes: a quote card's menu changes its code or removes it, leaving the rest of the note alone.
struct QuoteCardMenuTests {
    let body = """
    My thoughts first.

    > “make ATP”
    > — Cell Biology, p. 12 · #finding

    And after it.
    """

    var card: NSRange { LiveQuote.cardRange(quoting: "make ATP", source: "Cell Biology, p. 12", in: body)! }

    @Test func findsTheCardByItsWordsAndPage() {
        #expect((body as NSString).substring(with: card).hasPrefix("> “make ATP”"))
        #expect(LiveQuote.cardRange(quoting: "make ATP", source: "Cell Biology, p. 13", in: body) == nil)
    }

    @Test func readsAndChangesTheCode() {
        #expect(LiveQuote.tag(ofCard: card, in: body) == "#finding")
        let new = LiveQuote.retag(card: card, to: "#exam", in: body)
        #expect(new == body.replacingOccurrences(of: "· #finding", with: "· #exam"))
    }

    @Test func removingClosesUpTheTextAndCanBeUndone() {
        let cut = LiveQuote.removing(card: card, from: body)
        #expect(cut.body == "My thoughts first.\n\nAnd after it.")
        let back = (cut.body as NSString).replacingCharacters(in: NSRange(location: cut.at, length: 0), with: cut.text)
        #expect(back == body)
    }

    @Test func aCardAtTheEndLeavesNoBlankLines() {
        let end = "Notes.\n\n> “words”\n> — Paper, p. 2 · #idea"
        let r = LiveQuote.cardRange(quoting: "words", source: "Paper, p. 2", in: end)!
        #expect(LiveQuote.removing(card: r, from: end).body == "Notes.\n")
    }
}
