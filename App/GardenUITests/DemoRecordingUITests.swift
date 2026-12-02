import XCTest
import ObjectiveC

/// Feature walkthroughs for screen recordings, run against the mock library in CaptionNotesUI/MockData.
/// Each test is one clip: `Scripts/record-demos.sh` records the simulator while it runs.
/// The pauses are for the viewer, not for the app.
final class DemoRecordingUITests: XCTestCase {
    private var app: XCUIApplication!

    /// CaptionNotesUI/MockData/garden-mock-library.json, found from this file's location.
    private static let mockPath = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("MockData/garden-mock-library.json").path

    override func setUp() {
        continueAfterFailure = true
        Self.skipIdleWaits()
    }

    /// Live captions and timers keep the app animating, so XCUITest's "wait for app to idle" stalls for a minute
    /// before every step. For these recordings, skip that wait (the pauses below give the UI time to settle).
    private static let skipIdleWaits: () -> Void = {
        guard let cls = NSClassFromString("XCUIApplicationProcess") else { return {} }
        let noop1: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
        let noop2: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in }
        for (name, block) in [("waitForQuiescenceIncludingAnimationsIdle:", noop1 as Any),
                              ("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:", noop2 as Any)] {
            if let m = class_getInstanceMethod(cls, NSSelectorFromString(name)) {
                method_setImplementation(m, imp_implementationWithBlock(block))
            }
        }
        return {}
    }()

    private func launch(_ args: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-CNMockData", Self.mockPath] + args
        app.launch()
        // The recording script trims everything before this moment (the test runner starting up).
        try? String(Date().timeIntervalSince1970).write(toFile: "/tmp/cn-demo-marker", atomically: true, encoding: .utf8)
        pause(2)
    }

    private func pause(_ s: TimeInterval) { Thread.sleep(forTimeInterval: s) }

    /// Taps the first element whose label starts with `prefix` (buttons, then any element).
    @discardableResult
    private func tap(_ prefix: String, wait: TimeInterval = 5, then delay: TimeInterval = 1.6) -> Bool {
        let predicate = NSPredicate(format: "label BEGINSWITH %@", prefix)
        let button = app.buttons.matching(predicate).firstMatch
        let element = button.waitForExistence(timeout: wait) ? button
            : app.descendants(matching: .any).matching(predicate).firstMatch
        guard element.waitForExistence(timeout: 1), element.isHittable else { return false }
        element.tap()
        pause(delay)
        return true
    }

    /// The software keyboard covers half the live screen on video: tap its hide key.
    private func hideKeyboard() {
        let key = app.keyboards.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'keyboard' OR label CONTAINS[c] 'dismiss'")).firstMatch
        if key.exists { key.tap(); pause(0.8) }
    }

    private func slowType(_ text: String, into element: XCUIElement) {
        // A few characters at a time: reads as typing on video without one automation round trip per key.
        var rest = Substring(text)
        while !rest.isEmpty {
            element.typeText(String(rest.prefix(3)))
            rest = rest.dropFirst(3)
            Thread.sleep(forTimeInterval: 0.04)
        }
    }

    // MARK: Clips

    /// Library, smart views, colored nested tags, a note.
    func test01_LibraryTour() {
        launch(["-CNStartIn", "all"])
        app.swipeUp(); pause(1.2); app.swipeDown(); pause(1)
        tap("Today")
        tap("To-dos")
        tap("Live sessions")
        tap("exam")
        tap("thesis")
        tap("Untagged", then: 2.5)
        tap("Notes")
        tap("Chloroplast vs. mitochondria", then: 3)
        app.swipeUp(); pause(2)
    }

    /// Live Sessions: start captions from the sheet, mark moments, clip captions into notes, type notes, stop and save.
    func test02_LiveSessionStart() {
        launch(["-CNStartIn", "live", "-CNMockCaptions"])
        pause(1)
        tap("Start a recording session", then: 1.5)
        let name = app.textFields.firstMatch
        if name.waitForExistence(timeout: 3) {
            // Replace the suggested name: tapping the focused field shows its edit menu (Select All).
            // (Reading the field's value stalls XCUITest here, and ⌘A needs a hardware keyboard.)
            name.tap(); pause(0.8)
            let selectAll = app.menuItems["Select All"].exists ? app.menuItems["Select All"] : app.buttons["Select All"]
            if selectAll.waitForExistence(timeout: 2) { selectAll.tap(); pause(0.4) }
            slowType("Lecture 11: Photosynthesis", into: name)
            pause(0.6)
            let tags = app.textFields.element(boundBy: 1)
            if tags.exists { tags.tap(); slowType("#class/bio #exam", into: tags) }
            pause(1)
        }
        tap("Start captions", then: 6)

        // Quick marks while the lecturer is talking.
        tap("Mark as", then: 4)
        // Double-tap a finished caption to quote it into the notes.
        let caption = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "splits water")).firstMatch
        if caption.waitForExistence(timeout: 12) { caption.doubleTap(); pause(2.5) }

        // Type in the notes pane alongside the captions.
        let notes = app.textViews.matching(NSPredicate(format: "label == %@", "Note text")).firstMatch
        let editor = notes.exists ? notes : app.textViews.element(boundBy: app.textViews.count - 1)
        if editor.exists {
            editor.tap(); pause(0.5)
            editor.typeText(XCUIKeyboardKey.end.rawValue)
            slowType("\nWater is split at photosystem II → O₂", into: editor)
            pause(1.2)
            hideKeyboard()
        }
        pause(3)
        let examCaption = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "on the exam")).firstMatch
        if examCaption.waitForExistence(timeout: 15) {
            pause(1)
            let marks = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mark as")).allElementsBoundByIndex
            if marks.count > 1 { marks[1].tap() } else { marks.first?.tap() }
            pause(2)
        }
        examCaption.tap(); pause(2.5) // select a line: highlight / tag / comment tools
        tap("Marks", then: 3)
        pause(6)
        tap("Stop", then: 4)
        tap("Open session note", then: 4)
        app.swipeUp(); pause(2.5)
    }

    /// Live Sessions: captions streaming with caption size and pause/resume.
    func test03_LiveSessionCaptions() {
        launch(["-CNMockLive"])
        pause(10)
        if tap("Caption size", then: 1.2) { tap("Extra large", then: 5) }
        tap("Pause", then: 2.5)
        tap("Resume", then: 8)
        if tap("Caption size", then: 1.2) { tap("Medium", then: 3) }
    }

    /// Live Sessions: a saved session's note with its transcript, then Review & Annotate.
    func test04_SessionNoteAndReview() {
        launch(["-CNOpenNote", "Lecture 10: Cellular respiration"])
        pause(1.5)
        app.swipeUp(); pause(2.5)
        tap("Review & Annotate", then: 3)
        for label in ["Anaerobic", "~32 ATP", "Why a range"] {
            let mark = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
            if mark.waitForExistence(timeout: 3), mark.isHittable { mark.tap(); pause(2.2) }
        }
        tap("Show Exam", then: 2.5)
        tap("Show Exam", then: 1.5)
    }

    /// Live Sessions: review screen straight away, search the transcript.
    func test05_SessionReviewSearch() {
        launch(["-CNReviewSession", "Lecture 10: Cellular respiration"])
        pause(2)
        let find = app.searchFields.firstMatch.exists ? app.searchFields.firstMatch : app.textFields.firstMatch
        if find.waitForExistence(timeout: 3) {
            find.tap(); slowType("ATP", into: find); pause(1)
            hideKeyboard(); pause(1)
            tap("Next match", then: 1.8); tap("Next match", then: 1.8); tap("Next match", then: 1.8)
        }
        pause(2)
    }

    /// Knowledge garden: tags grow as plants; synthesis makes them flower.
    func test06_KnowledgeGarden() {
        launch(["-CNStartIn", "garden"])
        pause(3)
        // Each plant is a tag; tapping one shows its passages and synthesis below.
        for tag in ["#exam", "#thesis", "#class/bio/energy", "#question"] {
            let plant = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", tag + ",")).firstMatch
            if plant.waitForExistence(timeout: 2) { plant.tap(); pause(2.8) }
        }
        app.swipeUp(); pause(2.5)
    }

    /// PDF reader with highlights next to its note.
    func test07_PDFReader() {
        launch(["-CNOpenNote", "Cell Biology, Ch. 9", "-CNOpenPDF"])
        pause(2.5)
        // Annotations in the sidebar jump to their place in the PDF.
        for text in ["pumping protons", "Check the 2019", "It does not need"] {
            let item = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            if item.waitForExistence(timeout: 2), item.isHittable { item.tap(); pause(2.5) }
        }
        app.swipeUp(); pause(2)
    }

    /// Search across notes and transcripts.
    func test08_Search() {
        launch(["-CNStartIn", "all"])
        tap("Search", then: 1)
        let field = app.searchFields.firstMatch.exists ? app.searchFields.firstMatch : app.textFields.firstMatch
        if field.waitForExistence(timeout: 3) { slowType("ATP", into: field) }
        pause(1.2)
        hideKeyboard()
        pause(1.5)
        tap("Lecture 10", then: 3)
    }
}
