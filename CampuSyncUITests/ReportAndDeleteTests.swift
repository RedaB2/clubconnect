import XCTest

/// Uses the fictional sample community. The person signed in is its organizer, or an ordinary member after "View as a member".
@MainActor
final class ReportAndDeleteTests: XCTestCase {
    private let poll = "poll-23ab0000-0000-4000-8000-000000000001"

    override func setUpWithError() throws { continueAfterFailure = false }

    func testMemberRemovesOwnMessageAndReportsAnother() {
        let app = launchSample(asMember: true)
        openChat(in: app)
        send("Wrong chat, sorry", in: app)
        let mine = message("You, Wrong chat, sorry,", in: app)
        mine.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["Report"].exists, "Nobody reports their own message")
        app.buttons["Delete"].tap()
        app.buttons["Delete message"].firstMatch.tap()
        let trace = message("You removed this message,", in: app)
        XCTAssertTrue(trace.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(mine.exists)
        XCTAssertFalse(app.buttons["New messages"].exists, "Removing the newest message isn't a new message")
        let composer = app.descendants(matching: .any)["community-chat-composer"].firstMatch
        let visible = expectation(for: NSPredicate { _, _ in trace.frame.maxY <= composer.frame.minY }, evaluatedWith: nil)
        wait(for: [visible], timeout: 5)
        assertNoMenu(on: trace, in: app)

        let other = message("Omar Benali,", in: app)
        other.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Report"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Delete"].exists, "A member can't delete someone else's message")
        capture("Message menu for a member")
        app.buttons["Report"].tap()
        acknowledge(in: app)
        XCTAssertTrue(other.exists)
    }

    func testOrganizerRemovalLeavesTraceInChatAndInbox() throws {
        let app = launchSample()
        openChat(in: app)
        let newest = message("Lina Khoury, Yes!", in: app)
        XCTAssertTrue(newest.waitForExistence(timeout: 5))
        let time = newest.label.components(separatedBy: ", ").suffix(2)
        newest.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Report"].exists)
        capture("Message menu for an organizer")
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Delete message"].firstMatch.waitForExistence(timeout: 5))
        capture("Confirm deleting a message")
        app.buttons["Delete message"].firstMatch.tap()
        let trace = message("Lina Khoury, Removed by the board,", in: app)
        XCTAssertTrue(trace.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(newest.exists)
        XCTAssertEqual(Array(trace.label.components(separatedBy: ", ").suffix(2)), Array(time), "The original time stays")
        assertNoMenu(on: trace, in: app)
        capture("Removed by the board")

        // The trace and the missing text survive a relaunch, and the inbox shows the same thing.
        app.terminate()
        app.launchArguments.removeFirst()
        app.launch()
        XCTAssertTrue(app.buttons["Messages"].firstMatch.waitForExistence(timeout: 12))
        app.buttons["Messages"].firstMatch.tap()
        let room = app.descendants(matching: .any)["community-chat-menasa"].firstMatch
        XCTAssertTrue(room.waitForExistence(timeout: 5))
        XCTAssertTrue(room.label.contains("Lina Khoury: Removed by the board"), room.label)
        XCTAssertFalse(room.label.contains("unread"), room.label)
        capture("Inbox after a removal")
        room.tap()
        XCTAssertTrue(trace.waitForExistence(timeout: 5))
        XCTAssertFalse(newest.exists)
    }

    func testMemberReportsPollAndAnnouncement() {
        let app = launchSample(asMember: true)
        let more = app.buttons[poll + "-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5), app.debugDescription)
        more.tap()
        XCTAssertTrue(app.buttons["Report"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Delete"].exists)
        capture("Poll menu for a member")
        app.buttons["Report"].tap()
        acknowledge(in: app)

        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Meet your alumni mentor'")).firstMatch
        reveal(card, in: app)
        card.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Report"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Delete"].exists)
        capture("Announcement card menu for a member")
        app.buttons["Report"].tap()
        acknowledge(in: app)
        card.tap()
        app.buttons["announcement-more"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Report"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Delete"].exists)
        capture("Announcement page menu for a member")
        app.buttons["Report"].tap()
        acknowledge(in: app)
    }

    func testOrganizerDeletesPollAndAnnouncement() {
        let app = launchSample()
        let more = app.buttons[poll + "-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        app.buttons[poll + "-option-0"].tap()
        more.tap()
        app.buttons["Delete"].tap()
        app.buttons["Delete poll"].firstMatch.tap()
        XCTAssertTrue(more.waitForNonExistence(timeout: 5))

        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Meet your alumni mentor'")).firstMatch
        card.tap()
        app.buttons["announcement-more"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5))
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Delete announcement"].firstMatch.waitForExistence(timeout: 5))
        capture("Confirm deleting an announcement")
        app.buttons["Delete announcement"].firstMatch.tap()
        XCTAssertTrue(app.buttons["my-events"].waitForExistence(timeout: 5), "Deleting returns to the feed")
        XCTAssertFalse(card.exists)

        app.terminate()
        app.launchArguments.removeFirst()
        app.launch()
        XCTAssertTrue(app.buttons["my-events"].waitForExistence(timeout: 10))
        XCTAssertFalse(more.waitForExistence(timeout: 2))
        XCTAssertFalse(card.exists)
    }

    func testAnnouncementListMenu() {
        let app = launchSample()
        app.buttons["community-about"].tap()
        let link = app.buttons["Announcements and alerts"]
        reveal(link, in: app)
        link.tap()
        let post = message("Meet your alumni mentor", in: app)
        XCTAssertTrue(post.waitForExistence(timeout: 5))
        post.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Report"].waitForExistence(timeout: 5))
        app.buttons["Delete"].tap()
        app.buttons["Delete announcement"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No announcements yet"].waitForExistence(timeout: 5))
        XCTAssertFalse(post.exists)
    }

    func testMenusAtLargestTextSize() throws {
        let app = launchSample(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let more = app.buttons[poll + "-more"]
        reveal(more, in: app)
        capture("Poll at largest text size")
        more.tap()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5))
        capture("Poll menu at largest text size")
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Delete poll"].firstMatch.waitForExistence(timeout: 5))
        capture("Confirm deleting a poll at largest text size")
    }

    func testRemovedMessagesAtLargestTextSize() throws {
        let app = launchSample(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        openChat(in: app)
        remove("Lina Khoury, Yes!", leaving: "Lina Khoury, Removed by the board,", in: app)
        send("Oops", in: app)
        remove("You, Oops,", leaving: "You removed this message,", in: app)
        // Audit without the keyboard covering the conversation.
        app.terminate()
        app.launchArguments.removeFirst()
        app.launch()
        XCTAssertTrue(app.buttons["Messages"].firstMatch.waitForExistence(timeout: 12))
        openChat(in: app)
        XCTAssertTrue(message("You removed this message,", in: app).waitForExistence(timeout: 5))
        capture("Removed messages at largest text size")
        try app.performAccessibilityAudit(for: [.contrast, .textClipped, .sufficientElementDescription]) { issue in
            // Judge only the notes. The rest of the screen is the existing chat, and on iPad the inbox beside it.
            issue.element?.label.localizedCaseInsensitiveContains("removed") != true
        }
    }

    private func remove(_ label: String, leaving trace: String, in app: XCUIApplication) {
        message(label, in: app).press(forDuration: 1)
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["Delete"].tap()
        app.buttons["Delete message"].firstMatch.tap()
        XCTAssertTrue(message(trace, in: app).waitForExistence(timeout: 5), app.debugDescription)
    }

    private func launchSample(asMember: Bool = false, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extraArguments
        app.launch()
        let sample = app.buttons["explore-demo"]
        XCTAssertTrue(sample.waitForExistence(timeout: 15))
        for _ in 0..<4 where !sample.isHittable { app.swipeUp() }
        sample.tap()
        XCTAssertTrue(app.buttons["my-events"].waitForExistence(timeout: 10))
        if asMember {
            app.buttons["Clubs"].firstMatch.tap()
            app.buttons["select-club-menasa"].tap()
            let view = app.switches["member-view-toggle"].firstMatch
            reveal(view, in: app)
            view.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            app.buttons["Home"].firstMatch.tap()
            XCTAssertTrue(app.buttons["my-events"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["create-post"].exists)
        }
        return app
    }

    private func openChat(in app: XCUIApplication) {
        app.buttons["Messages"].firstMatch.tap()
        let room = app.descendants(matching: .any)["community-chat-menasa"].firstMatch
        XCTAssertTrue(room.waitForExistence(timeout: 8))
        room.tap()
        XCTAssertTrue(app.descendants(matching: .any)["community-chat-composer"].firstMatch.waitForExistence(timeout: 5))
    }

    private func send(_ text: String, in app: XCUIApplication) {
        let composer = app.descendants(matching: .any)["community-chat-composer"].firstMatch
        composer.tap()
        composer.typeText(text)
        app.buttons["community-chat-send"].tap()
        XCTAssertTrue(message("You, \(text),", in: app).waitForExistence(timeout: 5))
    }

    private func message(_ prefix: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func assertNoMenu(on trace: XCUIElement, in app: XCUIApplication) {
        trace.press(forDuration: 1)
        XCTAssertFalse(app.buttons["Copy"].waitForExistence(timeout: 1))
        XCTAssertFalse(app.buttons["Delete"].exists)
        XCTAssertFalse(app.buttons["Report"].exists)
    }

    private func acknowledge(in app: XCUIApplication) {
        let alert = app.alerts["Thanks for letting us know"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5), app.debugDescription)
        capture("Report acknowledgment")
        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        // An element is hittable as soon as an edge shows. A press lands on its middle, which must be clear of the tab bar.
        func inReach() -> Bool {
            guard element.exists, element.isHittable else { return false }
            let bar = app.tabBars.firstMatch
            return !bar.exists || bar.frame.minY < app.frame.midY || element.frame.midY < bar.frame.minY
        }
        for _ in 0..<8 where !inReach() { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(inReach(), app.debugDescription)
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
