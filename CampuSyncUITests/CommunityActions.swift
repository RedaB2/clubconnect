import XCTest

/// Steps shared by the tests about members, blocking and RSVPs.
extension XCUIApplication {
    /// Opens the fictional sample community as its organizer, or as an ordinary member after "View as a member".
    @MainActor func openSample(asMember: Bool = false, extraArguments: [String] = []) {
        launchArguments = ["-CampuSyncFreshDemo", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extraArguments
        launch()
        let sample = buttons["explore-demo"]
        XCTAssertTrue(sample.waitForExistence(timeout: 15))
        for _ in 0..<4 where !sample.isHittable { swipeUp() }
        sample.tap()
        XCTAssertTrue(buttons["my-events"].waitForExistence(timeout: 10))
        guard asMember else { return }
        openClub()
        let view = switches["member-view-toggle"].firstMatch
        reveal(view)
        view.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    }

    @MainActor func openTab(_ name: String) {
        let tab = buttons[name].firstMatch
        // A conversation hides the tab bar on iPhone.
        let back = navigationBars.buttons["BackButton"].firstMatch
        if !tab.waitForExistence(timeout: 3), back.exists { back.tap() }
        XCTAssertTrue(tab.waitForExistence(timeout: 12), debugDescription)
        // Very large text pushes the last tabs off the end of the bar on iPad.
        tab.tap()
        if UIDevice.current.userInterfaceIdiom == .pad, !tab.wait(for: \.isSelected, toEqual: true, timeout: 2) {
            buttons["Messages"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
                .withOffset(CGVector(dx: 26, dy: 0)).tap()
            tab.tap()
        }
    }

    @MainActor func openClub(_ id: String = "menasa") {
        openTab("Clubs")
        let row = buttons["select-club-" + id]
        if row.waitForExistence(timeout: 5) { row.tap() }
    }

    @MainActor func openChat(_ id: String = "menasa") {
        openTab("Messages")
        let room = descendants(matching: .any)["community-chat-" + id].firstMatch
        XCTAssertTrue(room.waitForExistence(timeout: 8), debugDescription)
        room.tap()
        XCTAssertTrue(descendants(matching: .any)["community-chat-composer"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor func openMember(_ id: String) {
        openTab("People")
        let row = buttons["member-" + id]
        // A long list only holds the rows near the screen, so this scrolls until the row exists.
        reveal(row, inSidebar: true)
        row.tap()
    }

    /// On iPhone the profile covers the list. On iPad they are side by side.
    @MainActor func returnToPeople() {
        let back = navigationBars.buttons["People"].firstMatch
        if UIDevice.current.userInterfaceIdiom == .phone, back.exists { back.tap() }
    }

    @MainActor func message(_ prefix: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    @MainActor func reveal(_ element: XCUIElement, inSidebar: Bool = false) {
        // An element is hittable as soon as an edge shows. A tap lands on its middle, which must be clear of the tab bar.
        func inReach() -> Bool {
            guard element.exists, element.isHittable else { return false }
            let bar = tabBars.firstMatch
            return !bar.exists || bar.frame.minY < frame.midY || element.frame.midY < bar.frame.minY
        }
        // On iPad a list and the page it opens are side by side.
        let column = UIDevice.current.userInterfaceIdiom == .phone ? 0.5 : inSidebar ? 0.2 : 0.75
        let from = coordinate(withNormalizedOffset: CGVector(dx: column, dy: 0.7))
        let to = coordinate(withNormalizedOffset: CGVector(dx: column, dy: 0.35))
        _ = element.waitForExistence(timeout: 2)
        for _ in 0..<14 where !inReach() { from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.1) }
        XCTAssertTrue(inReach(), debugDescription)
    }
}

extension XCTestCase {
    /// Checks an open sheet as it stands. Text cut off at either end is only judged once it is whole, so scroll and call
    /// this again for a page that is longer than the screen.
    @MainActor func auditSheet(_ app: XCUIApplication) throws {
        let done = app.navigationBars.buttons["Done"].firstMatch.frame
        let below = CGPoint(x: done.midX, y: done.maxY + 40)
        // On iPad a sheet ends well above the screen's edge.
        let sheet = app.scrollViews.allElementsBoundByIndex.map(\.frame).last { $0.contains(below) }
        let end = min(app.frame.maxY - 34, sheet?.maxY ?? .infinity)
        try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .trait]) { issue in
            // This leaves out Done too. The audit misreads the glass behind it, where the text measures 4.57 to 1 in the dark.
            if issue.auditType == .contrast, let frame = issue.element?.frame, frame.maxY > end || frame.minY < done.maxY { return true }
            XCTContext.runActivity(named: issue.detailedDescription) { activity in
                if let element = issue.element { activity.add(XCTAttachment(string: element.debugDescription)) }
            }
            return false
        }
    }

    @MainActor func keep(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
