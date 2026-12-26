import XCTest

@MainActor
final class PilotFlowTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "These flows exercise the iPhone tab bar and compact navigation.")
        continueAfterFailure = false
    }

    func testOrganizerPublishesEventAndChecksInMember() throws {
        let app = launchDemo()
        app.tabBars.buttons["Home"].tap()
        app.buttons["my-events"].tap()
        XCTAssertTrue(app.buttons["Create event"].waitForExistence(timeout: 5))
        attachScreenshot("Events on iPhone")

        app.buttons["Create event"].tap()
        app.textFields["Event title"].tap()
        app.textFields["Event title"].typeText("Pilot coffee hour")
        app.textFields["Location"].tap()
        app.textFields["Location"].typeText("Student Union")
        app.tapAfterTyping(app.buttons["Publish"])

        XCTAssertTrue(app.staticTexts["Pilot coffee hour"].waitForExistence(timeout: 5))
        app.buttons["RSVP"].tap()
        app.buttons["Show member pass"].tap()
        let ticketCode = app.descendants(matching: .any)["member-pass-code"].firstMatch
        XCTAssertTrue(ticketCode.waitForExistence(timeout: 5))
        let walletStatus = app.descendants(matching: .any)["wallet-status"].firstMatch
        XCTAssertTrue(walletStatus.exists, "The offline fixture should explain how to get a Wallet pass.")
        let code = ticketCode.label.isEmpty ? (try XCTUnwrap(ticketCode.value as? String)) : ticketCode.label
        XCTAssertFalse(code.isEmpty)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Done"].tap()

        app.buttons["Manage event"].tap()
        app.buttons["Check in members"].tap()
        let field = app.textFields["Member code"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(code)
        app.tapAfterTyping(app.buttons["Look up member"])
        let status = app.descendants(matching: .any)["member-rsvp-status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "RSVP confirmed")
        app.buttons["Check in member"].tap()
        XCTAssertTrue(app.staticTexts["Noor Haddad"].waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Checked in")
        app.buttons["Done"].tap()

        app.buttons["View RSVP"].tap()
        XCTAssertTrue(app.staticTexts["Checked in"].waitForExistence(timeout: 5))
        XCTAssertFalse(ticketCode.exists)
    }

    func testCancelEventClosesCheckIn() {
        let app = launchDemo()
        let event = app.buttons["event-a1000000-0000-4000-8000-000000000001"]
        event.tap()
        app.buttons["RSVP"].tap()
        XCTAssertTrue(app.buttons["Show member pass"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["Manage event"].tap()
        app.buttons["Cancel event"].tap()
        app.buttons["Cancel event"].tap()
        XCTAssertTrue(app.staticTexts["Event canceled"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Manage event"].exists)
        XCTAssertFalse(app.buttons["Add to Calendar"].exists)
        app.buttons["View RSVP"].tap()
        XCTAssertTrue(app.navigationBars["Your RSVP"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Show member pass"].exists)
        XCTAssertFalse(app.buttons["Cancel RSVP"].exists)
        app.buttons["Done"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["my-events"].tap()
        XCTAssertTrue(app.navigationBars["My events"].waitForExistence(timeout: 5))
        attachScreenshot("Canceled RSVP in My events")
        XCTAssertTrue(app.buttons["event-a1000000-0000-4000-8000-000000000001"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(event.label.contains("Canceled"))
    }

    func testProfileChangesAppearInDirectory() {
        let app = launchDemo()
        app.tabBars.buttons["Profile"].tap()
        app.buttons["Edit profile"].tap()
        let major = app.textFields["Major"]
        XCTAssertTrue(major.waitForExistence(timeout: 5))
        major.tap()
        major.typeText(" and Design")
        app.tapAfterTyping(app.buttons["Save"])
        XCTAssertTrue(app.staticTexts["Architecture and Design"].waitForExistence(timeout: 5))

        app.tabBars.buttons["People"].tap()
        app.buttons["Alumni"].tap()
        let alumni = app.descendants(matching: .any)["member-demo-yasmin"].firstMatch
        XCTAssertTrue(alumni.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["member-demo-organizer"].firstMatch.exists)
        alumni.tap()
        XCTAssertTrue(app.navigationBars["Member profile"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Yasmin Mansour"].exists)

        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Students"].tap()
        let student = app.descendants(matching: .any)["member-demo-organizer"].firstMatch
        XCTAssertTrue(student.waitForExistence(timeout: 5))
        student.tap()
        XCTAssertTrue(app.staticTexts["Architecture and Design"].waitForExistence(timeout: 5))
    }

    func testGraduationProfileAndAlumniDirectory() throws {
        let app = launchDemo()
        app.tabBars.buttons["Profile"].tap()
        let name = app.staticTexts["Noor Haddad"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.frame.midX, app.frame.midX, accuracy: 3)
        attachScreenshot("Centered member profile")

        app.buttons["Edit profile"].tap()
        let year = app.textFields["graduation-year-input"]
        app.scroll(to: year, above: app.buttons["Save"])
        XCTAssertTrue(year.waitForExistence(timeout: 5), app.debugDescription)
        let existingYear = try XCTUnwrap(year.value as? String)
        year.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        year.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existingYear.count))
        year.typeText("2004")
        XCTAssertEqual(year.value as? String, "2004")
        app.tapAfterTyping(app.buttons["Save"])
        XCTAssertTrue(app.staticTexts["Alumni"].waitForExistence(timeout: 5))

        app.tabBars.buttons["People"].tap()
        app.buttons["Students"].tap()
        let changedMember = app.descendants(matching: .any)["member-demo-organizer"].firstMatch
        XCTAssertFalse(changedMember.exists)
        app.buttons["Alumni"].tap()
        XCTAssertTrue(changedMember.waitForExistence(timeout: 5))
        changedMember.tap()
        XCTAssertTrue(app.staticTexts["Noor Haddad"].waitForExistence(timeout: 5))
    }

    func testCalendarEditorContainsSelectedEvent() {
        let app = launchDemo()
        app.tabBars.buttons["Home"].tap()
        app.buttons["event-a1000000-0000-4000-8000-000000000001"].tap()
        app.buttons["Add to Calendar"].tap()

        let titleField = app.descendants(matching: .any)
            .matching(NSPredicate(format: "value == %@", "Coffee at the Majlis")).firstMatch
        XCTAssertTrue(titleField.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["Cancel"].exists)
    }

    func testDarkModeEventDetailAccessibility() throws {
        let app = launchDemo(extraArguments: ["-CampuSyncDarkAppearance"])
        app.tabBars.buttons["Home"].tap()
        app.buttons["event-a1000000-0000-4000-8000-000000000001"].tap()
        XCTAssertTrue(app.buttons["RSVP"].waitForExistence(timeout: 5))
        attachScreenshot("Event detail in dark mode")
        XCTAssertLessThan(try pageBrightness(), 0.3, "The page must really be dark for this audit to mean anything.")
        try auditVisibleControls(in: app)
    }

    func testLargeTextEventNavigationAndAccessibility() throws {
        let app = launchDemo(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        app.tabBars.buttons["Home"].tap()
        app.buttons["my-events"].tap()
        XCTAssertTrue(app.buttons["event-filter-menu"].waitForExistence(timeout: 5))
        attachScreenshot("Events at largest accessibility size")
        try auditVisibleControls(in: app)

        let coffee = app.buttons["event-a1000000-0000-4000-8000-000000000001"]
        XCTAssertTrue(coffee.exists)
        coffee.tap()
        XCTAssertTrue(app.buttons["RSVP"].waitForExistence(timeout: 5))
        try auditVisibleControls(in: app)
    }

    /// Text that runs under the RSVP bar or the tab bar blends with it, which the audit reports as poor contrast.
    /// Those elements are judged after scrolling them clear of the bar, so nothing goes unchecked.
    private func auditVisibleControls(in app: XCUIApplication) throws {
        var covered = try auditContrast(app, above: 0)
        for _ in 0..<8 where !covered.isEmpty {
            app.swipeUp()
            covered = try auditContrast(app, above: app.navigationBars.firstMatch.frame.maxY)
        }
        XCTAssertEqual(covered, [], "Never came clear of the bar")
        // Separate, because looking for clipped text changes the text size, which returns the page to its top.
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .textClipped]) { issue in
            self.describe(issue)
            return false
        }
    }

    private func bottomBar(in app: XCUIApplication) -> CGFloat {
        var edge = app.frame.maxY
        if app.tabBars.firstMatch.exists { edge = min(edge, app.tabBars.firstMatch.frame.minY) }
        // The event page keeps its RSVP button in a bar 8 points taller than the button, except at accessibility sizes.
        let rsvp = app.buttons["RSVP"].firstMatch
        if rsvp.exists, rsvp.frame.maxY > edge - 40 { edge = min(edge, rsvp.frame.minY - 8) }
        return edge
    }

    /// Fails on poor contrast, except in elements that cross an edge. Returns the ones that cross the bottom edge.
    private func auditContrast(_ app: XCUIApplication, above top: CGFloat) throws -> [String] {
        let bottom = bottomBar(in: app), page = app.frame.maxY
        var covered: [String] = []
        try app.performAccessibilityAudit(for: .contrast) { issue in
            if let element = issue.element {
                let frame = element.frame
                if frame.maxY > bottom, frame.minY < page, !element.label.isEmpty {
                    covered.append(element.label)
                    return true
                }
                if frame.minY < top { return true }
            }
            self.describe(issue)
            return false
        }
        return covered
    }

    private func describe(_ issue: XCUIAccessibilityAuditIssue) {
        XCTContext.runActivity(named: issue.detailedDescription) { activity in
            if let element = issue.element { activity.add(XCTAttachment(string: element.debugDescription)) }
        }
    }

    /// From 0 to 1, for the left margin halfway down the page.
    private func pageBrightness() throws -> CGFloat {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let patch = try XCTUnwrap(image.cropping(to: CGRect(x: 6, y: image.height / 2, width: 1, height: 1)))
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(patch, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return CGFloat(pixel[..<3].max() ?? 255) / 255
    }

    private func launchDemo(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extraArguments
        app.launch()
        let explore = app.buttons["explore-demo"]
        XCTAssertTrue(explore.waitForExistence(timeout: 10))
        explore.tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        return app
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
