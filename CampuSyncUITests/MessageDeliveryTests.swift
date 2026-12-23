import XCTest

/// Sending over an unreliable connection, against the stand-in service. Everyone here is fictional.
@MainActor
final class MessageDeliveryTests: XCTestCase {
    private var service: LoopbackService!
    private let app = XCUIApplication()

    override func setUp() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        // Unsent messages outlive a test, so each one signs in as someone new.
        service = LoopbackService(account: .init(email: "first@usc.edu", id: UUID().uuidString.lowercased(),
                                                 name: "Rania Fares", pass: "0123456789ABCDEF"))
        try service.start()
        app.signIn(to: service)
        app.buttons["Messages"].firstMatch.tap()
    }

    override func tearDown() async throws { service?.stop() }

    func testUnsentMessageLeavesAfterRelaunchWithoutOpeningMessages() {
        openConversation()
        service.fail("send_message")
        send("Save me a seat")
        XCTAssertTrue(message("You, Save me a seat,").waitForExistence(timeout: 5))
        waitUntil { service.calls("send_message").count > 0 }
        app.terminate()
        // The next attempt is stored, but its reply never arrives. The one after that must not post it twice.
        service.recover(losingNextReply: true)
        let before = service.calls("send_message").count
        app.launch()
        XCTAssertTrue(app.buttons["home-member-pass"].firstMatch.waitForExistence(timeout: 12))
        waitUntil(45) { service.calls("send_message").count >= before + 2 }
        XCTAssertEqual(service.stored("Save me a seat").count, 1)
        XCTAssertEqual(Set(service.calls("send_message").compactMap { $0["message_id"] as? String }).count, 1)

        app.buttons["Messages"].firstMatch.tap()
        app.descendants(matching: .any)["conversation-menasa-" + LoopbackService.peer].firstMatch.tap()
        let sent = message("You, Save me a seat,")
        XCTAssertTrue(sent.waitForExistence(timeout: 5))
        XCTAssertTrue(sent.label.hasSuffix("Sent"), sent.label)
    }

    func testMessageBeingSentAgainCannotBeRemoved() {
        openConversation()
        let opened = Date.now
        service.fail("send_message")
        send("Too late to take back")
        XCTAssertTrue(message("You, Too late to take back,").waitForExistence(timeout: 5))
        // The conversation tries again less and less often. Between two of its attempts, only the app-wide one is running.
        var updates = service.calls("message_history").count
        waitUntil(75) {
            let now = service.calls("message_history").count
            defer { updates = now }
            return now > updates && Date.now.timeIntervalSince(opened) > 25
        }
        Thread.sleep(forTimeInterval: 1)
        service.recover()
        service.hold("send_message")
        let attempts = service.calls("send_message").count
        waitUntil(25) { service.calls("send_message").count > attempts }
        message("You, Too late to take back,").press(forDuration: 1)
        XCTAssertFalse(app.buttons["Remove from outbox"].waitForExistence(timeout: 2), "It's already on its way")
        service.release()
        waitUntil { service.stored("Too late to take back").count == 1 }
    }

    func testRetryingAnotherProblemLeavesRefusedMessagesAlone() {
        openConversation()
        service.refuse(text: "Never arrives")
        send("Never arrives")
        waitUntil { message("You, Never arrives,").label.hasSuffix("Not sent") }
        service.fail("message_history")
        // Coming back updates the conversation right away.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.staticTexts["Unavailable"].waitForExistence(timeout: 8))
        let attempts = service.calls("send_message").count
        service.recover()
        app.buttons["Retry"].tap()
        XCTAssertTrue(app.staticTexts["Unavailable"].waitForNonExistence(timeout: 8))
        XCTAssertEqual(service.calls("send_message").count, attempts)
        XCTAssertTrue(message("You, Never arrives,").label.hasSuffix("Not sent"))
    }

    func testRefusedChatMessageDoesNotHoldUpLaterOnes() {
        app.descendants(matching: .any)["community-chat-menasa"].firstMatch.tap()
        service.refuse(text: "Never arrives")
        send("Never arrives", composer: "community-chat-composer", button: "community-chat-send")
        send("See you at seven", composer: "community-chat-composer", button: "community-chat-send")
        waitUntil { service.stored("See you at seven").count == 1 }
        checkRefused("You, Never arrives,", operation: "send_community_message")
    }

    func testMessageToSomeoneWhoLeftStopsRetryingAndCanBeRemoved() {
        openConversation()
        // The server also refuses to list a conversation with someone who is gone.
        service.refuse("send_message")
        service.refuse("message_history")
        send("Are you still here?")
        checkRefused("You, Are you still here?,", operation: "send_message") {
            // The inbox has nothing for anyone to fix, so it doesn't show an error.
            self.app.navigationBars.buttons.element(boundBy: 0).tap()
            let row = self.app.descendants(matching: .any)["conversation-menasa-" + LoopbackService.peer].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertFalse(self.app.buttons["Try again"].exists, self.app.debugDescription)
            row.tap()
        }
    }

    func testRetryResendsARefusedMessage() {
        openConversation()
        service.refuse(text: "Second time lucky")
        send("Second time lucky")
        waitUntil { message("You, Second time lucky,").label.hasSuffix("Not sent") }
        service.refuse(text: "")
        app.buttons["Retry"].tap()
        waitUntil { service.stored("Second time lucky").count == 1 }
        waitUntil { message("You, Second time lucky,").label.hasSuffix("Sent") }
        XCTAssertFalse(app.buttons["Retry"].exists)
    }

    func testTappingSendTwiceSendsOnce() {
        openConversation()
        let composer = app.descendants(matching: .any)["Message to Mina Saab"].firstMatch
        composer.tap()
        composer.typeText("Once is enough")
        app.buttons["Send message"].doubleTap()
        waitUntil { service.stored("Once is enough").count > 0 }
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(service.stored("Once is enough").count, 1)
    }

    func testSignedOutAccountKeepsItsUnsentMessage() {
        let first = service.account
        openConversation()
        service.fail("send_message")
        send("For my eyes until it leaves")
        XCTAssertTrue(message("You, For my eyes until it leaves,").waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        signOut()

        // Someone else signs in on the same phone. Nothing leaves in their name.
        service.account = .init(email: "second@usc.edu", id: "c2000000-0000-4000-8000-000000000002", name: "Tala Aoun", pass: "FEDCBA9876543210")
        service.recover()
        let before = service.calls("send_message").count
        app.signIn(to: service)
        app.buttons["Messages"].firstMatch.tap()
        XCTAssertTrue(app.buttons["New message"].firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 5)
        XCTAssertEqual(service.calls("send_message").count, before)
        XCTAssertFalse(app.descendants(matching: .any)["conversation-menasa-" + LoopbackService.peer].exists)
        signOut()

        service.account = first
        app.signIn(to: service)
        waitUntil { service.stored("For my eyes until it leaves").count == 1 }
        XCTAssertEqual(service.stored("For my eyes until it leaves")[0]["sender"] as? String, first.id)
    }

    private func signOut() {
        app.buttons["Profile"].firstMatch.tap()
        let button = app.buttons["Sign out"]
        for _ in 0..<6 where !(button.exists && button.isHittable) { app.swipeUp() }
        button.tap()
        XCTAssertTrue(app.buttons["returning-sign-in"].waitForExistence(timeout: 30), app.debugDescription)
    }

    private func checkRefused(_ label: String, operation: String, meanwhile: () -> Void = {}) {
        waitUntil { message(label).label.hasSuffix("Not sent") }
        let attempts = service.calls(operation).count
        meanwhile()
        Thread.sleep(forTimeInterval: 2)
        let updates = service.calls("message_history").count
        // Longer than the interval at which waiting messages are sent again.
        Thread.sleep(forTimeInterval: 25)
        XCTAssertEqual(service.calls(operation).count, attempts, "Sending it again unchanged can't succeed")
        if operation == "send_message" { XCTAssertEqual(service.calls("message_history").count, updates, "Asking again can't bring them back") }
        message(label).press(forDuration: 1)
        let remove = app.buttons["Remove from outbox"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5), app.debugDescription)
        remove.tap()
        XCTAssertTrue(message(label).waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Retry"].exists)
    }

    private func openConversation() {
        app.buttons["New message"].firstMatch.tap()
        let mina = app.buttons["Mina Saab"]
        XCTAssertTrue(mina.waitForExistence(timeout: 5))
        mina.tap()
        XCTAssertTrue(app.descendants(matching: .any)["Message to Mina Saab"].firstMatch.waitForExistence(timeout: 5))
    }

    private func send(_ text: String, composer: String = "Message to Mina Saab", button: String = "Send message") {
        let field = app.descendants(matching: .any)[composer].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(text)
        app.buttons[button].tap()
    }

    private func message(_ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func waitUntil(_ timeout: TimeInterval = 10, line: UInt = #line, _ condition: () -> Bool) {
        let end = Date(timeIntervalSinceNow: timeout)
        while !condition() {
            guard Date.now < end else { return XCTFail("Timed out", line: line) }
            Thread.sleep(forTimeInterval: 0.25)
        }
    }
}
