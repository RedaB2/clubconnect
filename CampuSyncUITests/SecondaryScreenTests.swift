import XCTest

/// The screens behind the main tabs: they never block navigation, and a form says what it still needs.
@MainActor
final class SecondaryScreenTests: XCTestCase {
    private let member = LoopbackService.Account(email: "first@usc.edu", id: "c1000000-0000-4000-8000-000000000001",
                                                 name: "Rania Fares", pass: "0123456789ABCDEF")

    override func setUpWithError() throws { continueAfterFailure = false }

    // MARK: Leadership reminder

    func testReminderLeavesNavigationAndTabsUsable() {
        for (argument, label) in [("-CampuSyncIncomingOwnerOffer", "Campus Cinema · Review ownership offer"),
                                  ("-CampuSyncGraduatedOwner", "MENASA · Choose your successor")] {
            let app = sample([argument])
            let reminder = app.buttons[label]
            XCTAssertTrue(reminder.waitForExistence(timeout: 8), app.debugDescription)
            let bar = app.navigationBars.firstMatch
            XCTAssertFalse(reminder.frame.intersects(bar.frame))
            for control in [app.buttons["Switch club, MENASA"], app.buttons["home-member-pass"].firstMatch] {
                XCTAssertTrue(control.isHittable)
            }
            if app.tabBars.firstMatch.exists { XCTAssertFalse(reminder.frame.intersects(app.tabBars.firstMatch.frame)) }
            for name in ["People", "Clubs", "Messages", "Profile", "Home"] {
                let tab = tab(name, in: app)
                XCTAssertTrue(tab.isHittable, name)
                tab.tap()
                if name != "Home" { XCTAssertTrue(reminder.waitForNonExistence(timeout: 5), name) }
            }
            XCTAssertTrue(reminder.waitForExistence(timeout: 5))
            app.buttons["home-member-pass"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["member-pass-code"].waitForExistence(timeout: 5))
            app.buttons["Done"].tap()
            app.terminate()
        }
    }

