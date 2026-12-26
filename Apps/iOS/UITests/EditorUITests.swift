import CryptoKit
import XCTest

@MainActor final class EditorUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(language: String = "en", clearAgentSettings: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : "zh_CN",
                                "-ios.language", language]
        if clearAgentSettings {
            // AppStorage reads this as Data and starts with an empty provider setting.
            app.launchArguments += ["-ios.agent", "<>"]
        }
        app.launch()
        return app
    }

    private func openSample(_ app: XCUIApplication) {
        waitEnabled(app.buttons["library.photos"])
        app.openTestJPEG()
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
    func testAppStoreBuildHasNoAgentTransport() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ios.language", "en",
                               "-ios.agent", "{\"profile\":\"openrouter\",\"endpoint\":\"https://openrouter.ai/api/v1\",\"model\":\"saved\"}"]
        app.launch()
        let settings = app.buttons["library.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["library.connect-model"].exists)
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
        XCTAssertTrue(app.staticTexts["chat.unavailable"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["chat.provider"].exists)
        XCTAssertFalse(app.buttons["chat.send"].exists)
        XCTAssertFalse(app.staticTexts["chat.offline"].exists)
        XCTAssertFalse(app.buttons["chat.suggest-mono"].exists)
        XCTAssertTrue(app.buttons["chat.learn.tutorial"].exists)
    }
    #endif

    #if !LUMASWAY_LOCAL_ADVISOR_ONLY
    func testLibraryModelTipOpensProviderPickerAndCanBeDismissed() {
        let app = XCUIApplication()
        app.launchEnvironment["LUMASWAY_TEST_STOREFRONT"] = "USA"
        app.launchArguments = ["-ios.language", "zh-CN", "-ios.agent", "<>"]
        app.launchArguments += ["-ios.library.modelTipDismissed", "NO"]
        app.launch()
        let tip = app.buttons["library.connect-model"]
        waitEnabled(tip)
        XCTAssertTrue(tip.label.contains("API Key"))
        captureAccessibilityState(app, name: "Library model setup")
        tip.tap()
        waitEnabled(app.buttons["provider.option.deepseek"])
        XCTAssertTrue(app.buttons["provider.option.openrouter"].exists)
        app.buttons["provider.option.deepseek"].tap()
        waitEnabled(app.buttons["provider.profile"])
        app.buttons["关闭"].tap()
        let dismiss = app.buttons["library.dismiss-model-tip"]
        waitEnabled(dismiss)
        dismiss.tap()
        app.launchArguments.removeLast(2)
        app.terminate()
        app.launch()
        waitEnabled(app.buttons["library.settings"])
        XCTAssertFalse(tip.exists)
        app.buttons["library.settings"].tap()
        waitEnabled(app.buttons["provider.profile"])
    }

    func testMainlandStorefrontFixedServicesAndExplicitPreview() {
        let app = XCUIApplication()
        app.launchEnvironment["LUMASWAY_TEST_STOREFRONT"] = "CHN"
        app.launchArguments = ["-AppleLanguages", "(zh-CN)", "-AppleLocale", "zh_CN", "-ios.language", "zh-CN",
                               "-ios.library.modelTipDismissed", "NO"]
        app.launch()
        waitEnabled(app.buttons["library.settings"])
        let tip = app.buttons["library.connect-model"]
        if tip.exists {
            tip.tap()
        } else {
            app.buttons["library.settings"].tap()
            waitEnabled(app.buttons["provider.profile"])
            app.buttons["provider.profile"].tap()
        }
        waitEnabled(app.buttons["provider.option.deepseek"])
        captureAccessibilityState(app, name: "Mainland services")
        for id in ["deepseek", "volcengine", "bailian", "glm", "kimi"] {
            XCTAssertTrue(app.buttons["provider.option.\(id)"].exists, id)
        }
        for id in ["openrouter", "kimi-global", "huggingface", "ark-plan", "custom"] {
            XCTAssertFalse(app.buttons["provider.option.\(id)"].exists, id)
        }
        app.buttons["provider.option.deepseek"].tap()
        let photos = app.switches["provider.photo-permission"].switches.firstMatch
        XCTAssertTrue(photos.waitForExistence(timeout: 6))
        XCTAssertFalse(photos.isEnabled)
        XCTAssertFalse(app.textFields["provider.model"].exists)
        XCTAssertFalse(app.textFields["provider.endpoint"].exists)
        XCTAssertFalse(app.buttons["provider.find-models"].exists)
        app.buttons["provider.profile"].tap()
        waitEnabled(app.buttons["provider.option.glm"])
        app.buttons["provider.option.glm"].tap()
        let eligible = app.switches["provider.eligible"].switches.firstMatch
        waitEnabled(eligible)
        if eligible.value as? String == "0" { eligible.tap() }
        XCTAssertEqual(app.switches["provider.one-time"].switches.firstMatch.value as? String, "1")
        waitEnabled(photos)
        XCTAssertEqual(photos.value as? String, "0")
        if !photos.isHittable { app.swipeUp() }
        photos.tap()
        app.buttons["provider.save"].tap()
        waitEnabled(app.buttons["library.photos"])
        XCTAssertFalse(tip.exists)
        openSample(app)
        app.buttons["mode.chat"].tap()
        let attach = app.buttons["chat.attach"]
        waitEnabled(attach)
        XCTAssertFalse(attach.isSelected)
        captureAccessibilityState(app, name: "Mainland photo suggestions")
        app.buttons["chat.suggest-parameters"].tap()
        waitEnabled(app.buttons["chat.collapse"])
        app.buttons["chat.collapse"].tap()
        for preview in [false, true] {
            if preview { attach.tap() }
            waitEnabled(app.buttons["chat.send"])
            app.buttons["chat.send"].tap()
            XCTAssertTrue(app.secureTextFields["chat.consent.key"].waitForExistence(timeout: 6))
            XCTAssertFalse(app.buttons["chat.consent.send"].isEnabled)
            XCTAssertFalse(app.staticTexts["记住本次授权"].exists)
            let count = app.descendants(matching: .any)["chat.consent.photos"].firstMatch
            XCTAssertTrue(count.waitForExistence(timeout: 5))
            XCTAssertEqual(count.value as? String, preview ? "1" : "0")
            captureAccessibilityState(app, name: preview ? "Mainland preview" : "Mainland summary")
            app.buttons["chat.consent.cancel"].tap()
        }
    }

    func testUnknownStorefrontHidesBYOKAndIgnoresSavedService() {
        let app = XCUIApplication()
        app.launchEnvironment["LUMASWAY_TEST_STOREFRONT"] = "???"
        app.launchArguments = ["-ios.language", "en", "-ios.library.modelTipDismissed", "NO"]
        app.launch()
        waitEnabled(app.buttons["library.settings"])
        XCTAssertFalse(app.buttons["library.connect-model"].exists)
        app.buttons["library.settings"].tap()
        waitEnabled(app.buttons["Privacy policy"])
        XCTAssertFalse(app.buttons["provider.profile"].exists)
        XCTAssertFalse(app.buttons["provider.services"].exists)
        app.buttons["Close"].tap()
        openSample(app)
        app.buttons["mode.chat"].tap()
        XCTAssertTrue(app.staticTexts["chat.unavailable"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["chat.provider"].exists)
        XCTAssertFalse(app.buttons["chat.send"].exists)
        XCTAssertFalse(app.staticTexts["chat.offline"].exists)
        XCTAssertFalse(app.buttons["chat.suggest-mono"].exists)
        XCTAssertTrue(app.buttons["chat.learn.tutorial"].exists)
    }

    func testAgentRequiresSetupAndOffersExamplesWithoutConnecting() {
        let app = launch(language: "zh-CN", clearAgentSettings: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        let notice = app.buttons["chat.provider"]
        waitEnabled(notice)
        XCTAssertTrue(notice.label.contains("BYOK"))
        XCTAssertFalse(app.buttons["chat.send"].exists)
        XCTAssertFalse(app.staticTexts["chat.offline"].exists)
        for (id, title) in [("light", "提亮照片"), ("twilight", "蓝调夜景"), ("portrait", "逆光人像"),
                            ("mono", "黑白胶片"), ("warm", "落日暖调"), ("clean", "云层细节")] {
            let example = app.buttons["chat.suggest-\(id)"]
            waitForLabel(title, on: example)
            XCTAssertTrue(example.isHittable, title)
            XCTAssertLessThanOrEqual(example.frame.maxY, notice.frame.minY, title)
        }
        captureAccessibilityState(app, name: "Agent BYOK")
        notice.tap()
        let deepseek = app.buttons["provider.option.deepseek"]
        waitEnabled(deepseek)
        for id in ["glm", "openrouter", "kimi", "minimax"] {
            XCTAssertTrue(app.buttons["provider.option.\(id)"].exists)
        }
        captureAccessibilityState(app, name: "BYOK catalog")
        XCTAssertFalse(app.buttons["provider.option.ollama"].exists)
        XCTAssertFalse(app.buttons["provider.option.chatgpt-codex"].exists)
        deepseek.tap()
        let field = app.secureTextFields["provider.key"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertEqual(app.textFields["provider.model"].value as? String, "deepseek-flash")
        XCTAssertTrue(app.staticTexts["provider.fixed-endpoint"].label.contains("api.deepseek.com"))
        captureAccessibilityState(app, name: "DeepSeek setup")
        app.buttons["provider.profile"].tap()
        waitEnabled(app.buttons["provider.option.openrouter"])
        XCTAssertFalse(app.buttons["provider.option.mock"].exists)
        XCTAssertFalse(app.buttons["provider.option.ollama"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["关闭"].tap()
        waitEnabled(app.buttons["chat.suggest-twilight"])
        app.buttons["chat.suggest-twilight"].tap()
        waitEnabled(app.buttons["provider.option.deepseek"])
        XCTAssertFalse(app.buttons["chat.send"].exists)
    }
    #endif

    func testProtectionPointsAreLocal() {
        let app = launch(language: "zh-CN", clearAgentSettings: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        let points = app.buttons["review.points"]
        waitEnabled(points)
        points.tap()
        let photo = app.descendants(matching: .any)["review.photo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 8))
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["移除"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["完成"].firstMatch.tap()
        XCTAssertFalse(app.buttons["chat.consent.send"].exists)
        XCTAssertFalse(app.buttons["chat.apply"].exists)
    }

    func testSkillDraftDoesNotSend() {
        let app = launch(language: "zh-CN", clearAgentSettings: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        let picker = app.buttons["agent.skills"]
        waitEnabled(picker)
        picker.tap()
        waitEnabled(app.buttons["agent.skill.palette"])
        app.buttons["agent.skill.palette"].tap()
        captureAccessibilityState(app, name: "Photography skills")
        app.buttons["agent.skill.insert"].tap()
        waitForLabel("电影配色", on: picker)
        XCTAssertFalse(app.buttons["chat.consent.send"].exists)
        picker.tap()
        waitEnabled(app.buttons["agent.skill.remove"])
        app.buttons["agent.skill.remove"].tap()
        waitForLabel("摄影技能", on: picker)
    }

    func testReferenceEntryWithoutAProvider() {
        let app = launch(language: "zh-CN", clearAgentSettings: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        waitForLabel("修光影，留真景。", on: app.staticTexts["chat.slogan"])
        waitForLabel("只修原片，不用 AI 生图。", on: app.staticTexts["chat.photoOnly"])
        let reference = app.buttons["chat.learn.reference"]
        waitEnabled(reference)
        XCTAssertTrue(reference.isHittable)
        reference.tap()
        waitEnabled(app.buttons["learn.after.photos"])
        XCTAssertTrue(app.buttons["learn.after.files"].exists)
        XCTAssertFalse(app.buttons["learn.before.photos"].exists)
        XCTAssertFalse(app.segmentedControls["learn.method"].exists)
        XCTAssertTrue(app.staticTexts["learn.local"].exists)
        XCTAssertFalse(app.buttons["learn.preview"].isEnabled)
        app.segmentedControls["learn.references"].buttons["修前修后"].tap()
        waitEnabled(app.buttons["learn.before.current"])
        app.buttons["learn.before.current"].tap()
        XCTAssertFalse(app.buttons["learn.preview"].isEnabled)
        app.buttons["取消"].tap()
        XCTAssertFalse(app.buttons["chat.consent.send"].exists)
        XCTAssertFalse(app.staticTexts["chat.proposal"].exists)
        XCTAssertFalse(app.buttons["compare.original"].exists)
        XCTAssertFalse(app.buttons["compare.before"].exists)
        XCTAssertFalse(app.buttons["compare.result"].exists)
        app.buttons["chat.learn.pair"].tap()
        waitEnabled(app.buttons["learn.before.photos"])
        waitEnabled(app.buttons["learn.after.photos"])
    }

    func testPhotoPermissionIsOptInAndAttachmentStillNeedsConsent() {
        let app = launch(language: "en")
        waitEnabled(app.buttons["library.settings"])
        app.buttons["library.settings"].tap()
        app.buttons["provider.profile"].tap()
        waitEnabled(app.buttons["provider.option.deepseek"])
        app.buttons["provider.option.deepseek"].tap()
        let photos = app.switches["provider.photo-permission"].switches.firstMatch
        XCTAssertTrue(photos.waitForExistence(timeout: 5))
        XCTAssertFalse(photos.isEnabled)
        app.buttons["provider.profile"].tap()
        waitEnabled(app.buttons["provider.option.glm"])
        app.buttons["provider.option.glm"].tap()
        let eligibility = app.switches["provider.eligible"].switches.firstMatch
        if eligibility.waitForExistence(timeout: 3), eligibility.value as? String == "0" { eligibility.tap() }
        let once = app.switches["provider.one-time"].switches.firstMatch
        if once.value as? String == "0" { once.tap() }
        waitEnabled(photos)
        XCTAssertEqual(photos.value as? String, "0")
        if !photos.isHittable { app.swipeUp() }
        photos.tap()
        XCTAssertEqual(photos.value as? String, "1")
        app.buttons["provider.save"].tap()
        openSample(app)
        app.buttons["mode.chat"].tap()
        waitEnabled(app.buttons["chat.attach"])
        let reference = app.buttons["chat.learn.reference"]
        waitEnabled(reference)
        reference.tap()
        let method = app.segmentedControls["learn.method"]
        waitEnabled(method.buttons["Vision model"])
        XCTAssertTrue(method.buttons["On iPhone"].isSelected)
        method.buttons["Vision model"].tap()
        waitForLabel("Attach", on: app.buttons["learn.preview"])
        app.segmentedControls["learn.references"].buttons["Before & after"].tap()
        waitEnabled(app.buttons["learn.before.photos"])
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.buttons["chat.attach"].isSelected)
        app.buttons["chat.attach"].tap()
        XCTAssertTrue(app.buttons["chat.attach"].isSelected)
        let editor = app.textViews["chat.prompt"]
        let collapsedHeight = editor.frame.height
        editor.tap()
        waitEnabled(app.buttons["chat.collapse"])
        XCTAssertGreaterThan(editor.frame.height, collapsedHeight * 2)
        XCTAssertFalse(app.descendants(matching: .any)["editor.canvas"].exists)
        XCTAssertFalse(app.buttons["mode.adjust"].exists)
        editor.typeText("Lift the shadows")
        let inputShot = XCTAttachment(screenshot: app.screenshot())
        inputShot.name = "Expanded Agent editor"
        inputShot.lifetime = .keepAlways
        add(inputShot)
        app.buttons["chat.collapse"].tap()
        XCTAssertTrue(app.buttons["mode.adjust"].waitForExistence(timeout: 5))
        waitEnabled(app.buttons["chat.send"])
        app.buttons["chat.send"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '1024'")).firstMatch.waitForExistence(timeout: 6))
        app.buttons["chat.consent.cancel"].tap()
        waitEnabled(app.buttons["chat.send"])
        let prompt = app.textViews["chat.prompt"].exists ? app.textViews["chat.prompt"] : app.textFields["chat.prompt"]
        prompt.tap()
        prompt.typeText(" Generate an image of a cat")
        app.buttons["chat.send"].tap()
        XCTAssertTrue(app.staticTexts["chat.provider.issue"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["chat.provider.issue"].label.contains("AI image generation"))
        XCTAssertFalse(app.buttons["chat.consent.send"].exists)
        XCTAssertFalse(app.buttons["chat.provider.retry"].exists)
    }

    func testDeviceCodeAuthorizationCanCancelWithoutConnecting() {
        let app = launch(language: "en", clearAgentSettings: true)
        waitEnabled(app.buttons["library.settings"])
        app.buttons["library.settings"].tap()
        app.buttons["provider.profile"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("Hugging Face")
        waitEnabled(app.buttons["provider.option.huggingface"])
        app.buttons["provider.option.huggingface"].tap()
        let eligibility = app.switches["provider.eligible"].switches.firstMatch
        if eligibility.waitForExistence(timeout: 3), eligibility.value as? String == "0" { eligibility.tap() }
        let login = app.buttons["provider.hf.authorize"]
        waitEnabled(login)
        login.tap()
        let field = app.textFields["provider.hf.client"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["provider.hf.begin"].isEnabled)
        field.tap()
        field.typeText("example-public-client")
        waitEnabled(app.buttons["provider.hf.begin"])
        app.buttons["provider.hf.cancel"].tap()
        waitEnabled(login)
        let once = app.switches["provider.one-time"].switches.firstMatch
        once.tap()
        XCTAssertFalse(login.exists)
    }

    #if targetEnvironment(simulator)
    func testSavedManualAPIKeySurvivesRelaunchWithoutSending() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ISOLATED_MANUAL_KEY_UI"] == "1",
                          "Use a fresh, dedicated simulator with no existing keys.")
        let app = launch()
        let settings = app.buttons["library.settings"]
        waitEnabled(settings)
        settings.tap()
        app.buttons["provider.profile"].tap()
        waitEnabled(app.buttons["provider.option.deepseek"])
        app.buttons["provider.option.deepseek"].tap()
        let eligibility = app.switches["provider.eligible"].switches.firstMatch
        if eligibility.waitForExistence(timeout: 3), eligibility.value as? String == "0" { eligibility.tap() }
        let field = app.secureTextFields["provider.key"]
        let saved = app.staticTexts["provider.key.saved"]
        waitEnabled(field)
        guard !app.buttons["provider.key.remove"].exists else {
            return XCTFail("Use an empty test simulator")
        }
        field.tap()
        field.typeText("sk-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased())
        waitEnabled(app.buttons["provider.save"])
        app.buttons["provider.save"].tap()
        waitEnabled(settings)
        app.terminate()
        app.launch()
        waitEnabled(settings)
        settings.tap()
        XCTAssertTrue(saved.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["provider.key.remove"].exists)
        waitEnabled(app.buttons["provider.save"])
        app.buttons["provider.save"].tap()
        openSample(app)
        app.buttons["mode.chat"].tap()
        waitEnabled(app.buttons["chat.security"])
        app.buttons["chat.suggest-light"].tap()
        waitEnabled(app.buttons["chat.send"])
        app.buttons["chat.send"].tap()
        waitEnabled(app.buttons["chat.consent.send"])
        XCTAssertFalse(app.secureTextFields["chat.consent.key"].exists)
        app.buttons["chat.consent.cancel"].tap()
        app.terminate()
        app.launch()
        waitEnabled(settings)
        settings.tap()
        waitEnabled(app.buttons["provider.key.remove"])
        app.buttons["provider.key.remove"].tap()
        app.buttons["Remove"].tap()
        XCTAssertTrue(saved.waitForNonExistence(timeout: 6))
        app.terminate()
        app.launch()
        waitEnabled(settings)
        settings.tap()
        waitEnabled(field)
        XCTAssertFalse(app.buttons["provider.save"].isEnabled)
        XCTAssertFalse(saved.exists)
    }
    #endif

    func testOneTimeCredentialConsentWithoutSending() {
        let app = openOneTimeConsent(language: "en")
        app.buttons["chat.consent.cancel"].tap()
        waitEnabled(app.buttons["chat.send"])
    }

    #if DEBUG && targetEnvironment(simulator)
    func testAgentTimeoutAndLiveOutput() {
        let app = openOneTimeConsent(language: "zh-CN", timeoutFixture: true)
        let field = app.secureTextFields["chat.consent.key"]
        let send = app.buttons["chat.consent.send"]
        func confirm() {
            XCTAssertTrue(field.waitForExistence(timeout: 6))
            XCTAssertFalse(send.isEnabled)
            field.tap()
            field.typeText("synthetic-ios-qa-key")
            waitEnabled(send)
            send.tap()
        }
        confirm()
        let line = app.staticTexts["chat.live.output"]
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        XCTAssertTrue(line.label.contains("提亮阴影"))
        captureAccessibilityState(app, name: "Agent live progress")
        let alert = app.alerts["请求超时"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertFalse(line.exists)
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS '60'")).firstMatch.exists)
        captureAccessibilityState(app, name: "Agent timeout retry")
        alert.buttons["chat.timeout.cancel"].firstMatch.tap()
        waitEnabled(app.buttons["chat.send"])
        XCTAssertFalse(field.exists)
        app.buttons["chat.send"].tap()
        confirm()
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        alert.buttons["chat.timeout.retry"].firstMatch.tap()
        confirm()
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        let issue = app.staticTexts["chat.provider.issue"]
        XCTAssertTrue(issue.waitForExistence(timeout: 10))
        XCTAssertTrue(issue.label.contains("120"))
        XCTAssertFalse(alert.exists)
        XCTAssertFalse(line.exists)
        waitEnabled(app.buttons["chat.send"])
    }
    #endif

    private func openOneTimeConsent(language: String, timeoutFixture: Bool = false) -> XCUIApplication {
        // Do not override ios.agent via the launch domain. This case exercises
        // reading back the settings that the user just saved.
        let app = launch(language: language)
        if timeoutFixture { app.launchArguments.append("-ui-test-agent-timeout") }
        waitEnabled(app.buttons["library.settings"])
        app.buttons["library.settings"].tap()
        app.buttons["provider.profile"].tap()
        waitEnabled(app.buttons["provider.option.deepseek"])
        app.buttons["provider.option.deepseek"].tap()
        let eligibility = app.switches["provider.eligible"].switches.firstMatch
        if eligibility.waitForExistence(timeout: 3), eligibility.value as? String == "0" { eligibility.tap() }
        let once = app.switches["provider.one-time"].switches.firstMatch
        XCTAssertTrue(once.waitForExistence(timeout: 4))
        if once.value as? String == "0" { once.tap() }
        XCTAssertFalse(app.secureTextFields["provider.key"].exists)
        waitEnabled(app.buttons["provider.save"])
        app.buttons["provider.save"].tap()
        waitEnabled(app.buttons["library.settings"])
        app.terminate()
        app.launch()
        openSample(app)
        app.buttons["mode.chat"].tap()
        waitEnabled(app.buttons["chat.security"])
        app.buttons["chat.suggest-light"].tap()
        waitEnabled(app.buttons["chat.send"])
        app.buttons["chat.send"].tap()
        let field = app.secureTextFields["chat.consent.key"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["chat.consent.send"].isEnabled)
        return app
    }

    func testKeyPrivacyAndLockWithoutNetwork() {
        let app = launch(language: "zh-CN", clearAgentSettings: true)
        waitEnabled(app.buttons["library.settings"])
        app.buttons["library.settings"].tap()
        let security = app.buttons["provider.security"]
        waitEnabled(security)
        security.tap()
        let lock = app.buttons["security.lock"]
        waitEnabled(lock)
        lock.tap()
        XCTAssertTrue(app.staticTexts["下次使用已保存的密钥时需验证身份。"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["security.limits"].exists)
        app.buttons["security.history"].tap()
        XCTAssertTrue(app.staticTexts["暂无最近请求"].waitForExistence(timeout: 4))
    }

    func testProviderSearchMatchesIssuerAndRegion() {
        let app = launch(language: "en", clearAgentSettings: true)
        waitEnabled(app.buttons["library.settings"])
        app.buttons["library.settings"].tap()
        app.buttons["provider.profile"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 6))
        search.tap()
        search.typeText("moonshot global")
        let result = app.buttons["provider.option.kimi-global"]
        XCTAssertTrue(result.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["provider.option.kimi"].exists)
        result.tap()
        let key = app.secureTextFields["provider.key"]
        XCTAssertTrue(key.waitForExistence(timeout: 6))
        key.tap()
        key.typeText("sk-or-v1-example")
        let change = app.buttons["provider.switch-issuer"]
        XCTAssertTrue(change.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["provider.save"].isEnabled)
        change.tap()
        XCTAssertTrue(app.staticTexts["provider.fixed-endpoint"].label.contains("openrouter.ai"))
        XCTAssertFalse(app.buttons["provider.switch-issuer"].exists)
    }

    func testInteractivePlanPickerWithoutSending() {
        let app = launch(language: "zh-CN", clearAgentSettings: true)
        waitEnabled(app.buttons["library.settings"])
        app.buttons["library.settings"].tap()
        app.buttons["provider.profile"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 6))
        search.tap()
        search.typeText("MiniMax M Plan")
        let plan = app.buttons["provider.option.minimax-plan"]
        waitEnabled(plan)
        XCTAssertTrue(app.buttons["provider.option.minimax-plan-global"].exists)
        XCTAssertFalse(app.buttons["provider.option.minimax"].exists)
        plan.tap()
        XCTAssertTrue(app.staticTexts["provider.fixed-endpoint"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["provider.fixed-endpoint"].label.contains("api.minimax.cn"))
        XCTAssertEqual(app.textFields["provider.model"].value as? String, "MiniMax-M4")
        XCTAssertFalse(app.buttons["provider.find-models"].exists)
    }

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
        #if LUMASWAY_REVIEWED_BYOK
        XCTAssertFalse(authorize.isEnabled)
        app.switches["provider.eligible"].switches.firstMatch.tap()
        #endif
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

    func testWirelessImportIsVisibleBesidePhotoImport() {
        let app = launch(language: "zh-CN")
        let wireless = app.buttons["library.wireless-import"]
        waitEnabled(wireless)
        XCTAssertTrue(wireless.isHittable)
        XCTAssertFalse(app.buttons["library.sample"].exists)
        captureAccessibilityState(app, name: "Wireless import")
        wireless.tap()
        waitEnabled(app.buttons["camera.start"])
    }

    func testMoreImportsGroupsAdvancedOptionsWithoutDuplicatingWireless() {
        let app = launch()
        waitEnabled(app.buttons["library.photos"])
        XCTAssertTrue(app.buttons["library.files"].exists)
        let more = app.buttons["library.more-import"]
        waitEnabled(more)
        more.tap()
        XCTAssertTrue(app.buttons["library.review-folder"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["library.raw-original"].exists)
        XCTAssertTrue(app.buttons["library.restore-project"].exists)
        XCTAssertFalse(app.buttons["From camera"].exists)
        captureAccessibilityState(app, name: "Additional import options")
    }

    func testToolShelfSearchAndDraftRecovery() {
        let app = launch(language: "zh-CN")
        openSample(app)
        let canvas = app.descendants(matching: .any)["editor.canvas"].firstMatch
        let browseHeight = canvas.frame.height
        captureAccessibilityState(app, name: "Quick tools")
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
        XCTAssertFalse(app.alerts.firstMatch.exists)
        waitEnabled(app.buttons["adjust.toolbox"])
        app.buttons["adjust.toolbox"].tap()
        app.buttons["tools.scope.all"].tap()
        app.buttons["control.light.exposure"].tap()
        XCTAssertTrue(app.staticTexts["adjust.value"].waitForExistence(timeout: 5))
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

    func testEditEntryOpensToolsFromSampleAndRecentProject() {
        let app = launch(language: "zh-CN")
        let photos = app.buttons["library.photos"]
        waitEnabled(photos)
        XCTAssertFalse(app.staticTexts["修图"].exists)
        XCTAssertTrue(app.buttons["library.settings"].isHittable)
        XCTAssertTrue(photos.isHittable)
        XCTAssertTrue(photos.label.contains("导入照片"))
        XCTAssertTrue(app.buttons["library.batch"].isHittable)
        XCTAssertFalse(app.buttons["library.sample"].exists)
        let settings = app.buttons["library.settings"]
        XCTAssertLessThan(photos.frame.maxX, settings.frame.minX)
        XCTAssertEqual(photos.frame.midY, settings.frame.midY, accuracy: 2)
        let shortcuts = ["library.batch", "library.files", "library.wireless-import", "library.more-import"]
            .map { app.buttons[$0] }
        var edge = app.frame.minX
        for shortcut in shortcuts {
            XCTAssertTrue(shortcut.isHittable)
            XCTAssertGreaterThanOrEqual(shortcut.frame.minX, edge - 1)
            XCTAssertGreaterThan(shortcut.frame.minY, photos.frame.maxY)
            XCTAssertEqual(shortcut.frame.midY, shortcuts[0].frame.midY, accuracy: 2)
            XCTAssertGreaterThanOrEqual(shortcut.frame.height, 44)
            edge = shortcut.frame.maxX
        }
        captureAccessibilityState(app, name: "Photo import and shortcuts")
        openSample(app)
        app.buttons["editor.back"].tap()

        let project = app.buttons["library.latest"]
        waitEnabled(project)
        let menu = app.buttons["library.latest-actions"]
        waitEnabled(menu)
        captureAccessibilityState(app, name: "Recent project and actions")
        // Tapping the project name next to the menu should reopen the editor.
        let edit = project.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1))
            .withOffset(CGVector(dx: (menu.frame.minX - project.frame.minX) / 2, dy: -22))
        edit.tap()
        waitEnabled(app.buttons["quick.light.exposure"])
        let export = app.buttons["editor.export"]
        XCTAssertTrue(export.isHittable)
        XCTAssertLessThan(export.frame.maxY, app.buttons["quick.light.exposure"].frame.minY)
        app.buttons["quick.light.exposure"].tap()
        XCTAssertTrue(app.sliders["adjust.slider"].waitForExistence(timeout: 5))
        captureAccessibilityState(app, name: "Exposure after reopening")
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
        app.buttons["compare.split"].tap()
        drag(x: 0, y: -40)
        waitForLabel("滑动对比", on: app.staticTexts["editor.frame-status"])
        waitForLabel("对比度", on: parameter)
        app.buttons["compare.split"].tap()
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
        XCTAssertTrue(apply.isEnabled)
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
        app.buttons["compare.split"].tap()
        waitForLabel("Split view", on: app.staticTexts["editor.frame-status"])
        app.buttons["compare.split"].tap()
        XCTAssertFalse(app.buttons["editor.histogram"].exists)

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

    func testChineseExportPrioritizesPhotosAndKeepsFileActions() {
        let app = launch(language: "zh-CN")
        openSample(app)
        XCTAssertTrue(app.buttons["compare.split"].exists)
        XCTAssertFalse(app.buttons["editor.histogram"].exists)
        captureAccessibilityState(app, name: "comparison")
        app.buttons["editor.export"].tap()
        let photos = app.buttons["export.save-photos"]
        let render = app.buttons["export.render"]
        waitEnabled(photos)
        XCTAssertEqual(photos.label, "保存到照片")
        XCTAssertEqual(render.label, "生成导出文件")
        XCTAssertTrue(photos.isHittable && render.isHittable)
        XCTAssertLessThan(photos.frame.midY, render.frame.midY)
        captureAccessibilityState(app, name: "export")
        render.tap()
        waitEnabled(app.buttons["export.save-files"])
        XCTAssertTrue(photos.isHittable && app.buttons["export.share"].isHittable)
        captureAccessibilityState(app, name: "export-file")
        app.buttons["export.format"].tap()
        app.buttons["PNG"].tap()
        waitEnabled(render)
        XCTAssertFalse(app.buttons["export.save-files"].exists)
    }

    #if targetEnvironment(simulator)
    func testSaveToPhotosWithSimulatorAccess() throws {
        let access = ProcessInfo.processInfo.environment["IOS_QA_PHOTOS_ADD"]
        try XCTSkipUnless(access == "grant" || access == "revoke", "Set simulator photos-add access before running.")
        let app = launch(language: "zh-CN")
        openSample(app)
        app.buttons["editor.export"].tap()
        let save = app.buttons["export.save-photos"]
        waitEnabled(save)
        save.tap()
        if access == "grant" {
            XCTAssertTrue(app.descendants(matching: .any)["export.saved-photos"].firstMatch.waitForExistence(timeout: 20))
            XCTAssertFalse(save.exists)
            XCTAssertTrue(app.buttons["export.save-files"].isHittable)
            XCTAssertTrue(app.buttons["export.share"].isHittable)
            captureAccessibilityState(app, name: "photos-saved")
        } else {
            XCTAssertTrue(app.staticTexts["export.error"].waitForExistence(timeout: 10))
            captureAccessibilityState(app, name: "photos-denied")
            app.buttons["export.render"].tap()
            waitEnabled(app.buttons["export.save-files"])
            XCTAssertFalse(app.staticTexts["export.error"].exists)
        }
    }
    #endif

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
        waitEnabled(app.buttons["library.photos"])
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

    // Exercise proposal UI with the deterministic tutorial tool, independent of any account.
    private func previewTutorial(_ app: XCUIApplication) {
        let tutorial = app.buttons["chat.learn.tutorial"]
        waitEnabled(tutorial)
        for _ in 0..<4 where !tutorial.isHittable { app.scrollViews["chat.timeline"].swipeUp() }
        tutorial.tap()
        waitEnabled(app.buttons["learn.example"])
        app.buttons["learn.example"].tap()
        waitEnabled(app.buttons["learn.preview"])
        app.buttons["learn.preview"].tap()
        waitEnabled(app.buttons["chat.apply"])
    }

    func testProposalDetailOpensManualDraftWhileComparingBefore() {
        let app = launch(clearAgentSettings: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        previewTutorial(app)
        app.buttons["compare.split"].tap()
        app.buttons["chat.details"].tap()
        let manual = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "chat.manual.")).firstMatch
        waitEnabled(manual)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "→")).firstMatch.exists)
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
        let app = launch(clearAgentSettings: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        previewTutorial(app)
        app.buttons["compare.split"].tap()
        XCTAssertTrue(app.buttons["compare.split"].isSelected)
        app.buttons["compare.split"].tap()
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
        app.buttons["chat.details"].tap()
        XCTAssertTrue(app.staticTexts["Last applied proposal"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "→")).firstMatch.exists)
        app.buttons["chat.steps.done"].tap()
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
        XCTAssertTrue(app.buttons["chat.learn.tutorial"].waitForExistence(timeout: 8))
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

    func testBatchPickerKeepsSelectionInLibrary() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_QA_PHOTOS_SOURCE_TYPE"] == "JPEG")
        let app = launch()
        let batch = app.buttons["library.batch"]
        waitEnabled(batch)
        batch.tap()
        tapPhotosFixture(in: app)
        let add = app.buttons["Add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.staticTexts["library.batch-result"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["editor.export"].exists)
        waitEnabled(app.buttons["library.latest"])
        app.buttons["library.latest"].tap()
        waitEnabled(app.buttons["quick.light.exposure"])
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
        if expectedType != "JPEG", app.buttons["Add"].exists { app.buttons["Add"].tap() }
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
        let imports = [photos, app.buttons["library.batch"], files, app.buttons["library.wireless-import"], more]
        for button in imports { XCTAssertTrue(button.isHittable) }
        for (upper, lower) in zip(imports, imports.dropFirst()) {
            XCTAssertLessThan(upper.frame.maxY, lower.frame.minY)
        }
        captureAccessibilityState(app, name: "Library import controls at largest text size")
        checkCameraReceiverAtAccessibilityTextSize(app, language: "en")
        more.tap()
        XCTAssertTrue(app.buttons["library.restore-project"].waitForExistence(timeout: 6))
    }

    func testChineseCameraReceiverAtAccessibilityTextSize() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_ACCESSIBILITY_WORKFLOW"] == "1")
        let app = launch(language: "zh-CN")
        checkCameraReceiverAtAccessibilityTextSize(app, language: "zh-CN")
    }

    private func checkCameraReceiverAtAccessibilityTextSize(_ app: XCUIApplication, language: String) {
        let english = language == "en"
        let camera = app.buttons["library.wireless-import"]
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

    func testContinueEditingLimitsEachFilterWithoutLimitingReview() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_QA_RECENTS_LIMIT"] == "1",
                          "Stage recent-1 through recent-12, newest first, with 12 through 2 shortlisted.")
        let app = launch(language: "zh-CN")
        let picker = app.segmentedControls["library.shortlist"]
        waitEnabled(picker)
        XCTAssertFalse(app.staticTexts["修图"].exists)
        XCTAssertTrue(app.buttons["library.latest"].exists)
        let eleventh = app.buttons["library.recent.recent-11.photoproj"]
        app.swipeUp()
        app.swipeUp()
        XCTAssertTrue(app.buttons["library.recent.recent-10.photoproj"].isHittable)
        XCTAssertFalse(eleventh.exists)
        captureAccessibilityState(app, name: "Continue editing ends at project 10")

        app.swipeDown()
        app.swipeDown()
        picker.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.buttons["library.recent.recent-2.photoproj"].exists)
        app.swipeUp()
        app.swipeUp()
        XCTAssertTrue(eleventh.isHittable)
        XCTAssertFalse(app.buttons["library.recent.recent-12.photoproj"].exists)

        app.swipeDown()
        app.swipeDown()
        app.buttons["library.review"].tap()
        XCTAssertTrue(app.buttons["全部 12"].waitForExistence(timeout: 20))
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
        let app = launch(language: language, clearAgentSettings: true)
        let english = language == "en"
        waitEnabled(app.buttons["library.photos"])
        try audit(app, screen: "\(language) library")

        let camera = app.buttons["library.wireless-import"]
        waitEnabled(camera)
        camera.tap()
        waitEnabled(app.buttons["camera.start"])
        try audit(app, screen: "\(language) camera")
        app.buttons[english ? "Done" : "完成"].tap()

        openSample(app)
        try audit(app, screen: "\(language) adjust")
        app.buttons["mode.chat"].tap()
        previewTutorial(app)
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
        let app = launch(language: language, clearAgentSettings: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        XCTAssertFalse(app.buttons["chat.send"].exists)
        if app.buttons["chat.provider"].exists {
            XCTAssertTrue(app.buttons["chat.provider"].isHittable)
            XCTAssertGreaterThanOrEqual(app.buttons["chat.provider"].frame.height, 44)
        }
        captureAccessibilityState(app, name: "\(language) · onboarding")
        previewTutorial(app)

        let timeline = app.scrollViews["chat.timeline"]
        XCTAssertLessThanOrEqual(timeline.frame.maxX, app.frame.maxX)
        XCTAssertGreaterThan(timeline.frame.height, 100)
        let apply = app.buttons["chat.apply"]
        waitEnabled(apply)
        for _ in 0..<3 where !apply.isHittable { timeline.swipeUp() }
        XCTAssertTrue(apply.isHittable)
        XCTAssertGreaterThanOrEqual(apply.frame.height, 44)
        let compare = app.buttons["compare.split"]
        XCTAssertTrue(compare.isHittable)
        XCTAssertGreaterThanOrEqual(compare.frame.height, 44)
        compare.tap()
        XCTAssertTrue(compare.isSelected)
        compare.tap()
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
        XCTAssertEqual(app.buttons["mode.chat"].label, "Agent")
        XCTAssertFalse(app.buttons["editor.histogram"].exists)
        app.buttons["editor.captureInfo"].tap()
        let toggle = app.switches["editor.histogram"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 6))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        app.navigationBars.buttons["完成"].tap()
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
        let app = launch(clearAgentSettings: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        waitEnabled(app.buttons["chat.learn.pair"])
        for _ in 0..<3 where !app.buttons["chat.learn.pair"].isHittable { app.scrollViews["chat.timeline"].swipeUp() }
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
        let apply = app.buttons["chat.apply"]
        let strength = app.sliders["chat.strength"]
        for _ in 0..<3 where !strength.isHittable { timeline.swipeUp() }
        for x in [0.4, 0.75, 1.0] {
            strength.adjust(toNormalizedSliderPosition: CGFloat(x))
            XCTAssertTrue(save.isEnabled)
            XCTAssertTrue(apply.isEnabled)
        }
        for _ in 0..<3 where !save.isHittable { timeline.swipeDown() }
        save.tap()
        XCTAssertTrue(app.alerts.textFields.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()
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

    func testCompareLocalLooks() {
        let app = launch(language: "zh-CN")
        openSample(app)
        app.buttons["mode.looks"].tap()
        app.buttons["look.compare"].tap()
        let preview = app.buttons["look.preview.atlas-night-ferry"]
        waitEnabled(preview, timeout: 30)
        preview.tap()
        waitEnabled(app.buttons["look.apply"])
        XCTAssertTrue(app.sliders["look.strength"].exists)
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
        let position = apply.frame
        for x in [0.78, 0.27, 0.5] {
            app.sliders["look.strength"].adjust(toNormalizedSliderPosition: CGFloat(x))
            XCTAssertTrue(apply.isEnabled)
            XCTAssertEqual(apply.frame, position)
        }
        captureAccessibilityState(app, name: "风格胶片带")
        app.buttons["compare.split"].tap()
        app.buttons["look.recipe"].tap()
        XCTAssertTrue(app.navigationBars["风格配方"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "→")).firstMatch.exists)
        app.buttons["关闭"].tap()
        waitForLabel("滑动对比", on: app.staticTexts["editor.frame-status"])
        app.buttons["compare.split"].tap()
        waitEnabled(apply)
        apply.tap()
        waitForLabel("已应用", on: app.staticTexts["editor.frame-status"])
    }

    func testAgentNeverSendsWithNoSavedConfiguration() {
        let app = launch(language: "zh-CN", clearAgentSettings: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        let connect = app.buttons["chat.provider"]
        if connect.waitForExistence(timeout: 4) {
            XCTAssertTrue(connect.isHittable)
            XCTAssertTrue(app.buttons["chat.suggest-light"].exists)
            XCTAssertTrue(app.buttons["chat.suggest-twilight"].exists)
        } else {
            XCTAssertTrue(app.staticTexts["chat.unavailable"].exists)
            XCTAssertFalse(app.buttons["chat.suggest-light"].exists)
        }
        XCTAssertFalse(app.buttons["chat.send"].exists)
        XCTAssertFalse(app.staticTexts["chat.offline"].exists)
        captureAccessibilityState(app, name: "Agent without credentials")
    }

    func testUndoOneGestureAndDragSplitWithoutChangingExposure() {
        let app = launch(language: "zh-CN")
        openSample(app)
        app.buttons["quick.light.exposure"].tap()
        let readout = app.staticTexts["adjust.value"]
        let original = readout.label
        app.buttons["adjust.increase"].tap()
        let first = readout.label
        XCTAssertNotEqual(first, original)
        let slider = app.sliders["adjust.slider"]
        slider.adjust(toNormalizedSliderPosition: 0.82)
        let second = readout.label
        XCTAssertNotEqual(second, first)
        let undo = app.buttons["editor.undo"], redo = app.buttons["editor.redo"]
        waitEnabled(undo)
        undo.tap()
        waitForLabel(first, on: readout)
        undo.tap()
        waitForLabel(original, on: readout)
        XCTAssertFalse(undo.isEnabled)
        redo.tap()
        waitForLabel(first, on: readout)
        redo.tap()
        waitForLabel(second, on: readout)
        app.buttons["compare.split"].tap()
        let canvas = app.descendants(matching: .any)["editor.canvas"].firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "原片 50%"), object: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        captureAccessibilityState(app, name: "Split preview")
        let center = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let left = center.withOffset(CGVector(dx: -84, dy: 0))
        let right = center.withOffset(CGVector(dx: 84, dy: 0))
        center.press(forDuration: 0.15, thenDragTo: right)
        let rightValue = canvas.value as? String
        XCTAssertNotEqual(rightValue, "原片 50%")
        right.press(forDuration: 0.1, thenDragTo: left)
        XCTAssertNotEqual(canvas.value as? String, rightValue)
        XCTAssertEqual(readout.label, second)
        app.buttons["compare.split"].tap()
        XCTAssertEqual(canvas.value as? String, "100%")
        undo.tap()
        waitForLabel(first, on: readout)
        app.buttons["adjust.increase"].tap()
        XCTAssertFalse(redo.isEnabled)
    }

    func testDoneStaysEnabledAcrossContrastAndWarmthDrags() {
        let app = launch(language: "zh-CN")
        openSample(app)
        let done = app.buttons["adjust.apply"]
        for id in ["light.contrast", "color.warmth"] {
            app.buttons["adjust.toolbox"].tap()
            let tool = app.buttons["control." + id]
            waitEnabled(tool)
            tool.tap()
            let slider = app.sliders["adjust.slider"]
            XCTAssertTrue(slider.waitForExistence(timeout: 5))
            app.buttons["adjust.increase"].tap()
            waitEnabled(done)
            let position = done.frame
            for x in [0.78, 0.27, 0.63] {
                slider.adjust(toNormalizedSliderPosition: CGFloat(x))
                XCTAssertTrue(done.isEnabled)
                XCTAssertEqual(done.frame, position)
            }
        }
        done.tap()
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["版本 1"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["版本 2"].exists)
    }

    func testEditedIncludesDraftAndDoubleTapResetsOneValue() {
        let app = launch(language: "zh-CN")
        openSample(app)
        app.buttons["quick.light.exposure"].tap()
        let value = app.staticTexts["adjust.value"]
        let neutral = value.label
        app.buttons["adjust.increase"].tap()
        let changed = value.label
        XCTAssertNotEqual(changed, neutral)
        app.buttons["adjust.toolbox"].tap()
        app.buttons["control.light.contrast"].tap()
        app.buttons["adjust.increase"].tap()
        app.buttons["adjust.toolbox"].tap()
        app.buttons["tools.scope.edited"].tap()
        XCTAssertTrue(app.buttons["control.light.contrast"].exists)
        app.buttons["control.light.exposure"].tap()
        waitForLabel(changed, on: value)
        value.doubleTap()
        waitForLabel(neutral, on: value)
        app.buttons["adjust.toolbox"].tap()
        app.buttons["tools.scope.edited"].tap()
        XCTAssertTrue(app.buttons["control.light.contrast"].exists)
        XCTAssertFalse(app.buttons["control.light.exposure"].exists)
    }

    func testLandscapeAdjustmentControlsStayOnScreen() {
        let app = launch(language: "zh-CN")
        openSample(app)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        app.buttons["quick.color.warmth"].tap()
        app.buttons["adjust.increase"].tap()
        let done = app.buttons["adjust.apply"]
        waitEnabled(done)
        XCTAssertTrue(done.isHittable)
        app.buttons["adjust.cancel"].tap()
        app.buttons["quick.curve.master"].tap()
        let graph = app.descendants(matching: .any)["adjust.curve.histogram"].firstMatch
        XCTAssertTrue(graph.waitForExistence(timeout: 6))
        XCTAssertGreaterThan(graph.frame.height, 90)
        let center = graph.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.1, thenDragTo: center.withOffset(CGVector(dx: 32, dy: -30)))
        waitEnabled(done)
        XCTAssertTrue(done.isHittable)
        captureAccessibilityState(app, name: "Landscape curve")
        done.tap()
    }

    func testCurveRepeatedDragAndDoubleTapToRemove() {
        XCUIDevice.shared.orientation = .portrait
        let app = launch(language: "zh-CN")
        openSample(app)
        app.buttons["quick.curve.master"].tap()
        let graph = app.descendants(matching: .any)["adjust.curve.histogram"].firstMatch
        XCTAssertTrue(graph.waitForExistence(timeout: 6))
        let center = graph.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.tap()
        let top = center.withOffset(CGVector(dx: -58, dy: -42))
        let bottom = center.withOffset(CGVector(dx: 56, dy: 38))
        center.press(forDuration: 0.05, thenDragTo: top)
        let first = graph.value as? String
        top.press(forDuration: 0.05, thenDragTo: bottom)
        XCTAssertNotEqual(first, graph.value as? String)
        bottom.press(forDuration: 0.05, thenDragTo: top)
        captureAccessibilityState(app, name: "Repeated curve drag")
        top.doubleTap()
        XCTAssertFalse(app.buttons["adjust.curve.delete"].isEnabled)
        app.buttons["adjust.cancel"].tap()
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

        XCTAssertGreaterThan(chart.frame.height, 120)
        let center = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.tap()
        let remove = app.buttons["adjust.curve.delete"]
        waitEnabled(remove)
        remove.tap()
        XCTAssertFalse(remove.isEnabled)
        center.press(forDuration: 0.1, thenDragTo: center.withOffset(CGVector(dx: 35, dy: -42)))
        waitEnabled(remove)
        let value = chart.value as? String
        XCTAssertTrue(value?.contains("Output") == true)
        let anchor = center.withOffset(CGVector(dx: 35, dy: -42))
        anchor.press(forDuration: 0.1, thenDragTo: center.withOffset(CGVector(dx: 0, dy: 35)))
        XCTAssertNotEqual(chart.value as? String, value)
        let done = app.buttons["adjust.apply"]
        waitEnabled(done)
        captureAccessibilityState(app, name: "Curve gesture")
        let channels = app.segmentedControls["adjust.curve.channel"]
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

extension XCUIApplication {
    /// Exercise the same file import as Files, without a sample action in the shipping UI.
    func openTestJPEG() {
        launchArguments.append("-ui-test-open-jpeg")
        launch()
        launchArguments.removeLast()
    }
}
