import XCTest

@MainActor
final class SignInCodeTests: XCTestCase {
    private var service: LoopbackService!

    override func setUp() async throws {
        continueAfterFailure = false
        service = LoopbackService(account: .init(email: "first@usc.edu", id: "c1000000-0000-4000-8000-000000000001",
                                                 name: "Rania Fares", pass: "0123456789ABCDEF"))
        try service.start()
    }

    override func tearDown() async throws { service.stop() }

    func testTheAddressDecidesTheReply() {
        let app = welcome()
        let reply = app.staticTexts["account-reply"]
        let hint = "Students, use @usc.edu. Alumni, any email."
        let alum = "You’re coming in as an alum. Each club’s organizers approve you first. Still a student? Use your @usc.edu email."
        XCTAssertEqual(reply.label, hint)
        app.buttons["account-send-code"].tap()
        wait(for: "Type your email first.", on: reply)

        let address = app.textFields["account-email"]
        address.typeText("name@usc.ed")
        wait(for: hint, on: reply)
        // Long enough for a reply that waits out the typing pause.
        RunLoop.current.run(until: .now + 1)
        XCTAssertEqual(reply.label, hint, "An unfinished USC address never looks like an alum's.")
        XCTAssertTrue(app.buttons["explore-demo"].exists)
        app.buttons["account-send-code"].tap()
        wait(for: "That address looks unfinished.", on: reply)
        address.typeText("u")
        wait(for: "That’s USC. You can join a club right away.", on: reply)
        XCTAssertTrue(app.buttons["I already have a code"].exists)

        address.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7) + "example.com")
        wait(for: alum, on: reply)
        address.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 11) + "alumni.usc.edu")
        wait(for: alum, on: reply)
        XCTAssertTrue(service.calls("otp").isEmpty)
    }

    func testSixthDigitSubmitsOnceAndAWrongCodeExplainsItself() throws {
        let app = welcome()
        let code = requestCode(app, "First@usc.edu")
        // Asking for a callback or a challenge would bring back an email link.
        let request = try XCTUnwrap(service.calls("otp").first)
        XCTAssertEqual(request as? [String: String], ["email": "first@usc.edu"])
        XCTAssertNil(service.query("otp"))

        code.typeText("00000")
        RunLoop.current.run(until: .now + 0.5)
        XCTAssertTrue(service.calls("verify").isEmpty)
        code.typeText("0")
        let reply = app.staticTexts["account-reply"]
        wait(for: "That code didn’t work. Use the newest email, or send a new code.", on: reply)
        XCTAssertEqual(service.calls("verify").count, 1)
        capture("Wrong code")
        // The field is empty and still focused, so the next code can be typed straight away.
        code.typeText("1")
        XCTAssertTrue(reply.waitForNonExistence(timeout: 5), "The error leaves with the next digit.")
        XCTAssertEqual(code.value as? String, "1")
        code.typeText(String(LoopbackService.code.dropFirst()))
        assertHome(app)
        XCTAssertEqual(service.calls("verify").compactMap { $0["token"] as? String }, ["000000", LoopbackService.code])
    }

    func testLostConnectionKeepsTheDigitsForAnotherTry() {
        let app = welcome()
        let code = requestCode(app, "first@usc.edu")
        service.hold("verify")
        code.typeText(LoopbackService.code)
        let reply = app.staticTexts["account-reply"]
        wait(for: "Getting you in sync…", on: reply)
        XCTAssertFalse(app.navigationBars.buttons["Back"].exists, "Leaving waits for the answer.")
        XCTAssertFalse(app.buttons["Use a different address"].exists)
        capture("Checking")
        waitForRequests("verify", 1)
        service.release(failing: true)
        wait(for: "Couldn’t reach CampuSync. Your code is still here.", on: reply)
        XCTAssertEqual(code.value as? String, LoopbackService.code)
        XCTAssertTrue(app.navigationBars.buttons["Back"].exists)
        capture("Connection lost")
        XCTAssertEqual(service.calls("verify").count, 1, "Only a tap tries again.")
        app.buttons["account-retry"].tap()
        assertHome(app)
        XCTAssertEqual(service.calls("verify").count, 2)
    }

    func testPastedMessageFillsTheCode() {
        let app = welcome()
        let code = requestCode(app, "first@usc.edu")
        // A pasted code replaces whatever was typed, and its spaces and neighbors are ignored.
        code.typeText("99")
        UIPasteboard.general.string = "It lasts 10 minutes. Your CampuSync code: 123 456"
        code.press(forDuration: 1.2)
        let paste = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Paste'")).firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 5), app.debugDescription)
        paste.tap()
        assertHome(app)
        XCTAssertEqual(service.calls("verify").compactMap { $0["token"] as? String }, [LoopbackService.code])
    }

    func testANewCodeClearsTheOldDigitsAndTheAddressCanChange() {
        let app = welcome()
        let address = app.textFields["account-email"]
        address.tap()
        address.typeText("first@usc.edu")
        app.buttons["I already have a code"].tap()
        let code = app.textFields["account-otp"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.typeText("12")
        app.buttons["Send a new code"].tap()
        wait(for: "New code sent. Only the newest one works.", on: app.staticTexts["account-reply"])
        XCTAssertNotEqual(code.value as? String, "12")
        let countdown = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Send a new code in '")).firstMatch
        XCTAssertTrue(countdown.exists)
        capture("New code sent")

        app.buttons["Use a different address"].tap()
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        XCTAssertEqual(address.value as? String, "first@usc.edu")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The address is ready to edit.")
        let send = app.buttons["account-send-code"]
        XCTAssertLessThan(send.frame.maxY, app.keyboards.firstMatch.frame.minY)
        // The service refuses a second request this soon, and the first code still works.
        send.tap()
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertTrue(countdown.exists)
        XCTAssertEqual(service.calls("otp").count, 1)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        address.tap()
        // Only one address was waiting. Another gets its own code.
        address.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 13) + "second@usc.edu")
        app.buttons["account-send-code"].tap()
        XCTAssertTrue(app.staticTexts["Enter the six digits we sent to second@usc.edu."].waitForExistence(timeout: 5))
        XCTAssertEqual(service.calls("otp").compactMap { $0["email"] as? String }, ["first@usc.edu", "second@usc.edu"])
    }

    func testNewMemberIsToldWhatTheProfileStillNeeds() {
        service.joined = false
        let app = welcome()
        requestCode(app, "first@usc.edu").typeText(LoopbackService.code)
        let name = app.textFields["onboarding-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["Introduce yourself."].exists)
        let next = app.buttons["onboarding-continue"]
        let reply = app.staticTexts["account-reply"]
        XCTAssertEqual(next.label, "Pick your first club")
        XCTAssertFalse(reply.exists)
        next.tap()
        wait(for: "Add your name first.", on: reply)
        name.typeText("Rania Fares")
        next.tap()
        wait(for: "Add your graduation term and year.", on: reply)
        app.buttons["graduation-term-picker"].tap()
        app.buttons["Spring"].tap()
        let year = app.textFields["graduation-year-input"]
        year.tap()
        year.typeText("1850")
        XCTAssertTrue(reply.label.hasPrefix("Enter a year between 1900 and "), reply.label)
        let graduation = Calendar.current.component(.year, from: .now) + 2
        year.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + String(graduation))
        next.tap()
        wait(for: "Choose your class standing.", on: reply)
        app.buttons["standing-picker"].tap()
        app.buttons["Junior"].tap()
        capture("Profile")
        next.tap()
        XCTAssertTrue(app.staticTexts["Pick your first club"].waitForExistence(timeout: 5))
        let join = app.buttons["onboarding-join"]
        XCTAssertEqual(join.label, "Join MENASA")
        capture("First club")
        app.buttons["Start a new club"].tap()
        XCTAssertEqual(join.label, "Create club")
        join.tap()
        wait(for: "Name your club first.", on: reply)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'MENASA'")).firstMatch.tap()
        join.tap()
        assertHome(app)
        let saved = service.calls("enroll_student").first
        XCTAssertEqual(saved?["display_name"] as? String, "Rania Fares")
        XCTAssertEqual(saved?["graduation_year"] as? Int, graduation)
        XCTAssertEqual(saved?["class_standing"] as? String, "junior")
    }

    func testAlumProfileNeedsAPastGraduation() {
        service.account = .init(email: "alum@example.org", id: "c1000000-0000-4000-8000-000000000003", name: "Jad Mansour", pass: nil)
        service.joined = false
        let app = welcome()
        requestCode(app, "alum@example.org").typeText(LoopbackService.code)
        let name = app.textFields["onboarding-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(app.staticTexts["When did you graduate?"].exists)
        XCTAssertEqual(app.buttons["onboarding-continue"].label, "Find your clubs")
        name.tap()
        name.typeText("Jad Mansour")
        app.buttons["graduation-term-picker"].tap()
        app.buttons["Fall"].tap()
        let year = app.textFields["graduation-year-input"]
        year.tap()
        year.typeText(String(Calendar.current.component(.year, from: .now) + 1))
        let reply = app.staticTexts["account-reply"]
        wait(for: "Alumni profiles need a graduation that has already passed. Still a student? Sign out and use your @usc.edu email.", on: reply)
        XCTAssertFalse(app.buttons["standing-picker"].exists)
        capture("Alum with a future graduation")
        year.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "2020")
        XCTAssertTrue(reply.waitForNonExistence(timeout: 5))
    }

    // MARK: Steps

    private func welcome() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["CAMPUSYNC_LOCAL_API_URL"] = service.url
        app.launchArguments = ["-CampuSyncFreshDemo", "-campusync.active-club", "menasa", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.textFields["account-email"].waitForExistence(timeout: 12))
        return app
    }

    /// Leaves the code field focused and empty.
    @discardableResult
    private func requestCode(_ app: XCUIApplication, _ email: String) -> XCUIElement {
        let address = app.textFields["account-email"]
        address.tap()
        address.typeText(email)
        app.buttons["account-send-code"].tap()
        let code = app.textFields["account-otp"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        return code
    }

    private func assertHome(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["home-member-pass"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
    }

    private func wait(for label: String, on element: XCUIElement) {
        let change = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [change], timeout: 6), .completed, element.exists ? element.label : "No reply")
    }

    private func waitForRequests(_ name: String, _ count: Int) {
        for _ in 0..<50 where service.calls(name).count < count { RunLoop.current.run(until: .now + 0.1) }
        XCTAssertEqual(service.calls(name).count, count)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
