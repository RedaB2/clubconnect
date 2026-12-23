import XCTest

@MainActor
final class OfflinePassTests: XCTestCase {
    private let first = LoopbackService.Account(email: "first@usc.edu", id: "c1000000-0000-4000-8000-000000000001",
                                                name: "Rania Fares", pass: "0123456789ABCDEF")
    private let second = LoopbackService.Account(email: "second@usc.edu", id: "c1000000-0000-4000-8000-000000000002",
                                                 name: "Jad Mansour", pass: nil)

    override func setUpWithError() throws { continueAfterFailure = false }

    func testPassOpensOfflineUntilSignOutAndStaysWithItsAccount() throws {
        let service = LoopbackService(account: first)
        try service.start()
        let app = XCUIApplication()
        app.signIn(to: service)
        // The pass is saved in the background. This member never opens it while connected.
        waitForPass(from: service, count: 1)

        app.terminate()
        service.stop()
        launchOffline(app)
        capture("Offline launch with a saved pass")
        app.buttons["Show member pass"].tap()
        let code = app.staticTexts["member-pass-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertEqual(code.label, "0123-4567-89AB-CDEF")
        XCTAssertTrue(app.staticTexts["Rania Fares"].exists)
        XCTAssertTrue(app.staticTexts["saved-pass-note"].waitForExistence(timeout: 5), "An unrefreshed pass says so.")
        XCTAssertFalse(app.buttons["add-member-to-wallet"].exists)
        capture("Saved pass offline")

        // Back online, the same screen shows a current pass without the note.
        app.buttons["Done"].tap()
        try service.start()
        app.buttons["Show member pass"].tap()
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["saved-pass-note"].waitForExistence(timeout: 2))
        app.buttons["Done"].tap()
        service.stop()

        app.buttons["Sign out"].tap()
        XCTAssertTrue(app.buttons["returning-sign-in"].waitForExistence(timeout: 30))
        app.terminate()

        // The next account has no pass of its own yet and must not see the previous one.
        service.account = second
        try service.start()
        app.signIn(to: service)
        waitForPass(from: service, count: 3)
        app.terminate()
        service.stop()
        launchOffline(app)
        XCTAssertFalse(app.buttons["Show member pass"].exists)
        capture("Offline launch without a saved pass")
        app.buttons["Sign out"].tap()
        XCTAssertTrue(app.buttons["returning-sign-in"].waitForExistence(timeout: 30))
    }

    func testRefusedPassIsForgotten() throws {
        let service = LoopbackService(account: first)
        try service.start()
        let app = XCUIApplication()
        app.signIn(to: service)
        waitForPass(from: service, count: 1)
        app.terminate()

        service.refuse("my_member_pass")
        app.launch()
        waitForPass(from: service, count: 2)
        app.terminate()
        service.stop()
        launchOffline(app)
        XCTAssertFalse(app.buttons["Show member pass"].exists)
        app.buttons["Sign out"].tap()
        XCTAssertTrue(app.buttons["returning-sign-in"].waitForExistence(timeout: 30))
    }

    private func launchOffline(_ app: XCUIApplication) {
        app.launch()
        let alert = app.alerts["CampuSync"]
        XCTAssertTrue(alert.waitForExistence(timeout: 15))
        alert.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 5))
    }

    private func waitForPass(from service: LoopbackService, count: Int) {
        let requested = NSPredicate { _, _ in service.calls("my_member_pass").count >= count }
        wait(for: [expectation(for: requested, evaluatedWith: nil)], timeout: 15)
        // Let the app store the reply before it is terminated.
        RunLoop.current.run(until: .now + 1)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
