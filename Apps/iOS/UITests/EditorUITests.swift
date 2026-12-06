import XCTest

@MainActor final class EditorUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(language: String = "en") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : "zh_CN",
                                "-ios.language", language]
        app.launch()
        return app
    }

    private func openSample(_ app: XCUIApplication) {
        let sample = app.buttons["library.sample"]
        waitEnabled(sample)
        if !sample.isHittable { app.swipeUp() }
        sample.tap()
        XCTAssertTrue(app.buttons["mode.adjust"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts["editor.source"].label, "JPEG")
    }

    private func waitEnabled(_ element: XCUIElement, timeout: TimeInterval = 12) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == YES AND enabled == YES"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed)
    }

    private func waitForLabel(_ label: String, on element: XCUIElement) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 6), .completed)
    }

    func testCameraImportLivesInSecondaryLibraryMenu() {
        let app = launch()
        waitEnabled(app.buttons["library.photos"])
        XCTAssertTrue(app.buttons["library.files"].exists)
        let more = app.buttons["library.more-import"]
        waitEnabled(more)
        more.tap()
        let camera = app.buttons["From camera"]
        XCTAssertTrue(camera.waitForExistence(timeout: 5))
        camera.tap()
        XCTAssertTrue(app.navigationBars["Camera import"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["camera.start"].exists)
        XCTAssertFalse(app.buttons["camera.import-selected"].exists)
        app.buttons["Done"].tap()
        waitEnabled(app.buttons["library.photos"])
    }

    func testCanvasDragAdjustsOnlyAtFitScale() {
        let app = launch()
        openSample(app)
        let canvas = app.descendants(matching: .any)["editor.canvas"].firstMatch
        let display = app.staticTexts["adjust.value"]
        waitEnabled(app.sliders["adjust.slider"])
        XCTAssertEqual(canvas.value as? String, "100%")
        let initialValue = display.label
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.52))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.52))
        start.press(forDuration: 0.05, thenDragTo: end)
        let apply = app.buttons["adjust.apply"]
        waitEnabled(apply)
        XCTAssertNotEqual(display.label, initialValue)
        let stagedValue = display.label

        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.2)
        waitForLabel("Manual preview", on: app.staticTexts["editor.frame-status"])
        XCTAssertEqual(display.label, stagedValue)

        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        let zoomed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "200%"), object: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [zoomed], timeout: 5), .completed)
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertEqual(canvas.value as? String, "200%")
        XCTAssertEqual(display.label, stagedValue)
        waitEnabled(apply)
        apply.tap()
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Revision 2"].exists)
    }

    func testManualComparisonHistoryExportAndResume() {
        let app = launch()
        openSample(app)
        app.buttons["compare.original"].tap()
        waitForLabel("Original", on: app.staticTexts["editor.frame-status"])
        app.buttons["editor.histogram"].tap()
        XCTAssertTrue(app.otherElements["editor.histogram.data"].waitForExistence(timeout: 10) ||
                      app.staticTexts["editor.histogram.data"].exists)
        app.buttons["editor.histogram"].tap()

        let slider = app.sliders["adjust.slider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 0.57)
        let apply = app.buttons["adjust.apply"]
        waitEnabled(apply)
        apply.tap()
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 12))
        app.buttons["history.undo"].tap()
        XCTAssertTrue(app.staticTexts["Revision 2"].waitForExistence(timeout: 12))
        app.buttons["history.redo"].tap()
        XCTAssertTrue(app.staticTexts["Revision 3"].waitForExistence(timeout: 12))
        app.buttons["Close"].tap()

        app.buttons["editor.export"].tap()
        app.buttons["export.render"].tap()
        XCTAssertTrue(app.buttons["export.share"].waitForExistence(timeout: 15))
        app.buttons["Close"].tap()
        app.buttons["editor.back"].tap()
        let recent = app.buttons["library.latest"]
        waitEnabled(recent)
        recent.tap()
        XCTAssertTrue(app.buttons["editor.history"].waitForExistence(timeout: 12))
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 3"].waitForExistence(timeout: 12))
    }

    func testLocalAgentCandidateAndManualHandoff() {
        let app = launch()
        openSample(app)
        app.buttons["mode.chat"].tap()
        let prompt = app.textViews["chat.prompt"].exists ? app.textViews["chat.prompt"] : app.textFields["chat.prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.tap()
        prompt.typeText("Try black and white")
        app.buttons["chat.send"].tap()
        XCTAssertTrue(app.staticTexts["chat.proposal"].waitForExistence(timeout: 12) || app.staticTexts["Agent proposal"].exists)
        app.buttons["compare.before"].tap()
        waitForLabel("Before", on: app.staticTexts["editor.frame-status"])
        app.buttons["compare.result"].tap()
        let apply = app.buttons["chat.apply"]
        waitEnabled(apply)
        if !apply.isHittable { app.swipeUp() }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Agent proposal on the editor canvas"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        apply.tap()
        let applied = app.staticTexts["Proposal applied"]
        XCTAssertTrue(applied.waitForExistence(timeout: 12) || app.staticTexts["chat.proposal"].label == "Proposal applied")
        app.buttons["mode.adjust"].tap()
        XCTAssertTrue(app.sliders["adjust.slider"].waitForExistence(timeout: 5))
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 12))
    }

    func testChineseEditorWithHistogram() {
        let app = launch(language: "zh-CN")
        openSample(app)
        XCTAssertEqual(app.buttons["mode.adjust"].label, "调整")
        XCTAssertEqual(app.buttons["mode.chat"].label, "对话")
        app.buttons["editor.histogram"].tap()
        let histogram = app.descendants(matching: .any)["editor.histogram.data"].firstMatch
        XCTAssertTrue(histogram.waitForExistence(timeout: 10))
        XCTAssertTrue(histogram.label.contains("近黑"))
    }

    func testCurveChannelSwitchKeepsTheDraftAndUpdatesTheHistogram() {
        let app = launch()
        openSample(app)
        app.buttons["adjust.pro"].tap()
        let curves = app.buttons["control.curve.master"]
        waitEnabled(curves)
        curves.tap()
        let chart = app.descendants(matching: .any)["adjust.curve.histogram"].firstMatch
        waitForLabel("RGB input histogram and curve", on: chart)

        app.buttons["Add"].tap()
        let output = app.sliders["adjust.curve.1"]
        if !output.isHittable { chart.swipeUp() }
        XCTAssertTrue(output.isHittable)
        let originalValue = output.value as? String
        output.adjust(toNormalizedSliderPosition: 0.2)
        XCTAssertNotEqual(output.value as? String, originalValue)
        let done = app.buttons["adjust.apply"]
        waitEnabled(done)

        let red = app.segmentedControls["adjust.curve.channel"].buttons["R"]
        if !red.isHittable { output.swipeDown() }
        red.tap()
        waitForLabel("R input histogram and curve", on: chart)
        waitEnabled(done)
        done.tap()
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 12))
    }
}
