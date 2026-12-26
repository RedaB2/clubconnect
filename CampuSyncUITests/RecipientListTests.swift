import XCTest

@MainActor
final class RecipientListTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testLongListLoadsInPagesAndSearchReachesEveryone() throws {
        let service = LoopbackService(account: .init(email: "first@usc.edu", id: "c1000000-0000-4000-8000-000000000001",
                                                     name: "Rania Fares", pass: "0123456789ABCDEF"))
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        app.buttons["Messages"].firstMatch.tap()
        app.buttons["New message"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Mina Saab"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["message-recipient-club"].firstMatch.tap()
        app.buttons["Rooftop Astronomy"].firstMatch.tap()

        XCTAssertTrue(app.buttons["Stargazer 001"].waitForExistence(timeout: 5))
        XCTAssertTrue(header(app, "Rooftop Astronomy members, 215").exists, "The heading counts everyone, not only the loaded page.")
        XCTAssertEqual(service.calls("message_recipient_page").count, 1)
        XCTAssertTrue(service.calls("message_recipients").isEmpty)

        // Someone who is on the fifth page is found before that page loads.
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Stargazer 199")
        XCTAssertTrue(app.buttons["Stargazer 199"].waitForExistence(timeout: 5))
        XCTAssertTrue(header(app, "Rooftop Astronomy members, 1").exists)
        let found = service.calls("message_recipient_page")
        XCTAssertEqual(found.last?["search"] as? String, "Stargazer 199")
        XCTAssertFalse(found.contains { $0["after_id"] != nil }, "No further page was needed.")

        search.typeText("9")
        XCTAssertTrue(app.staticTexts["No Results for “Stargazer 1999”"].waitForExistence(timeout: 5))
        app.buttons["Clear text"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Stargazer 001"].waitForExistence(timeout: 5))

        // On a small iPhone the keyboard covers the middle of the list, where the other swipes start.
        app.buttons["Stargazer 001"].swipeUp()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Scrolling the list puts the keyboard away.")
        let last = app.buttons["Stargazer 215"]
        for _ in 0..<60 where !last.exists { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        let pages = service.calls("message_recipient_page").filter { $0["after_id"] != nil }
        XCTAssertEqual(pages.count, 5, "215 people arrive as six pages, each requested once.")
        while !last.isHittable { app.swipeUp() }
        last.tap()
        XCTAssertTrue(app.descendants(matching: .any)["Message to Stargazer 215"].firstMatch.waitForExistence(timeout: 5))
    }

    func testListRecoversAfterLosingTheConnection() throws {
        let service = LoopbackService(account: .init(email: "first@usc.edu", id: "c1000000-0000-4000-8000-000000000001",
                                                     name: "Rania Fares", pass: "0123456789ABCDEF"))
        try service.start()
        defer { service.stop() }
        let app = XCUIApplication()
        app.signIn(to: service)
        app.buttons["Messages"].firstMatch.tap()
        app.buttons["New message"].firstMatch.tap()
        app.descendants(matching: .any)["message-recipient-club"].firstMatch.tap()
        app.buttons["Rooftop Astronomy"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Stargazer 001"].waitForExistence(timeout: 5))

        service.stop()
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Stargazer 0")
        // The inbox behind the sheet offers its own retry.
        func retry() -> XCUIElement? { app.buttons.matching(identifier: "Try again").allElementsBoundByIndex.last { $0.isHittable } }
        XCTAssertTrue(app.buttons["Stargazer 001"].waitForExistence(timeout: 5), "People already loaded stay available.")
        search.typeText("\n")
        for _ in 0..<15 where retry() == nil { app.swipeUp(velocity: .fast) }
        let button = try XCTUnwrap(retry())
        try service.start()
        button.tap()
        let result = app.buttons["Stargazer 045"]
        for _ in 0..<15 where !result.exists { app.swipeUp() }
        XCTAssertTrue(result.waitForExistence(timeout: 5))
    }

    func testLongSampleListMatchesTheLiveBehavior() {
        let app = XCUIApplication()
        app.launchArguments = ["-CampuSyncFreshDemo", "-CampuSyncLargeSample", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let sample = app.buttons["explore-demo"]
        XCTAssertTrue(sample.waitForExistence(timeout: 12))
        sample.tap()
        app.buttons["Messages"].firstMatch.tap()
        app.buttons["New message"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Adam Amari"].waitForExistence(timeout: 5))
        XCTAssertTrue(header(app, "MENASA members, 328").exists)
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("zoe wah")
        let person = app.buttons["Zoë Wahbi"]
        XCTAssertTrue(person.waitForExistence(timeout: 5))
        XCTAssertTrue(header(app, "MENASA members, 1").exists)
        person.tap()
        XCTAssertTrue(app.descendants(matching: .any)["Message to Zoë Wahbi"].firstMatch.waitForExistence(timeout: 5))
    }

    private func header(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any)[label].firstMatch
    }
}
