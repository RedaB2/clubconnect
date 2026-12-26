import XCTest

@MainActor
final class CampusClubsTests: XCTestCase {
    func testManagingTwoClubsAndSwitchingToMemberView() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo"]
        app.launch()
        app.buttons["explore-demo"].tap()
        app.tabBars.buttons["Clubs"].tap()
        app.buttons["select-club-menasa"].tap()
        let memberMode = app.switches["member-view-toggle"].firstMatch
        for _ in 0..<3 where !memberMode.isHittable { app.swipeUp() }
        XCTAssertTrue(memberMode.waitForExistence(timeout: 5))
        tapRoleSwitch(memberMode, in: app)
        XCTAssertEqual(memberMode.value as? String, "1")
        app.tabBars.buttons["Home"].tap()
        XCTAssertFalse(app.buttons["create-post"].exists)
        app.tabBars.buttons["Clubs"].tap()
        tapRoleSwitch(memberMode, in: app)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Create a club"].tap()
        app.textFields["Club name"].tap()
        app.textFields["Club name"].typeText("Campus Robotics")
        app.tapAfterTyping(app.buttons["Create club"])
        XCTAssertTrue(app.navigationBars["Campus Robotics"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(app.buttons["create-post"].exists)
        XCTAssertFalse(app.buttons["event-a1000000-0000-4000-8000-000000000001"].exists)
        app.buttons["Switch club, Campus Robotics"].tap()
        app.buttons["MENASA"].tap()
        XCTAssertTrue(app.buttons["event-a1000000-0000-4000-8000-000000000001"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["create-post"].exists)
    }

    func testAdmissionsSettingPersists() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo"]
        app.launch()
        app.buttons["explore-demo"].tap()
        app.tabBars.buttons["Clubs"].tap()
        app.buttons["select-club-menasa"].tap()
        app.buttons["Edit club"].tap()
        let admissions = app.switches["club-admissions"].firstMatch
        XCTAssertTrue(admissions.waitForExistence(timeout: 5))
        XCTAssertEqual(admissions.value as? String, "1")
        app.scroll(to: admissions, above: app.buttons["Save"])
        admissions.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.buttons["Save"].tap()
        app.buttons["Edit club"].tap()
        XCTAssertTrue(admissions.waitForExistence(timeout: 5))
        XCTAssertEqual(admissions.value as? String, "0")
        app.scroll(to: admissions, above: app.buttons["Save"])
        admissions.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.buttons["Save"].tap()
        app.buttons["Edit club"].tap()
        XCTAssertEqual(admissions.value as? String, "1")
    }

    private func tapRoleSwitch(_ control: XCUIElement, in app: XCUIApplication) {
        // A tall agenda can place the switch underneath the floating tab bar.
        let visibleBottom = app.tabBars.firstMatch.frame.minY
        if control.frame.maxY >= visibleBottom { app.swipeUp() }
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    }
}
