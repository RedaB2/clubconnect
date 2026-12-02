import XCTest

@MainActor
final class GuestWalletTests: XCTestCase {
    func testGuestCanOpenTheSignedSamplePassInAppleWallet() throws {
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
        let coffee = app.buttons["event-a1000000-0000-4000-8000-000000000001"]
        XCTAssertTrue(coffee.waitForExistence(timeout: 8))
        coffee.tap()
        if app.buttons["RSVP"].exists {
            app.buttons["RSVP"].tap()
        } else {
            app.buttons["View ticket"].tap()
        }
        let code = app.staticTexts["event-ticket-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertEqual(code.label, "D260C077")
        let openPass = app.buttons["add-ticket-to-wallet"]
        XCTAssertTrue(openPass.waitForExistence(timeout: 5))
        openPass.tap()
        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 10), app.debugDescription)
        let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        capture.name = "Guest sample pass in Apple Wallet"
        capture.lifetime = .keepAlways
        add(capture)
        app.buttons["Cancel"].tap()
    }
}
