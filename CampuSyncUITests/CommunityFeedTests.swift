import XCTest

@MainActor
final class CommunityFeedTests: XCTestCase {
    private let coffee = "a1000000-0000-4000-8000-000000000001"

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
    }

    private func sample(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extraArguments
        app.launch()
        let explore = app.buttons["explore-demo"]
        XCTAssertTrue(explore.waitForExistence(timeout: 12))
        for _ in 0..<4 where !explore.isHittable { app.swipeUp() }
        explore.tap()
        XCTAssertTrue(app.buttons["my-events"].waitForExistence(timeout: 6))
        return app
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    func testHomeLogoFitsBetweenClubAndActions() {
        let app = sample(extraArguments: ["-CampuSyncDarkAppearance"])
        let bar = app.navigationBars.firstMatch
        let logo = bar.staticTexts["home-logo"]
        XCTAssertTrue(logo.waitForExistence(timeout: 5), bar.debugDescription)
        XCTAssertEqual(logo.label, "Home")
        XCTAssertEqual(logo.frame.midX, bar.frame.midX, accuracy: 1)
        XCTAssertGreaterThan(logo.frame.width, logo.frame.height)
        XCTAssertTrue(bar.frame.contains(logo.frame))
        for control in [app.buttons["Switch club, MENASA"], app.buttons["home-member-pass"], app.buttons["create-post"]] {
            XCTAssertTrue(control.isHittable)
            XCTAssertFalse(logo.frame.intersects(control.frame))
        }
        capture("Home with launch logo in dark mode")
        app.buttons["community-about"].tap()
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 5))
        XCTAssertFalse(logo.exists)
    }

    func testHomeAndVotingAtLargestTextSize() throws {
        let app = sample(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        capture("Home at largest text size")
        try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .textClipped])
        let option = app.buttons["poll-23ab0000-0000-4000-8000-000000000001-option-0"]
        for _ in 0..<3 where !option.isHittable { app.swipeUp() }
        option.tap()
        XCTAssertTrue(option.wait(for: \.isSelected, toEqual: true, timeout: 5))
        capture("Poll at largest text size")
    }

    func testFeedRSVPMovesToUpcomingAndPastShowsAttendance() {
        let app = sample()
        capture("Community updates")
        app.buttons["home-member-pass"].tap()
        let code = app.staticTexts["member-pass-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        let original = code.label
        XCTAssertFalse(original.isEmpty)
        app.buttons["Done"].tap()

        let rsvp = app.buttons["feed-rsvp-" + coffee]
        if !rsvp.isHittable || rsvp.frame.maxY >= app.tabBars.firstMatch.frame.minY {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(rsvp.isHittable)
        capture("Upcoming event in feed")
        rsvp.tap()
        XCTAssertTrue(app.buttons["Show member pass"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        let calendar = app.buttons["my-events"]
        if !calendar.isHittable { app.swipeDown() }
        calendar.tap()
        XCTAssertTrue(app.staticTexts["You’re going"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["event-" + coffee].label.contains("Going"))
        capture("Upcoming RSVPs")
        app.buttons["events-member-pass"].tap()
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertEqual(original, code.label)
        app.buttons["Done"].tap()
        app.buttons["Past"].tap()
        XCTAssertFalse(app.buttons["event-" + coffee].exists)
        let past = app.buttons["event-a1000000-0000-4000-8000-000000000004"]
        XCTAssertTrue(past.waitForExistence(timeout: 5))
        XCTAssertTrue(past.label.contains("Attended"))
        capture("Past attendance")
    }

    func testPostAnnouncementAndReadFromFeed() {
        let app = sample()
        app.buttons["create-post"].tap()
        app.buttons["New announcement"].tap()
        app.buttons["Post"].tap()
        XCTAssertTrue(app.staticTexts["account-reply"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["account-reply"].label, "Add a title first.")
        let title = "Study group"
        let field = app.textFields["Title"]
        field.tap()
        field.typeText(title)
        let message = app.descendants(matching: .any)["Message"].firstMatch
        message.tap()
        message.typeText("Meet in the library.")
        app.tapAfterTyping(app.buttons["Post"])
        let post = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(post.waitForExistence(timeout: 5))
        capture("New post")
        post.tap()
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Meet in the library."].exists)
        XCTAssertTrue(app.navigationBars["Board update"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(post.waitForExistence(timeout: 5))
    }

    func testSwitchClubFromAboutClearsFeedAndHidesPostingForMembers() {
        let app = sample()
        app.buttons["community-about"].tap()
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 5))
        capture("Community overview")
        app.swipeUp()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Respect different'")).firstMatch.exists)
        capture("Board and rules")
        app.tabBars.buttons["Clubs"].tap()
        let discover = app.buttons["discover-club-campus-cinema"]
        if !discover.isHittable { app.swipeUp() }
        discover.tap()
        app.buttons["Join Campus Cinema"].tap()
        XCTAssertTrue(app.navigationBars["Campus Cinema"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(app.staticTexts["No updates yet"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["create-post"].exists)
        XCTAssertFalse(app.buttons["feed-rsvp-" + coffee].exists)
        capture("Empty member feed")
        app.buttons["community-about"].tap()
        let board = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Omar Benali'")).firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 5))
        if !board.isHittable { app.swipeUp() }
        board.tap()
        XCTAssertTrue(app.navigationBars["Member profile"].waitForExistence(timeout: 5))
        let message = app.buttons["Message"]
        for _ in 0..<4 where !message.isHittable { app.swipeUp() }
        message.tap()
        XCTAssertTrue(app.descendants(matching: .any)["Message to Omar Benali"].firstMatch.waitForExistence(timeout: 5))
    }
}
