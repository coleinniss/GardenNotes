import Testing
import Foundation
@testable import CaptionNotes

struct MissedSummaryTests {
    private func line(_ t: TimeInterval, _ text: String) -> CaptionLine { CaptionLine(start: t, text: text) }

    @Test func windowsStartWhereExpected() {
        #expect(MissedSummary.start(of: .oneMinute, now: 600, leftAt: nil) == 540)
        #expect(MissedSummary.start(of: .fiveMinutes, now: 200, leftAt: nil) == 0)
        #expect(MissedSummary.start(of: .sinceLeft, now: 600, leftAt: 420) == 420)
    }

    @Test func picksCuesAndMarksInSpokenOrder() {
        let lines = [
            line(0, "Okay so let's get going with today's material."),
            line(10, "Homework: read chapter 7 by Thursday."),
            line(20, "Chloroplasts make sugar and mitochondria turn it into energy."),
            line(30, "Any questions so far, anyone at all?"),
            line(40, "This diagram will be on the exam, so copy it down."),
            line(50, "Moving on to the next slide now."),
        ]
        let picked = MissedSummary.picked(lines, markedLineIDs: [lines[2].id], limit: 3)
        #expect(picked == ["Homework: read chapter 7 by Thursday.",
                           "Chloroplasts make sugar and mitochondria turn it into energy.",
                           "This diagram will be on the exam, so copy it down."])
    }

    @Test func shortStretchesKeepEveryRealLine() {
        let picked = MissedSummary.picked([line(0, "Okay."), line(5, "um, so the two organelles work together")])
        #expect(picked == ["So the two organelles work together"])
    }

    @Test func noteTextHasRangeAndBullets() {
        #expect(MissedSummary.noteText(["A", "B"], from: 60, to: 125) == "**What I missed  1:00 to 2:05**\n- A\n- B")
    }
}

struct NameAlertTests {
    @Test func matchesWholeWordsIgnoringCaseAndAccents() throws {
        let hit = try #require(NameAlerts.match(in: "Okay cole, can you share your notes?", names: ["Cole"]))
        #expect(hit.name == "Cole")
        #expect(hit.range == NSRange(location: 5, length: 4))
        #expect(NameAlerts.match(in: "Coleman will present", names: ["Cole"]) == nil)
        #expect(NameAlerts.match(in: "Ask José about it", names: ["Jose"])?.name == "Jose")
        #expect(NameAlerts.match(in: "Mr. Inniss, please", names: ["Cole", "Mr. Inniss"])?.name == "Mr. Inniss")
    }

    @Test func parsesCommaSeparatedNamesWithoutDuplicates() {
        #expect(NameAlerts.parse(" Cole, Mr. Inniss ,cole,, ") == ["Cole", "Mr. Inniss"])
    }
}

struct BulletParsingTests {
    @Test func stripsDoubledAndNumberedMarkers() {
        let text = "Here you go:\n- - The light reactions happen in the chloroplast.\n• Water is split.\n2) ATP is made.\n-\n"
        #expect(MissedSummary.bulletLines(text) == ["The light reactions happen in the chloroplast.", "Water is split.", "ATP is made."])
    }
}
