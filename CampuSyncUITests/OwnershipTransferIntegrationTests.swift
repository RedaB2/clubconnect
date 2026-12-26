import XCTest

@MainActor
final class OwnershipTransferIntegrationTests: XCTestCase {
    /// Both disposable accounts are current students in the same club. The first owns it.
    func testNewPresidentAcceptsAndManagesAdminsInTheirOwnSession() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        guard let clubID = env["CC_TRANSFER_CLUB_ID"], let clubName = env["CC_TRANSFER_CLUB_NAME"],
              let ownerEmail = env["CC_TRANSFER_OWNER_EMAIL"], let ownerCode = env["CC_TRANSFER_OWNER_CODE"],
              let incomingEmail = env["CC_TRANSFER_RECIPIENT_EMAIL"], let incomingCode = env["CC_TRANSFER_RECIPIENT_CODE"],
              let ownerName = env["CC_TRANSFER_OWNER_NAME"], let incomingName = env["CC_TRANSFER_RECIPIENT_NAME"] else {
            throw XCTSkip("This test needs two disposable accounts and a club dedicated to ownership transfer.")
        }
        let app = XCUIApplication()
        app.launchEnvironment["CAMPUSYNC_LOCAL_API_URL"] = env["CC_ONBOARDING_PROJECT_URL"]
        app.launchArguments = ["-CampuSyncFreshDemo"]
        app.launch()
        signIn(app, email: ownerEmail, code: ownerCode)
        app.tabBars.buttons["Clubs"].tap()
        app.buttons["select-club-" + clubID].tap()
        let leadership = app.buttons["Club leadership"]
        for _ in 0..<5 where !leadership.isHittable { app.swipeUp() }
        leadership.tap()
        app.buttons["Choose successor"].tap()
        app.person(incomingName).tap()
        app.buttons["Offer ownership"].tap()
        XCTAssertTrue(app.staticTexts["Waiting for " + incomingName + " to accept."].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Add admin"].exists)
        app.buttons["Done"].tap()
        app.tabBars.buttons["Profile"].tap()
        let signOut = app.buttons["Sign out"]
        for _ in 0..<5 where !signOut.isHittable { app.swipeUp() }
        signOut.tap()

        signIn(app, email: incomingEmail, code: incomingCode)
        app.buttons[clubName + " · Review ownership offer"].tap()
        app.buttons["review-ownership-accept"].tap()
        app.buttons["Become owner"].tap()
        XCTAssertTrue(app.buttons["Add admin"].waitForExistence(timeout: 8))
        app.buttons["Add admin"].tap()
        app.person(ownerName).tap()
        let remove = app.buttons["Remove admin " + ownerName]
        XCTAssertTrue(remove.waitForExistence(timeout: 8))
        remove.tap()
        app.buttons["Remove admin"].tap()
        XCTAssertTrue(app.staticTexts["No additional admins"].waitForExistence(timeout: 8))
    }

    private func signIn(_ app: XCUIApplication, email: String, code: String) {
        let address = app.textFields["account-email"]
        XCTAssertTrue(address.waitForExistence(timeout: 12))
        address.tap()
        address.typeText(email)
        app.buttons["I already have a code"].tap()
        let otp = app.textFields["account-otp"]
        XCTAssertTrue(otp.waitForExistence(timeout: 5))
        otp.typeText(code)
        XCTAssertTrue(app.tabBars.buttons["Clubs"].waitForExistence(timeout: 14))
    }
}
