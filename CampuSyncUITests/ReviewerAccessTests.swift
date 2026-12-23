import XCTest

@MainActor
final class ReviewerAccessTests: XCTestCase {
    func testGuestCanPublishEventRSVPAndMessageWithoutSigningIn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let next = app.buttons["intro-next"]
        if next.waitForExistence(timeout: 6) {
            next.tap()
            XCTAssertTrue(app.staticTexts["intro-page-1"].waitForExistence(timeout: 5))
            next.tap()
            app.buttons["intro-finish"].tap()
        } else if app.tabBars.buttons["Profile"].exists {
            leaveGuestCommunity(in: app)
        }

        let explore = app.buttons["explore-demo"]
        XCTAssertTrue(explore.waitForExistence(timeout: 8))
        XCTAssertEqual(explore.label, "Explore the sample community")
        reveal(explore, in: app)
        explore.tap()

        app.buttons["create-post"].tap()
        let create = app.buttons["Create event"]
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        create.tap()
        let title = "Review meetup " + String(UUID().uuidString.prefix(8))
        app.textFields["Event title"].tap()
        app.textFields["Event title"].typeText(title)
        app.textFields["Location"].tap()
        app.textFields["Location"].typeText("Student Union")
        app.buttons["Publish"].tap()
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
        app.buttons["RSVP"].tap()
        XCTAssertTrue(app.buttons["Show member pass"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        app.tabBars.buttons["Messages"].tap()
        let conversation = app.descendants(matching: .any)["conversation-menasa-demo-yasmin"].firstMatch
        XCTAssertTrue(conversation.waitForExistence(timeout: 8))
        conversation.tap()
        let composer = app.descendants(matching: .any)["Message to Yasmin Mansour"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        let message = "See you at " + title
        composer.tap()
        composer.typeText(message)
        app.buttons["Send message"].tap()
        let sent = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "You, " + message + ",")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Profile"].waitForExistence(timeout: 8))
        leaveGuestCommunity(in: app)
        XCTAssertTrue(explore.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["returning-sign-in"].exists)
    }

    private func leaveGuestCommunity(in app: XCUIApplication) {
        app.tabBars.buttons["Profile"].tap()
        let leave = app.buttons["Leave sample community"]
        reveal(leave, in: app)
        leave.tap()
    }

    private func reveal(_ button: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !button.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(button.isHittable)
    }
}
