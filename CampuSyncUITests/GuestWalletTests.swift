import XCTest

@MainActor
final class GuestWalletTests: XCTestCase {
    func testMemberPassIsAvailableBeforeRSVPAndStaysTheSameAtAnEvent() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        let app = XCUIApplication()
        #if DEBUG
        app.launchArguments = ["-CampuSyncFreshDemo"]
        #endif
        app.launch()

        let next = app.buttons["intro-next"]
        if next.waitForExistence(timeout: 5) {
            next.tap()
            XCTAssertTrue(app.staticTexts["intro-page-1"].waitForExistence(timeout: 5))
            next.tap()
            app.buttons["intro-finish"].tap()
        }
        let explore = app.buttons["explore-demo"]
        if explore.waitForExistence(timeout: 5) {
            for _ in 0..<4 where !explore.isHittable { app.swipeUp() }
            explore.tap()
        }
        app.tabBars.buttons["Profile"].tap()
        app.buttons["show-member-pass"].tap()
        let code = app.staticTexts["member-pass-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Sample member pass"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let beforeRSVP = code.label
        XCTAssertFalse(beforeRSVP.isEmpty)
        XCTAssertTrue(app.staticTexts["wallet-status"].exists)
        app.buttons["Done"].tap()
        app.tabBars.buttons["Events"].tap()
        app.buttons["event-a1000000-0000-4000-8000-000000000001"].tap()
        app.buttons["RSVP"].tap()
        app.buttons["Show member pass"].tap()
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertEqual(code.label, beforeRSVP)
    }
}
