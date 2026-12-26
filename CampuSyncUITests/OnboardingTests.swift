import XCTest

@MainActor
final class OnboardingTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
    }

    func testWelcomeAndCodeEntryForAnExistingCode() {
        let app = welcome()
        capture("Campus welcome")
        XCTAssertTrue(app.buttons["explore-demo"].exists)
        let email = app.textFields["account-email"]
        email.tap()
        email.typeText("member@example.org")
        XCTAssertFalse(app.buttons["explore-demo"].exists, "One secondary action at a time.")
        app.buttons["I already have a code"].tap()
        XCTAssertTrue(app.staticTexts["Check your email."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Enter the six digits we sent to member@example.org."].exists)
        XCTAssertTrue(app.textFields["account-otp"].exists)
        XCTAssertTrue(app.buttons["Send a new code"].exists, "Nothing was just sent, so there is nothing to wait for.")
        app.buttons["Use a different address"].tap()
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        XCTAssertEqual(email.value as? String, "member@example.org")
    }

    func testWarmAlumniInvitationChangesTheWelcome() throws {
        let app = welcome()
        try openWarmLink("campusync://join/menasa?alumni=1", in: app)
        XCTAssertTrue(app.staticTexts["Welcome back to MENASA."].waitForExistence(timeout: 8))
        let reply = app.staticTexts["account-reply"]
        XCTAssertEqual(reply.label, "Use any email. MENASA’s organizers approve you before you see members and events.")
        capture("Alumni invitation")
        let email = app.textFields["account-email"]
        email.tap()
        email.typeText("alum@example.org")
        wait(for: "You’re coming in as an alum. MENASA’s organizers approve you first. Still a student? Use your @usc.edu email.", on: reply)
        try openWarmLink("campusync://join/menasa", in: app)
        XCTAssertTrue(app.staticTexts["Join MENASA."].waitForExistence(timeout: 8))
        XCTAssertEqual(email.value as? String, "alum@example.org")
        // Its name isn't known before sign-in.
        try openWarmLink("campusync://join/b2000000-0000-4000-8000-000000000001", in: app)
        XCTAssertTrue(app.staticTexts["Join your club."].waitForExistence(timeout: 8))
    }

    // These use the fictional accounts that supabase/local/run.sh supplies through the test runner.
    func testVerifiedCampusProfileAndReturningMember() throws {
        let fixture = try hostedFixture("CAMPUS")
        let app = welcome()
        verify(app, email: fixture.email, code: fixture.code)
        capture("Verified first profile")
        let next = app.buttons["onboarding-continue"]
        next.tap()
        XCTAssertEqual(app.staticTexts["account-reply"].label, "Add your name first.")
        enterProfile(app, year: Calendar.current.component(.year, from: .now) + 2)
        next.tap()
        XCTAssertEqual(app.staticTexts["account-reply"].label, "Choose your class standing.")
        app.buttons["standing-picker"].tap()
        app.buttons["Junior"].tap()
        next.tap()
        XCTAssertTrue(app.staticTexts["Pick your first club"].waitForExistence(timeout: 5))
        capture("Choose your first club")
        app.buttons["onboarding-join"].tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 20))
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.textFields["onboarding-name"].exists)
    }

    func testVerifiedAlumniCreatesProfileBeforeRequestingMembership() async throws {
        let fixture = try hostedFixture("ALUMNI")
        let env = ProcessInfo.processInfo.environment
        let firstID = try XCTUnwrap(env["CC_ONBOARDING_ALUMNI_CLUB"])
        let secondID = try XCTUnwrap(env["CC_ONBOARDING_ALUMNI_SECOND_CLUB"])
        let reviewer = try XCTUnwrap(env["CC_ONBOARDING_REVIEW_TOKEN"])
        let app = welcome()
        verify(app, email: fixture.email, code: fixture.code)
        enterProfile(app, year: 2020)
        XCTAssertFalse(app.buttons["standing-picker"].exists)
        app.buttons["onboarding-continue"].tap()
        XCTAssertTrue(app.navigationBars["Alumni clubs"].waitForExistence(timeout: 18))
        XCTAssertFalse(app.tabBars.buttons["Messages"].exists)
        capture("Alumni club discovery")

        app.buttons["Account"].tap()
        app.buttons["Edit alumni profile"].tap()
        XCTAssertTrue(app.navigationBars["Edit profile"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["Major"].exists)
        app.buttons["Cancel"].tap()
        app.launchArguments = []
        app.open(try XCTUnwrap(URL(string: "campusync://join/" + firstID + "?alumni=1")))
        let first = app.buttons["alumni-club-" + firstID]
        let second = app.buttons["alumni-club-" + secondID]
        XCTAssertTrue(app.buttons["Request to join"].waitForExistence(timeout: 18), app.debugDescription)
        capture("Review an alumni club request")
        app.buttons["Request to join"].tap()
        await waitForLabel("Pending organizer review", on: first)
        second.tap()
        app.buttons["Request to join"].tap()
        await waitForLabel("Pending organizer review", on: second)
        XCTAssertTrue(first.label.contains("Pending"))
        capture("Two pending alumni memberships")

        app.terminate()
        app.launch()
        XCTAssertTrue(first.waitForExistence(timeout: 18))
        XCTAssertTrue(first.label.contains("Pending") && second.label.contains("Pending"))
        XCTAssertFalse(app.tabBars.buttons["People"].exists)
        first.tap()
        app.buttons["Withdraw request"].tap()
        app.buttons.matching(identifier: "Withdraw request").allElementsBoundByIndex.last?.tap()
        await waitForLabel("Withdrawn", on: first)
        first.tap()
        app.buttons["Request to join"].tap()
        await waitForLabel("Pending", on: first)
        try await decideFixture(clubID: firstID, reviewer: reviewer, approve: false)
        app.buttons["Refresh"].tap()
        await waitForLabel("Declined", on: first)
        XCTAssertTrue(second.label.contains("Pending"))
        capture("Declined and pending club requests")
        let firstEvent = try await sharedFixtureEvent("First club welcome", club: firstID, reviewer: reviewer)
        app.open(firstEvent)
        app.buttons["Request to join"].tap()
        await waitForLabel("Pending", on: first)

        try await decideFixture(clubID: firstID, reviewer: reviewer, approve: true)
        XCTAssertTrue(app.staticTexts["First club welcome"].waitForExistence(timeout: 35), app.debugDescription)
        app.buttons["Close"].tap()
        XCTAssertTrue(app.tabBars.buttons["People"].waitForExistence(timeout: 18))
        XCTAssertTrue(app.tabBars.buttons["Messages"].exists)
        app.tabBars.buttons["Clubs"].tap()
        if app.navigationBars["Alumni UI Fixture"].exists { app.navigationBars.buttons.firstMatch.tap() }
        let joinedFirst = app.buttons["select-club-" + firstID]
        let joinedSecond = app.buttons["select-club-" + secondID]
        XCTAssertTrue(joinedFirst.waitForExistence(timeout: 12))
        XCTAssertFalse(joinedSecond.exists)
        let pendingSecond = app.buttons["discover-club-" + secondID]
        XCTAssertTrue(pendingSecond.exists)
        capture("First club admitted with another request pending")
        pendingSecond.tap()
        XCTAssertTrue(app.staticTexts["Pending review"].waitForExistence(timeout: 5))
        app.buttons["Withdraw request"].tap()
        app.buttons.matching(identifier: "Withdraw request").allElementsBoundByIndex.last?.tap()
        await waitForLabel("Withdrawn", on: pendingSecond)

        // Apply through an event in the other club, then restart while admission is pending.
        let title = "Alumni welcome gathering"
        let eventURL = try await sharedFixtureEvent(title, club: secondID, reviewer: reviewer)
        app.open(eventURL)
        XCTAssertTrue(app.buttons["Request to join"].waitForExistence(timeout: 10))
        app.buttons["Request to join"].tap()
        XCTAssertTrue(app.tabBars.buttons["Clubs"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Clubs"].tap()
        await waitForLabel("Pending", on: pendingSecond)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Clubs"].waitForExistence(timeout: 12))
        // Home already offers an RSVP for the first club's event. The other club's stays hidden until it approves.
        XCTAssertTrue(app.staticTexts["First club welcome"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts[title].exists)
        app.tabBars.buttons["Clubs"].tap()
        try await decideFixture(clubID: secondID, reviewer: reviewer, approve: true)
        app.buttons["Refresh memberships"].tap()
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 18), app.debugDescription)
        XCTAssertTrue(app.buttons["RSVP"].exists)
        app.buttons["Close"].tap()
        app.tabBars.buttons["Clubs"].tap()
        XCTAssertTrue(joinedSecond.waitForExistence(timeout: 18))
        joinedSecond.tap()
        XCTAssertTrue(app.navigationBars["Alumni UI Studio"].waitForExistence(timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()
        joinedFirst.tap()
        XCTAssertTrue(app.navigationBars["Alumni UI Fixture"].waitForExistence(timeout: 8))
    }

    func testVerifiedNonmemberCanDeleteTheirOwnAccount() throws {
        let fixture = try hostedFixture("DELETION")
        let app = welcome()
        verify(app, email: fixture.email, code: fixture.code)
        app.buttons["Account"].tap()
        app.buttons["Delete account"].tap()
        XCTAssertTrue(app.buttons["Delete my account"].waitForExistence(timeout: 5))
        app.buttons["Delete my account"].tap()
        XCTAssertTrue(app.alerts["Account deleted"].waitForExistence(timeout: 18))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.textFields["account-email"].waitForExistence(timeout: 5))
    }

    /// `XCUIApplication.open` starts the app again. This reaches the one that is already running.
    private func openWarmLink(_ link: String, in app: XCUIApplication) throws {
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: link)))
        let confirm = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
        if confirm.waitForExistence(timeout: 3) { confirm.tap() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
    }

    private func wait(for label: String, on element: XCUIElement) {
        let change = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [change], timeout: 5), .completed, element.label)
    }

    private func waitForLabel(_ text: String, on element: XCUIElement) async {
        let status = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        await fulfillment(of: [status], timeout: 18)
    }

    /// Uses the separate fixture organizer while the applicant stays signed in on the simulator.
    private func decideFixture(clubID: String, reviewer: String, approve: Bool) async throws {
        let data = try await fixtureRPC("review_alumni_applications", ["c": clubID], reviewer: reviewer)
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        let id = try XCTUnwrap(rows.first { ($0["status"] as? String) == "pending" }?["id"] as? String)
        _ = try await fixtureRPC("decide_alumni_application", ["c": clubID, "application_id": id, "approve": approve], reviewer: reviewer)
    }

    private func sharedFixtureEvent(_ title: String, club: String, reviewer: String) async throws -> URL {
        let id = UUID().uuidString.lowercased()
        let now = Date.now
        _ = try await fixtureRPC("save_event", [
            "c": club, "entry": [
                "id": id, "title": title, "location": "Student Union", "summary": "", "category": "Social",
                "startsAt": now.addingTimeInterval(86_400).ISO8601Format(),
                "endsAt": now.addingTimeInterval(90_000).ISO8601Format(),
            ],
        ], reviewer: reviewer)
        return try XCTUnwrap(URL(string: "campusync://event/" + id + "?club=" + club))
    }

    private func fixtureRPC(_ name: String, _ payload: [String: Any], reviewer: String) async throws -> Data {
        let env = ProcessInfo.processInfo.environment
        let base = try XCTUnwrap(env["CC_ONBOARDING_PROJECT_URL"])
        let key = try XCTUnwrap(env["CC_ONBOARDING_PUBLIC_KEY"])
        let url = try XCTUnwrap(URL(string: base + "/rest/v1/rpc/" + name))
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("Bearer " + reviewer, forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = try XCTUnwrap((response as? HTTPURLResponse)?.statusCode)
        XCTAssertTrue((200...299).contains(code))
        return data
    }

    private func hostedFixture(_ role: String) throws -> (email: String, code: String) {
        let env = ProcessInfo.processInfo.environment
        guard let email = env["CC_ONBOARDING_" + role + "_EMAIL"],
              let code = env["CC_ONBOARDING_" + role + "_CODE"] else {
            throw XCTSkip("Run this through supabase/local/run.sh, which supplies the accounts.")
        }
        return (email, code)
    }

    private func verify(_ app: XCUIApplication, email: String, code: String) {
        let field = app.textFields["account-email"]
        field.tap()
        field.typeText(email)
        app.buttons["I already have a code"].tap()
        let input = app.textFields["account-otp"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.typeText(code)
        XCTAssertTrue(app.textFields["onboarding-name"].waitForExistence(timeout: 20))
    }

    private func enterProfile(_ app: XCUIApplication, year: Int) {
        let name = app.textFields["onboarding-name"]
        name.tap()
        name.typeText("Pilot Member")
        app.buttons["graduation-term-picker"].tap()
        app.buttons["Spring"].tap()
        let yearField = app.textFields["graduation-year-input"]
        yearField.tap()
        yearField.typeText(String(year))
    }

    private func welcome() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["CAMPUSYNC_LOCAL_API_URL"] = ProcessInfo.processInfo.environment["CC_ONBOARDING_PROJECT_URL"]
        app.launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.textFields["account-email"].waitForExistence(timeout: 10))
        return app
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
