import XCTest

/// RSVP counts and lists for organizers. Everyone here is fictional.
@MainActor
final class AttendanceTests: XCTestCase {
    private let mixer = "a1000000-0000-4000-8000-000000000001"

    override func setUpWithError() throws { continueAfterFailure = false }

    func testOrganizerSeesWhoIsComing() {
        let app = XCUIApplication()
        app.openSample()
        openEvent(mixer, in: app)
        let row = app.buttons["event-attendance"]
        app.reveal(row)
        XCTAssertTrue(row.label.contains("3 RSVPs"), row.label)
        keep("Event page for an organizer")
        row.tap()
        XCTAssertTrue(app.message("Omar Benali").waitForExistence(timeout: 5), app.debugDescription)
        keep("RSVP list")
        let search = app.searchFields["Find a member"]
        search.tap()
        search.typeText("lina")
        XCTAssertTrue(app.message("Lina Khoury").waitForExistence(timeout: 5))
        XCTAssertTrue(app.message("Omar Benali").waitForNonExistence(timeout: 5))
        search.typeText("zz")
        XCTAssertTrue(app.staticTexts["Nobody found"].waitForExistence(timeout: 5))
        keep("RSVP search without a match")
    }

    func testMembersDoNotSeeRSVPs() {
        let app = XCUIApplication()
        app.openSample(asMember: true)
        openEvent(mixer, in: app)
        XCTAssertTrue(app.staticTexts["Coffee at the Majlis"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["event-attendance"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'RSVPs'")).firstMatch.exists)
    }

    func testListRecoversFromAFailure() throws {
        let service = LoopbackService(account: .init(email: "ada.moreno@example.com", id: "c0000000-0000-4000-8000-00000000aaaa",
                                                     name: "Ada Moreno", pass: "ada-pass"))
        service.ownsClubs = true
        service.hasPosts = true
        try service.start()
        addTeardownBlock { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        openEvent(LoopbackService.event, in: app)
        let row = app.buttons["event-attendance"]
        app.reveal(row)
        XCTAssertTrue(row.label.contains("1 RSVP · 1 checked in"), row.label)
        service.fail("event_attendees")
        row.tap()
        let retry = app.buttons["Try again"]
        XCTAssertTrue(retry.waitForExistence(timeout: 8), app.debugDescription)
        keep("RSVP list failed")
        service.recover()
        retry.tap()
        XCTAssertTrue(app.message("Mina Saab").waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertFalse(retry.exists)
        keep("RSVP list after a retry")
    }

    func testListAtLargestTextInTheDark() throws {
        let app = XCUIApplication()
        app.openSample(extraArguments: ["-CampuSyncDarkAppearance", "-UIPreferredContentSizeCategoryName",
                                        "UICTContentSizeCategoryAccessibilityXXXL"])
        openEvent(mixer, in: app)
        app.reveal(app.buttons["event-attendance"])
        keep("RSVP total, largest text, dark")
        app.buttons["event-attendance"].tap()
        XCTAssertTrue(app.message("Lina Khoury").waitForExistence(timeout: 5), app.debugDescription)
        keep("RSVP list, largest text, dark")
        try auditSheet(app)
    }

    private func openEvent(_ id: String, in app: XCUIApplication) {
        app.openTab("Home")
        let card = app.buttons["event-" + id]
        XCTAssertTrue(card.waitForExistence(timeout: 8), app.debugDescription)
        app.reveal(card)
        card.tap()
    }
}
