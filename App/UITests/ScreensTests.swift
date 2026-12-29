import XCTest

final class ScreensTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    func testLookingAtAScannedHome() {
        let app = XCUIApplication()
        app.launchArguments = ["-sample"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Garden flat"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Ready to send"].exists)
        keep("1-homes")
        app.staticTexts["Garden flat"].tap()
        XCTAssertTrue(app.buttons["Send scan"].waitForExistence(timeout: 5))
        keep("2-home")

        // The middle of the plan's lower left corner is the living room.
        app.otherElements["Floor plan"].coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)).tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "Rooms on the plan can be tapped")
        XCTAssertEqual(name.value as? String, "Living room")
        app.buttons["Room type, Living room"].tap()
        app.buttons["Office"].tap()
        XCTAssertTrue(app.navigationBars["Office"].waitForExistence(timeout: 5), "The name follows the type")
        XCTAssertEqual(name.value as? String, "Office")
        keep("3-room")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Office"].waitForExistence(timeout: 5))

        app.buttons["Send scan"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 20), "The packed scan can be shared")
        keep("4-send")
    }

    func testDoorsToNowhereAreAskedAbout() {
        let app = XCUIApplication()
        app.launchArguments = ["-sample", "-open-doors"]
        app.launch()
        XCTAssertTrue(app.staticTexts["6 rooms scanned"].waitForExistence(timeout: 20))
        app.staticTexts["Garden flat"].tap()
        XCTAssertTrue(app.buttons["Scan the next room"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Send scan"].exists, "Nothing can be sent until every door is accounted for")
        app.buttons["That was every room"].tap()
        for title in ["3 doors to check", "2 doors to check", "Last door"] {
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            if title.hasPrefix("3") { keep("5-doors") }
            app.buttons["Leave it closed"].tap()
        }
        XCTAssertTrue(app.buttons["Send scan"].waitForExistence(timeout: 5))
    }

    func testANewHomeGoesStraightToScanning() {
        let app = XCUIApplication()
        app.launchArguments = ["-sample"]
        app.launch()
        app.buttons["New home"].firstMatch.tap()
        let name = app.textFields["12 Oak Street"]
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        name.tap()
        name.typeText("7 Mill Lane")
        keep("6-new-home")
        app.buttons["Start scanning"].tap()
        // The simulator has no camera, so this only opens the scanner and comes back.
        XCTAssertTrue(app.staticTexts["Scanning needs a newer phone"].waitForExistence(timeout: 10))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Scan the first room"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Send scan"].exists)
        keep("7-first-room")
    }
}
