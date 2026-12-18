import XCTest

@MainActor final class ProviderRecoveryUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testRateLimitRetryAsksForFreshConsent() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PROVIDER_RECOVERY_UI"] == "1",
                          "Run the loopback substitute on port 11434 and use a dedicated QA simulator.")
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ios.language", "en"]
        app.launch()

        let settings = app.buttons["library.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        let provider = app.descendants(matching: .any)["provider.profile"].firstMatch
        XCTAssertTrue(provider.waitForExistence(timeout: 8))
        provider.tap()
        let providerOption = app.buttons["provider.option.custom"]
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("custom")
        providerOption.tap()
        let endpoint = app.textFields["provider.endpoint"]
        XCTAssertTrue(endpoint.waitForExistence(timeout: 8))
        endpoint.tap()
        endpoint.typeText("http://127.0.0.1:11434/v1")
        let model = app.textFields["provider.model"]
        model.tap()
        model.typeText("ios-qa")
        let once = app.switches["provider.one-time"].switches.firstMatch
        XCTAssertTrue(once.waitForExistence(timeout: 5))
        if once.value as? String == "0" { once.tap() }
        app.buttons["provider.save"].tap()

        app.openTestJPEG()
        let chat = app.buttons["mode.chat"]
        XCTAssertTrue(chat.waitForExistence(timeout: 15))
        chat.tap()

        let prompt = app.textViews["chat.prompt"].exists ? app.textViews["chat.prompt"] : app.textFields["chat.prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 8))
        prompt.tap()
        prompt.typeText("QA summary")
        app.buttons["chat.send"].tap()
        let consent = app.buttons["chat.consent.send"]
        func sendOnce() {
            let key = app.secureTextFields["chat.consent.key"]
            XCTAssertTrue(key.waitForExistence(timeout: 5))
            XCTAssertFalse(consent.isEnabled)
            key.tap()
            key.typeText("synthetic-ios-qa-key")
            XCTAssertTrue(consent.isEnabled)
            consent.tap()
        }
        XCTAssertTrue(consent.waitForExistence(timeout: 8))
        sendOnce()
        XCTAssertTrue(app.staticTexts["chat.proposal"].waitForExistence(timeout: 12))

        let follow = app.buttons["chat.follow"]
        XCTAssertTrue(follow.waitForExistence(timeout: 8))
        follow.tap()
        let input = "QA recovery 429 \(UUID().uuidString.lowercased())"
        prompt.typeText(input)
        app.buttons["chat.send"].tap()
        let attachment = app.staticTexts["chat.consent.proposal"]
        XCTAssertTrue(attachment.waitForExistence(timeout: 8))
        XCTAssertEqual(attachment.label, "Lift exposure gently")
        XCTAssertTrue(consent.waitForExistence(timeout: 8))
        XCTAssertTrue(consent.isHittable)
        sendOnce()

        let retry = app.buttons["chat.provider.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["chat.provider.issue"].label.contains("rate limiting"))
        XCTAssertEqual(prompt.value as? String, input)
        XCTAssertEqual(follow.label, "Proposal attached")
        retry.tap()
        XCTAssertTrue(attachment.waitForExistence(timeout: 8))
        XCTAssertEqual(attachment.label, "Lift exposure gently")
        app.buttons["chat.consent.cancel"].tap()
        XCTAssertTrue(retry.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["chat.proposal"].exists)
        XCTAssertEqual(prompt.value as? String, input)

        retry.tap()
        XCTAssertTrue(attachment.waitForExistence(timeout: 8))
        XCTAssertTrue(consent.isHittable)
        sendOnce()
        let result = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                app.staticTexts["chat.proposal"].exists &&
                !app.staticTexts["chat.provider.issue"].exists &&
                !app.buttons["chat.stop"].exists
            }, object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [result], timeout: 12), .completed)
    }
}
