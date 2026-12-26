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
        XCTAssertTrue(app.staticTexts["saved-pass-note"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["saved-pass-note"].label, "Your pass works without a connection.")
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
        XCTAssertTrue(app.textFields["account-email"].waitForExistence(timeout: 30))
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
        XCTAssertTrue(app.textFields["account-email"].waitForExistence(timeout: 30))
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
        XCTAssertTrue(app.textFields["account-email"].waitForExistence(timeout: 30))
    }

    func testPassOpenedDuringSlowLoadingStaysOpenUntilDone() throws {
        let service = LoopbackService(account: first)
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        waitForPass(from: service, count: 1)
        app.terminate()

        // A normal launch never offers the pass on the way in.
        app.launch()
        let offer = app.buttons["Show member pass"]
        let home = app.buttons["home-member-pass"].firstMatch
        while !home.exists { XCTAssertFalse(offer.exists) }
        app.terminate()

        service.hold("club_catalog")
        app.launch()
        let progress = app.activityIndicators["Opening CampuSync…"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 10))
        let position = progress.frame
        XCTAssertTrue(offer.waitForExistence(timeout: 10))
        RunLoop.current.run(until: .now + 0.5)
        XCTAssertEqual(progress.frame, position, "The button appears without moving anything.")
        XCTAssertEqual(offer.frame.height, 44, accuracy: 0.5)
        capture("Slow launch offers the pass")
        offer.tap()
        let code = app.staticTexts["member-pass-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))

        let loads = service.calls("snapshot").count
        service.release()
        let loaded = NSPredicate { _, _ in service.calls("snapshot").count > loads }
        wait(for: [expectation(for: loaded, evaluatedWith: nil)], timeout: 10)
        XCTAssertFalse(code.waitForNonExistence(timeout: 3), "The pass stays up for the organizer’s scan.")
        app.buttons["Done"].tap()
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        home.tap()
        XCTAssertTrue(code.waitForExistence(timeout: 5), "The app works as usual afterward.")
    }

    func testPassStaysOpenWhenSlowLoadingFails() throws {
        let service = LoopbackService(account: first)
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        waitForPass(from: service, count: 1)
        app.terminate()

        // The service is reachable but failing, so the note can't blame the member's connection.
        service.account.pass = nil
        service.hold("club_catalog")
        app.launch()
        XCTAssertTrue(app.buttons["Show member pass"].waitForExistence(timeout: 15))
        app.buttons["Show member pass"].tap()
        let code = app.staticTexts["member-pass-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["saved-pass-note"].waitForExistence(timeout: 5))
        service.release(failing: true)
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 3), "Nothing covers the pass.")
        XCTAssertTrue(code.isHittable)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Couldn’t load your club."].exists)
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 2), "The screen explains the failure once.")
        XCTAssertFalse(app.staticTexts["Unavailable"].exists, "Nobody needs the server’s own words.")
        XCTAssertTrue(app.buttons["Show member pass"].exists)
    }

    func testLinkWaitsForAPassOpenedDuringSlowLoading() throws {
        let service = LoopbackService(account: first)
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        waitForPass(from: service, count: 1)
        app.terminate()

        service.hold("club_catalog")
        app.launch()
        XCTAssertTrue(app.buttons["Show member pass"].waitForExistence(timeout: 15))
        app.open(try XCTUnwrap(URL(string: "campusync://join/" + LoopbackService.otherClub)))
        XCTAssertTrue(app.buttons["Show member pass"].waitForExistence(timeout: 15))
        app.buttons["Show member pass"].tap()
        let code = app.staticTexts["member-pass-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        service.release()
        XCTAssertFalse(code.waitForNonExistence(timeout: 4))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Rooftop Astronomy"].waitForExistence(timeout: 8), app.debugDescription)
    }

    func testSlowLoadingOffersNothingWithoutASavedPassOrInTheSample() throws {
        let service = LoopbackService(account: second)
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        waitForPass(from: service, count: 1)
        app.terminate()
        service.hold("club_catalog")
        app.launch()
        XCTAssertFalse(app.buttons["Show member pass"].waitForExistence(timeout: 7))
        XCTAssertTrue(app.staticTexts["Opening CampuSync…"].firstMatch.exists)
        service.account = LoopbackService.Account(email: second.email, id: second.id, name: second.name, pass: "FEDCBA9876543210")
        service.release()
        waitForPass(from: service, count: 2)
        app.terminate()

        service.hold("club_catalog")
        app.launchArguments += ["-campusync.mode", "sample"]
        app.launch()
        XCTAssertFalse(app.buttons["Show member pass"].waitForExistence(timeout: 7))
        XCTAssertTrue(app.staticTexts["Opening CampuSync…"].firstMatch.exists)
    }

    func testTryingAgainExplainsAFailureAndThenOpensTheClub() throws {
        let service = LoopbackService(account: first)
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        waitForPass(from: service, count: 1)
        app.terminate()
        service.fail("club_catalog")
        app.launch()
        let again = app.buttons["Try again"]
        XCTAssertTrue(again.waitForExistence(timeout: 15))

        service.hold("club_catalog")
        again.tap()
        XCTAssertTrue(app.buttons["Trying again…"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Couldn’t load your club."].exists, "The screen stays while it tries.")
        service.release(failing: true)
        let reply = app.staticTexts["account-reply"]
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        XCTAssertTrue(reply.label.hasPrefix("Still no answer."), reply.label)
        XCTAssertFalse(app.alerts.firstMatch.exists)

        service.recover()
        again.tap()
        XCTAssertTrue(app.buttons["home-member-pass"].firstMatch.waitForExistence(timeout: 10))
    }

    private func launchOffline(_ app: XCUIApplication) {
        app.launch()
        XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 2), "The screen explains the failure once.")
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
