import Testing
import Foundation
@testable import CaptionNotes

/// Open caption model: lines end at sentences, and the second pass changes punctuation only.
struct CaptionTextTests {
    @Test func aSentenceEndsOnceTheNextWordStarts() {
        let split = CaptionText.finishedSentences(in: "So the cell. Makes energy and then")
        #expect(split.sentences == ["So the cell."])
        #expect(split.rest == "Makes energy and then")
        #expect(split.consumed == 13)
    }

    @Test func aPeriodAtTheVeryEndWaits() {
        // "3." could still become "3.5"; a pause ends the line instead.
        #expect(CaptionText.finishedSentences(in: "It went up 3.").sentences.isEmpty)
    }

    @Test func abbreviationsAndDecimalsDontEndLines() {
        let split = CaptionText.finishedSentences(in: "Dr. Patel said 3.5 percent. Then we")
        #expect(split.sentences == ["Dr. Patel said 3.5 percent."])
        #expect(CaptionText.finishedSentences(in: "e.g. this one. And").sentences == ["e.g. this one."])
    }

    @Test func questionsAndShortAnswersAreTheirOwnLines() {
        let split = CaptionText.finishedSentences(in: "Is that right? Yes. Okay")
        #expect(split.sentences == ["Is that right?", "Yes."])
        #expect(split.rest == "Okay")
    }

    @Test func endsSentence() {
        #expect(CaptionText.endsSentence("That’s the cycle."))
        #expect(CaptionText.endsSentence("Right?”"))
        #expect(!CaptionText.endsSentence("We saw Dr."))
        #expect(!CaptionText.endsSentence("and then"))
    }

    @Test func theSecondPassMovesPunctuationNotWords() throws {
        let fix = try #require(PunctuationFix.make(
            line: "So the mitochondria. Make energy and then the electrons move.",
            second: "and so the mitochondria make energy, and then the electrons move. Next"))
        #expect(fix.revised == "So the mitochondria make energy, and then the electrons move.")
    }

    @Test func aCommaIsAdded() throws {
        let fix = try #require(PunctuationFix.make(line: "Then we looked at photosynthesis",
                                                   second: "Then, we looked at photosynthesis."))
        #expect(fix.revised == "Then, we looked at photosynthesis.")
    }

    @Test func differentWordsMeanNoChange() {
        #expect(PunctuationFix.make(line: "Then we looked at photosynthesis.",
                                    second: "we looked at photo synthesis in") == nil)
    }

    @Test func aCutOffSecondPassKeepsTheLinesLastPeriod() throws {
        let fix = try #require(PunctuationFix.make(line: "Okay so this is the Krebs cycle.",
                                                   second: "Okay, so this is the Krebs cycle"))
        #expect(fix.revised == "Okay, so this is the Krebs cycle.")
    }

    @Test func highlightsMoveWithTheirWords() throws {
        let line = "So the mitochondria. Make energy"
        let fix = try #require(PunctuationFix.make(line: line, second: "So the mitochondria make energy."))
        #expect(fix.revised == "So the mitochondria make energy.")
        let make = (line as NSString).range(of: "Make")
        let moved = NSRange(location: fix.revisedOffset(make.location),
                            length: fix.revisedOffset(NSMaxRange(make)) - fix.revisedOffset(make.location))
        #expect((fix.revised as NSString).substring(with: moved) == "make")
    }
}
