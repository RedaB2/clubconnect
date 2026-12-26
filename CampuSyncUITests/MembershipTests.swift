import XCTest

/// Leaving a club, and organizers removing members. Everyone here is fictional.
@MainActor
final class MembershipTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testMemberLeavesAClub() throws {
        let service = try service()
        let app = XCUIApplication()
        app.signIn(to: service)
        app.openClub()
        let leave = app.buttons["leave-club"]
        app.reveal(leave)
        keep("Leave a club")
        leave.tap()
        XCTAssertTrue(app.buttons["Leave club"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        keep("Confirm leaving")
        XCTAssertTrue(service.calls("leave_club").isEmpty, "Nothing happens before the question is answered")

        // A failure keeps the membership and says why.
        service.fail("leave_club")
        app.buttons["Leave club"].firstMatch.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 8), app.debugDescription)
        keep("Leaving failed")
        alert.buttons.firstMatch.tap()
        XCTAssertTrue(leave.waitForExistence(timeout: 5))
        service.recover()
        leave.tap()
        app.buttons["Leave club"].firstMatch.tap()

        // The other club opens, and the one that was left is gone from the list.
        XCTAssertTrue(app.buttons["Switch club, Rooftop Astronomy"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(service.calls("leave_club").last?["c"] as? String, "menasa")
        app.openTab("Clubs")
        XCTAssertTrue(app.buttons["select-club-" + LoopbackService.otherClub].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["select-club-menasa"].exists)
        keep("Clubs after leaving")
    }

    func testLeavingTheOnlyClubOpensTheClubList() throws {
        let service = try service()
        service.removeAccount(from: LoopbackService.otherClub)
        let app = XCUIApplication()
        app.signIn(to: service)
        app.openClub()
        app.reveal(app.buttons["leave-club"])
        app.buttons["leave-club"].tap()
        app.buttons["Leave club"].firstMatch.tap()
        XCTAssertTrue(app.buttons["leave-club"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'MENASA'")).firstMatch.waitForExistence(timeout: 8),
                      app.debugDescription)
        keep("After leaving the only club")
    }

    func testRemovedMemberIsTold() throws {
        let service = try service()
        let app = XCUIApplication()
        app.signIn(to: service)
        service.removeAccount(from: "menasa")
        XCUIDevice.shared.press(.home)
        app.activate()
        let alert = app.alerts.firstMatch
        if !alert.waitForExistence(timeout: 5) { app.swipeDown() }
        XCTAssertTrue(alert.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(alert.label.contains("no longer a member of MENASA") || alert.staticTexts["You’re no longer a member of MENASA."].exists,
                      app.debugDescription)
        keep("Removed by an organizer")
        alert.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Switch club, Rooftop Astronomy"].waitForExistence(timeout: 8), app.debugDescription)
    }

    func testOrganizerRemovesAMemberAndLetsThemBackIn() throws {
        let service = try service()
        service.ownsClubs = true
        let app = XCUIApplication()
        app.signIn(to: service)
        app.openMember(LoopbackService.peer)
        let remove = app.buttons["remove-member"]
        app.reveal(remove)
        keep("Organizer view of a profile")
        service.fail("remove_member")
        remove.tap()
        XCTAssertTrue(app.buttons["Remove"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        keep("Confirm removing")
        app.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["account-reply"].firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        service.recover()
        remove.tap()
        app.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(app.buttons["member-" + LoopbackService.peer].waitForNonExistence(timeout: 10))
        XCTAssertTrue(remove.waitForNonExistence(timeout: 5), "The profile closes with the membership")
        XCTAssertEqual(service.calls("remove_member").last?["person"] as? String, LoopbackService.peer)
        XCTAssertTrue(app.buttons["member-" + service.account.id].waitForExistence(timeout: 5), app.debugDescription)
        keep("People after a removal")

        app.openClub()
        let removed = app.buttons["Removed members"]
        app.reveal(removed)
        removed.tap()
        let back = app.buttons["Let back in, Mina Saab"]
        XCTAssertTrue(back.waitForExistence(timeout: 8), app.debugDescription)
        keep("Removed members")
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 8))
        XCTAssertEqual(service.calls("readmit_member").last?["person"] as? String, LoopbackService.peer)
        keep("Nobody removed")
    }

    func testOwnerIsToldToHandTheClubOver() {
        let app = XCUIApplication()
        app.openSample()
        app.openClub()
        let note = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'You own this club.'")).firstMatch
        app.reveal(note)
        XCTAssertFalse(app.buttons["leave-club"].exists)
        keep("Owner can't leave")
    }

    func testRemovedMembersAtLargestTextInTheDark() throws {
        let app = XCUIApplication()
        app.openSample(extraArguments: ["-CampuSyncDarkAppearance", "-UIPreferredContentSizeCategoryName",
                                        "UICTContentSizeCategoryAccessibilityXXXL"])
        app.openMember("demo-omar")
        app.reveal(app.buttons["remove-member"])
        keep("Organizer actions, largest text, dark")
        app.buttons["remove-member"].tap()
        app.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(app.buttons["remove-member"].waitForNonExistence(timeout: 8))
        app.openClub()
        app.reveal(app.buttons["Removed members"])
        app.buttons["Removed members"].tap()
        XCTAssertTrue(app.buttons["Let back in, Omar Benali"].waitForExistence(timeout: 5), app.debugDescription)
        keep("Removed members, largest text, dark")
        try auditSheet(app)
        app.reveal(app.buttons["Let back in, Omar Benali"])
        keep("Removed person, largest text, dark")
        try auditSheet(app)
    }

    private func service() throws -> LoopbackService {
        let service = LoopbackService(account: .init(email: "ada.moreno@example.com", id: "c0000000-0000-4000-8000-00000000aaaa",
                                                     name: "Ada Moreno", pass: "ada-pass"))
        try service.start()
        addTeardownBlock { service.stop() }
        return service
    }
}
