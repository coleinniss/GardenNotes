import XCTest
@testable import CaptionNotesUI

final class TokenTests: XCTestCase {
    func testTypeRampMatchesFigma() {
        XCTAssertEqual(CNTextStyle.body.size, 17)
        XCTAssertEqual(CNTextStyle.body.lineHeight / CNTextStyle.body.size, 26.0 / 17.0, accuracy: 0.001) // ≈1.5em
        XCTAssertEqual(CNTextStyle.captionLive.size, 20)
        XCTAssertEqual(CNTextStyle.allCases.count, 13)
    }

    func testReaderDefaultsMatchSpec() {
        let r = ReaderSettings()
        XCTAssertEqual(r.fontSize, 17); XCTAssertEqual(r.lineHeight, 1.5); XCTAssertEqual(r.lineWidth, 48)
        XCTAssertEqual(r.maxLineWidthPoints, 816)
    }

    func testHighlightTagMapping() {
        XCTAssertEqual(HighlightColor.peach.defaultTag, "#exam")
        XCTAssertEqual(HighlightColor.yellow.defaultTag, "#question")
        XCTAssertEqual(HighlightColor.allCases.count, 6)
    }

    func testReminderStatus() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(status(ReminderModel(title: "a", due: nil, sourceTitle: "n"), now), "none")
        XCTAssertEqual(status(ReminderModel(title: "a", due: now.addingTimeInterval(-60), sourceTitle: "n"), now), "overdue")
        XCTAssertEqual(status(ReminderModel(title: "a", due: now.addingTimeInterval(30 * 60), sourceTitle: "n"), now), "dueSoon")
        XCTAssertEqual(status(ReminderModel(title: "a", due: now.addingTimeInterval(3 * 3600), sourceTitle: "n"), now), "scheduled")
        XCTAssertEqual(status(ReminderModel(title: "a", isDone: true, due: now.addingTimeInterval(-60), sourceTitle: "n"), now), "done")
    }

    private func status(_ m: ReminderModel, _ now: Date) -> String {
        switch m.status(now: now) { case .none: "none"; case .scheduled: "scheduled"; case .dueSoon: "dueSoon"; case .overdue: "overdue"; case .done: "done" }
    }
}
