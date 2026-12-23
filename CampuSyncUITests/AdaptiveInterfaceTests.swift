import XCTest

@MainActor
final class AdaptiveInterfaceTests: XCTestCase {
    func testIPadEventAndDirectoryDetails() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo"]
        app.launch()
        XCTAssertTrue(app.buttons["explore-demo"].waitForExistence(timeout: 10))
        record("Welcome on iPad")
        app.buttons["explore-demo"].tap()
        let coffee = app.buttons["event-a1000000-0000-4000-8000-000000000001"]
        XCTAssertTrue(coffee.waitForExistence(timeout: 10), app.debugDescription)
        coffee.tap()
        XCTAssertTrue(app.buttons["RSVP"].waitForExistence(timeout: 5), app.debugDescription)
        record("Event details on iPad")
        // The adaptive tab bar presents People as a sidebar cell in landscape.
        let people = app.descendants(matching: .any)["People"].firstMatch
        XCTAssertTrue(people.waitForExistence(timeout: 5), app.debugDescription)
        people.tap()
        // In a narrow split view the alumni rows aren't loaded until scrolled into view.
        let alumni = app.buttons["Alumni"].firstMatch
        XCTAssertTrue(alumni.waitForExistence(timeout: 5), app.debugDescription)
        alumni.tap()
        let member = app.descendants(matching: .any)["member-demo-yasmin"].firstMatch
        XCTAssertTrue(member.waitForExistence(timeout: 5), app.debugDescription)
        member.tap()
        let bio = app.staticTexts["Happy to talk about the first year after graduation."]
        XCTAssertTrue(bio.waitForExistence(timeout: 5))
        record("Directory on iPad")
        let experience = app.staticTexts["Software engineer"]
        if !experience.exists { bio.swipeUp() }
        XCTAssertTrue(experience.waitForExistence(timeout: 5))
    }

    func testSharedEventRestoresSessionOnColdLaunch() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo"]
        app.launch()
        app.buttons["explore-demo"].tap()
        app.descendants(matching: .any)["People"].firstMatch.tap()
        let url = try XCTUnwrap(URL(string: "campusync://event/a1000000-0000-4000-8000-000000000002?sample=1"))
        app.terminate()
        app.launchArguments = []
        app.open(url)
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["After graduation"].firstMatch.exists)
        XCTAssertTrue(app.buttons["RSVP"].exists)
        app.buttons["Close"].tap()
    }

    private func record(_ title: String) {
        let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        capture.name = title
        capture.lifetime = .keepAlways
        add(capture)
    }
}
