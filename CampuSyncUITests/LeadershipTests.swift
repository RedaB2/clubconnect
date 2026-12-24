import XCTest

@MainActor
final class LeadershipTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
    }

    func testEBoardCanAnnounceWithoutManagingClub() {
        let app = sample(["-CampuSyncEBoardMember"])
        app.buttons["create-post"].tap()
        XCTAssertTrue(app.buttons["New poll"].exists)
        XCTAssertFalse(app.buttons["Create event"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.6)).tap()
        app.tabBars.buttons["Clubs"].tap()
        app.buttons["select-club-menasa"].tap()
        XCTAssertFalse(app.buttons["Edit club"].exists)
        app.buttons["club-announcements"].tap()
        app.buttons["compose-announcement"].tap()
        app.textFields["Title"].tap()
        app.textFields["Title"].typeText("Board update")
        let message = app.descendants(matching: .any)["Message"].firstMatch
        message.tap()
        message.typeText("Meet us on Friday.")
        app.buttons["Post"].tap()
        XCTAssertTrue(app.staticTexts["Board update"].waitForExistence(timeout: 5))
    }

    func testEBoardAppointmentAppearsOnMemberProfileAndCanBeRemoved() {
        let app = sample()
        openLeadership(app)
        select("Lina Khoury", from: "Add e-board member", in: app)
        XCTAssertTrue(app.buttons["Remove e-board member Lina Khoury"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.tabBars.buttons["People"].tap()
        let lina = app.buttons["member-demo-lina"]
        XCTAssertTrue(lina.waitForExistence(timeout: 5))
        XCTAssertTrue(lina.label.contains("E-board"))
        lina.tap()
        XCTAssertTrue(app.staticTexts["E-board · MENASA"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Clubs"].tap()
        app.buttons["Club leadership"].tap()
        app.buttons["Remove e-board member Lina Khoury"].tap()
        XCTAssertTrue(app.staticTexts["No e-board members yet"].waitForExistence(timeout: 5))
    }

    func testOwnerAddsTwoAdminsAndReplacesPendingSuccessor() {
        let app = sample()
        openLeadership(app)
        select("Omar Benali", from: "Add admin", in: app)
        select("Lina Khoury", from: "Add admin", in: app)
        XCTAssertFalse(app.buttons["Add admin"].exists)
        XCTAssertTrue(app.buttons["Remove admin Omar Benali"].exists)
        app.buttons["Remove admin Lina Khoury"].tap()
        XCTAssertTrue(app.buttons["Add admin"].exists)
        app.buttons["Choose successor"].tap()
        XCTAssertFalse(app.buttons["Yasmin Mansour"].exists)
        XCTAssertFalse(app.buttons["Samir Osman"].exists)
        app.buttons["Lina Khoury"].tap()
        app.buttons["Offer ownership"].tap()
        XCTAssertTrue(app.staticTexts["Waiting for Lina Khoury to accept."].waitForExistence(timeout: 5))
        app.buttons["Cancel ownership offer"].tap()
        select("Omar Benali", from: "Choose successor", in: app)
        app.buttons["Offer ownership"].tap()
        XCTAssertTrue(app.staticTexts["Waiting for Omar Benali to accept."].waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = []
        app.launch()
        openLeadership(app)
        XCTAssertTrue(app.staticTexts["Waiting for Omar Benali to accept."].exists)
        XCTAssertTrue(app.buttons["Remove admin Omar Benali"].exists)
    }

    func testRecipientAcceptsAndCanAppointAdmin() {
        let app = sample(["-CampuSyncIncomingOwnerOffer"])
        app.buttons["Campus Cinema · Review ownership offer"].tap()
        app.buttons["review-ownership-accept"].tap()
        app.buttons["Become owner"].tap()
        XCTAssertTrue(app.buttons["Add admin"].waitForExistence(timeout: 5))
        select("Omar Benali", from: "Add admin", in: app)
        XCTAssertTrue(app.buttons["Remove admin Omar Benali"].exists)
        XCTAssertFalse(app.buttons["Decline offer"].exists)
    }

    func testRecipientCanDeclineWithoutBecomingAnAdmin() {
        let app = sample(["-CampuSyncIncomingOwnerOffer"])
        app.buttons["Campus Cinema · Review ownership offer"].tap()
        app.buttons["Decline offer"].tap()
        XCTAssertFalse(app.buttons["Add admin"].exists)
        app.buttons["Done"].tap()
        XCTAssertFalse(app.buttons["Campus Cinema · Review ownership offer"].exists)
        XCTAssertFalse(app.buttons["create-post"].exists)
    }

    func testEditingGraduationRequiresSuccessionInBothOwnedClubs() throws {
        let app = sample(["-CampuSyncIncomingOwnerOffer"])
        app.buttons["Campus Cinema · Review ownership offer"].tap()
        app.buttons["review-ownership-accept"].tap()
        app.buttons["Become owner"].tap()
        XCTAssertTrue(app.buttons["Add admin"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.tabBars.buttons["Profile"].tap()
        app.buttons["Edit profile"].tap()
        let year = app.textFields["graduation-year-input"]
        if !year.exists { app.swipeUp() }
        let existing = try XCTUnwrap(year.value as? String)
        year.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        year.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count))
        year.typeText("2004")
        XCTAssertEqual(year.value as? String, "2004")
        app.buttons["Save"].tap()
        let notices = app.buttons["Review club leadership (2)"]
        XCTAssertTrue(notices.waitForExistence(timeout: 8))
        notices.tap()
        XCTAssertTrue(app.buttons["Campus Cinema · Choose your successor"].exists)
        app.buttons["MENASA · Choose your successor"].tap()
        XCTAssertTrue(app.buttons["Choose successor"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Add admin"].exists)
        app.buttons["Done"].tap()
        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(app.buttons["Switch club, MENASA"].exists)
        XCTAssertFalse(app.buttons["create-post"].exists)
    }

    func testOwnerApproachingGraduationCanTransferWhileStillManagingEvents() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let year = calendar.component(.year, from: .now)
        let spring = calendar.component(.month, from: .now) < 6
        let cutoff = try XCTUnwrap(calendar.date(from: DateComponents(year: spring ? year : year + 1, month: spring ? 6 : 1, day: 1)))
        let start = try XCTUnwrap(calendar.date(byAdding: .day, value: -90, to: cutoff))
        let app = sample(["-CampuSyncGraduatingOwner"])
        let reminder = app.buttons["MENASA · Plan your graduation handoff"]
        XCTAssertEqual(reminder.exists, Date.now >= start)
        XCTAssertTrue(app.buttons["create-post"].exists)
        if reminder.exists {
            reminder.tap()
            XCTAssertTrue(app.buttons["Choose successor"].waitForExistence(timeout: 5))
        }
    }

    func testGraduatedOwnerCanOfferSuccessorWithoutOperationalControls() {
        let app = sample(["-CampuSyncGraduatedOwner"])
        app.buttons["MENASA · Choose your successor"].tap()
        XCTAssertFalse(app.buttons["Add admin"].exists)
        select("Omar Benali", from: "Choose successor", in: app)
        app.buttons["Offer ownership"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["MENASA · Ownership offer pending"].exists)
        XCTAssertFalse(app.buttons["create-post"].exists)
    }

    func testOwnerReviewsAllOwnedClubsBeforeDeletingAccount() throws {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["CC_ONBOARDING_OWNER_EMAIL"], let code = env["CC_ONBOARDING_OWNER_CODE"],
              let server = env["CC_ONBOARDING_PROJECT_URL"] else { throw XCTSkip("A disposable club owner fixture is required.") }
        let app = XCUIApplication()
        app.launchEnvironment["CAMPUSYNC_LOCAL_API_URL"] = server
        app.launchArguments = ["-CampuSyncFreshDemo"]
        app.launch()
        XCTAssertTrue(app.textFields["account-email"].waitForExistence(timeout: 12))
        app.textFields["account-email"].tap()
        app.textFields["account-email"].typeText(email)
        app.buttons["I already have a code"].tap()
        XCTAssertTrue(app.textFields["account-otp"].waitForExistence(timeout: 5))
        app.textFields["account-otp"].typeText(code)
        let profile = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 20))
        profile.tap()
        let delete = app.buttons["Delete account"]
        for _ in 0..<5 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        XCTAssertTrue(app.navigationBars["Club ownership"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Delete my account"].exists)
        XCTAssertTrue(app.buttons["Alumni UI Fixture"].exists)
        app.buttons["Alumni UI Studio"].tap()
        let leadership = app.navigationBars["Club leadership"]
        XCTAssertTrue(leadership.waitForExistence(timeout: 10))
        leadership.buttons["Done"].tap()
    }

    private func sample(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo"] + extra
        app.launch()
        app.buttons["explore-demo"].tap()
        return app
    }

    private func openLeadership(_ app: XCUIApplication) {
        let clubs = app.tabBars.buttons["Clubs"]
        XCTAssertTrue(clubs.waitForExistence(timeout: 18), app.debugDescription)
        clubs.tap()
        app.buttons["select-club-menasa"].tap()
        let button = app.buttons["Club leadership"]
        for _ in 0..<5 where !button.isHittable { app.swipeUp() }
        button.tap()
        XCTAssertTrue(app.navigationBars["Club leadership"].waitForExistence(timeout: 5))
    }

    private func select(_ name: String, from menu: String, in app: XCUIApplication) {
        app.buttons[menu].tap()
        app.buttons[name].tap()
    }
}
