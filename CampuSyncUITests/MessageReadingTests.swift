import XCTest

/// Receiving messages, against the stand-in service. Everyone here is fictional.
@MainActor
final class MessageReadingTests: XCTestCase {
    private var service: LoopbackService!
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        // Unsent messages outlive a test, so each one signs in as someone new.
        service = LoopbackService(account: .init(email: "first@usc.edu", id: UUID().uuidString.lowercased(),
                                                 name: "Rania Fares", pass: "0123456789ABCDEF"))
        try service.start()
    }

    override func tearDown() async throws { service.stop() }

    func testIncomingMessageLeavesYouInTheHistoryYouAreReading() { checkHistoryStaysPut(messages: 30, reading: 4) }

    /// Here the end of the conversation stays loaded just below the screen.
    func testIncomingMessageLeavesYouInAShortHistory() { checkHistoryStaysPut(messages: 12, reading: 1) }

    private func checkHistoryStaysPut(messages count: Int, reading number: Int) {
        for number in 1...count { service.receive("Line \(number)") }
        openConversation()
        XCTAssertTrue(message("Mina Saab, Line \(count),").waitForExistence(timeout: 5))
        // An unsent message stays last, and shouldn't hide that something arrived above it.
        service.refuse(text: "Never arrives")
        let composer = app.descendants(matching: .any)["Message to Mina Saab"].firstMatch
        composer.tap()
        composer.typeText("Never arrives")
        app.buttons["Send message"].tap()
        waitUntil { message("You, Never arrives,").label.hasSuffix("Not sent") }
        let reading = message("Mina Saab, Line \(number),")
        // The keyboard has scroll views of its own.
        let conversation = app.scrollViews.containing(NSPredicate(format: "label BEGINSWITH 'Mina Saab, Line'")).firstMatch
        for _ in 0..<10 where !(reading.exists && reading.isHittable) { conversation.swipeDown() }
        XCTAssertTrue(reading.isHittable)

        let receipts = service.calls("read_messages").count
        service.receive("Something new")
        let jump = app.buttons["New messages"]
        XCTAssertTrue(jump.waitForExistence(timeout: 40), app.debugDescription)
        XCTAssertTrue(reading.isHittable, "The message being read stays on screen")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(service.calls("read_messages").count, receipts, "Nobody has seen it yet")
        XCTAssertNil(service.stored("Something new")[0]["readAt"])
        jump.tap()
        let newest = message("Mina Saab, Something new,")
        XCTAssertTrue(newest.waitForExistence(timeout: 5))
        XCTAssertTrue(newest.isHittable)
        XCTAssertTrue(jump.waitForNonExistence(timeout: 5))
        waitUntil { service.stored("Something new")[0]["readAt"] != nil }
    }

    func testMessagesArrivingAtTheEndComeIntoViewAndAreRead() {
        for number in 1...30 { service.receive("Line \(number)") }
        openConversation()
        waitUntil { service.calls("read_messages").count == 1 }
        for number in 31...33 {
            service.receive("Line \(number)")
            let newest = message("Mina Saab, Line \(number),")
            waitUntil(40) { newest.exists && newest.isHittable }
            waitUntil { service.stored("Line \(number)")[0]["readAt"] != nil }
            XCTAssertFalse(app.buttons["New messages"].exists)
        }
    }

    func testMessageStoredBeforeYourDelayedOneIsStillAnnounced() {
        for number in 1...30 { service.receive("Line \(number)") }
        openConversation()
        XCTAssertTrue(message("Mina Saab, Line 30,").waitForExistence(timeout: 5))
        service.hold("send_message")
        let composer = app.descendants(matching: .any)["Message to Mina Saab"].firstMatch
        composer.tap()
        composer.typeText("Written first")
        app.buttons["Send message"].tap()
        XCTAssertTrue(message("You, Written first,").waitForExistence(timeout: 5))
        let reading = message("Mina Saab, Line 4,")
        let conversation = app.scrollViews.containing(NSPredicate(format: "label BEGINSWITH 'Mina Saab, Line'")).firstMatch
        for _ in 0..<10 where !(reading.exists && reading.isHittable) { conversation.swipeDown() }
        service.receive("Stored first")
        service.release()
        waitUntil { service.stored("Written first").count == 1 }
        XCTAssertTrue(app.buttons["New messages"].waitForExistence(timeout: 5), "Your own message is last, but Mina's is new")
    }

    func testConversationsShowTheirMessagesEveryTimeTheyAreOpened() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        service.receive("Hello")
        service.receiveInChat("Hello everyone")
        app.signIn(to: service)
        app.buttons["Messages"].firstMatch.tap()
        let direct = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mina Saab,'")).firstMatch
        let chat = app.descendants(matching: .any)["community-chat-menasa"].firstMatch
        for (step, opensChat) in [false, false, true, false, true, true, false].enumerated() {
            let row = opensChat ? chat : direct
            XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
            row.tap()
            XCTAssertTrue(message(opensChat ? "Mina Saab, Hello everyone," : "Mina Saab, Hello,").waitForExistence(timeout: 5), "Step \(step)")
            if step < 6 { app.navigationBars.buttons.element(boundBy: 0).tap() }
        }
        service.receive("Still here?")
        XCTAssertTrue(message("Mina Saab, Still here?,").waitForExistence(timeout: 40))
        waitUntil { service.stored("Still here?")[0]["readAt"] != nil }
    }

    /// A large iPhone lays the inbox beside the conversation in landscape.
    func testConversationAndDraftSurviveRotation() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        defer { XCUIDevice.shared.orientation = .portrait }
        service.receive("Hello")
        openConversation()
        let composer = app.descendants(matching: .any)["Message to Mina Saab"].firstMatch
        composer.tap()
        composer.typeText("Almost done")
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(message("Mina Saab, Hello,").waitForExistence(timeout: 5), app.debugDescription)
            waitUntil { composer.exists && composer.value as? String == "Almost done" }
        }
        composer.tap()
        app.buttons["Send message"].tap()
        waitUntil { service.stored("Almost done").count == 1 }
        service.receive("Still here?")
        XCTAssertTrue(message("Mina Saab, Still here?,").waitForExistence(timeout: 40))
    }

    func testMessageArrivingAfterLeavingStaysUnread() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        service.receive("Hello")
        openConversation()
        waitUntil { service.calls("read_messages").count == 1 }
        let composer = app.descendants(matching: .any)["Message to Mina Saab"].firstMatch
        composer.tap()
        composer.typeText("On my way")
        // A weak signal: the conversation is still updating when it's closed.
        service.hold("message_history")
        let before = service.calls("message_history").count
        waitUntil(40) { service.calls("message_history").count > before }
        app.buttons["Send message"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["New message"].firstMatch.waitForExistence(timeout: 5))
        waitUntil { service.stored("On my way").count == 1 }
        Thread.sleep(forTimeInterval: 1)
        service.receive("Not seen yet")
        service.release()
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(service.calls("read_messages").count, 1, "Only an open conversation is marked as read")
    }

    func testMessageArrivingInTheBackgroundIsReadOnReturn() {
        service.receive("Hello")
        openConversation()
        waitUntil { service.calls("read_messages").count == 1 }
        XCUIDevice.shared.press(.home)
        service.receive("Are you around?")
        Thread.sleep(forTimeInterval: 8)
        XCTAssertEqual(service.calls("read_messages").count, 1)
        app.activate()
        XCTAssertTrue(message("Mina Saab, Are you around?,").waitForExistence(timeout: 8))
        waitUntil { service.calls("read_messages").count == 2 }
    }

    /// On iPad the conversation stays open while another tab covers it.
    func testMessageArrivingBehindAnotherTabIsReadOnReturn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        service.receive("Hello")
        openConversation()
        waitUntil { service.calls("read_messages").count == 1 }
        app.buttons["Home"].firstMatch.tap()
        XCTAssertTrue(app.buttons["home-member-pass"].firstMatch.waitForExistence(timeout: 5))
        service.receive("Are you around?")
        Thread.sleep(forTimeInterval: 8)
        XCTAssertEqual(service.calls("read_messages").count, 1)
        app.buttons["Messages"].firstMatch.tap()
        waitUntil { service.calls("read_messages").count == 2 }
    }

    func testSpacesAroundAMessageDoNotCountTowardTheLimit() {
        app.signIn(to: service)
        app.buttons["Messages"].firstMatch.tap()
        app.buttons["New message"].firstMatch.tap()
        app.buttons["Mina Saab"].tap()
        let send = app.buttons["Send message"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        let composer = app.descendants(matching: .any)["Message to Mina Saab"].firstMatch
        let body = String(repeating: "abcd ", count: 799) + "abcde"
        XCTAssertEqual(body.count, 4000)
        paste(body + String(repeating: "\n", count: 5), into: composer)
        // 4,000 characters once the blank lines are removed.
        waitUntil { send.isEnabled }
        send.tap()
        waitUntil { service.stored(body).count == 1 }

        paste(body + "f", into: composer)
        XCTAssertTrue(app.staticTexts["Messages can contain up to 4,000 characters."].waitForExistence(timeout: 5))
        XCTAssertFalse(send.isEnabled)
    }

    private func paste(_ text: String, into field: XCUIElement) {
        UIPasteboard.general.string = text
        func pasted() -> Bool { (field.value as? String)?.contains("abcd") == true }
        field.tap()
        // The system menu doesn't open every time.
        for _ in 0..<3 where !pasted() {
            field.press(forDuration: 1.2)
            let paste = app.menuItems["Paste"].firstMatch
            if paste.waitForExistence(timeout: 3) { paste.tap() }
        }
        waitUntil { pasted() }
    }

    private func openConversation() {
        app.signIn(to: service)
        app.buttons["Messages"].firstMatch.tap()
        let row = app.descendants(matching: .any)["conversation-menasa-" + LoopbackService.peer].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), app.debugDescription)
        row.tap()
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
