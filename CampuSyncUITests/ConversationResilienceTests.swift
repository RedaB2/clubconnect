import XCTest

@MainActor
final class ConversationResilienceTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testCommunityChatOpensAtNewestMessageAndStaysThereWithKeyboard() {
        let app = openMessages()
        openThread("community-chat-menasa", in: app)
        let composer = app.descendants(matching: .any)["community-chat-composer"].firstMatch
        send(14, composer: composer, button: app.buttons["community-chat-send"], in: app)
        reopen("community-chat-menasa", in: app)
        assertVisible("You, Line 14,", above: composer, in: app)
        composer.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        assertVisible("You, Line 14,", above: composer, in: app)
    }

    func testDirectMessagesOpenAtNewestMessage() {
        let app = openMessages()
        openThread("conversation-menasa-demo-yasmin", in: app)
        let composer = app.descendants(matching: .any)["Message to Yasmin Mansour"].firstMatch
        send(14, composer: composer, button: app.buttons["Send message"], in: app)
        reopen("conversation-menasa-demo-yasmin", in: app)
        assertVisible("You, Line 14,", above: composer, in: app)
    }

    func testLongDirectMessagesAppearAboveTheKeyboard() {
        checkLongMessages(in: "conversation-menasa-demo-yasmin", composer: "Message to Yasmin Mansour", button: "Send message")
    }

    func testLongCommunityMessagesAppearAboveTheKeyboard() {
        checkLongMessages(in: "community-chat-menasa", composer: "community-chat-composer", button: "community-chat-send")
    }

    /// The field grows with a long message and shrinks once it's sent, just as the message joins the conversation.
    private func checkLongMessages(in thread: String, composer id: String, button: String) {
        let app = openMessages()
        openThread(thread, in: app)
        let composer = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        composer.tap()
        let long = " is long enough to need several lines, both in the field where it is written and in the conversation it joins."
        for (number, text) in ["", long, long, "", long, long].enumerated() {
            composer.typeText("Note \(number)" + text)
            app.buttons[button].tap()
            assertVisible("You, Note \(number)", above: composer, in: app)
        }
    }

    func testFirstDirectMessageOfTheDayIsVisibleInLandscape() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let app = openMessages()
        openThread("conversation-menasa-demo-yasmin", in: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let composer = app.descendants(matching: .any)["Message to Yasmin Mansour"].firstMatch
        send(1, composer: composer, button: app.buttons["Send message"], in: app)
        assertVisible("You, Line 1,", above: composer, in: app)
    }

    func testLoadingEarlierMessagesKeepsYourPlace() {
        let app = openMessages()
        openThread("community-chat-menasa", in: app)
        let composer = app.descendants(matching: .any)["community-chat-composer"].firstMatch
        // The sample starts with three messages, so the newest page begins at Line 5.
        send(44, composer: composer, button: app.buttons["community-chat-send"], in: app)
        reopen("community-chat-menasa", in: app)
        let earlier = app.buttons["Load earlier messages"]
        for _ in 0..<25 where !(earlier.exists && earlier.isHittable) { app.scrollViews.firstMatch.swipeDown(velocity: .fast) }
        XCTAssertTrue(earlier.isHittable)
        earlier.tap()
        let anchor = message("You, Line 5,", in: app)
        XCTAssertTrue(anchor.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(anchor.isHittable, "The message being read stays on screen")
    }

    func testDraftsSurviveLeavingAConversation() {
        let app = openMessages()
        openThread("community-chat-menasa", in: app)
        let chat = app.descendants(matching: .any)["community-chat-composer"].firstMatch
        XCTAssertTrue(chat.waitForExistence(timeout: 5))
        chat.tap()
        chat.typeText("Half a thought")
        reopen("community-chat-menasa", in: app)
        XCTAssertEqual(chat.value as? String, "Half a thought")
        app.buttons["community-chat-send"].tap()
        XCTAssertTrue(message("You, Half a thought,", in: app).waitForExistence(timeout: 5))
        reopen("community-chat-menasa", in: app)
        XCTAssertFalse(app.buttons["community-chat-send"].isEnabled, "A sent draft doesn't come back")
    }

    func testInvisibleTextCannotBeSent() {
        let app = openMessages()
        openThread("community-chat-menasa", in: app)
        let chat = app.descendants(matching: .any)["community-chat-composer"].firstMatch
        XCTAssertTrue(chat.waitForExistence(timeout: 5))
        chat.tap()
        chat.typeText("\u{200B}\u{2060}")
        XCTAssertFalse(app.buttons["community-chat-send"].isEnabled)
    }

    func testUnfinishedPollAsksBeforeDiscarding() {
        let app = launchSample()
        app.buttons["create-post"].tap()
        app.buttons["New poll"].firstMatch.tap()
        let prompt = app.descendants(matching: .any)["poll-prompt"].firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 5), app.debugDescription)
        prompt.tap()
        prompt.typeText("Where should we meet?")
        app.navigationBars["New poll"].swipeDown(velocity: .fast)
        XCTAssertTrue(prompt.waitForExistence(timeout: 3))
        XCTAssertEqual(prompt.value as? String, "Where should we meet?")
        app.navigationBars["New poll"].buttons["Cancel"].tap()
        let discard = app.buttons["Discard changes"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 3), app.debugDescription)
        discard.tap()
        XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
    }

    func testInboxIsVisibleBesideConversationOnIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = openMessages()
        let room = app.descendants(matching: .any)["community-chat-menasa"].firstMatch
        XCTAssertTrue(room.wait(for: \.isHittable, toEqual: true, timeout: 5), "Messages opens with the inbox")
        room.tap()
        let composer = app.descendants(matching: .any)["community-chat-composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        composer.tap()
        composer.typeText("Hello")
        XCTAssertEqual(composer.value as? String, "Hello", "The inbox doesn't cover the conversation")
    }

    private func launchSample() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let sample = app.buttons["explore-demo"]
        XCTAssertTrue(sample.waitForExistence(timeout: 15))
        sample.tap()
        XCTAssertTrue(app.buttons["Messages"].firstMatch.waitForExistence(timeout: 10))
        return app
    }

    private func openMessages() -> XCUIApplication {
        let app = launchSample()
        app.buttons["Messages"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["community-chat-menasa"].firstMatch.waitForExistence(timeout: 8))
        return app
    }

    private func openThread(_ id: String, in app: XCUIApplication) {
        let row = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), app.debugDescription)
        row.tap()
    }

    private func reopen(_ id: String, in app: XCUIApplication) {
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.navigationBars.buttons.element(boundBy: 0).tap()
            openThread(id, in: app)
        } else {
            let other = id.hasPrefix("community") ? "conversation-menasa-demo-yasmin" : "community-chat-menasa"
            for next in [other, id] {
                showInbox(in: app)
                openThread(next, in: app)
            }
        }
    }

    private func showInbox(in app: XCUIApplication) {
        let row = app.descendants(matching: .any)["community-chat-menasa"].firstMatch
        if !row.exists || !row.isHittable {
            app.navigationBars.buttons["Show Sidebar"].firstMatch.tap()
            XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        }
    }

    private func send(_ count: Int, composer: XCUIElement, button: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        composer.tap()
        for number in 1...count {
            composer.typeText("Line \(number)")
            button.tap()
        }
        XCTAssertTrue(message("You, Line \(count),", in: app).waitForExistence(timeout: 5))
    }

    private func message(_ prefix: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func assertVisible(_ prefix: String, above composer: XCUIElement, in app: XCUIApplication, line: UInt = #line) {
        let newest = message(prefix, in: app)
        XCTAssertTrue(newest.waitForExistence(timeout: 5), app.debugDescription, line: line)
        let settled = expectation(for: NSPredicate { _, _ in
            newest.exists && newest.isHittable && newest.frame.maxY <= composer.frame.minY + 8
        }, evaluatedWith: nil)
        if XCTWaiter().wait(for: [settled], timeout: 5) != .completed {
            XCTFail("Newest message at \(newest.frame) is hidden by the composer at \(composer.frame)", line: line)
        }
    }
}
