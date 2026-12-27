import UIKit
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
        app.openTestJPEG()

        let adjust = app.buttons["mode.adjust"]
        XCTAssertTrue(adjust.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["editor.histogram"].exists)
        save("02-adjust", locale: locale)

        app.buttons["mode.chat"].tap()
        let tutorial = app.buttons["chat.learn.tutorial"]
        XCTAssertTrue(tutorial.waitForExistence(timeout: 8))
        for _ in 0..<3 where !tutorial.isHittable { app.scrollViews["chat.timeline"].swipeUp() }
        tutorial.tap()
        app.buttons["learn.example"].tap()
        app.buttons["learn.preview"].tap()
        XCTAssertTrue(app.staticTexts["chat.proposal"].waitForExistence(timeout: 15))
        let apply = app.buttons["chat.apply"]
        let rendered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == YES AND enabled == YES"),
                                                object: apply)
        XCTAssertEqual(XCTWaiter.wait(for: [rendered], timeout: 15), .completed)
        let timeline = app.scrollViews["chat.timeline"]
        let proposal = app.staticTexts["chat.proposal"]
        for _ in 0..<3 where !apply.isHittable { timeline.swipeUp() }
        let visibleTop = timeline.frame.minY + 5
        if proposal.frame.minY < visibleTop {
            let start = timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            let distance = visibleTop - proposal.frame.minY + 14
            let end = start.withOffset(CGVector(dx: 0, dy: distance))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertGreaterThanOrEqual(proposal.frame.minY, timeline.frame.minY,
                                    "The tutorial proposal must be fully visible in the screenshot.")
        XCTAssertTrue(apply.isHittable)
        XCTAssertTrue(timeline.frame.contains(apply.frame), "The Agent action must be fully visible in the screenshot.")
        save("05-agent", locale: locale)

        app.buttons["mode.looks"].tap()
        let discard = app.alerts.buttons[language == "en" ? "Discard draft" : "放弃草稿"]
        waitUntilReady(discard)
        discard.tap()
        let oat = app.buttons["look.ins-oat"]
        waitUntilReady(oat)
        oat.tap()
        let lookReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == YES AND enabled == YES"),
            object: app.buttons["look.apply"]
        )
        XCTAssertEqual(XCTWaiter.wait(for: [lookReady], timeout: 15), .completed)
        try captureLooks(in: app, locale: locale, language: language)

        app.buttons["editor.back"].tap()
        waitUntilReady(discard)
        discard.tap()
        try captureCamera(in: app, raw: raw, locale: locale, language: language)
    }

    private func captureLooks(in app: XCUIApplication, locale: String, language: String) throws {
        let pin = app.buttons["compare.pin"]
        waitUntilReady(pin)
        pin.tap()
        let canvas = app.descendants(matching: .any)["editor.canvas"].firstMatch
        let pinned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "A 50%"), object: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [pinned], timeout: 15), .completed)
        app.buttons["look.browse"].tap()
        let search = app.searchFields.firstMatch
        waitUntilReady(search)
        let favorite = app.buttons["look.favorite.ins-peach"]
        waitUntilReady(favorite)
        let saved = favorite.label.hasPrefix(language == "en" ? "Unfavorite" : "取消收藏")
        if !saved { favorite.tap() }
        try saveGallery(in: app, locale: locale)
        if !saved { favorite.tap() }
        search.tap()
        search.typeText("L03")
        let platinum = app.buttons["look.browse.platinum-print"]
        waitUntilReady(platinum)
        platinum.tap()
        waitUntilReady(app.buttons["compare.restore"])
        XCTAssertEqual(canvas.value as? String, "A 50%")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        waitUntilReady(app.buttons["look.apply"])
        save("01-compare", locale: locale)

        app.buttons["editor.export"].tap()
        waitUntilReady(app.buttons["export.applyDraft"])
        waitUntilReady(app.buttons["export.useSaved"])
        XCTAssertEqual(app.staticTexts["export.draftDimensions"].label, "1120 × 1400 px")
        save("04-export", locale: locale)
        app.buttons[language == "en" ? "Close" : "关闭"].firstMatch.tap()
        waitUntilReady(app.buttons["editor.back"])
    }

    private func waitUntilReady(_ element: XCUIElement) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == YES AND enabled == YES"),
                                             object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed)
    }

    // The real gallery loads thumbnails asynchronously. A visible button alone can
    // still contain a placeholder. Check the bundled street scene in the exact
    // screenshot we keep, excluding the labels, selection border and heart.
    private func saveGallery(in app: XCUIApplication, locale: String) throws {
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'look.browse.'"))
            .allElementsBoundByIndex.map(\.frame).filter { $0.height > 140 && $0.width > 100 }
        let viewport = app.frame.insetBy(dx: 0, dy: 12)
        let regions = cards.map { $0.insetBy(dx: 20, dy: 42).intersection(viewport) }
            .filter { $0.height > 24 }
        XCTAssertGreaterThanOrEqual(regions.count, 4)
        let deadline = Date().addingTimeInterval(24)
        repeat {
            let shot = XCUIScreen.main.screenshot()
            let image = try XCTUnwrap(shot.image.cgImage)
            let scale = CGFloat(image.width) / viewport.width
            let loaded = regions.allSatisfy { bounds in
                let rect = bounds.applying(CGAffineTransform(scaleX: scale, y: scale))
                guard let tile = image.cropping(to: rect),
                      let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8,
                                              bytesPerRow: 16, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0),
                      let data = context.data else { return false }
                context.interpolationQuality = .high
                context.draw(tile, in: CGRect(x: 0, y: 0, width: 16, height: 16))
                let samples = withExtendedLifetime(context) {
                    UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: 256).sorted()
                }
                return Int(samples[243]) - Int(samples[12]) > 35
            }
            if loaded {
                save("03-gallery", locale: locale, screenshot: shot)
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        } while Date() < deadline
        XCTFail("The visible sample thumbnails did not finish rendering.")
    }

    private func captureCamera(in app: XCUIApplication, raw: URL, locale: String, language: String) throws {
        let jpeg = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "rainy-street", withExtension: "jpg"))
        let wireless = app.buttons["library.wireless-import"]
        let libraryReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == YES AND enabled == YES"),
                                                    object: wireless)
        XCTAssertEqual(XCTWaiter.wait(for: [libraryReady], timeout: 12), .completed)
        wireless.tap()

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
        save("06-camera", locale: locale)
        app.buttons[language == "en" ? "Done" : "完成"].tap()
    }

    private func save(_ name: String, locale: String, screenshot shot: XCUIScreenshot? = nil) {
        let screenshot = XCTAttachment(screenshot: shot ?? XCUIScreen.main.screenshot())
        screenshot.name = "Store-\(locale)-\(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
