import XCTest

@MainActor
final class SignInCodeTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testEmailedCodeSignsInAfterAMistypedOne() throws {
        let service = LoopbackService(account: .init(email: "first@usc.edu", id: "c1000000-0000-4000-8000-000000000001",
                                                     name: "Rania Fares", pass: "0123456789ABCDEF"))
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.launchEnvironment["CAMPUSYNC_LOCAL_API_URL"] = service.url
        app.launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let returning = app.buttons["returning-sign-in"]
        XCTAssertTrue(returning.waitForExistence(timeout: 12))
        returning.tap()
        let address = app.textFields["account-email"]
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        address.tap()
        address.typeText("First@usc.edu")
        app.buttons["Email me a code"].tap()

        let code = app.textFields["account-otp"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        // Asking for a callback or a challenge would bring back an email link.
        let request = try XCTUnwrap(service.calls("otp").first)
        XCTAssertEqual(request as? [String: String], ["email": "first@usc.edu"])
        XCTAssertNil(service.query("otp"))

        code.tap()
        code.typeText("000000")
        app.buttons["Verify email"].tap()
        XCTAssertTrue(app.staticTexts["Sign-in error. That code didn’t work. Check the latest email, or send a new code."].waitForExistence(timeout: 5))
        code.tap()
        code.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + LoopbackService.code)
        app.buttons["Verify email"].tap()
        XCTAssertTrue(app.buttons["home-member-pass"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
    }
}
