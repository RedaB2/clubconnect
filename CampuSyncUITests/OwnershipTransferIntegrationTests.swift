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
        app.buttons[incomingName].tap()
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
        app.buttons[ownerName].tap()
        let remove = app.buttons["Remove admin " + ownerName]
        XCTAssertTrue(remove.waitForExistence(timeout: 8))
        remove.tap()
        XCTAssertTrue(app.staticTexts["No additional admins"].waitForExistence(timeout: 8))
    }

    private func signIn(_ app: XCUIApplication, email: String, code: String) {
        let returning = app.buttons["returning-sign-in"]
        XCTAssertTrue(returning.waitForExistence(timeout: 12))
        returning.tap()
        let address = app.textFields["account-email"]
        address.tap()
        address.typeText(email)
        app.buttons["I already have a code"].tap()
        let otp = app.textFields["account-otp"]
        otp.tap()
        otp.typeText(code)
        app.buttons["Verify email"].tap()
        XCTAssertTrue(app.tabBars.buttons["Clubs"].waitForExistence(timeout: 14))
    }
}