    func testReminderForAnotherClubFollowsTheClubSwitch() {
        let app = sample(["-CampuSyncIncomingOwnerOffer"])
        let reminder = app.buttons["Campus Cinema · Review ownership offer"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 8))
        app.buttons["Switch club, MENASA"].tap()
        app.buttons["Campus Cinema"].tap()
        XCTAssertTrue(app.buttons["Switch club, MENASA"].waitForNonExistence(timeout: 5))
        // The longer name doesn't fit beside the tabs on iPad, where iPadOS moves the menu into "More".
        if UIDevice.current.userInterfaceIdiom == .phone { XCTAssertTrue(app.buttons["Switch club, Campus Cinema"].exists) }
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        reminder.tap()
        XCTAssertTrue(app.buttons["review-ownership-accept"].waitForExistence(timeout: 5))
    }

    func testTryAgainRepeatsAFailedClubSwitch() throws {
        let service = LoopbackService(account: member)
        service.offersOtherClub = true
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        let reminder = app.buttons["Rooftop Astronomy · Review ownership offer"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 8))
        service.fail("snapshot")
        reminder.tap()
        let again = app.buttons["Try again"]
        XCTAssertTrue(again.waitForExistence(timeout: 8))
        again.tap()
        XCTAssertTrue(again.waitForExistence(timeout: 8), "A second failure leaves the sheet open too.")
        service.recover()
        again.tap()
        XCTAssertTrue(app.buttons["review-ownership-accept"].waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(app.navigationBars["Club leadership"].exists)
    }

    func testClubPickerShowsPeopleAndExplainsAnEmptySearch() {
        let app = sample()
        open("Clubs", in: app)
        app.buttons["select-club-menasa"].tap()
        let leadership = app.buttons["Club leadership"]
        for _ in 0..<5 where !leadership.isHittable { app.swipeUp() }
        leadership.tap()
        let add = app.buttons["Add admin"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.person("Omar Benali").waitForExistence(timeout: 5))
        XCTAssertTrue(app.person("Omar Benali").label.contains("Film Studies"))
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("zzz")
        XCTAssertTrue(app.staticTexts["No students found"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.person("Omar Benali").exists)
    }

    func testClosingLeadershipEarlyKeepsTheClub() throws {
        let service = LoopbackService(account: member)
        service.offersOtherClub = true
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        let reminder = app.buttons["Rooftop Astronomy · Review ownership offer"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 8))
        let opened = service.calls("snapshot").count
        service.hold("snapshot")
        reminder.tap()
        XCTAssertTrue(app.navigationBars["Club leadership"].waitForExistence(timeout: 5))
        let asked = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in service.calls("snapshot").count > opened }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [asked], timeout: 5), .completed)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Club leadership"].waitForNonExistence(timeout: 5))
        service.release()
        XCTAssertFalse(app.buttons["Switch club, MENASA"].waitForNonExistence(timeout: 4), "The club changed after the sheet closed.")
        // The abandoned switch doesn't block the next one.
        reminder.tap()
        XCTAssertTrue(app.buttons["review-ownership-accept"].waitForExistence(timeout: 8))
    }

    func testTappingANameRemovesNobody() {
        let app = sample()
        open("Clubs", in: app)
        app.buttons["select-club-menasa"].tap()
        let leadership = app.buttons["Club leadership"]
        for _ in 0..<5 where !leadership.isHittable { app.swipeUp() }
        leadership.tap()
        XCTAssertTrue(app.buttons["Add admin"].waitForExistence(timeout: 5))
        app.buttons["Add admin"].tap()
        app.person("Omar Benali").tap()
        let remove = app.buttons["Remove admin Omar Benali"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Omar Benali'")).firstMatch.tap()
        XCTAssertFalse(app.buttons["Remove admin"].waitForExistence(timeout: 2))
        XCTAssertTrue(remove.exists)
        remove.tap()
        app.buttons["Remove admin"].tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 5))
    }

    // MARK: Forms explain themselves

    func testCreatingAClubSaysWhatIsMissing() {
        let app = sample()
        open("Clubs", in: app)
        app.buttons["Create a club"].tap()
        let create = app.buttons["Create club"], name = app.textFields["Club name"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        expect("Name your club first.", in: app)
        name.typeText(String(repeating: "a", count: 61))
        expect("Use a club name of up to 60 characters.", in: app)
        app.tapAfterTyping(create)
        XCTAssertTrue(name.exists, "Nothing was created.")
        name.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(reply(in: app).waitForNonExistence(timeout: 5))
        app.tapAfterTyping(create)
        XCTAssertTrue(app.navigationBars[String(repeating: "a", count: 60)].waitForExistence(timeout: 8))
    }

    func testAnnouncementSaysWhatIsMissing() {
        let app = sample()
        app.buttons["create-post"].tap()
        app.buttons["New announcement"].tap()
        let post = app.buttons["Post"], title = app.textFields["Title"]
        XCTAssertTrue(post.waitForExistence(timeout: 5))
        post.tap()
        expect("Add a title first.", in: app)
        title.typeText(String(repeating: "a", count: 101))
        expect("Use a title of up to 100 characters.", in: app)
        title.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(reply(in: app).waitForNonExistence(timeout: 5))
        app.tapAfterTyping(post)
        expect("Write your message first.", in: app)
        // The message has the focus now.
        app.typeText("Hello")
        XCTAssertTrue(reply(in: app).waitForNonExistence(timeout: 5))
        app.tapAfterTyping(app.buttons["Cancel"])
        XCTAssertTrue(app.buttons["Discard changes"].waitForExistence(timeout: 5))
    }

    func testPollAndEventSayWhatIsMissing() {
        let app = sample()
        app.buttons["create-post"].tap()
        app.buttons["New poll"].tap()
        XCTAssertTrue(app.buttons["post-poll"].waitForExistence(timeout: 5))
        app.buttons["post-poll"].tap()
        expect("Ask a question first.", in: app)
        app.typeText("Where next?")
        app.tapAfterTyping(app.buttons["post-poll"])
        expect("Fill in this option first.", in: app)
        app.typeText("Library")
        XCTAssertEqual(app.textFields["poll-option-1"].value as? String, "Library")
        app.tapAfterTyping(app.buttons["Cancel"])
        // The question can bring the keyboard back too, and a tap while it slides in is lost.
        _ = app.keyboards.firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 5)
        app.buttons["Discard changes"].tap()

        XCTAssertTrue(app.buttons["post-poll"].waitForNonExistence(timeout: 5))
        app.buttons["create-post"].tap()
        app.buttons["Create event"].tap()
        XCTAssertTrue(app.buttons["Publish"].waitForExistence(timeout: 5))
        app.buttons["Publish"].tap()
        expect("Add a title first.", in: app)
        app.typeText("Picnic")
        app.tapAfterTyping(app.buttons["Publish"])
        expect("Say where it is first.", in: app)
        XCTAssertTrue(app.buttons["Publish"].exists)
    }

    func testProfileSaysWhatIsMissing() throws {
        let app = sample()
        open("Profile", in: app)
        app.buttons["Edit profile"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let typed = try XCTUnwrap(name.value as? String)
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: typed.count))
        app.tapAfterTyping(app.buttons["Save"])
        expect("Add your name first.", in: app)
        XCTAssertTrue(app.buttons["Save"].exists)
    }

    func testAnEarlierProblemLeavesTheFieldInUseVisible() {
        let app = sample()
        app.buttons["create-post"].tap()
        app.buttons["New poll"].tap()
        let post = app.buttons["post-poll"], first = app.textFields["poll-option-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        first.typeText(String(repeating: "x", count: 61))
        expect("Use up to 60 characters per option.", in: app)
        let add = app.buttons["Add option"]
        for _ in 0..<3 {
            app.scroll(to: add, above: post)
            add.tap()
        }
        let last = app.textFields["poll-option-5"]
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        last.typeText("Library")
        XCTAssertEqual(last.value as? String, "Library")
        // Scrolling waits for the layout to settle.
        sleep(1)
        XCTAssertLessThanOrEqual(last.frame.maxY, post.frame.minY, "The field is behind Post.")
    }

    func testAYearThatIsTooLongIsNotShortened() throws {
        let app = sample()
        open("Profile", in: app)
        app.buttons["Edit profile"].tap()
        let year = app.textFields["graduation-year-input"], save = app.buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        app.scroll(to: year, above: save)
        year.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        year.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "20040")
        XCTAssertEqual(year.value as? String, "20040")
        XCTAssertTrue(reply(in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(reply(in: app).label.hasPrefix("Enter a year between"), reply(in: app).label)
        app.tapAfterTyping(save)
        XCTAssertTrue(year.exists, "Nothing was saved.")
    }

    func testCheckInReturnsToTheCodeWithoutACamera() {
        let app = sample()
        app.buttons["event-a1000000-0000-4000-8000-000000000001"].tap()
        app.buttons["Manage event"].tap()
        app.buttons["Check in members"].tap()
        let scan = app.buttons["Scan member pass"], field = app.textFields["Member code"]
        XCTAssertTrue(scan.waitForExistence(timeout: 5))
        scan.tap()
        XCTAssertTrue(app.staticTexts["No camera here."].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        app.buttons["Type the code"].tap()
        let look = app.buttons["Look up member"]
        XCTAssertTrue(look.waitForExistence(timeout: 5), "The code field has the focus.")
        look.tap()
        expect("Type the member’s code first.", in: app)
        field.typeText("nope")
        app.tapAfterTyping(look)
        expect("That isn’t a member code. It’s under the QR code on the member’s pass.", in: app)
    }

    func testDeniedCameraOffersSettings() {
        let app = sample(["-CampuSyncCameraDenied"])
        app.buttons["event-a1000000-0000-4000-8000-000000000001"].tap()
        app.buttons["Manage event"].tap()
        app.buttons["Check in members"].tap()
        app.buttons["Scan member pass"].tap()
        XCTAssertTrue(app.staticTexts["The camera is off."].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Open Settings"].isHittable)
        XCTAssertTrue(app.buttons["Type the code"].isHittable)
    }

    // MARK: Account

    func testInvitationAndOwnershipScreens() throws {
        let service = LoopbackService(account: member)
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        open("Profile", in: app)
        let redeem = app.buttons["Redeem organizer invitation"]
        for _ in 0..<5 where !redeem.isHittable { app.swipeUp() }
        redeem.tap()
        XCTAssertTrue(app.buttons["Redeem"].waitForExistence(timeout: 5))
        app.buttons["Redeem"].tap()
        expect("Enter your invitation code first.", in: app)
        XCTAssertTrue(service.calls("claim_organizer").isEmpty)
        app.secureTextFields["Invitation code"].typeText("welcome")
        app.tapAfterTyping(app.buttons["Redeem"])
        expect("Not part of this fixture.", in: app)
        app.buttons["Cancel"].tap()

        service.ownsClubs = true
        let delete = app.buttons["Delete account"]
        for _ in 0..<5 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        XCTAssertTrue(app.navigationBars["Club ownership"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Delete my account"].exists)
        XCTAssertTrue(app.buttons["MENASA"].exists)
        app.buttons["Rooftop Astronomy"].tap()
        XCTAssertTrue(app.buttons["Choose successor"].waitForExistence(timeout: 8), app.debugDescription)
    }

    func testSigningOutWithoutAnAnswerShowsProgress() throws {
        let service = LoopbackService(account: member)
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        app.terminate()
        service.fail("club_catalog")
        app.launch()
        let again = app.buttons["Try again"], out = app.buttons["Sign out"]
        XCTAssertTrue(again.waitForExistence(timeout: 20))
        service.hold("club_catalog")
        again.tap()
        XCTAssertTrue(app.buttons["Trying again…"].waitForExistence(timeout: 5))
        XCTAssertFalse(out.isEnabled)
        service.release()
        XCTAssertTrue(again.waitForExistence(timeout: 8))
        service.hold("logout")
        out.tap()
        XCTAssertTrue(app.buttons["Signing out…"].waitForExistence(timeout: 5))
        XCTAssertFalse(again.isEnabled)
        service.release()
        XCTAssertTrue(app.textFields["account-email"].waitForExistence(timeout: 10))
    }

    // MARK: Helpers

    private func sample(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["explore-demo"].waitForExistence(timeout: 12))
        app.buttons["explore-demo"].tap()
        XCTAssertTrue(app.buttons["home-member-pass"].firstMatch.waitForExistence(timeout: 8))
        return app
    }

    private func tab(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let bar = app.tabBars.buttons[name]
        return bar.exists ? bar : app.descendants(matching: .any)[name].firstMatch
    }

    private func open(_ name: String, in app: XCUIApplication) { tab(name, in: app).tap() }

    private func reply(in app: XCUIApplication) -> XCUIElement { app.staticTexts["account-reply"] }

    private func expect(_ text: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: reply(in: app))
        XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: 5), .completed, reply(in: app).exists ? reply(in: app).label : "No reply",
                       file: file, line: line)
    }
}
