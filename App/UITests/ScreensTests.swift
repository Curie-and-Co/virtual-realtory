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

        app.staticTexts["Living room"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Leave the door closed"].waitForExistence(timeout: 5))
        keep("3-room")
        app.buttons["Done"].tap()

        app.buttons["Send scan"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 20), "The packed scan can be shared")
        keep("4-send")
    }

    func testANewHomeStartsWithItsRoomList() {
        let app = XCUIApplication()
        app.launchArguments = ["-sample"]
        app.launch()
        app.buttons["New home"].firstMatch.tap()
        let name = app.textFields["12 Oak Street"]
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        name.tap()
        name.typeText("7 Mill Lane")
        keep("5-new-home")
        app.buttons["Create"].tap()
        XCTAssertTrue(app.buttons["Scan living room"].waitForExistence(timeout: 10), "It points at the first room to scan")
        XCTAssertFalse(app.buttons["Send scan"].exists, "Nothing can be sent until every room is accounted for")
        keep("6-rooms-to-scan")

        // The simulator has no camera, so this only opens the scanner and comes back.
        app.buttons["Scan living room"].tap()
        XCTAssertTrue(app.staticTexts["Scanning needs a newer phone"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Scan living room"].waitForExistence(timeout: 5))
    }
}
