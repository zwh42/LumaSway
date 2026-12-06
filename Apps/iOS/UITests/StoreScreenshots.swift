import XCTest

@MainActor final class StoreScreenshots: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testEnglishScreenshots() throws {
        try capture(locale: "en-US", language: "en", region: "en_US")
    }

    func testChineseScreenshots() throws {
        try capture(locale: "zh-Hans", language: "zh-CN", region: "zh_CN")
    }

    private func capture(locale: String, language: String, region: String) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["STORE_SCREENSHOTS"] == "1")
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", region, "-ios.language", language]
        app.launch()
        let sample = app.buttons["library.sample"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == YES AND enabled == YES"),
                                               object: sample)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 20), .completed)
        sample.tap()

        let adjust = app.buttons["mode.adjust"]
        XCTAssertTrue(adjust.waitForExistence(timeout: 15))
        app.buttons["editor.histogram"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["editor.histogram.data"].firstMatch.waitForExistence(timeout: 12))
        save("01-adjust", locale: locale)

        app.buttons["editor.histogram"].tap()
        app.buttons["mode.chat"].tap()
        app.buttons["chat.suggest-mono"].tap()
        XCTAssertTrue(app.staticTexts["chat.proposal"].waitForExistence(timeout: 15))
        let apply = app.buttons["chat.apply"]
        let rendered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == YES AND enabled == YES"),
                                                object: apply)
        XCTAssertEqual(XCTWaiter.wait(for: [rendered], timeout: 15), .completed)
        save("02-agent", locale: locale)

        app.buttons["mode.looks"].tap()
        save("03-looks", locale: locale)
    }

    private func save(_ name: String, locale: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Store-\(locale)-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
