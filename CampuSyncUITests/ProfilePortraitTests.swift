import XCTest

@MainActor
final class ProfilePortraitTests: XCTestCase {
    private func openSample(tab: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let explore = app.buttons["explore-demo"]
        XCTAssertTrue(explore.waitForExistence(timeout: 12))
        explore.tap()
        app.descendants(matching: .any)[tab].firstMatch.tap()
        return app
    }

    private func assertPortrait(_ app: XCUIApplication, isExpanded: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let value = isExpanded ? "Expanded" : "Collapsed"
        let match = NSPredicate(format: "identifier == %@ AND value == %@", "profile-portrait", value)
        XCTAssertTrue(app.buttons.matching(match).firstMatch.waitForExistence(timeout: 5),
                      "Expected a \(value.lowercased()) profile photo", file: file, line: line)
    }

    func testMyPortraitTogglesAndKeepsProfileActionsAvailable() {
        let app = openSample(tab: "Profile")
        assertPortrait(app, isExpanded: false)
        let portrait = app.buttons["profile-portrait"]
        let originalWidth = portrait.frame.width
        portrait.tap()
        assertPortrait(app, isExpanded: true)
        XCTAssertGreaterThan(portrait.frame.width, originalWidth)
        XCTAssertTrue(app.staticTexts["Noor Haddad"].firstMatch.exists)
        XCTAssertTrue(app.buttons["show-member-pass"].isHittable)
        XCTAssertTrue(app.buttons["Edit profile"].isHittable)
        portrait.tap()
        assertPortrait(app, isExpanded: false)
        XCTAssertEqual(portrait.frame.width, originalWidth, accuracy: 1)
        app.buttons["show-member-pass"].tap()
        XCTAssertTrue(app.staticTexts["member-pass-code"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["Edit profile"].tap()
        XCTAssertTrue(app.buttons["edit-interests"].waitForExistence(timeout: 5))
    }

    func testRemovingExpandedPhotoRestoresInitials() {
        let app = openSample(tab: "Profile")
        let portrait = app.buttons["profile-portrait"]
        XCTAssertTrue(portrait.waitForExistence(timeout: 5))
        portrait.tap()
        assertPortrait(app, isExpanded: true)
        app.buttons["Edit profile"].tap()
        app.buttons["Remove photo"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Noor Haddad"].waitForExistence(timeout: 5))
        XCTAssertFalse(portrait.exists)
        XCTAssertTrue(app.buttons["show-member-pass"].isHittable)
    }

    func testRecommendationPortraitTogglesAndMessageOpens() {
        let app = openSample(tab: "People")
        app.buttons["recommendation-demo-omar"].firstMatch.tap()
        assertPortrait(app, isExpanded: false)
        let portrait = app.buttons["profile-portrait"]
        portrait.tap()
        assertPortrait(app, isExpanded: true)
        XCTAssertTrue(app.staticTexts["Omar Benali"].firstMatch.exists)
        portrait.tap()
        assertPortrait(app, isExpanded: false)
        let message = app.buttons["Message"]
        if !message.isHittable { portrait.swipeUp() }
        message.tap()
        let composer = app.descendants(matching: .any)["Message to Omar Benali"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
    }

    func testPullDownExpandsAndUpwardDragCollapsesPortrait() {
        let app = openSample(tab: "Profile")
        assertPortrait(app, isExpanded: false)
        let portrait = app.buttons["profile-portrait"]
        let start = portrait.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        start.press(forDuration: 0.1, thenDragTo: end)
        assertPortrait(app, isExpanded: true)
        let bottom = portrait.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        let top = portrait.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        bottom.press(forDuration: 0.1, thenDragTo: top)
        assertPortrait(app, isExpanded: false)
    }
}
