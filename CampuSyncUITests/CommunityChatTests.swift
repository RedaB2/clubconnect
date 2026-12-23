import XCTest

@MainActor
final class CommunityChatTests: XCTestCase {
    func testCommunityMessagePersistsOutsideDirectThreads() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let sample = app.buttons["explore-demo"]
        XCTAssertTrue(sample.waitForExistence(timeout: 12))
        sample.tap()

        let messages = app.buttons["Messages"].firstMatch
        XCTAssertTrue(messages.waitForExistence(timeout: 8))
        messages.tap()
        let room = app.descendants(matching: .any)["community-chat-menasa"].firstMatch
        let direct = app.descendants(matching: .any)["conversation-menasa-demo-yasmin"].firstMatch
        XCTAssertTrue(room.waitForExistence(timeout: 5))
        XCTAssertTrue(direct.waitForExistence(timeout: 5))
        XCTAssertLessThan(room.frame.minY, direct.frame.minY)
        room.tap()

        let composer = app.descendants(matching: .any)["community-chat-composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["Choose photo"].exists)
        let send = app.buttons["community-chat-send"]
        XCTAssertFalse(send.isEnabled)
        let body = "See you all in the courtyard!"
        composer.tap()
        composer.typeText(body)
        XCTAssertTrue(send.isEnabled)
        send.tap()
        let sent = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "You, \(body),")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 5))
        XCTAssertFalse(send.isEnabled)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "MENASA community conversation"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(messages.waitForExistence(timeout: 12))
        messages.tap()
        XCTAssertTrue(direct.waitForExistence(timeout: 5))
        XCTAssertFalse(direct.label.contains(body))
        XCTAssertTrue(room.waitForExistence(timeout: 5))
        XCTAssertTrue(room.label.contains(body), room.label)
        room.tap()
        XCTAssertTrue(sent.waitForExistence(timeout: 5))
    }
}
