import XCTest

@MainActor
final class PollTests: XCTestCase {
    func testChangeVoteAndRestoreAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["explore-demo"].tap()
        let first = app.buttons["poll-23ab0000-0000-4000-8000-000000000001-option-0"]
        let second = app.buttons["poll-23ab0000-0000-4000-8000-000000000001-option-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        XCTAssertTrue(first.wait(for: \.isSelected, toEqual: true, timeout: 3))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '5 votes'")).firstMatch.exists)
        XCTAssertTrue(second.wait(for: \.isEnabled, toEqual: true, timeout: 3))
        second.tap()
        XCTAssertTrue(second.wait(for: \.isSelected, toEqual: true, timeout: 3), app.debugDescription)
        XCTAssertFalse(first.isSelected)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '5 votes'")).firstMatch.exists)
        app.terminate()
        app.launchArguments.removeFirst()
        app.launch()
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertTrue(second.isSelected)
    }

    func testPublishNewPollAndRejectDuplicates() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["explore-demo"].tap()
        app.buttons["create-post"].tap()
        app.buttons["New poll"].tap()
        let prompt = app.descendants(matching: .any)["poll-prompt"]
        prompt.tap()
        prompt.typeText("Pick a day")
        let first = app.textFields["poll-option-1"]
        app.tapAfterTyping(first)
        first.typeText("Friday")
        let second = app.textFields["poll-option-2"]
        XCTAssertTrue(second.wait(for: \.isEnabled, toEqual: true, timeout: 3))
        app.tapAfterTyping(second)
        second.typeText("friday")
        let reply = app.staticTexts["account-reply"]
        XCTAssertTrue(reply.waitForExistence(timeout: 3))
        XCTAssertEqual(reply.label, "Give each option a different name.")
        app.tapAfterTyping(app.buttons["post-poll"])
        XCTAssertTrue(reply.waitForExistence(timeout: 3), "A duplicate can't be posted.")
        XCTAssertTrue(second.exists)
        second.typeText(" evening")
        XCTAssertTrue(reply.waitForNonExistence(timeout: 3))
        app.tapAfterTyping(app.buttons["post-poll"])
        XCTAssertTrue(app.staticTexts["Pick a day"].waitForExistence(timeout: 5))
    }

    func testFailedVoteSaysSoAndCanBeRepeated() throws {
        continueAfterFailure = false
        let service = LoopbackService(account: .init(email: "ada.moreno@example.com", id: "c0000000-0000-4000-8000-00000000aaaa",
                                                     name: "Ada Moreno", pass: "ada-pass"))
        service.hasPosts = true
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        let option = app.buttons["poll-" + LoopbackService.poll + "-option-0"]
        XCTAssertTrue(option.waitForExistence(timeout: 8), app.debugDescription)
        app.reveal(option)
        service.fail("vote_poll")
        option.tap()
        let reply = app.descendants(matching: .any)["account-reply"].firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertFalse(option.isSelected)
        app.reveal(reply)
        keep("Vote not saved")
        service.recover()
        option.tap()
        XCTAssertTrue(option.wait(for: \.isSelected, toEqual: true, timeout: 8), app.debugDescription)
        XCTAssertFalse(reply.exists)
    }
}
