import XCTest

/// Taps note links outside plain text (tagged parts, table cells) and a shortened tag.
final class LinkUITests: XCTestCase {
    private let tag = "#edu/introductoryseminar00101/survey"

    private func launch(_ arguments: [String]) throws -> XCUIApplication {
        let json = """
        {"tagColors":{},"notes":[
        {"title":"Linker","body":"[[Other]] is the link \(tag)\\n\\n| A | B |\\n| --- | --- |\\n| [[Other]] | x |\\n"},
        {"title":"Other","body":"Hi"}]}
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("links.json")
        try Data(json.utf8).write(to: url)
        let app = XCUIApplication()
        app.launchArguments = ["-CNMockData", url.path] + arguments
        app.launch()
        return app
    }

    private func opened(_ app: XCUIApplication) -> Bool {
        app.staticTexts["Linked from 1 note"].waitForExistence(timeout: 4) || app.buttons["Linked from 1 note"].exists
    }

    func testTaggedPartLinkOpensItsNote() throws {
        let app = try launch(["-CNStartIn", tag, "-tag.showsTaggedParts", "YES"])
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Other is the link'")).firstMatch
        let link = app.links["Other"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8) || link.exists, app.debugDescription)
        func press() {
            if link.exists { link.tap() }
            else { card.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 30, dy: 0)).tap() }
        }
        press()
        XCTAssertTrue(opened(app), app.debugDescription)
    }

    func testTableLinkOpensItsNote() throws {
        let app = try launch(["-CNOpenNote", "Linker"])
        let body = app.textViews["Note text"]
        XCTAssertTrue(body.waitForExistence(timeout: 8))
        // The link in the table's second row (iPad Air 11-inch, portrait).
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 341, dy: 323)).tap()
        XCTAssertTrue(opened(app), "The table link should open its note")
    }

    func testTappingAShortTagShowsAllOfIt() throws {
        let app = try launch(["-CNOpenNote", "Linker"])
        let body = app.textViews["Note text"]
        XCTAssertTrue(body.waitForExistence(timeout: 8))
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 500, dy: 217)).tap()
        Thread.sleep(forTimeInterval: 1.5)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "tag"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertTrue((body.value as? String ?? "").contains(tag), "The note keeps the whole tag")
    }
}
