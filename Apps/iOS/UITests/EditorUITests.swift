import CryptoKit
import XCTest

@MainActor final class EditorUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(language: String = "en", useBuiltInAdvisor: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : "zh_CN",
                                "-ios.language", language]
        if useBuiltInAdvisor {
            // AppStorage reads this as Data and falls back to the built-in advisor with an empty setting.
            app.launchArguments += ["-ios.agent", "<>"]
        }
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

    #if LUMASWAY_LOCAL_ADVISOR_ONLY
    func testAppStoreBuildOffersOnlyLocalAdvisor() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ios.language", "en",
                               "-ios.agent", "{\"profile\":\"openrouter\",\"endpoint\":\"https://openrouter.ai/api/v1\",\"model\":\"saved\"}"]
        app.launch()
        let settings = app.buttons["library.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(app.buttons["Privacy policy"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["provider.profile"].exists)
        XCTAssertFalse(app.buttons["provider.openrouter.authorize"].exists)
        XCTAssertFalse(app.buttons["provider.find-models"].exists)
        XCTAssertFalse(app.buttons["provider.save"].exists)
        app.buttons["support.camera-help"].tap()
        let guidance = app.staticTexts["support.camera-guidance"]
        XCTAssertTrue(guidance.waitForExistence(timeout: 10))
        if ProcessInfo.processInfo.environment["LUMASWAY_LIVE_SUPPORT"] == "1" {
            let remote = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH %@", "If camera transfer stalls"),
                                                   object: guidance)
            XCTAssertEqual(XCTWaiter.wait(for: [remote], timeout: 12), .completed)
        }
        app.buttons["Done"].tap()
        app.buttons["Close"].tap()

        openSample(app)
        app.buttons["mode.chat"].tap()
        XCTAssertTrue(app.buttons["chat.suggest-mono"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["chat.offline"].exists)
        XCTAssertFalse(app.buttons["chat.provider"].exists)
        XCTAssertTrue(app.buttons["chat.learn.tutorial"].exists)
        XCTAssertFalse(app.buttons["chat.attach"].exists)
        app.buttons["chat.suggest-mono"].tap()
        XCTAssertTrue(app.staticTexts["chat.proposal"].waitForExistence(timeout: 15))
        waitEnabled(app.buttons["chat.apply"])
        XCTAssertFalse(app.buttons["chat.provider.settings"].exists)
    }
    #endif

    #if !LUMASWAY_LOCAL_ADVISOR_ONLY
    func testAgentExplainsOfflineModeAndOffersModelSetupWithoutConnecting() {
        let app = launch(language: "zh-CN", useBuiltInAdvisor: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        let notice = app.buttons["chat.provider"]
        waitEnabled(notice)
        XCTAssertTrue(notice.label.contains("未接入大模型"))
        notice.tap()
        let local = app.buttons["provider.local-models"]
        waitEnabled(local)
        local.tap()
        waitEnabled(app.buttons["provider.option.ollama"])
        XCTAssertFalse(app.buttons["provider.option.openrouter"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        let services = app.buttons["provider.services"]
        waitEnabled(services)
        services.tap()
        waitEnabled(app.buttons["provider.option.openrouter"])
        XCTAssertFalse(app.buttons["provider.option.ollama"].exists)
        XCTAssertFalse(app.buttons["provider.option.glm-coding"].exists)
        XCTAssertFalse(app.buttons["provider.option.chatgpt-codex"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["关闭"].tap()
        waitEnabled(app.buttons["chat.learn.tutorial"])
        XCTAssertFalse(app.buttons["chat.attach"].exists)
    }
    #endif

    func testProviderSettingsSeparateCodingPlanFromOpenAPI() {
        checkProviderSettings(language: "en")
    }

    func testChineseProviderSettingsSeparateCodingPlanFromOpenAPI() {
        checkProviderSettings(language: "zh-CN")
    }

    func testOpenRouterAuthorizationOpensCodeFormAndCanCancel() {
        checkOpenRouterAuthorization(language: "en")
    }

    func testChineseOpenRouterAuthorizationOpensCodeFormAndCanCancel() {
        checkOpenRouterAuthorization(language: "zh-CN")
    }

    private func checkOpenRouterAuthorization(language: String) {
        let app = launch(language: language)
        let settings = app.buttons["library.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        app.buttons["provider.profile"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 6))
        search.tap()
        search.typeText("openrouter")
        let provider = app.buttons["provider.option.openrouter"]
        XCTAssertTrue(provider.waitForExistence(timeout: 6))
        provider.tap()
        let authorize = app.buttons["provider.openrouter.authorize"]
        for _ in 0..<2 where !authorize.isHittable { app.swipeUp() }
        waitEnabled(authorize)
        authorize.tap()
        XCTAssertTrue(app.descendants(matching: .any)["provider.openrouter.browser"].firstMatch.waitForExistence(timeout: 6))
        let code = app.secureTextFields["provider.openrouter.code"]
        let verify = app.buttons["provider.openrouter.verify"]
        for _ in 0..<2 where !verify.exists { app.swipeUp() }
        XCTAssertTrue(verify.exists)
        XCTAssertFalse(verify.isEnabled)
        for _ in 0..<2 where !code.isHittable { app.swipeDown() }
        XCTAssertTrue(code.isHittable)
        captureAccessibilityState(app, name: "\(language) · OpenRouter authorization")
        code.tap()
        code.typeText("sample-authorization-code")
        for _ in 0..<2 where !verify.exists { app.swipeUp() }
        waitEnabled(verify)
        app.buttons["provider.openrouter.cancel"].tap()
        XCTAssertTrue(code.waitForNonExistence(timeout: 6))
        XCTAssertTrue(authorize.waitForExistence(timeout: 6))
    }

    private func checkProviderSettings(language: String) {
        let app = launch(language: language)
        let settings = app.buttons["library.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        let provider = app.descendants(matching: .any)["provider.profile"].firstMatch
        XCTAssertTrue(provider.waitForExistence(timeout: 6))
        provider.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 6))
        search.tap()
        search.typeText("glm")
        let usageAPI = app.buttons["provider.option.glm"]
        XCTAssertTrue(usageAPI.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["provider.option.glm-coding"].exists)
        usageAPI.tap()
        let endpoint = app.staticTexts["provider.fixed-endpoint"]
        XCTAssertTrue(endpoint.waitForExistence(timeout: 6))
        XCTAssertTrue(endpoint.label.contains("https://open.bigmodel.cn/api/paas/v4"))
        XCTAssertFalse(app.textFields["provider.endpoint"].exists)
        let lookupDisclosure = language == "en" ? "Model lookup uses your key and sends no photo data." :
            "查找模型会使用你的密钥，不发送照片数据。"
        XCTAssertTrue(app.staticTexts[lookupDisclosure].exists)
        captureAccessibilityState(app, name: "\(language) · API settings")
        XCTAssertTrue(app.secureTextFields["provider.key"].exists)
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

    func testToolShelfSearchAndDraftRecovery() {
        let app = launch(language: "zh-CN")
        openSample(app)
        let canvas = app.descendants(matching: .any)["editor.canvas"].firstMatch
        let browseHeight = canvas.frame.height
        XCTAssertFalse(app.sliders["adjust.slider"].exists)
        canvas.doubleTap()
        XCTAssertEqual(canvas.value as? String, "200%")
        let shortcut = app.buttons["quick.geometry"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        shortcut.press(forDuration: 0.05, thenDragTo: shortcut.withOffset(CGVector(dx: 0, dy: -85)))
        XCTAssertTrue(app.buttons["tools.close"].waitForExistence(timeout: 5))
        app.buttons["tools.close"].tap()
        XCTAssertEqual(canvas.value as? String, "200%")
        canvas.doubleTap()
        app.buttons["quick.light.exposure"].tap()
        XCTAssertLessThan(canvas.frame.height, browseHeight)
        app.buttons["adjust.increase"].tap()
        app.buttons["adjust.toolbox"].tap()
        app.buttons["tools.scope.color"].tap()
        XCTAssertFalse(app.buttons["control.light.exposure"].exists)
        app.buttons["control.grading"].tap()
        app.alerts.firstMatch.buttons["继续编辑"].tap()
        app.buttons["tools.close"].tap()
        XCTAssertTrue(app.staticTexts["adjust.value"].label.contains("+0.05 EV"))
        app.buttons["adjust.cancel"].tap()
        XCTAssertTrue(app.buttons["quick.geometry"].waitForExistence(timeout: 5))
        app.buttons["mode.adjust"].tap()
        let search = app.textFields["tools.search"]
        search.tap()
        search.typeText("curve.master")
        app.buttons["control.curve.master"].tap()
        XCTAssertTrue(app.segmentedControls["adjust.curve.channel"].waitForExistence(timeout: 5))
        app.buttons["adjust.cancel"].tap()
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["版本 0"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["版本 1"].exists)
    }

    func testLibraryAndExposureFineSteps() {
        let app = launch(language: "zh-CN")
        XCTAssertFalse(app.staticTexts["弄影"].exists)
        openSample(app)
        app.buttons["quick.light.exposure"].tap()
        let value = app.staticTexts["adjust.value"]
        let neutral = value.label
        app.buttons["adjust.increase"].tap()
        XCTAssertTrue(value.label.contains("+0.05 EV"))
        app.buttons["adjust.decrease"].tap()
        XCTAssertEqual(value.label, neutral)
        app.buttons["adjust.decrease"].tap()
        XCTAssertTrue(value.label.replacingOccurrences(of: "−", with: "-").contains("-0.05 EV"))
        waitEnabled(app.buttons["adjust.apply"])
        app.buttons["adjust.apply"].tap()
        XCTAssertTrue(app.buttons["quick.light.exposure"].waitForExistence(timeout: 8))
    }

    func testCanvasDragAdjustsOnlyAtFitScale() {
        let app = launch()
        openSample(app)
        app.buttons["quick.light.exposure"].tap()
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
        let detail = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.35))
        detail.doubleTap()
        XCTAssertEqual(canvas.value as? String, "100%")
        canvas.pinch(withScale: 1.8, velocity: 1.5)
        XCTAssertNotEqual(canvas.value as? String, "100%")
        let parameter = app.buttons["adjust.parameter"]
        let active = parameter.label
        detail.press(forDuration: 0.05, thenDragTo: detail.withOffset(CGVector(dx: 0, dy: 45)))
        XCTAssertEqual(parameter.label, active)
        XCTAssertEqual(display.label, stagedValue)
        waitEnabled(apply)
        apply.tap()
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Revision 2"].exists)
    }

    func testCanvasTuningSwitchesParametersAndCommitsOneRevision() {
        let app = launch(language: "zh-CN")
        openSample(app)
        app.buttons["quick.light.exposure"].tap()
        let parameter = app.buttons["adjust.parameter"]
        waitForLabel("曝光", on: parameter)
        let canvas = app.descendants(matching: .any)["editor.canvas"].firstMatch
        let value = app.staticTexts["adjust.value"]
        let center = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.50))
        func drag(x: CGFloat, y: CGFloat) {
            center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: x, dy: y)),
                         withVelocity: .slow, thenHoldForDuration: 0.35)
        }
        let initial = value.label
        drag(x: 68, y: 2)
        let exposure = value.label
        XCTAssertNotEqual(exposure, initial)
        drag(x: 1, y: -40)
        waitForLabel("对比度", on: parameter)
        let neutral = value.label
        drag(x: 64, y: 0)
        let contrast = value.label
        XCTAssertNotEqual(contrast, neutral)
        drag(x: 1, y: 40)
        waitForLabel("曝光", on: parameter)
        XCTAssertEqual(value.label, exposure)

        parameter.tap()
        app.buttons["对比度"].tap()
        waitForLabel("对比度", on: parameter)
        XCTAssertEqual(value.label, contrast)
        app.buttons["compare.before"].tap()
        drag(x: 0, y: -40)
        waitForLabel("修改前", on: app.staticTexts["editor.frame-status"])
        waitForLabel("对比度", on: parameter)
        app.buttons["compare.result"].tap()
        let apply = app.buttons["adjust.apply"]
        waitEnabled(apply)
        apply.tap()
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["版本 1"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["版本 2"].exists)
    }

    func testCanvasScrubsLookStrengthAndZoomedDragOnlyPans() {
        let app = launch()
        openSample(app)
        app.buttons["mode.looks"].tap()
        app.buttons["look.ins-oat"].tap()
        let canvas = app.descendants(matching: .any)["editor.canvas"].firstMatch
        let strength = app.sliders["look.strength"]
        let apply = app.buttons["look.apply"]
        waitEnabled(apply)
        let full = strength.value as? String
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.67, dy: 0.5))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.29, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        let reduced = strength.value as? String
        XCTAssertNotEqual(reduced, full)
        start.doubleTap()
        XCTAssertEqual(canvas.value as? String, "200%")
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertEqual(strength.value as? String, reduced)
        start.doubleTap()
        XCTAssertEqual(canvas.value as? String, "100%")
        app.buttons["Cancel"].tap()
        waitForLabel("Applied", on: app.staticTexts["editor.frame-status"])
        app.buttons["editor.history"].tap()
        XCTAssertFalse(app.staticTexts["Revision 1"].exists)
    }

    func testManualComparisonHistoryExportAndResume() {
        let app = launch()
        openSample(app)
        app.buttons["quick.light.exposure"].tap()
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

    func testRotateThenCropAppliesOneRevision() {
        let app = launch()
        openSample(app)
        app.buttons["adjust.toolbox"].tap()
        let geometry = app.buttons["control.geometry"]
        XCTAssertTrue(geometry.isHittable)
        geometry.tap()

        let rotate = app.buttons["geometry.rotate"]
        waitEnabled(rotate)
        rotate.tap()
        let crop = app.buttons["4:5"]
        waitEnabled(crop)
        crop.tap()
        waitForLabel("Manual preview", on: app.staticTexts["editor.frame-status"])
        let complete = app.buttons["adjust.apply"]
        waitEnabled(complete)
        complete.tap()
        XCTAssertTrue(app.buttons["quick.light.exposure"].waitForExistence(timeout: 8))

        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Revision 2"].exists)
    }

    func testExportCanOpenSaveToFilesAgainAfterCancellingThePicker() {
        let app = launch()
        openSample(app)
        app.buttons["editor.export"].tap()
        let verifyLargeText = ProcessInfo.processInfo.environment["IOS_ACCESSIBILITY_WORKFLOW"] == "1"
        let render = app.buttons["export.render"]
        if verifyLargeText {
            waitEnabled(render)
            XCTAssertTrue(render.isHittable)
            captureAccessibilityState(app, name: "Export · ready to render")
        }
        render.tap()
        let saveToFiles = app.buttons["export.save-files"]
        XCTAssertTrue(saveToFiles.waitForExistence(timeout: 12))
        if verifyLargeText {
            XCTAssertTrue(saveToFiles.isHittable)
            XCTAssertTrue(app.buttons["export.share"].isHittable)
            captureAccessibilityState(app, name: "Export · ready to save")
        }
        if !saveToFiles.isHittable { app.swipeUp() }

        for _ in 0..<2 {
            saveToFiles.tap()
            let save = app.navigationBars.buttons.matching(NSPredicate(
                format: "label IN %@", ["Save", "存储", "保存"]
            )).firstMatch
            XCTAssertTrue(save.waitForExistence(timeout: 10))
            let buttons = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消", "Close", "关闭"]))
            if let cancel = buttons.allElementsBoundByIndex.first(where: \.isHittable) {
                cancel.tap()
            } else {
                // The document browser shown inside an iOS sheet can omit the Cancel button.
                let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
                top.press(forDuration: 0.07, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
            }
            XCTAssertTrue(save.waitForNonExistence(timeout: 8))
            waitEnabled(saveToFiles)
            XCTAssertTrue(saveToFiles.isHittable)
        }
        XCTAssertTrue(app.buttons["export.share"].exists)
        app.buttons["Close"].tap()
        XCTAssertTrue(saveToFiles.waitForNonExistence(timeout: 8))
    }

    func testExportSavedToFilesSurvivesClosingAndRelaunching() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let folderPath = environment["IOS_QA_EXPORT_FOLDER"], let expectedDigest = environment["IOS_QA_EXPORT_SHA256"] else {
            throw XCTSkip("Stage a new local Files folder and a CLI reference digest for this opt-in test.")
        }
        let folder = URL(filePath: folderPath, directoryHint: .isDirectory)
        let saved = folder.appending(path: "LumaSway.jpg")
        XCTAssertFalse(FileManager.default.fileExists(atPath: saved.path))

        let app = launch()
        openSample(app)
        app.buttons["editor.export"].tap()
        app.buttons["export.render"].tap()
        let saveToFiles = app.buttons["export.save-files"]
        XCTAssertTrue(saveToFiles.waitForExistence(timeout: 12))
        if !saveToFiles.isHittable { app.swipeUp() }
        saveToFiles.tap()
        saveCopy(in: folder, using: app)
        let bytes = try Data(contentsOf: saved)
        XCTAssertTrue(bytes.starts(with: [0xff, 0xd8, 0xff]))
        XCTAssertEqual(SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(), expectedDigest)

        app.buttons["Close"].tap()
        XCTAssertTrue(saveToFiles.waitForNonExistence(timeout: 8))
        app.terminate()
        app.launch()
        waitEnabled(app.buttons["library.sample"])
        XCTAssertEqual(try Data(contentsOf: saved), bytes)
    }

    func testProjectCopyFromFilesRetainsOriginalAndCanBeEditedIndependently() throws {
        guard let folderPath = ProcessInfo.processInfo.environment["IOS_QA_PROJECT_COPY_FOLDER"] else {
            throw XCTSkip("Stage a new local Files folder for the project copy.")
        }
        let folder = URL(filePath: folderPath, directoryHint: .isDirectory)
        let package = folder.appending(path: "rainy-street.photoproj", directoryHint: .isDirectory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: package.path))
        let app = launch()
        openSample(app)
        app.buttons["quick.light.exposure"].tap()

        let slider = app.sliders["adjust.slider"]
        let apply = app.buttons["adjust.apply"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 0.7)
        waitEnabled(apply)
        apply.tap()
        waitEnabled(app.buttons["editor.back"])
        app.buttons["editor.back"].tap()
        let actions = app.buttons["library.latest-actions"]
        waitEnabled(actions)
        if !actions.isHittable { app.swipeUp() }
        actions.tap()
        app.buttons["library.save-project-copy"].tap()
        saveCopy(in: folder, using: app)

        struct SavedProject: Decodable {
            let originalPath: String
            let originalSha256: String
            let currentRevision: UInt64
        }
        let manifestURL = package.appending(path: "manifest.json")
        let manifest = try Data(contentsOf: manifestURL)
        let project = try JSONDecoder().decode(SavedProject.self, from: manifest)
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "rainy-street", withExtension: "jpg"))
        let original = package.appending(path: project.originalPath)
        let originalBytes = try Data(contentsOf: original)
        XCTAssertEqual(originalBytes, try Data(contentsOf: source))
        XCTAssertEqual(SHA256.hash(data: originalBytes).map { String(format: "%02x", $0) }.joined(), project.originalSha256)
        XCTAssertEqual(project.currentRevision, 1)

        app.open(package)
        let history = app.buttons["editor.history"]
        XCTAssertTrue(history.waitForExistence(timeout: 20))
        history.tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 8))
        app.buttons["Close"].tap()
        app.buttons["quick.light.exposure"].tap()
        slider.adjust(toNormalizedSliderPosition: 0.35)
        waitEnabled(apply)
        apply.tap()
        history.tap()
        XCTAssertTrue(app.staticTexts["Revision 2"].waitForExistence(timeout: 8))
        XCTAssertEqual(try Data(contentsOf: manifestURL), manifest)
        XCTAssertEqual(try Data(contentsOf: original), originalBytes)
    }

    private func saveCopy(in folder: URL, using app: XCUIApplication) {
        let save = app.navigationBars.buttons.matching(NSPredicate(
            format: "label IN %@", ["Save", "存储", "保存"]
        )).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        if ProcessInfo.processInfo.environment["IOS_ACCESSIBILITY_WORKFLOW"] == "1" {
            openFilesDestinationAtAccessibilityTextSize(folder.lastPathComponent, in: app)
        } else {
            let elements = app.descendants(matching: .any)
            let destination = elements.matching(NSPredicate(format: "label BEGINSWITH %@", folder.lastPathComponent)).firstMatch
            if !destination.exists {
                let browse = app.buttons.matching(NSPredicate(format: "label IN %@", ["Browse", "浏览"])).firstMatch
                if browse.exists && browse.isHittable { browse.tap() }
                let local = elements.matching(NSPredicate(
                    format: "label IN %@", ["On My iPhone", "我的 iPhone", "在我的 iPhone 上"]
                )).firstMatch
                if local.exists && local.isHittable { local.tap() }
            }
            if !destination.waitForExistence(timeout: 6) {
                let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                screenshot.name = "Save copy destination"
                screenshot.lifetime = .keepAlways
                add(screenshot)
                print(app.debugDescription)
            }
            XCTAssertTrue(destination.exists)
            destination.tap()
        }
        waitEnabled(save)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
    }

    private func openFilesDestinationAtAccessibilityTextSize(_ name: String, in app: XCUIApplication) {
        let heading = app.navigationBars.descendants(matching: .any).matching(NSPredicate(
            format: "label IN %@ OR identifier == %@", [name, "\(name), Actions Menu", "\(name), 操作菜单"], name
        )).firstMatch
        if heading.exists { return }

        let locations = app.navigationBars.buttons.matching(NSPredicate(
            format: "label IN %@", ["Browse", "浏览"]
        )).firstMatch
        let localParent = app.navigationBars.buttons.matching(NSPredicate(
            format: "label IN %@", ["On My iPhone", "我的 iPhone", "在我的 iPhone 上"]
        )).firstMatch
        let local = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier IN %@", ["DOC.sidebar.item.On My iPhone", "DOC.sidebar.item.我的 iPhone"]
        )).firstMatch
        let localRoot = app.otherElements.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@",
            "DOC.browsingRoot", "Title: On My iPhone"
        )).firstMatch
        // The provider root keeps its identifier even while the picker is inside a child folder.
        if !locations.exists && localParent.isHittable { localParent.tap() }
        if !localRoot.exists {
            if !local.isHittable && locations.isHittable { locations.tap() }
            if local.waitForExistence(timeout: 12) && local.isHittable { local.tap() }
        }

        let browser = app.collectionViews["File View"]
        guard browser.waitForExistence(timeout: 12) else {
            captureAccessibilityState(app, name: "Files · local directory unavailable")
            print(app.debugDescription)
            XCTFail("Open On My iPhone in the Files picker.")
            return
        }
        if (browser.value as? String) == "Icon Mode" {
            // Prefer the system list layout when large icon captions fill the picker.
            let more = app.navigationBars.buttons["More"].firstMatch
            waitEnabled(more)
            more.tap()
            let list = app.descendants(matching: .any).matching(NSPredicate(
                format: "label IN %@", ["List", "列表"]
            )).firstMatch
            guard list.waitForExistence(timeout: 10) else {
                captureAccessibilityState(app, name: "Files · view menu")
                print(app.debugDescription)
                XCTFail("The Files view menu must offer List.")
                return
            }
            list.tap()
        }
        let namedFolder = NSPredicate(format: "identifier CONTAINS %@ OR label CONTAINS %@", name, name)
        let folder = browser.cells.matching(namedFolder).firstMatch
        if folder.isHittable {
            folder.tap()
        } else {
            // A pull-down at the top of the compact Files sheet dismisses it.
            let search = app.navigationBars.searchFields.firstMatch
            guard search.waitForExistence(timeout: 10) && search.isHittable else {
                captureAccessibilityState(app, name: "Files · search unavailable")
                XCTFail("Open the search field in the Files picker.")
                return
            }
            search.tap()
            search.typeText(name + "\n")
            let result = app.cells.matching(namedFolder).firstMatch
            guard result.waitForExistence(timeout: 12) && result.isHittable else {
                captureAccessibilityState(app, name: "Files · folder search result unavailable")
                print(app.debugDescription)
                XCTFail("Find the designated folder in Files search.")
                return
            }
            result.tap()
        }

        if !heading.waitForExistence(timeout: 15) {
            captureAccessibilityState(app, name: "Files · destination not confirmed")
            print(app.debugDescription)
            XCTFail("Open the designated folder before saving.")
        }
    }

    func testDeleteProjectCanBeCancelledAndPersistsAfterRelaunch() {
        let app = launch()
        openSample(app)
        app.buttons["editor.back"].tap()
        openSample(app)
        app.buttons["quick.light.exposure"].tap()
        let slider = app.sliders["adjust.slider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 0.75)
        let apply = app.buttons["adjust.apply"]
        waitEnabled(apply)
        apply.tap()
        waitEnabled(app.buttons["editor.back"])
        app.buttons["editor.back"].tap()

        let actions = app.buttons["library.latest-actions"]
        let latest = app.buttons["library.latest"]
        let confirm = app.alerts["Delete Project?"]
        waitEnabled(actions)
        actions.tap()
        app.buttons["Delete Project"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        confirm.buttons["Cancel"].tap()
        waitEnabled(latest)
        latest.tap()
        XCTAssertTrue(app.buttons["editor.history"].waitForExistence(timeout: 12))
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 8))
        app.buttons["Close"].tap()
        app.buttons["editor.back"].tap()

        waitEnabled(actions)
        actions.tap()
        app.buttons["Delete Project"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        confirm.buttons["Delete"].tap()
        waitEnabled(latest)
        app.terminate()
        app.launch()
        waitEnabled(latest)
        latest.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        let reopened = app.buttons["editor.history"].waitForExistence(timeout: 12)
        if !reopened { captureAccessibilityState(app, name: "After reopening the retained project") }
        XCTAssertTrue(reopened)
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 0"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Revision 1"].exists)
    }

    func testProposalDetailOpensManualDraftWhileComparingBefore() {
        let app = launch(useBuiltInAdvisor: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        let suggestion = app.buttons["chat.suggest-light"]
        waitEnabled(suggestion)
        suggestion.tap()
        waitEnabled(app.buttons["chat.apply"])

        let timeline = app.scrollViews["chat.timeline"]
        let details = app.buttons["chat.details"]
        for _ in 0..<3 where !details.isHittable { timeline.swipeUp() }
        XCTAssertTrue(details.isHittable)
        details.tap()
        app.buttons["compare.before"].tap()
        waitForLabel("Before", on: app.staticTexts["editor.frame-status"])

        let manual = timeline.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "chat.manual.")).firstMatch
        for _ in 0..<3 where !manual.isHittable { timeline.swipeUp() }
        XCTAssertTrue(manual.isHittable)
        manual.tap()
        waitForLabel("Manual preview", on: app.staticTexts["editor.frame-status"])
        let apply = app.buttons["adjust.apply"]
        waitEnabled(apply)
        apply.tap()
        XCTAssertTrue(app.buttons["quick.light.exposure"].waitForExistence(timeout: 8))
        app.buttons["mode.chat"].tap()
        waitForLabel("Based on an earlier revision", on: app.staticTexts["chat.proposal"])
    }

    func testLocalAgentCandidateAndManualHandoff() {
        let app = launch(useBuiltInAdvisor: true)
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
        app.buttons["quick.light.exposure"].tap()
        XCTAssertTrue(app.sliders["adjust.slider"].waitForExistence(timeout: 5))
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 12))
        app.buttons["history.undo"].tap()
        XCTAssertTrue(app.staticTexts["Revision 2"].waitForExistence(timeout: 12))
        app.buttons["Close"].tap()
        app.buttons["mode.chat"].tap()
        waitForLabel("Proposal undone", on: app.staticTexts["chat.proposal"])

        app.buttons["editor.history"].tap()
        app.buttons["history.redo"].tap()
        XCTAssertTrue(app.staticTexts["Revision 3"].waitForExistence(timeout: 12))
        app.buttons["Close"].tap()
        waitForLabel("Proposal applied", on: app.staticTexts["chat.proposal"])

        app.buttons["editor.back"].tap()
        let recent = app.buttons["library.latest"]
        waitEnabled(recent)
        recent.tap()
        XCTAssertTrue(app.buttons["editor.history"].waitForExistence(timeout: 12))
        app.buttons["mode.chat"].tap()
        XCTAssertTrue(app.buttons["chat.suggest-mono"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["chat.proposal"].exists)
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 3"].waitForExistence(timeout: 12))
    }

    func testColdRecentRAWShowsSavedThumbnailAndCancels() throws {
        guard let projectName = ProcessInfo.processInfo.environment["IOS_QA_COLD_RAW_PROJECT"] else {
            throw XCTSkip("Stage a large RAW project and its saved thumbnail as the latest project.")
        }
        let app = launch()
        let recent = app.buttons["library.latest"]
        waitEnabled(recent)
        XCTAssertTrue(recent.label.contains(projectName))
        recent.tap()

        let preview = app.staticTexts["library.project-thumbnail-preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertEqual(preview.label, "Saved project thumbnail")
        XCTAssertFalse(app.staticTexts["library.raw-import-preview"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Saved RAW thumbnail while opening from Recents"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["library.cancel-opening"].tap()
        waitEnabled(recent)
        XCTAssertFalse(app.buttons["editor.history"].exists)

        recent.tap()
        XCTAssertTrue(app.buttons["editor.history"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["editor.source"].label, "RAW")
        XCTAssertFalse(preview.exists)
    }

    func testCancellingProjectOpenedFromFilesLeavesTheLibraryReadyToRetry() throws {
        guard let fixture = ProcessInfo.processInfo.environment["IOS_QA_RESTORE_CANCEL_PACKAGE"] else {
            throw XCTSkip("Stage a portable project with a large history in Files.")
        }
        let package = URL(fileURLWithPath: fixture, isDirectory: true)
        let app = launch()
        let more = app.buttons["library.more-import"]
        waitEnabled(more)
        let projectButtons = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR identifier BEGINSWITH %@", "library.latest", "library.recent."
        ))
        let projectCount = projectButtons.count

        app.open(package)
        let cancel = app.buttons["library.cancel-transfer"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 6))
        cancel.tap()
        waitEnabled(more, timeout: 18)
        XCTAssertEqual(projectButtons.count, projectCount)
        XCTAssertFalse(app.buttons["editor.history"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)

        app.open(package)
        let history = app.buttons["editor.history"]
        XCTAssertTrue(history.waitForExistence(timeout: 30))
        XCTAssertEqual(app.staticTexts["editor.source"].label, "RAW")
        history.tap()
        XCTAssertTrue(app.staticTexts["Revision 6500"].waitForExistence(timeout: 8))

        let earlier = app.buttons["history.load-earlier"]
        for _ in 0..<8 where !earlier.isHittable { app.swipeUp() }
        XCTAssertTrue(earlier.isHittable)
        earlier.tap()
        let olderRevision = app.staticTexts["Revision 6453"]
        for _ in 0..<8 where !olderRevision.isHittable { app.swipeUp() }
        XCTAssertTrue(olderRevision.isHittable)
    }

    func testBatchFilesReportsAndRetriesOnlyTheDamagedInput() throws {
        guard let fixture = ProcessInfo.processInfo.environment["IOS_QA_BATCH_FOLDER"] else {
            throw XCTSkip("Stage a mixed JPEG and RAW batch in the system Files provider.")
        }
        let app = launch()
        let files = app.buttons["library.files"]
        waitEnabled(files)
        files.tap()

        let folder = URL(fileURLWithPath: fixture, isDirectory: true)
        let repairName = "B Retry Photo.jpg"
        let good = "A Batch Street.jpg"
        let locations = app.descendants(matching: .any)
        func element(_ title: String) -> XCUIElement {
            locations.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        }
        if !element(good).exists {
            let browse = app.buttons.matching(NSPredicate(format: "label IN %@", ["Browse", "浏览"])).firstMatch
            if browse.waitForExistence(timeout: 5) { browse.tap() }
            let batchFolder = element(folder.lastPathComponent)
            if !batchFolder.waitForExistence(timeout: 2) {
                let local = locations.matching(NSPredicate(
                    format: "label IN %@", ["On My iPhone", "我的 iPhone", "在我的 iPhone 上"]
                )).firstMatch
                if local.waitForExistence(timeout: 5) { local.tap() }
            }
            if !batchFolder.waitForExistence(timeout: 5) { print(app.debugDescription) }
            XCTAssertTrue(batchFolder.exists)
            batchFolder.tap()
        }

        for name in [good, repairName, "C Batch Sony.arw"] {
            let base = URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent
            let photo = element(base)
            if !photo.waitForExistence(timeout: 6) { print(app.debugDescription) }
            XCTAssertTrue(photo.exists)
            photo.tap()
        }
        let open = app.buttons.matching(NSPredicate(format: "label IN %@", ["Open", "打开"])).firstMatch
        if !open.waitForExistence(timeout: 5) { print(app.debugDescription) }
        XCTAssertTrue(open.exists)
        open.tap()

        let alert = app.alerts["Import incomplete"]
        XCTAssertTrue(alert.waitForExistence(timeout: 20))
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Imported 2 of 3")).firstMatch.exists)
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", repairName)).firstMatch.exists)
        alert.buttons["Close"].firstMatch.tap()
        let pending = app.buttons["library.batch-retry"]
        waitEnabled(pending)
        XCTAssertEqual(app.staticTexts["library.batch-result"].label, "Imported 2 of 3")

        let goodData = try Data(contentsOf: folder.appending(path: good))
        try goodData.write(to: folder.appending(path: repairName), options: .atomic)
        pending.tap()
        let summary = app.staticTexts["library.batch-result"]
        XCTAssertTrue(summary.waitForExistence(timeout: 12))
        waitForLabel("Imported 1 of 1", on: summary)
        XCTAssertFalse(pending.exists)
        XCTAssertFalse(app.buttons["editor.history"].exists)
    }

    func testSystemPhotosPickerImportsTheSelectedCameraPhoto() throws {
        guard let expectedType = ProcessInfo.processInfo.environment["IOS_QA_PHOTOS_SOURCE_TYPE"] else {
            throw XCTSkip("Stage the camera photo fixture in the system Photos library.")
        }
        let app = launch()
        let photos = app.buttons["library.photos"]
        waitEnabled(photos)
        if expectedType != "JPEG" {
            app.buttons["library.more-import"].tap()
            let original = app.buttons["library.raw-original"]
            XCTAssertTrue(original.waitForExistence(timeout: 5))
            original.tap()
        } else {
            photos.tap()
        }
        tapPhotosFixture(in: app)
        let add = app.buttons["Add"]
        if add.exists { add.tap() }
        if expectedType.hasPrefix("LIMITED") {
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let limit = system.buttons.matching(NSPredicate(
                format: "label BEGINSWITH %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@",
                "Limit Access", "限制访问", "Select Photos"
            )).firstMatch
            XCTAssertTrue(limit.waitForExistence(timeout: 8))
            limit.tap()
            let recovering = expectedType != "LIMITED"
            choosePhotoFromLimitedLibrary(app, includesFixture: !recovering)
            if recovering {
                let manage = app.alerts.firstMatch.buttons["Manage Photos Access"].firstMatch
                XCTAssertTrue(manage.waitForExistence(timeout: 10))
                XCTAssertFalse(app.staticTexts["editor.source"].exists)
                manage.tap()
                if expectedType == "LIMITED_KEEP" {
                    finishLimitedLibrarySelection(app)
                    waitEnabled(photos)
                    XCTAssertFalse(app.staticTexts["editor.source"].exists)
                    return
                }
                choosePhotoFromLimitedLibrary(app)
            }
        } else if expectedType == "RAW" {
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let permit = system.buttons.matching(NSPredicate(format: "label IN %@", ["Allow Full Access", "允许完全访问"])).firstMatch
            if permit.waitForExistence(timeout: 2) { permit.tap() }
        }
        if expectedType == "DENIED" {
            let alert = app.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 12))
            XCTAssertTrue(alert.staticTexts["Allow access to the photo in Settings, or import the RAW file from Files."].exists)
            XCTAssertTrue(alert.buttons["Open Settings"].firstMatch.exists)
            XCTAssertFalse(app.staticTexts["editor.source"].exists)
            return
        }
        let source = app.staticTexts["editor.source"]
        XCTAssertTrue(source.waitForExistence(timeout: 20))
        XCTAssertEqual(source.label, expectedType.hasPrefix("LIMITED") ? "RAW" : expectedType)
        app.buttons["quick.light.exposure"].tap()

        let slider = app.sliders["adjust.slider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 0.6)
        let apply = app.buttons["adjust.apply"]
        waitEnabled(apply)
        apply.tap()
        app.buttons["editor.export"].tap()
        app.buttons["export.render"].tap()
        XCTAssertTrue(app.buttons["export.share"].waitForExistence(timeout: 20))
    }

    private func choosePhotoFromLimitedLibrary(_ app: XCUIApplication, includesFixture: Bool = true) {
        tapPhotosFixture(in: app, includesFixture: includesFixture)
        finishLimitedLibrarySelection(app)
    }

    private func finishLimitedLibrarySelection(_ app: XCUIApplication) {
        let confirm = app.buttons.matching(NSPredicate(
            format: "label IN %@ OR identifier IN %@",
            ["Done", "完成", "Allow Access", "允许访问", "Allow Selected Photos", "允许访问所选照片"],
            ["Add", "Done"]
        )).firstMatch
        if !confirm.waitForExistence(timeout: 5) { print(app.debugDescription) }
        XCTAssertTrue(confirm.exists)
        confirm.tap()
    }

    private func tapPhotosFixture(in app: XCUIApplication, includesFixture: Bool = true) {
        let photo = app.images.matching(NSPredicate(
            format: "label MATCHES %@", "(Photo|照片), (March 21, 2027|2027年3月21日), [^,]+"
        )).firstMatch
        if photo.waitForExistence(timeout: 5), photo.isHittable {
            if includesFixture {
                photo.tap()
            } else {
                photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    .withOffset(CGVector(dx: photo.frame.width + 4, dy: 0)).tap()
            }
        } else {
            let firstRow = app.otherElements.matching(NSPredicate(
                format: "identifier == %@ AND (label BEGINSWITH %@ OR label BEGINSWITH %@)",
                "PXGGridLayout-Group", "Photo, March 21, 2027", "Photo, 2027年3月21日"
            )).firstMatch
            if !firstRow.waitForExistence(timeout: 5) { print(app.debugDescription) }
            XCTAssertTrue(firstRow.exists)
            // The dated fixture is the most recent item in the default three-column picker.
            firstRow.coordinate(withNormalizedOffset: CGVector(dx: includesFixture ? 1.0 / 6 : 0.5, dy: 0))
                .withOffset(CGVector(dx: 0, dy: firstRow.frame.width / 6)).tap()
        }
    }

    func testEmbeddedPreviewOffersSeparateFullRAWProject() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_QA_FULL_RAW_PROJECT"] == "1",
                          "Stage FullRAWPreviewFixture.photoproj as the latest project.")
        let app = launch(language: "en")
        let embedded = "Embedded preview"
        let recent = app.buttons["library.latest"]
        waitEnabled(recent)
        XCTAssertEqual(recent.label, "nef-nikon-zf-he")
        XCTAssertTrue((recent.value as? String)?.contains(embedded) == true)
        let actions = app.buttons["library.latest-actions"]
        let createAction = app.buttons["Create Full RAW Project…"]
        let confirmation = app.alerts["Create Full RAW Project?"]
        func showConfirmation() {
            if !actions.isHittable { app.swipeUp() }
            actions.tap()
            XCTAssertTrue(createAction.waitForExistence(timeout: 5))
            createAction.tap()
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        }
        showConfirmation()
        confirmation.buttons["Cancel"].tap()
        waitEnabled(actions)
        showConfirmation()
        confirmation.buttons["Create Project"].tap()

        let source = app.staticTexts["editor.source"]
        let history = app.buttons["editor.history"]
        XCTAssertTrue(source.waitForExistence(timeout: 20))
        XCTAssertEqual(source.label, "RAW")
        history.tap()
        XCTAssertTrue(app.staticTexts["Revision 0"].waitForExistence(timeout: 8))
        app.buttons["Close"].tap()
        app.buttons["editor.back"].tap()
        waitEnabled(recent)
        XCTAssertTrue((recent.value as? String)?.contains("RAW") == true)
        let preview = app.buttons["library.recent.FullRAWPreviewFixture.photoproj"]
        waitEnabled(preview)
        if !preview.isHittable { app.swipeUp() }
        preview.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 12))
        XCTAssertEqual(source.label, embedded)
        history.tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 8))
    }

    func testFilesRestoresNewerRAWProjectAndOffersEmbeddedPreview() throws {
        guard let fixture = ProcessInfo.processInfo.environment["IOS_QA_NEWER_RAW_PACKAGE"] else {
            throw XCTSkip("Stage the Nikon RAW project created on iOS 26.")
        }
        let app = launch(language: "en")
        waitEnabled(app.buttons["library.more-import"])
        app.open(URL(fileURLWithPath: fixture, isDirectory: true))

        let source = app.staticTexts["editor.source"]
        let history = app.buttons["editor.history"]
        XCTAssertTrue(source.waitForExistence(timeout: 20))
        XCTAssertEqual(source.label, "RAW")
        history.tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 8))
    }

    func testRecentRAWFromNewerIOSShowsLocalizedDecoderGuidance() throws {
        guard let projectName = ProcessInfo.processInfo.environment["IOS_QA_INCOMPATIBLE_RAW_PROJECT"] else {
            throw XCTSkip("Stage a recent RAW project whose recorded decoder is unavailable on this iOS version.")
        }
        let app = launch(language: "zh-CN")
        let predicate = NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "library.recent.", projectName)
        let recent = app.buttons.matching(predicate).firstMatch
        waitEnabled(recent)
        recent.tap()
        let dialog = app.alerts["RAW 解码器不可用"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 8))
        XCTAssertTrue(dialog.buttons["创建预览项目"].exists)
        dialog.buttons["关闭"].tap()
        waitEnabled(recent)
        XCTAssertFalse(app.buttons["editor.history"].exists)
    }

    func testLibraryImportControlsAtAccessibilityTextSize() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_ACCESSIBILITY_WORKFLOW"] == "1")
        let app = launch()
        let photos = app.buttons["library.photos"]
        let files = app.buttons["library.files"]
        let more = app.buttons["library.more-import"]
        waitEnabled(photos)
        for button in [photos, files, more] { XCTAssertTrue(button.isHittable) }
        XCTAssertLessThan(photos.frame.maxY, files.frame.minY)
        XCTAssertLessThan(files.frame.maxY, more.frame.minY)
        captureAccessibilityState(app, name: "Library import controls at largest text size")
        more.tap()
        XCTAssertTrue(app.buttons["library.restore-project"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["library.camera-import"].exists)
        checkCameraReceiverAtAccessibilityTextSize(app, language: "en")
    }

    func testChineseCameraReceiverAtAccessibilityTextSize() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_ACCESSIBILITY_WORKFLOW"] == "1")
        let app = launch(language: "zh-CN")
        let more = app.buttons["library.more-import"]
        waitEnabled(more)
        more.tap()
        checkCameraReceiverAtAccessibilityTextSize(app, language: "zh-CN")
    }

    private func checkCameraReceiverAtAccessibilityTextSize(_ app: XCUIApplication, language: String) {
        let english = language == "en"
        let camera = app.buttons["library.camera-import"]
        waitEnabled(camera)
        camera.tap()
        let start = app.buttons["camera.start"]
        waitEnabled(start)
        XCTAssertTrue(start.isHittable)
        XCTAssertEqual(start.label, english ? "Start Wi-Fi receiver" : "开启 Wi‑Fi 接收")
        XCTAssertGreaterThanOrEqual(start.frame.height, 44)
        captureAccessibilityState(app, name: "\(language) · Camera receiver at largest text size")
        app.buttons[english ? "Done" : "完成"].tap()
        XCTAssertTrue(start.waitForNonExistence(timeout: 6))
    }

    func testRecentProjectCardsKeepThumbnailsAndMenusInsideTheirColumns() throws {
        guard let layout = ProcessInfo.processInfo.environment["IOS_QA_RECENTS_LAYOUT"] else {
            throw XCTSkip("Stage the portrait and landscape library fixtures.")
        }
        let accessibility = layout == "accessibility"
        let app = launch(language: accessibility ? "zh-CN" : "en")
        let portrait = app.buttons["library.latest"]
        let portraitMenu = app.buttons["library.latest-actions"]
        let landscape = app.buttons["library.recent.recents-qa-landscape.photoproj"]
        let landscapeMenu = app.buttons["library.actions.recents-qa-landscape.photoproj"]
        let portraitTitle = "Rainy Street Evening Contact Sheet"
        let landscapeTitle = "山谷的光与远处的房子－横幅取景原片"
        waitEnabled(portrait)
        if accessibility { revealRecentProjectMenu(portraitMenu, in: app) }
        waitEnabled(portraitMenu)
        captureAccessibilityState(app, name: accessibility ? "Recents at maximum text size" : "Recents two-column layout")
        XCTAssertTrue(portrait.label.contains(portraitTitle))
        XCTAssertTrue(portrait.frame.contains(portraitMenu.frame))
        XCTAssertGreaterThanOrEqual(portrait.frame.minX, app.frame.minX + 19)
        let portraitWidth = portrait.frame.width

        if accessibility {
            XCTAssertEqual(portraitWidth, app.frame.width - 40, accuracy: 2)
            checkRecentProjectMenu(portraitMenu, title: portraitTitle, app: app, chinese: true)
            revealRecentProjectMenu(landscapeMenu, in: app)
            waitEnabled(landscapeMenu)
            XCTAssertEqual(landscape.frame.width, portraitWidth, accuracy: 2)
        } else {
            waitEnabled(landscape)
            XCTAssertGreaterThanOrEqual(landscape.frame.minX, portrait.frame.maxX + 10)
            XCTAssertLessThanOrEqual(landscape.frame.maxX, app.frame.maxX - 19)
            XCTAssertEqual(portrait.frame.width, landscape.frame.width, accuracy: 2)
            checkRecentProjectMenu(portraitMenu, title: portraitTitle, app: app, chinese: false)
        }
        XCTAssertTrue(landscape.label.contains(landscapeTitle))
        XCTAssertTrue(landscape.frame.contains(landscapeMenu.frame))
        checkRecentProjectMenu(landscapeMenu, title: landscapeTitle, app: app, chinese: accessibility)
    }

    private func revealRecentProjectMenu(_ menu: XCUIElement, in app: XCUIApplication) {
        let scroll = app.scrollViews.firstMatch
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.83))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.50))
        for _ in 0..<6 where !menu.isHittable {
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
    }

    private func checkRecentProjectMenu(_ menu: XCUIElement, title: String, app: XCUIApplication, chinese: Bool) {
        XCTAssertTrue(menu.isHittable)
        menu.tap()
        let remove = app.buttons[chinese ? "删除项目" : "Delete Project"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        let confirmation = app.alerts[chinese ? "删除项目？" : "Delete Project?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmation.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", title)).firstMatch.exists)
        confirmation.buttons[chinese ? "取消" : "Cancel"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
    }

    func testEnglishAgentWorkflowAtAccessibilityTextSize() throws {
        try checkAgentWorkflowAtAccessibilityTextSize(language: "en")
    }

    func testChineseAgentWorkflowAtAccessibilityTextSize() throws {
        try checkAgentWorkflowAtAccessibilityTextSize(language: "zh-CN")
    }

    func testEnglishPrimaryScreensAccessibilityAudit() throws {
        try auditPrimaryScreens(language: "en")
    }

    func testChinesePrimaryScreensAccessibilityAudit() throws {
        try auditPrimaryScreens(language: "zh-CN")
    }

    private func auditPrimaryScreens(language: String) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_ACCESSIBILITY_AUDIT"] == "1")
        let app = launch(language: language, useBuiltInAdvisor: true)
        let english = language == "en"
        waitEnabled(app.buttons["library.photos"])
        try audit(app, screen: "\(language) library")

        app.buttons["library.more-import"].tap()
        let camera = app.buttons["library.camera-import"]
        waitEnabled(camera)
        camera.tap()
        waitEnabled(app.buttons["camera.start"])
        try audit(app, screen: "\(language) camera")
        app.buttons[english ? "Done" : "完成"].tap()

        openSample(app)
        try audit(app, screen: "\(language) adjust")
        app.buttons["mode.chat"].tap()
        waitEnabled(app.buttons["chat.suggest-mono"])
        app.buttons["chat.suggest-mono"].tap()
        XCTAssertTrue(app.staticTexts["chat.proposal"].waitForExistence(timeout: 20))
        let apply = app.buttons["chat.apply"]
        waitEnabled(apply, timeout: 20)
        let timeline = app.scrollViews["chat.timeline"]
        for _ in 0..<3 where !apply.isHittable { timeline.swipeUp() }
        XCTAssertTrue(apply.isHittable)
        try audit(app, screen: "\(language) proposal")

        app.buttons["editor.export"].tap()
        waitEnabled(app.buttons["export.render"])
        try audit(app, screen: "\(language) export")
    }

    private func audit(_ app: XCUIApplication, screen: String) throws {
        var findings: [String] = []
        try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .textClipped,
                                                .dynamicType, .trait]) { issue in
            let element = issue.element
            let line = "\(issue.auditType.rawValue) | \(element?.identifier ?? "") | \(element?.label ?? "") | " +
                "\(issue.compactDescription) | \(issue.detailedDescription)"
            findings.append(line)
            print("ACCESSIBILITY AUDIT \(screen) | \(line)")
            return true
        }
        let report = XCTAttachment(string: ([screen] + findings).joined(separator: "\n"))
        report.name = "Accessibility audit · \(screen)"
        report.lifetime = .keepAlways
        add(report)
        print("ACCESSIBILITY AUDIT \(screen) | \(findings.count) findings")
    }

    private func checkAgentWorkflowAtAccessibilityTextSize(language: String) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_ACCESSIBILITY_WORKFLOW"] == "1")
        let english = language == "en"
        let app = launch(language: language, useBuiltInAdvisor: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        let prompt = app.descendants(matching: .any)["chat.prompt"].firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 6))
        XCTAssertTrue(prompt.isHittable)
        prompt.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 6))
        prompt.typeText("Try black and white")
        let send = app.buttons["chat.send"]
        waitEnabled(send)
        XCTAssertTrue(send.isHittable, "Send must stay reachable while the software keyboard is open.")
        XCTAssertGreaterThanOrEqual(send.frame.height, 44)
        captureAccessibilityState(app, name: "\(language) · composing")
        send.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.25)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8))

        let timeline = app.scrollViews["chat.timeline"]
        XCTAssertLessThanOrEqual(timeline.frame.maxX, app.frame.maxX)
        XCTAssertGreaterThan(timeline.frame.height, 100)
        let apply = app.buttons["chat.apply"]
        waitEnabled(apply)
        for _ in 0..<3 where !apply.isHittable { timeline.swipeUp() }
        XCTAssertTrue(apply.isHittable)
        XCTAssertGreaterThanOrEqual(apply.frame.height, 44)
        let choices = app.scrollViews["compare.choices"]
        XCTAssertTrue(choices.exists)
        let status = app.staticTexts["editor.frame-status"]
        for (choice, label) in [("before", english ? "Before" : "修改前"),
                                ("result", english ? "Proposal preview" : "方案预览")] {
            let button = app.buttons["compare.\(choice)"]
            for _ in 0..<3 where !button.isHittable { choices.swipeLeft() }
            XCTAssertTrue(button.isHittable)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            button.tap()
            waitForLabel(label, on: status)
        }
        XCTAssertGreaterThanOrEqual(status.frame.height, 28, "The preview status must scale at accessibility sizes.")
        for _ in 0..<3 where !apply.isHittable { timeline.swipeUp() }
        captureAccessibilityState(app, name: "\(language) · reviewing")
        apply.tap()
        XCTAssertTrue(app.staticTexts[english ? "Proposal applied" : "方案已应用"].waitForExistence(timeout: 12))
        app.buttons["mode.adjust"].tap()
        app.buttons["quick.light.exposure"].tap()
        let slider = app.sliders["adjust.slider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 8))
        XCTAssertTrue(slider.isHittable)
        let value = app.staticTexts["adjust.value"]
        let initialValue = value.label
        slider.adjust(toNormalizedSliderPosition: 0.75)
        XCTAssertNotEqual(value.label, initialValue)
        let done = app.buttons["adjust.apply"]
        waitEnabled(done)
        XCTAssertTrue(done.isHittable)
        captureAccessibilityState(app, name: "\(language) · adjusting")
        done.tap()
        XCTAssertTrue(app.buttons["quick.light.exposure"].waitForExistence(timeout: 8))
    }

    private func captureAccessibilityState(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testChineseEditorWithHistogram() {
        let app = launch(language: "zh-CN")
        openSample(app)
        XCTAssertEqual(app.buttons["mode.adjust"].label, "工具")
        app.buttons["quick.light.exposure"].tap()
        XCTAssertEqual(app.buttons["mode.chat"].label, "对话")
        app.buttons["editor.histogram"].tap()
        let histogram = app.descendants(matching: .any)["editor.histogram.data"].firstMatch
        XCTAssertTrue(histogram.waitForExistence(timeout: 10))
        XCTAssertTrue(histogram.label.contains("近黑"))
    }

    func testStarredColorWheelsKeepMultipleTonesInOneRevision() {
        let app = launch()
        openSample(app)
        app.buttons["adjust.toolbox"].tap()
        app.buttons["tools.scope.all"].tap()
        let wheels = app.buttons["control.grading"]
        waitEnabled(wheels)
        captureAccessibilityState(app, name: "Studio toolbox")
        wheels.tap()
        let star = app.buttons["adjust.star"]
        if star.label == "Star tool" { star.tap() }
        let shadows = app.sliders["grade.grading.shadows.sat"]
        waitEnabled(shadows)
        let wheel = app.descendants(matching: .any)["grade.wheel"].firstMatch
        let center = wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let blue = wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.22))
        center.press(forDuration: 0.1, thenDragTo: blue)
        XCTAssertNotEqual(wheel.value as? String, "0°")
        shadows.adjust(toNormalizedSliderPosition: 0.28)
        let shadowValue = shadows.value as? String
        app.segmentedControls["grade.band"].buttons["Highlights"].tap()
        app.sliders["grade.grading.highlights.sat"].adjust(toNormalizedSliderPosition: 0.6)
        app.segmentedControls["grade.band"].buttons["Shadows"].tap()
        XCTAssertEqual(shadows.value as? String, shadowValue)
        let done = app.buttons["adjust.apply"]
        waitEnabled(done)
        captureAccessibilityState(app, name: "Three-way grading")
        done.tap()
        app.buttons["editor.focus"].tap()
        XCTAssertFalse(app.buttons["adjust.toolbox"].exists)
        app.buttons["editor.focus"].tap()
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Revision 2"].exists)
        app.buttons["Close"].tap()
        app.buttons["editor.back"].tap()
        openSample(app)
        app.buttons["adjust.toolbox"].tap()
        app.buttons["tools.scope.favorites"].tap()
        wheels.tap()
        XCTAssertEqual(star.label, "Unstar tool")
        star.tap()
    }

    func testTutorialPreviewCanBeSavedAndHandsAppliedValuesToManualControls() {
        let app = launch(useBuiltInAdvisor: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        waitEnabled(app.buttons["chat.learn.pair"])
        app.buttons["chat.learn.pair"].tap()
        waitEnabled(app.buttons["learn.before.current"])
        XCTAssertFalse(app.buttons["learn.preview"].isEnabled)
        app.buttons["Cancel"].tap()
        waitEnabled(app.buttons["chat.learn.tutorial"])
        app.buttons["chat.learn.tutorial"].tap()
        waitEnabled(app.buttons["learn.example"])
        app.buttons["learn.example"].tap()
        waitEnabled(app.buttons["learn.preview"])
        app.buttons["learn.preview"].tap()
        let timeline = app.scrollViews["chat.timeline"]
        let save = app.buttons["chat.saveLook"]
        waitEnabled(save)
        for _ in 0..<3 where !save.isHittable { timeline.swipeDown() }
        save.tap()
        XCTAssertTrue(app.alerts.textFields.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()
        let apply = app.buttons["chat.apply"]
        waitEnabled(apply)
        for _ in 0..<3 where !apply.isHittable { timeline.swipeUp() }
        apply.tap()
        waitForLabel("Proposal applied", on: app.staticTexts["chat.proposal"])
        app.buttons["mode.adjust"].tap()
        app.buttons["adjust.toolbox"].tap()
        waitEnabled(app.buttons["tools.scope.edited"])
        app.buttons["tools.scope.edited"].tap()
        waitEnabled(app.buttons["control.light.highlights"])
        XCTAssertFalse(app.buttons["control.geometry"].exists)
        app.buttons["control.light.exposure"].tap()
        XCTAssertTrue(app.staticTexts["adjust.value"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["adjust.value"].label.contains("+0.30 EV"))
    }

    func testContinuousLookStripUsesCodesAndKeepsTheRecipeName() {
        let app = launch(language: "zh-CN")
        openSample(app)
        app.buttons["mode.looks"].tap()
        let first = app.buttons["look.ins-oat"]
        waitEnabled(first)
        XCTAssertEqual(first.label, "A01")
        XCTAssertEqual(app.buttons["look.ins-peach"].label, "A02")
        XCTAssertFalse(app.buttons["look.category"].exists)
        XCTAssertFalse(app.buttons["look.featured.ins"].exists)
        XCTAssertFalse(app.buttons["look.featured.photographers"].exists)
        first.tap()
        waitEnabled(app.buttons["look.apply"])
        let strip = app.scrollViews["look.strip"]
        let umbrella = app.buttons["look.leiter-umbrella"]
        for _ in 0..<8 where !umbrella.isHittable {
            let start = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.38))
            let end = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.38))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertEqual(umbrella.label, "B01")
        umbrella.tap()
        waitEnabled(app.buttons["look.apply"])
        app.buttons["look.recipe"].tap()
        XCTAssertTrue(app.staticTexts["莱特·红伞"].waitForExistence(timeout: 5))
        app.buttons["关闭"].tap()
        app.buttons["look.apply"].tap()
        waitForLabel("已应用", on: app.staticTexts["editor.frame-status"])
    }

    func testCaptureInformationAndLookImports() {
        let app = launch()
        openSample(app)
        let details = app.buttons["editor.captureInfo"]
        waitEnabled(details)
        details.tap()
        XCTAssertTrue(app.staticTexts["No camera AF point available."].waitForExistence(timeout: 8))
        XCTAssertFalse(app.switches["editor.showCameraFocus"].exists)
        app.buttons["Done"].tap()
        app.buttons["mode.looks"].tap()
        XCTAssertTrue(app.buttons["import.preset"].waitForExistence(timeout: 5))
        app.buttons["mode.adjust"].tap()
        app.buttons["adjust.toolbox"].tap()
        app.buttons["tools.scope.color"].tap()
        let mask = app.buttons["control.mask"]
        waitEnabled(mask)
        mask.tap()
        XCTAssertTrue(app.buttons["import.mask"].waitForExistence(timeout: 5))
    }

    func testLookFilmstripShowsRecipeAtPreviewStrength() {
        let app = launch(language: "zh-CN")
        openSample(app)
        app.buttons["mode.looks"].tap()
        app.buttons["look.ins-oat"].tap()
        let apply = app.buttons["look.apply"]
        waitEnabled(apply)
        app.sliders["look.strength"].adjust(toNormalizedSliderPosition: 0.5)
        waitEnabled(apply)
        captureAccessibilityState(app, name: "风格胶片带")
        app.buttons["compare.original"].tap()
        app.buttons["look.recipe"].tap()
        XCTAssertTrue(app.navigationBars["风格配方"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "→")).firstMatch.exists)
        app.buttons["关闭"].tap()
        waitForLabel("原片", on: app.staticTexts["editor.frame-status"])
        app.buttons["compare.result"].tap()
        waitEnabled(apply)
        apply.tap()
        waitForLabel("已应用", on: app.staticTexts["editor.frame-status"])
    }

    func testCurveChannelSwitchKeepsTheDraftAndUpdatesTheHistogram() {
        let app = launch()
        openSample(app)
        app.buttons["adjust.toolbox"].tap()
        app.buttons["tools.scope.all"].tap()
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

        let channels = app.segmentedControls["adjust.curve.channel"]
        if !channels.buttons["R"].isHittable { output.swipeDown() }
        for channel in ["R", "G", "B"] {
            channels.buttons[channel].tap()
            waitForLabel("\(channel) input histogram and curve", on: chart)
        }
        channels.buttons["RGB"].tap()
        waitForLabel("RGB input histogram and curve", on: chart)
        waitEnabled(done)
        done.tap()
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 12))
    }
}
