import XCTest

@MainActor
final class PeopleRecommendationTests: XCTestCase {
    private func openSample() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo"]
        app.launch()
        XCTAssertTrue(app.buttons["explore-demo"].waitForExistence(timeout: 12))
        app.buttons["explore-demo"].tap()
        return app
    }

    private func capture(_ title: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = title
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testRecommendationOpensSharedProfile() {
        let app = openSample()
        app.descendants(matching: .any)["People"].firstMatch.tap()
        let card = app.buttons["recommendation-demo-omar"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(card.label.contains("Film"), card.label)
        XCTAssertFalse(app.buttons["recommendation-demo-organizer"].exists)
        capture("Matches in MENASA")
        card.tap()
        XCTAssertTrue(app.staticTexts["Omar Benali"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["In common"].firstMatch.waitForExistence(timeout: 5))
        capture("Shared profile")
        let community = app.descendants(matching: .any)["profile-community-menasa"].firstMatch
        if !community.exists { app.staticTexts["In common"].firstMatch.swipeUp() }
        XCTAssertTrue(community.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["profile-community-campus-cinema"].firstMatch.exists)
    }

    func testInterestsChangeMatchesAndPersist() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let app = openSample()
        app.tabBars.buttons["Profile"].tap()
        app.buttons["Edit profile"].tap()
        app.buttons["edit-interests"].tap()
        let film = app.buttons["interest-Film"]
        XCTAssertTrue(film.waitForExistence(timeout: 5))
        XCTAssertTrue(film.isSelected)
        capture("Structured interests")
        film.tap()
        XCTAssertFalse(film.isSelected)
        for topic in ["Music", "Photography", "Writing", "Dance"] {
            app.buttons["interest-" + topic].tap()
        }
        XCTAssertFalse(app.buttons["interest-Art"].isEnabled)
        app.buttons["interest-Photography"].tap()
        XCTAssertTrue(app.buttons["interest-Art"].isEnabled)
        app.buttons["Done"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Noor Haddad"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = []
        app.launch()
        app.tabBars.buttons["People"].tap()
        let card = app.buttons["recommendation-demo-yasmin"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("Music"), card.label)
        XCTAssertFalse(app.buttons["recommendation-demo-omar"].exists)
        app.buttons["For you"].tap()
        XCTAssertTrue(app.buttons["member-demo-yasmin"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["member-demo-omar"].exists)
        XCTAssertFalse(app.buttons["member-demo-organizer"].exists)
    }
}
