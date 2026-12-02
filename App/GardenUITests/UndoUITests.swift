import XCTest

/// Drives the real app on an iPad simulator: type in a note, then ⌘Z / ⇧⌘Z and the Undo / Redo buttons.
final class UndoUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()   // opens on a new, empty note
    }

    private var body: XCUIElement { app.textViews["Note text"] }
    private var text: String { body.value as? String ?? "" }

    private func type(_ s: String) {
        body.typeText(s)
        // A pause longer than the typing group, so the next typing is a separate undo step.
        Thread.sleep(forTimeInterval: 1.5)
    }

    func testCommandZUndoesAndShiftCommandZRedoes() {
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        body.tap()
        type("Cells")
        type(" divide")
        XCTAssertEqual(text, "Cells divide")

        body.typeKey("z", modifierFlags: .command)
        XCTAssertEqual(text, "Cells", "⌘Z with the cursor in the text")

        body.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertEqual(text, "Cells divide", "⇧⌘Z with the cursor in the text")
    }

    func testCommandZWithTheCursorInTheTitle() {
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        body.tap()
        type("Cells")
        let title = app.textViews["Title"]
        title.tap()
        type(into: title, "Bio")
        // On the simulator a ⌘Z sent within ~2s of typing in the title is sometimes never delivered to the app
        // (traced: no app code runs at all), so wait a little longer here.
        Thread.sleep(forTimeInterval: 1)
        title.typeKey("z", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(title.value as? String, "", "first ⌘Z undoes the title.")
        XCTAssertEqual(text, "Cells")
        app.typeKey("z", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(text, "", "second ⌘Z undoes the text typed before")
        app.typeKey("z", modifierFlags: [.command, .shift])
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(text, "Cells", "⇧⌘Z redoes")
    }

    private func type(into element: XCUIElement, _ s: String) {
        element.typeText(s)
        Thread.sleep(forTimeInterval: 1.5)
    }

    func testUndoAndRedoButtons() {
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        body.tap()
        type("Cells")
        type(" divide")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertEqual(text, "Cells")
        app.buttons["Redo"].firstMatch.tap()
        XCTAssertEqual(text, "Cells divide")
    }
}
