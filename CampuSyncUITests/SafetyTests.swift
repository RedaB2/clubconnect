import XCTest

/// Blocking people, and reporting profiles and direct messages. Everyone here is fictional.
@MainActor
final class SafetyTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testBlockingHidesSomeoneUntilTheyAreUnblocked() {
        let app = XCUIApplication()
        app.openSample(asMember: true)
        app.openChat()
        let theirs = app.message("Omar Benali,")
        XCTAssertTrue(theirs.waitForExistence(timeout: 5))
        app.openMember("demo-omar")
        keep("Someone else's profile")
        let block = app.buttons["Block Omar"]
        app.reveal(block)
        keep("End of someone else's profile")
        block.tap()
        XCTAssertTrue(app.staticTexts["Block Omar Benali?"].waitForExistence(timeout: 5), app.debugDescription)
        keep("Confirm blocking")
        app.buttons["Block"].firstMatch.tap()
        XCTAssertTrue(app.buttons["unblock-demo-omar"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["message-demo-omar"].exists)
        for _ in 0..<4 { app.swipeDown() }
        keep("Blocked profile")

        // Members no longer see them in the list or the chat, and this lasts.
        app.terminate()
        app.launchArguments.removeAll { $0 == "-CampuSyncFreshDemo" }
        app.launch()
        app.openTab("People")
        XCTAssertTrue(app.buttons["member-demo-lina"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["member-demo-omar"].exists)
        app.openChat()
        XCTAssertTrue(app.message("Lina Khoury,").waitForExistence(timeout: 5))
        XCTAssertFalse(theirs.exists)

        openBlockedPeople(in: app)
        let unblock = app.buttons["Unblock, Omar Benali"]
        XCTAssertTrue(unblock.waitForExistence(timeout: 5), app.debugDescription)
        keep("Blocked people")
        unblock.tap()
        XCTAssertTrue(app.staticTexts["You haven’t blocked anyone. To block someone, open their profile."].waitForExistence(timeout: 5))
        keep("Nobody blocked")
        app.buttons["Done"].tap()
        app.openChat()
        XCTAssertTrue(theirs.waitForExistence(timeout: 5))
    }

    func testBlockingFromTheChat() {
        let app = XCUIApplication()
        app.openSample(asMember: true)
        app.openChat()
        let theirs = app.message("Omar Benali,")
        XCTAssertTrue(theirs.waitForExistence(timeout: 5))
        theirs.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Block Omar Benali"].waitForExistence(timeout: 5), app.debugDescription)
        keep("Chat message menu")
        app.buttons["Block Omar Benali"].tap()
        app.buttons["Block"].firstMatch.tap()
        XCTAssertTrue(theirs.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.message("Lina Khoury,").exists)
    }

    func testOrganizersStillSeeWhoTheyBlocked() {
        let app = XCUIApplication()
        app.openSample()
        app.openMember("demo-omar")
        app.reveal(app.buttons["Block Omar"])
        app.buttons["Block Omar"].tap()
        app.buttons["Block"].firstMatch.tap()
        XCTAssertTrue(app.buttons["unblock-demo-omar"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["remove-member"].exists, "Blocking someone doesn't stop an organizer from managing the club")
        app.returnToPeople()
        let row = app.buttons["member-demo-omar"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(row.label.contains("Blocked"), row.label)
        keep("Blocked member for an organizer")
    }

    func testReportsAndBlocksWithTheService() throws {
        let service = try service()
        service.receive("Buy my telescope now")
        let app = XCUIApplication()
        app.signIn(to: service)
        app.openTab("Messages")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Buy my telescope now'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), app.debugDescription)
        row.tap()
        let received = app.message("Mina Saab, Buy my telescope now,")
        XCTAssertTrue(received.waitForExistence(timeout: 8))
        received.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Report"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["Delete"].exists)
        keep("Direct message menu")
        app.buttons["Report"].tap()
        acknowledge(in: app)
        let id = service.stored("Buy my telescope now").first?["id"] as? String
        XCTAssertEqual(service.calls("report_post").last?["kind"] as? String, "direct")
        XCTAssertEqual(service.calls("report_post").last?["post_id"] as? String, id)

        openProfileFromThread(in: app)
        app.reveal(app.buttons["Report profile"])
        app.buttons["Report profile"].tap()
        acknowledge(in: app)
        XCTAssertEqual(service.calls("report_post").last?["kind"] as? String, "profile")
        XCTAssertEqual(service.calls("report_post").last?["post_id"] as? String, LoopbackService.peer)

        // A failure says so and changes nothing.
        service.fail("block_member")
        block(in: app)
        XCTAssertTrue(app.descendants(matching: .any)["account-reply"].firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        keep("Blocking failed")
        XCTAssertFalse(app.buttons["unblock-" + LoopbackService.peer].exists)
        service.recover()
        block(in: app)
        let unblock = app.buttons["unblock-" + LoopbackService.peer]
        XCTAssertTrue(unblock.waitForExistence(timeout: 8))
        XCTAssertEqual(service.calls("block_member").last?["person"] as? String, LoopbackService.peer)
        app.buttons["Done"].firstMatch.tap()

        // The conversation stays readable, but there is nowhere to write.
        XCTAssertTrue(received.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Send message"].exists)
        XCTAssertTrue(unblock.waitForExistence(timeout: 5))
        keep("Conversation with someone you blocked")
        unblock.tap()
        XCTAssertTrue(app.buttons["Send message"].waitForExistence(timeout: 8))
        XCTAssertEqual(service.calls("unblock_member").count, 1)
    }

    func testProfileActionsAndBlockedPeopleAtLargestTextInTheDark() throws {
        let app = XCUIApplication()
        app.openSample(extraArguments: ["-CampuSyncDarkAppearance", "-UIPreferredContentSizeCategoryName",
                                        "UICTContentSizeCategoryAccessibilityXXXL"])
        app.openMember("demo-omar")
        app.reveal(app.buttons["Block Omar"])
        keep("Profile actions, largest text, dark")
        app.buttons["Block Omar"].tap()
        XCTAssertTrue(app.buttons["Block"].firstMatch.waitForExistence(timeout: 5))
        keep("Confirm blocking, largest text, dark")
        app.buttons["Block"].firstMatch.tap()
        XCTAssertTrue(app.buttons["unblock-demo-omar"].waitForExistence(timeout: 5))
        openBlockedPeople(in: app)
        XCTAssertTrue(app.buttons["Unblock, Omar Benali"].waitForExistence(timeout: 5))
        keep("Blocked people, largest text, dark")
        try auditSheet(app)
        app.reveal(app.buttons["Unblock, Omar Benali"])
        keep("Blocked person, largest text, dark")
        try auditSheet(app)
    }

    private func service() throws -> LoopbackService {
        let service = LoopbackService(account: .init(email: "ada.moreno@example.com", id: "c0000000-0000-4000-8000-00000000aaaa",
                                                     name: "Ada Moreno", pass: "ada-pass"))
        try service.start()
        addTeardownBlock { service.stop() }
        return service
    }

    private func openBlockedPeople(in app: XCUIApplication) {
        app.openTab("Profile")
        let button = app.buttons["Blocked people"]
        app.reveal(button)
        button.tap()
    }

    private func openProfileFromThread(in app: XCUIApplication) {
        let profile = app.buttons.matching(NSPredicate(format: "label CONTAINS 'profile' AND label CONTAINS 'Mina'")).firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 5), app.debugDescription)
        profile.tap()
    }

    private func block(in app: XCUIApplication) {
        app.reveal(app.buttons["Block Mina"])
        app.buttons["Block Mina"].tap()
        XCTAssertTrue(app.buttons["Block"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Block"].firstMatch.tap()
    }

    private func acknowledge(in app: XCUIApplication) {
        let alert = app.alerts["Thanks for letting us know"]
        XCTAssertTrue(alert.waitForExistence(timeout: 8), app.debugDescription)
        keep("Report received")
        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    }
}
