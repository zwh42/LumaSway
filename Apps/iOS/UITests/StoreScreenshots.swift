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
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["STORE_SCREENSHOTS"] == "1")
        let rawPath = try XCTUnwrap(environment["STORE_SCREENSHOT_ARW_PATH"], "Stage the pinned Sony ARW.")
        let raw = URL(filePath: rawPath)
        XCTAssertTrue(FileManager.default.isReadableFile(atPath: raw.path))
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", region, "-ios.language", language,
                               "-camera-import-test-loopback"]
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
        let timeline = app.scrollViews["chat.timeline"]
        let message = app.staticTexts[language == "en" ? "Try black and white" : "试试黑白"]
        XCTAssertTrue(message.exists)
        let visibleTop = timeline.frame.minY + 5
        if message.frame.minY < visibleTop {
            let start = timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            let distance = visibleTop - message.frame.minY + 14
            let end = start.withOffset(CGVector(dx: 0, dy: distance))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertGreaterThanOrEqual(message.frame.minY, timeline.frame.minY,
                                    "The user message must be fully visible in the screenshot.")
        XCTAssertTrue(apply.isHittable)
        XCTAssertTrue(timeline.frame.contains(apply.frame), "The Agent action must be fully visible in the screenshot.")
        save("02-agent", locale: locale)

        app.buttons["mode.looks"].tap()
        let portra = app.buttons["look.kodak-portra-400"]
        XCTAssertTrue(portra.waitForExistence(timeout: 5))
        portra.tap()
        let lookReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == YES AND enabled == YES"),
            object: app.buttons["look.apply"]
        )
        XCTAssertEqual(XCTWaiter.wait(for: [lookReady], timeout: 15), .completed)
        save("03-looks", locale: locale)

        app.buttons["editor.back"].tap()
        try captureCamera(in: app, raw: raw, locale: locale, language: language)
    }

    private func captureCamera(in app: XCUIApplication, raw: URL, locale: String, language: String) throws {
        let jpeg = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "rainy-street", withExtension: "jpg"))
        let more = app.buttons["library.more-import"]
        let libraryReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == YES AND enabled == YES"),
                                                    object: more)
        XCTAssertEqual(XCTWaiter.wait(for: [libraryReady], timeout: 12), .completed)
        more.tap()
        app.buttons["library.camera-import"].tap()

        let start = app.buttons["camera.start"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == YES AND enabled == YES"),
                                             object: start)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        start.tap()

        func connectionValue(_ field: String) throws -> String {
            let row = app.descendants(matching: .any)["camera.connection.\(field)"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8))
            return try XCTUnwrap(row.value as? String)
        }

        let camera = try FTPTestClient(port: try XCTUnwrap(UInt16(connectionValue("port"))))
        try camera.expect("220")
        try camera.signIn(username: connectionValue("user"), password: connectionValue("password"))
        let rawName = "DSC02436.ARW"
        let jpegName = "DSC02437.JPG"
        try camera.store(raw, name: rawName, extendedPassive: true)
        try camera.store(jpeg, name: jpegName, extendedPassive: false)
        try camera.send("QUIT")
        try camera.expect("221")

        let stop = app.buttons[language == "en" ? "Stop receiving" : "停止接收"]
        XCTAssertTrue(stop.waitForExistence(timeout: 8))
        stop.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["camera.connection.password"].exists)

        let receipts = app.buttons.matching(identifier: "camera.receipt")
        for (name, format) in [(rawName, "RAW"), (jpegName, "JPEG")] {
            let receipt = receipts.matching(NSPredicate(format: "label == %@", name)).firstMatch
            XCTAssertTrue(receipt.waitForExistence(timeout: 8))
            XCTAssertEqual(receipt.value as? String, format)
            receipt.tap()
        }
        let importButton = app.buttons["camera.import-selected"]
        XCTAssertEqual(importButton.label, language == "en" ? "Import selected (2)" : "导入所选（2）")
        XCTAssertTrue(importButton.isHittable)
        save("04-camera", locale: locale)
        app.buttons[language == "en" ? "Done" : "完成"].tap()
    }

    private func save(_ name: String, locale: String) {
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Store-\(locale)-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
