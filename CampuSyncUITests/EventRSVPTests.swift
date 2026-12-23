import XCTest

/// The RSVP page answers a different question before the event, at the door and afterwards.
@MainActor
final class EventRSVPTests: XCTestCase {
    private let eventID = "b1000000-0000-4000-8000-000000000001"
    private let nextID = "b1000000-0000-4000-8000-000000000002"

    override func setUp() { continueAfterFailure = false }

    /// Opens the RSVP page for an event at a chosen point in time. The fixture enters through the
    /// argument domain, so the app reads it as an ordinary saved sample community.
    private func openRSVP(startsIn: TimeInterval, checkedIn: Bool = false, canceled: Bool = false,
                          extraArguments: [String] = []) throws -> XCUIApplication {
        let now = Date.now
        func event(_ id: String, _ title: String, _ start: Date) -> [String: Any] {
            ["id": id, "title": title, "summary": "Short films and a discussion.", "location": "Campus Cinema",
             "startsAt": start.timeIntervalSinceReferenceDate,
             "endsAt": start.addingTimeInterval(7200).timeIntervalSinceReferenceDate, "category": "Culture"]
        }
        var subject = event(eventID, "Cinema after dark", now.addingTimeInterval(startsIn))
        if canceled { subject["canceledAt"] = now.addingTimeInterval(-600).timeIntervalSinceReferenceDate }
        let year = Calendar.current.component(.year, from: now)
        let state: [String: Any] = [
            "club": ["id": "menasa", "name": "MENASA", "fullName": "MENASA", "about": "",
                     "accentHex": "#974A30", "secondaryHex": "#31675D"],
            "members": [["id": "demo-organizer", "name": "Noor Haddad", "kind": "student", "major": "Architecture",
                         "interests": [String](), "experience": "", "bio": "", "graduationTerm": "spring",
                         "graduationYear": year + 2, "classStanding": "junior"]],
            "events": [subject, event(nextID, "After graduation", now.addingTimeInterval(6 * 86_400))],
            "tickets": [["id": "ticket", "eventID": eventID, "checkedIn": checkedIn]],
            "myID": "demo-organizer", "isAdmin": true
        ]
        let hex = try JSONSerialization.data(withJSONObject: state).map { String(format: "%02x", $0) }.joined()
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-campusync.sample.v1", "<" + hex + ">"] + extraArguments
        app.launch()
        let explore = app.buttons["explore-demo"]
        XCTAssertTrue(explore.waitForExistence(timeout: 12))
        for _ in 0..<5 where !explore.isHittable { app.swipeUp() }
        explore.tap()
        let calendar = app.buttons["my-events"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 8))
        calendar.tap()
        let row = app.buttons["event-" + eventID]
        if startsIn < -7200 {
            XCTAssertTrue(app.buttons["Past"].waitForExistence(timeout: 5))
            app.buttons["Past"].tap()
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let view = app.buttons["View RSVP"]
        XCTAssertTrue(view.waitForExistence(timeout: 5))
        for _ in 0..<5 where !view.isHittable { app.swipeUp() }
        view.tap()
        XCTAssertTrue(app.navigationBars["Your RSVP"].waitForExistence(timeout: 5))
        return app
    }

    private func assertStatus(_ text: String, _ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let status = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'rsvp-status' AND label == %@", text)).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5), "Expected status \(text)", file: file, line: line)
    }

    private func assertClosed(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for label in ["Show member pass", "Cancel RSVP", "Add to Calendar"] {
            // The event page behind the sheet isn't in the hierarchy XCUITest exposes as hittable.
            XCTAssertFalse(app.buttons[label].firstMatch.exists && app.buttons[label].firstMatch.isHittable,
                           label + " should be gone", file: file, line: line)
        }
    }

    private func attach(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    func testPlanningKeepsPassCalendarAndConfirmedCancellation() throws {
        let app = try openRSVP(startsIn: 2 * 86_400)
        assertStatus("You’re going", app)
        attach("RSVP before the event")
        XCTAssertFalse(app.staticTexts["rsvp-pass-code"].exists, "The code appears once the doors are close.")
        XCTAssertTrue(app.staticTexts["In 2 days"].exists)

        app.buttons["Show member pass"].tap()
        XCTAssertTrue(app.staticTexts["member-pass-code"].waitForExistence(timeout: 5))
        app.navigationBars["Member pass"].buttons.firstMatch.tap()

        let cancel = app.buttons["Cancel RSVP"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        for _ in 0..<4 where !cancel.isHittable { app.swipeUp() }
        cancel.tap()
        let message = app.staticTexts["This releases your place at the event. You’ll keep your member pass."]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        app.buttons.matching(identifier: "Cancel RSVP").allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(app.buttons["RSVP"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Your RSVP"].exists)
    }

    func testCalendarEditorOpensWithTheEvent() throws {
        let app = try openRSVP(startsIn: 2 * 86_400)
        // The event page behind the sheet has the same button.
        let button = app.buttons.matching(identifier: "Add to Calendar").allElementsBoundByIndex.last { $0.isHittable }
        try XCTUnwrap(button).tap()
        let title = app.descendants(matching: .any)
            .matching(NSPredicate(format: "value == %@", "Cinema after dark")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 12))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Your RSVP"].waitForExistence(timeout: 5))
    }

    func testDoorShowsTheMemberCode() throws {
        let app = try openRSVP(startsIn: 1800)
        assertStatus("You’re going", app)
        let code = app.staticTexts["rsvp-pass-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        attach("RSVP at the door")
        let shown = code.label
        app.buttons["Show member pass"].tap()
        let full = app.staticTexts["member-pass-code"]
        XCTAssertTrue(full.waitForExistence(timeout: 5))
        XCTAssertEqual(full.label, shown)
    }

    func testCheckedIn() throws {
        let app = try openRSVP(startsIn: -600, checkedIn: true)
        assertStatus("Checked in", app)
        XCTAssertFalse(app.staticTexts["rsvp-pass-code"].exists)
        assertClosed(app)
    }

    func testAttendedOffersTheNextEvent() throws {
        let app = try openRSVP(startsIn: -3 * 86_400, checkedIn: true)
        assertStatus("Attended", app)
        assertClosed(app)
        let next = app.buttons["next-event-" + nextID]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        for _ in 0..<4 where !next.isHittable { app.swipeUp() }
        next.tap()
        XCTAssertTrue(app.buttons["RSVP"].waitForExistence(timeout: 5))
    }

    func testEndedWithoutCheckIn() throws {
        let app = try openRSVP(startsIn: -3 * 86_400)
        assertStatus("Ended", app)
        assertClosed(app)
    }

    func testCanceledEvent() throws {
        let app = try openRSVP(startsIn: 2 * 86_400, canceled: true)
        assertStatus("Event canceled", app)
        attach("RSVP for a canceled event")
        assertClosed(app)
    }

    func testLargestTextSize() throws {
        let app = try openRSVP(startsIn: 2 * 86_400, extraArguments:
            ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        assertStatus("You’re going", app)
        attach("RSVP at the largest text size")
        let cancel = app.buttons["Cancel RSVP"].firstMatch
        try audit(app)
        for _ in 0..<8 where !cancel.isHittable { app.swipeUp() }
        XCTAssertTrue(cancel.isHittable)
    }

    /// Contrast is sampled from the screen, so a line cut off or hidden by the edge of the sheet
    /// reads as low contrast. Only lines in full view are judged.
    private func audit(_ app: XCUIApplication) throws {
        let page = app.scrollViews.containing(.any, identifier: "rsvp-status").firstMatch.frame
        let bar = app.navigationBars["Your RSVP"].frame
        let visible = CGRect(x: page.minX, y: bar.maxY, width: page.width, height: page.maxY - bar.maxY)
        try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .textClipped]) { issue in
            guard let frame = issue.element?.frame else { return false }
            return issue.auditType == .contrast && !visible.contains(frame) && !bar.contains(frame)
        }
    }
}
