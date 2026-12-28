import CryptoKit
import ImageIO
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

    func testSearchOpensAnOlderProjectAndConfirmsTheCorrectName() throws {
        let app = launch()
        waitEnabled(app.buttons["library.photos"])
        let search = app.textFields["library.search"]
        guard search.waitForExistence(timeout: 3) else {
            throw XCTSkip("Stage at least 12 projects with CapriStudy-001.photoproj and CapriStudy-002.photoproj as the oldest.")
        }
        search.tap()
        search.typeText("capri 001\n")
        let match = app.buttons["library.recent.CapriStudy-001.photoproj"]
        guard match.waitForExistence(timeout: 4) else {
            throw XCTSkip("Stage the two named CapriStudy search fixtures in the test library.")
        }
        XCTAssertFalse(app.buttons["library.recent.CapriStudy-002.photoproj"].exists)
        captureAccessibilityState(app, name: "Older project search")
        let menu = app.buttons["library.actions.CapriStudy-001.photoproj"]
        waitEnabled(menu)
        menu.tap()
        app.buttons["Delete Project"].tap()
        let confirm = app.alerts["Delete Project?"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        XCTAssertTrue(confirm.staticTexts.containing(NSPredicate(format: "label CONTAINS 'CapriStudy-001'")).firstMatch.exists)
        confirm.buttons["Cancel"].tap()
        match.tap()
        waitEnabled(app.buttons["editor.back"])
        app.buttons["editor.back"].tap()
        waitEnabled(match)
        app.buttons["library.search.clear"].tap()
        waitEnabled(app.buttons["library.latest"])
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
        XCTAssertTrue(app.staticTexts["export.fileSize"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["export.share"].isHittable)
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

    func testDraftIsProtectedOnBackAndModeSwitch() {
        let app = launch()
        openSample(app)
        app.buttons["quick.light.exposure"].tap()
        app.buttons["adjust.increase"].tap()
        let value = app.staticTexts["adjust.value"].label
        app.buttons["editor.back"].tap()
        let keep = app.alerts.buttons["Keep editing"]
        waitEnabled(keep)
        captureAccessibilityState(app, name: "Draft decision")
        keep.tap()
        XCTAssertEqual(app.staticTexts["adjust.value"].label, value)
        app.buttons["mode.looks"].tap()
        let save = app.alerts.buttons["Apply and continue"]
        waitEnabled(save)
        save.tap()
        let look = app.buttons["look.ins-oat"]
        waitEnabled(look)
        look.tap()
        waitEnabled(app.buttons["look.apply"])
        app.buttons["mode.adjust"].tap()
        waitEnabled(keep)
        keep.tap()
        XCTAssertTrue(app.buttons["look.apply"].isEnabled)
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["history.undo"].isEnabled)
        app.buttons["Close"].tap()
        app.buttons["editor.back"].tap()
        let discard = app.alerts.buttons["Discard draft"]
        waitEnabled(discard)
        discard.tap()
        let latest = app.buttons["library.latest"]
        waitEnabled(latest)
        latest.tap()
        waitEnabled(app.buttons["editor.history"])
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 1"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Revision 2"].exists)
    }

    func testPinRestoresLookAndStrengthWithoutSaving() {
        let app = launch(language: "zh-CN")
        openSample(app)
        app.buttons["mode.looks"].tap()
        let first = app.buttons["look.ins-oat"]
        // Imported looks precede A01 on a non-empty device. LazyHStack
        // creates the tile only after it enters the visible range.
        let strip = app.scrollViews["look.strip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 8))
        for _ in 0..<12 {
            if first.exists && first.isHittable { break }
            strip.swipeLeft(velocity: .slow)
        }
        waitEnabled(first)
        first.tap()
        let amount = app.sliders["look.strength"]
        waitEnabled(amount)
        amount.adjust(toNormalizedSliderPosition: 0.37)
        let old = amount.value as? String
        let pin = app.buttons["compare.pin"]
        waitEnabled(pin)
        pin.tap()
        amount.adjust(toNormalizedSliderPosition: 0.85)
        let restore = app.buttons["compare.restore"]
        waitEnabled(restore)
        XCTAssertNotEqual(amount.value as? String, old)
        let canvas = app.descendants(matching: .any)["editor.canvas"].firstMatch
        XCTAssertTrue(canvas.label.contains(old ?? "missing"))
        XCTAssertTrue(canvas.label.contains(amount.value as? String ?? "missing"))
        XCTAssertEqual(app.buttons["look.apply"].label, "应用 B")
        captureAccessibilityState(app, name: "One look two strengths")
        restore.tap()
        XCTAssertEqual(amount.value as? String, old)
        XCTAssertFalse(app.buttons["compare.split"].isSelected)
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["版本 0"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["版本 1"].exists)
    }

    func testExportShowsSavedGeometryWhileDraftIsRotated() {
        checkExportGeometry(language: "en")
    }

    func testChineseExportShowsSavedGeometryWhileDraftIsRotated() {
        checkExportGeometry(language: "zh-CN")
    }

    private func checkExportGeometry(language: String) {
        let english = language == "en"
        let app = launch(language: language)
        openSample(app)
        app.buttons["adjust.toolbox"].tap()
        app.buttons["control.geometry"].tap()
        app.buttons["geometry.rotate"].tap()
        waitEnabled(app.buttons["adjust.apply"])
        app.buttons["editor.export"].tap()
        let size = app.staticTexts["export.dimensions"]
        waitEnabled(size)
        XCTAssertEqual(size.label, "1120 × 1400 px")
        XCTAssertTrue(app.staticTexts["export.draftNotice"].exists)
        XCTAssertEqual(app.staticTexts["export.revision"].label, english ? "Applied revision 0" : "已应用版本 0")
        let applyDraft = app.buttons["export.applyDraft"]
        waitEnabled(applyDraft)
        XCTAssertEqual(app.staticTexts["export.draftDimensions"].label, "1400 × 1120 px")
        XCTAssertFalse(app.buttons["export.render"].exists)
        captureAccessibilityState(app, name: english ? "Choose export version" : "选择导出版本")
        if !english {
            let draft = app.buttons["export.inspect.draft"]
            XCTAssertEqual(draft.label, "放大查看当前草稿")
            draft.tap()
            let canvas = app.descendants(matching: .any)["export.inspection.canvas"].firstMatch
            let size = app.staticTexts["export.inspection.dimensions"]
            waitForLabel("1400 × 1120 px", on: size)
            XCTAssertEqual(canvas.label, "草稿")
            canvas.doubleTap()
            XCTAssertEqual(canvas.value as? String, "200%")
            app.buttons["已存 0"].tap()
            waitForLabel("1120 × 1400 px", on: size)
            XCTAssertEqual(canvas.value as? String, "100%")
            captureAccessibilityState(app, name: "大图核对构图")
            app.navigationBars.buttons.firstMatch.tap()
            waitEnabled(applyDraft)
            XCTAssertFalse(app.buttons["export.render"].exists)
            XCTAssertEqual(app.staticTexts["export.revision"].label, "已应用版本 0")
        }
        app.buttons["export.useSaved"].tap()
        let render = app.buttons["export.render"]
        waitEnabled(render)
        XCTAssertTrue(app.staticTexts["export.savedOnly"].exists)
        render.tap()
        waitEnabled(app.buttons["export.save-files"])
        XCTAssertTrue(app.staticTexts["export.fileSize"].waitForExistence(timeout: 15))
        captureAccessibilityState(app, name: english ? "Saved export preview" : "已存版导出预览")
        app.buttons[english ? "Close" : "关闭"].tap()
        waitEnabled(app.buttons["adjust.apply"])
        app.buttons["editor.export"].tap()
        waitEnabled(applyDraft)
        applyDraft.tap()
        waitEnabled(render, timeout: 18)
        XCTAssertEqual(size.label, "1400 × 1120 px")
        XCTAssertFalse(app.staticTexts["export.draftNotice"].exists)
        XCTAssertEqual(app.staticTexts["export.revision"].label, english ? "Applied revision 1" : "已应用版本 1")
    }

    func testInspectingTonesKeepsZoomWithoutApplyingTheDraft() {
        let app = launch()
        openSample(app)
        app.buttons["mode.looks"].tap()
        app.buttons["look.ins-oat"].tap()
        let apply = app.buttons["look.apply"]
        waitEnabled(apply)
        app.buttons["editor.export"].tap()
        let saved = app.buttons["export.inspect.saved"]
        waitEnabled(saved)
        saved.tap()
        let canvas = app.descendants(matching: .any)["export.inspection.canvas"].firstMatch
        waitForLabel("Saved 0", on: canvas)
        canvas.doubleTap()
        XCTAssertEqual(canvas.value as? String, "200%")
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.86))
        start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.05)
        XCTAssertTrue(canvas.isHittable)
        app.buttons["Draft"].tap()
        waitForLabel("Draft", on: canvas)
        XCTAssertEqual(canvas.value as? String, "200%")
        // XCTest can enumerate the underlying editor while the system sheet covers it.
        let captureButton = app.buttons["editor.captureInfo"]
        XCTAssertFalse(captureButton.exists && captureButton.isHittable)
        captureAccessibilityState(app, name: "Full preview at the same detail")
        app.navigationBars.buttons.firstMatch.tap()
        waitEnabled(saved)
        app.buttons["Close"].tap()
        waitEnabled(apply)
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts["Revision 0"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Revision 1"].exists)
    }

    func testLandscapeInspectionPreservesZoomAndLeavesVersionUnchosen() {
        let app = launch(language: "zh-CN")
        openSample(app)
        app.buttons["mode.looks"].tap()
        app.buttons["look.ins-oat"].tap()
        waitEnabled(app.buttons["look.apply"])
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        waitForLandscapePanel(app, item: app.buttons["look.apply"])
        app.buttons["editor.export"].tap()
        let choice = app.buttons["export.applyDraft"]
        waitEnabled(choice)
        app.buttons["export.inspect.draft"].tap()
        let canvas = app.descendants(matching: .any)["export.inspection.canvas"].firstMatch
        waitForLabel("草稿", on: canvas)
        XCTAssertGreaterThanOrEqual(canvas.frame.height, 140)
        canvas.doubleTap()
        let saved = app.buttons["已存 0"]
        XCTAssertGreaterThanOrEqual(saved.frame.height, 44)
        XCTAssertTrue(saved.isHittable)
        saved.tap()
        waitForLabel("已存 0", on: canvas)
        XCTAssertEqual(canvas.value as? String, "200%")
        captureAccessibilityState(app, name: "横屏核对细节")
        app.navigationBars.buttons.firstMatch.tap()
        waitEnabled(choice)
        XCTAssertFalse(app.buttons["export.render"].exists)
        app.buttons["关闭"].tap()
        waitEnabled(app.buttons["look.apply"])
    }

    func testLookSearchHandlesRapidCodeChanges() {
        let app = launch()
        openSample(app)
        app.buttons["mode.looks"].tap()
        app.buttons["look.browse"].tap()
        let field = app.searchFields.firstMatch
        waitEnabled(field)
        field.tap()
        let codes = [("L03", "platinum-print"), ("B01", "leiter-umbrella"), ("A01", "ins-oat")]
        for (index, (code, id)) in (codes + codes).enumerated() {
            if index > 0 {
                let clear = field.buttons.firstMatch
                XCTAssertTrue(clear.waitForExistence(timeout: 4))
                clear.tap()
            }
            field.typeText(code)
            let complete = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", code), object: field)
            guard XCTWaiter.wait(for: [complete], timeout: 4) == .completed else {
                XCTFail("Typed \(code), got \(String(describing: field.value))")
                return
            }
            waitEnabled(app.buttons["look.browse.\(id)"])
            XCTAssertEqual(field.value as? String, code)
        }
    }

    func testLookSearchKeepsCodeAndNameWhileAuditioning() {
        let app = launch()
        openSample(app)
        app.buttons["mode.looks"].tap()
        let browser = app.buttons["look.browse"]
        browser.tap()
        let search = app.searchFields.firstMatch
        waitEnabled(search)
        search.tap()
        let query = "l03 platinum"
        search.typeText(query)
        let look = app.buttons["look.browse.platinum-print"]
        waitEnabled(look)
        XCTAssertEqual(search.value as? String, query)
        XCTAssertFalse(app.buttons["look.browse.ins-oat"].exists)
        look.tap()
        waitEnabled(app.buttons["look.apply"])
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        browser.tap()
        waitEnabled(look)
        XCTAssertEqual(search.value as? String, query)
        XCTAssertTrue(look.isSelected)
        XCTAssertFalse(app.buttons["look.browse.ins-oat"].exists)
        app.buttons["Close"].firstMatch.tap()
        waitEnabled(app.buttons["look.apply"])
    }

    func testLandscapeVersionChoiceKeepsFileSettingsThroughApply() {
        let app = launch()
        openSample(app)
        app.buttons["mode.looks"].tap()
        app.buttons["look.browse"].tap()
        let search = app.searchFields.firstMatch
        waitEnabled(search)
        search.tap()
        search.typeText("L03")
        let look = app.buttons["look.browse.platinum-print"]
        waitEnabled(look)
        XCTAssertEqual(search.value as? String, "L03")
        look.tap()
        waitEnabled(app.buttons["look.apply"])
        app.buttons["editor.export"].tap()
        let apply = app.buttons["export.applyDraft"]
        let saved = app.buttons["export.useSaved"]
        waitEnabled(apply)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        waitForLandscapePanel(app, item: apply)
        XCTAssertTrue(saved.isHittable)
        for id in ["export.dimensions", "export.draftDimensions"] {
            let size = app.staticTexts[id]
            XCTAssertTrue(size.isHittable)
            XCTAssertLessThan(size.frame.maxX, apply.frame.minX)
        }
        captureAccessibilityState(app, name: "Landscape version choice")
        saved.tap()
        let choose = app.buttons["export.chooseVersion"]
        waitEnabled(choose)
        let fileAction = app.buttons["export.save-files"]
        waitEnabled(fileAction)
        XCTAssertTrue(fileAction.isHittable)
        XCTAssertLessThanOrEqual(choose.frame.maxX, fileAction.frame.minX)
        XCTAssertTrue(app.staticTexts["export.savedOnly"].isHittable)
        captureAccessibilityState(app, name: "Landscape file actions")
        XCUIDevice.shared.orientation = .portrait
        let format = app.buttons["export.format"]
        let portrait = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            MainActor.assumeIsolated {
                app.frame.height > app.frame.width && format.exists && format.isHittable
                    && format.frame.maxY <= fileAction.frame.minY
            }
        }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [portrait], timeout: 12), .completed)
        format.tap()
        app.buttons["PNG"].tap()
        XCTAssertEqual(format.value as? String, "PNG", format.debugDescription)
        choose.tap()
        waitEnabled(apply)
        apply.tap()
        waitEnabled(format)
        XCTAssertEqual(app.staticTexts["export.revision"].label, "Applied revision 1")
        XCTAssertEqual(format.value as? String, "PNG")
        XCTAssertFalse(app.staticTexts["export.savedOnly"].exists)
        app.buttons["export.render"].tap()
        waitEnabled(app.buttons["export.save-files"])
        XCTAssertTrue(app.staticTexts["export.fileSize"].waitForExistence(timeout: 15))
        captureAccessibilityState(app, name: "PNG retained after version change")
    }

    private func assertPairedDestinations(_ files: XCUIElement, _ share: XCUIElement, filesLabel: String,
                                          file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(files.isHittable && share.isHittable, file: file, line: line)
        XCTAssertEqual(files.label, filesLabel, file: file, line: line)
        let a = files.frame
        let b = share.frame
        XCTAssertGreaterThanOrEqual(min(a.height, b.height, a.width, b.width), 44, file: file, line: line)
        XCTAssertFalse(a.intersects(b), file: file, line: line)
        XCTAssertEqual(a.height, b.height, accuracy: 1, "Keep each destination on one line", file: file, line: line)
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
        let files = app.buttons["export.save-files"]
        let share = app.buttons["export.share"]
        XCTAssertEqual(render.label, "查看文件大小")
        XCTAssertTrue(photos.isHittable && render.isHittable && files.isHittable && share.isHittable)
        XCTAssertLessThan(photos.frame.midY, files.frame.midY)
        XCTAssertLessThan(photos.frame.midY, share.frame.midY)
        assertPairedDestinations(files, share, filesLabel: "存储到文件")
        XCTAssertFalse(app.staticTexts["export.fileSize"].exists)
        captureAccessibilityState(app, name: "export")
        render.tap()
        waitEnabled(app.buttons["export.save-files"])
        let fileSize = app.staticTexts["export.fileSize"]
        XCTAssertTrue(fileSize.waitForExistence(timeout: 15))
        XCTAssertTrue(photos.isHittable && app.buttons["export.share"].isHittable)
        XCTAssertTrue(fileSize.label.contains("字节"))
        captureAccessibilityState(app, name: "export-file")
        app.buttons["export.inspect.output"].tap()
        let proof = app.descendants(matching: .any)["export.inspection.canvas"].firstMatch
        waitForLabel("已存 0", on: proof)
        proof.doubleTap()
        XCTAssertEqual(proof.value as? String, "200%")
        XCTAssertFalse(app.buttons["草稿"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        waitEnabled(photos)
        XCTAssertTrue(fileSize.exists)
        app.buttons["export.format"].tap()
        app.buttons["PNG"].tap()
        waitEnabled(render)
        XCTAssertFalse(app.staticTexts["export.fileSize"].exists)
        XCTAssertTrue(files.isHittable && share.isHittable)
    }

    func testShareFromFreshExportOpensSystemSheetWithoutSavingToPhotos() {
        let app = launch()
        openSample(app)
        app.buttons["editor.export"].tap()
        let share = app.buttons["export.share"]
        waitEnabled(share)
        XCTAssertFalse(app.staticTexts["export.fileSize"].exists)
        share.tap()
        // Inspect the system sheet. Never choose an activity or send a file.
        let activity = app.descendants(matching: .any)["ActivityListView"].firstMatch
        let copy = app.buttons.matching(NSPredicate(format: "label IN %@", ["Copy", "拷贝", "复制"])).firstMatch
        let systemSheet = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            MainActor.assumeIsolated {
                (activity.exists && activity.isHittable && activity.frame.minY < app.frame.height * 0.8)
                    || (copy.exists && copy.isHittable)
            }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [systemSheet], timeout: 15), .completed)
        // iOS can expose the activity container before its first action appears onscreen.
        // Confirm an actual share action is available, without activating it.
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            MainActor.assumeIsolated {
                (copy.exists && copy.isHittable)
                    || (activity.exists && activity.buttons.allElementsBoundByIndex.contains(where: { $0.isHittable }))
            }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        XCTAssertFalse(share.isHittable)
        captureAccessibilityState(app, name: "Native share preview")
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
            XCTAssertLessThanOrEqual(render.frame.maxY, app.buttons["export.save-photos"].frame.minY)
            captureAccessibilityState(app, name: "Export · ready to render")
        }
        render.tap()
        let saveToFiles = app.buttons["export.save-files"]
        XCTAssertTrue(saveToFiles.waitForExistence(timeout: 12))
        if verifyLargeText {
            assertPairedDestinations(saveToFiles, app.buttons["export.share"], filesLabel: "Save to Files")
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
            XCTAssertFalse(app.descendants(matching: .any)["export.saved-file"].firstMatch.exists)
        }
        XCTAssertTrue(app.buttons["export.share"].exists)
        app.buttons["Close"].tap()
        XCTAssertTrue(saveToFiles.waitForNonExistence(timeout: 8))
    }

    func testRAWExportWritesTheChosenSizeAndDisplayP3Profile() throws {
        guard let folderPath = ProcessInfo.processInfo.environment["IOS_QA_RAW_EXPORT_FOLDER"] else {
            throw XCTSkip("Stage the unedited R6 II project and a new empty folder in On My iPhone.")
        }
        let folder = URL(filePath: folderPath, directoryHint: .isDirectory)
        let saved = folder.appending(path: "LumaSway.jpg")
        XCTAssertFalse(FileManager.default.fileExists(atPath: saved.path))
        let app = launch()
        let recent = app.buttons["library.latest"]
        waitEnabled(recent)
        XCTAssertTrue(recent.label.contains("cr3-canon-r6m2-craw"))
        recent.tap()
        let source = app.staticTexts["editor.source"]
        XCTAssertTrue(source.waitForExistence(timeout: 30))
        XCTAssertEqual(source.label, "RAW")
        app.buttons["editor.export"].tap()
        let dimensions = app.staticTexts["export.dimensions"]
        waitForLabel("6000 × 4000 px", on: dimensions)
        let size = app.buttons["export.longestEdge"]
        let color = app.buttons["export.colorSpace"]
        XCTAssertTrue(size.isHittable && color.isHittable)
        XCTAssertLessThan(size.frame.maxY, color.frame.maxY)
        size.tap()
        let edge = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "1[^0-9]?600 px")).firstMatch
        waitEnabled(edge)
        edge.tap()
        waitForLabel("1600 × 1067 px", on: dimensions)
        let check = app.buttons["export.render"]
        let bytes = app.staticTexts["export.fileSize"]
        check.tap()
        XCTAssertTrue(bytes.waitForExistence(timeout: 45))
        color.tap()
        app.buttons["Display P3"].tap()
        waitEnabled(check)
        XCTAssertFalse(bytes.exists)
        check.tap()
        XCTAssertTrue(bytes.waitForExistence(timeout: 45))
        captureAccessibilityState(app, name: "RAW · resized Display P3")
        app.buttons["export.save-files"].tap()
        saveCopy(in: folder, using: app)
        waitForSavedFile(saved)
        let output = try Data(contentsOf: saved)
        XCTAssertTrue(bytes.label.contains(output.count.formatted()))
        let image = try XCTUnwrap(CGImageSourceCreateWithData(output as CFData, nil))
        let metadata = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [String: Any])
        XCTAssertEqual(metadata[kCGImagePropertyPixelWidth as String] as? Int, 1600)
        XCTAssertEqual(metadata[kCGImagePropertyPixelHeight as String] as? Int, 1067)
        let profile = try XCTUnwrap(metadata[kCGImagePropertyProfileName as String] as? String)
        XCTAssertTrue(profile.localizedCaseInsensitiveContains("P3"), profile)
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
        let saveToFiles = app.buttons["export.save-files"]
        XCTAssertTrue(saveToFiles.waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["export.fileSize"].exists)
        if !saveToFiles.isHittable { app.swipeUp() }
        saveToFiles.tap()
        saveCopy(in: folder, using: app)
        waitForSavedFile(saved, digest: expectedDigest)
        let receipt = app.descendants(matching: .any)["export.saved-file"].firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 10))
        XCTAssertTrue(receipt.label.contains("LumaSway.jpg"))
        captureAccessibilityState(app, name: "File delivery receipt")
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
        waitForSavedFile(manifestURL)
        let manifest = try Data(contentsOf: manifestURL)
        let project = try JSONDecoder().decode(SavedProject.self, from: manifest)
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "rainy-street", withExtension: "jpg"))
        let original = package.appending(path: project.originalPath)
        waitForSavedFile(original, digest: project.originalSha256)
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

    // The Files sheet can dismiss before its provider has materialized the data on disk.
    private func waitForSavedFile(_ file: URL, digest: String? = nil) {
        let complete = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let bytes = try? Data(contentsOf: file), !bytes.isEmpty else { return false }
            if let digest {
                return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() == digest
            }
            if file.pathExtension.lowercased() == "jpg" {
                return bytes.starts(with: [0xff, 0xd8, 0xff]) && bytes.suffix(2).elementsEqual([0xff, 0xd9])
            }
            return (try? JSONSerialization.jsonObject(with: bytes)) != nil
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [complete], timeout: 15), .completed,
                       "Expected a complete copy of \(file.lastPathComponent) in Files.")
    }

    private func saveCopy(in folder: URL, using app: XCUIApplication) {
        let save = app.navigationBars.buttons.matching(NSPredicate(
            format: "label IN %@", ["Save", "存储", "保存"]
        )).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        let name = folder.lastPathComponent
        let heading = app.navigationBars.descendants(matching: .any).matching(NSPredicate(
            format: "label IN %@ OR identifier == %@", [name, "\(name), Actions Menu", "\(name), 操作菜单"], name
        )).firstMatch
        if !heading.exists && ProcessInfo.processInfo.environment["IOS_ACCESSIBILITY_WORKFLOW"] == "1" {
            openFilesDestinationAtAccessibilityTextSize(name, in: app)
        } else if !heading.exists {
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
            // The Files grid only exposes visible rows and a small look-ahead window.
            // An initially empty query can also mean the destination is below those rows.
            let grid = app.collectionViews["File View"]
            if !destination.waitForExistence(timeout: 3), grid.isHittable {
                for _ in 0..<5 where !destination.exists { grid.swipeUp() }
            }
            guard destination.waitForExistence(timeout: 3) else {
                captureAccessibilityState(app, name: "Files · folder not in view")
                XCTFail("Locate the designated test folder in Files.")
                return
            }
            destination.tap()
        }
        // Save can be enabled on the parent while Files is still pushing the new directory.
        guard heading.waitForExistence(timeout: 15) else {
            captureAccessibilityState(app, name: "Files · destination not confirmed")
            XCTFail("Open the designated folder before saving.")
            return
        }
        waitEnabled(save)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))
    }

    private func openFilesDestinationAtAccessibilityTextSize(_ name: String, in app: XCUIApplication) {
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

    func testCancelledHandoffCanReviewAndExportTheOriginalProposal() {
        let app = launch(clearAgentSettings: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        previewTutorial(app)
        app.buttons["chat.details"].tap()
        let manual = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "chat.manual.")).firstMatch
        waitEnabled(manual)
        manual.tap()
        waitEnabled(app.buttons["adjust.cancel"])
        app.buttons["adjust.cancel"].tap()
        app.buttons["editor.export"].tap()
        let apply = app.buttons["export.applyDraft"]
        waitEnabled(apply)
        XCTAssertTrue(app.staticTexts["export.draftDimensions"].exists)
        app.buttons["export.useSaved"].tap()
        waitEnabled(app.buttons["export.chooseVersion"])
        app.buttons["export.chooseVersion"].tap()
        waitEnabled(apply)
        apply.tap()
        waitEnabled(app.buttons["export.render"], timeout: 20)
        XCTAssertEqual(app.staticTexts["export.revision"].label, "Applied revision 1")
        app.buttons["Close"].tap()
        waitForLabel("Proposal applied", on: app.staticTexts["chat.proposal"])
    }

    func testLocalAgentCandidateAndManualHandoff() {
        let app = launch(clearAgentSettings: true)
        openSample(app)
        app.buttons["mode.chat"].tap()
        let provider = app.buttons["chat.provider"]
        let allowsProviders = provider.waitForExistence(timeout: 4)
        previewTutorial(app)
        if allowsProviders {
            XCTAssertTrue(provider.isHittable)
            XCTAssertEqual(provider.label, "Agent settings")
            XCTAssertGreaterThanOrEqual(provider.frame.height, 44)
            XCTAssertLessThan(provider.frame.width, app.frame.width / 3)
        } else {
            XCTAssertFalse(provider.exists)
        }
        app.buttons["compare.split"].tap()
        XCTAssertTrue(app.buttons["compare.split"].isSelected)
        app.buttons["compare.split"].tap()
        let apply = app.buttons["chat.apply"]
        waitEnabled(apply)
        if !apply.isHittable { app.swipeUp() }
        let timeline = app.scrollViews["chat.timeline"]
        let save = app.buttons["chat.saveLook"]
        XCTAssertTrue(save.isHittable)
        XCTAssertGreaterThanOrEqual(save.frame.minY, timeline.frame.minY - 1)
        XCTAssertLessThanOrEqual(apply.frame.maxY, timeline.frame.maxY + 1)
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
            // A fresh Files picker opens Recents. Wait for its tabs before looking for a folder.
            let tabs = app.tabBars.buttons
            let browse = tabs.matching(NSPredicate(format: "label IN %@", ["Browse", "浏览"])).firstMatch
            if browse.waitForExistence(timeout: 12), !browse.isSelected { browse.tap() }
            let batchFolder = element(folder.lastPathComponent)
            if !batchFolder.waitForExistence(timeout: 2), !element(good).exists {
                let local = locations.matching(NSPredicate(
                    format: "label IN %@", ["On My iPhone", "我的 iPhone", "在我的 iPhone 上"]
                )).firstMatch
                if local.waitForExistence(timeout: 8), local.isHittable { local.tap() }
            }
            if !element(good).exists {
                guard batchFolder.waitForExistence(timeout: 8) else {
                    captureAccessibilityState(app, name: "Batch · locate folder")
                    XCTFail("Locate the staged batch in Files.")
                    return
                }
                batchFolder.tap()
            }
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
        XCTAssertTrue(app.staticTexts["export.fileSize"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["export.share"].isHittable)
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
        app.buttons["Close"].tap()

        // A preview-only project keeps its own edits and cannot silently switch to full RAW.
        app.buttons["adjust.toolbox"].tap()
        app.buttons["control.geometry"].tap()
        app.buttons["geometry.rotate"].tap()
        waitEnabled(app.buttons["adjust.apply"])
        app.buttons["editor.export"].tap()
        let useSaved = app.buttons["export.useSaved"]
        waitEnabled(useSaved)
        useSaved.tap()
        let savedImage = app.buttons["export.inspect.output"]
        waitEnabled(savedImage)
        XCTAssertTrue(app.staticTexts["export.savedOnly"].isHittable)
        XCTAssertFalse(app.buttons["export.format"].exists)
        XCTAssertTrue(app.staticTexts["Embedded preview · up to 1600 px · JPEG / sRGB"].exists)
        let change = app.buttons["export.chooseVersion"]
        XCTAssertTrue(change.isHittable)
        XCTAssertTrue(app.buttons["export.share"].isHittable)
        captureAccessibilityState(app, name: "Embedded preview · draft excluded")
        savedImage.tap()
        let proof = app.descendants(matching: .any)["export.inspection.canvas"].firstMatch
        waitForLabel("Saved 1", on: proof)
        proof.doubleTap()
        XCTAssertEqual(proof.value as? String, "200%")
        app.navigationBars.buttons.firstMatch.tap()
        waitEnabled(change)
        change.tap()
        waitEnabled(useSaved)
        XCTAssertEqual(app.staticTexts["export.revision"].label, "Applied revision 1")
        app.buttons["Close"].firstMatch.tap()
        waitEnabled(app.buttons["adjust.apply"])
        XCTAssertEqual(source.label, embedded)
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

    func testRestoreUndecodableRAWKeepsTheProjectWhenPreviewIsDeclined() throws {
        guard let fixture = ProcessInfo.processInfo.environment["IOS_QA_UNDECODABLE_RAW_COPY"] else {
            throw XCTSkip("Provide a verified portable RAW project that can’t be decoded on this device.")
        }
        let app = launch(language: "en")
        waitEnabled(app.buttons["library.more-import"])
        app.open(URL(fileURLWithPath: fixture, isDirectory: true))
        let dialog = app.alerts["RAW project restored"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 20))
        XCTAssertTrue(dialog.buttons["Create Preview Project"].exists)
        captureAccessibilityState(app, name: "RAW · restored without a decoder")
        dialog.buttons["Close"].tap()
        let latest = app.buttons["library.latest"]
        waitEnabled(latest)
        XCTAssertTrue((latest.value as? String)?.contains("RAW") == true)
        XCTAssertFalse(app.buttons["editor.history"].exists)
        latest.tap()
        let warning = app.alerts["Can’t decode this RAW file"]
        XCTAssertTrue(warning.waitForExistence(timeout: 12))
        XCTAssertTrue(warning.buttons["Create Preview Project"].exists)
        warning.buttons["Close"].tap()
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
        let dialog = app.alerts["本机无法解码 RAW"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 8))
        XCTAssertTrue(dialog.staticTexts["原片和编辑不变。如有内嵌预览，可另建项目。"].exists)
        XCTAssertTrue(dialog.buttons["创建预览项目"].exists)
        captureAccessibilityState(app, name: "RAW · unavailable decoder")
        dialog.buttons["关闭"].tap()
        waitEnabled(recent)
        XCTAssertFalse(app.buttons["editor.history"].exists)

        // Only attempt recovery when a readable embedded JPEG was staged for this test.
        guard ProcessInfo.processInfo.environment["IOS_QA_INCOMPATIBLE_HAS_PREVIEW"] == "1" else { return }
        recent.tap()
        XCTAssertTrue(dialog.waitForExistence(timeout: 8))
        dialog.buttons["library.create-embedded-preview"].firstMatch.tap()
        let source = app.staticTexts["editor.source"]
        XCTAssertTrue(source.waitForExistence(timeout: 15))
        XCTAssertEqual(source.label, "内嵌预览")
        app.buttons["editor.export"].tap()
        waitEnabled(app.buttons["export.save-files"])
        XCTAssertTrue(app.staticTexts["内嵌预览 · 最长边 1600 px · JPEG / sRGB"].exists)
        XCTAssertFalse(app.buttons["export.format"].exists)
        app.buttons["export.render"].tap()
        XCTAssertTrue(app.staticTexts["export.fileSize"].waitForExistence(timeout: 15))
        captureAccessibilityState(app, name: "RAW · separate embedded preview")
        app.buttons["关闭"].firstMatch.tap()
        waitEnabled(app.buttons["editor.back"])
        app.buttons["editor.back"].tap()
        // The new preview pushes the RAW card down in a one-column accessibility layout.
        waitEnabled(app.buttons["library.latest"])
        revealRecentProjectControl(recent, in: app)
        waitEnabled(recent)
        XCTAssertTrue((recent.value as? String)?.contains("RAW") == true)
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

    func testContinueEditingReachesOlderProjectsInBothScopes() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_QA_RECENTS_LIMIT"] == "1",
                          "Stage recent-1 through recent-12, newest first, with 12 through 2 shortlisted.")
        let app = launch(language: "zh-CN")
        let picker = app.segmentedControls["library.shortlist"]
        waitEnabled(picker)
        XCTAssertFalse(app.staticTexts["修图"].exists)
        XCTAssertTrue(app.buttons["library.latest"].exists)
        let eleventh = app.buttons["library.recent.recent-11.photoproj"]
        let last = app.buttons["library.recent.recent-12.photoproj"]
        for _ in 0..<4 where !last.isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["library.recent.recent-10.photoproj"].isHittable)
        XCTAssertTrue(eleventh.isHittable)
        XCTAssertTrue(last.isHittable)
        captureAccessibilityState(app, name: "Continue editing includes all twelve projects")

        app.swipeDown()
        app.swipeDown()
        picker.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.buttons["library.recent.recent-2.photoproj"].exists)
        XCTAssertFalse(app.buttons["library.latest"].exists)
        let search = app.textFields["library.search"]
        search.tap()
        search.typeText("12\n")
        XCTAssertTrue(last.waitForExistence(timeout: 4))
        XCTAssertTrue(last.isHittable)
        XCTAssertFalse(eleventh.exists)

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
        if accessibility { revealRecentProjectControl(portraitMenu, in: app) }
        waitEnabled(portraitMenu)
        captureAccessibilityState(app, name: accessibility ? "Recents at maximum text size" : "Recents two-column layout")
        XCTAssertTrue(portrait.label.contains(portraitTitle))
        XCTAssertTrue(portrait.frame.contains(portraitMenu.frame))
        XCTAssertGreaterThanOrEqual(portrait.frame.minX, app.frame.minX + 19)
        let portraitWidth = portrait.frame.width

        if accessibility {
            XCTAssertEqual(portraitWidth, app.frame.width - 40, accuracy: 2)
            checkRecentProjectMenu(portraitMenu, title: portraitTitle, app: app, chinese: true)
            revealRecentProjectControl(landscapeMenu, in: app)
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

    private func revealRecentProjectControl(_ control: XCUIElement, in app: XCUIApplication) {
        let scroll = app.scrollViews.firstMatch
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.83))
        let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.50))
        for _ in 0..<6 where !control.isHittable {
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
        app.buttons["mode.looks"].tap()
        waitEnabled(app.buttons["look.browse"])
        try audit(app, screen: "\(language) strip")
        app.buttons["look.browse"].tap()
        waitEnabled(app.buttons["look.browse.ins-oat"])
        try audit(app, screen: "\(language) gallery")
        app.buttons[english ? "Close" : "关闭"].firstMatch.tap()
        waitEnabled(app.buttons["mode.chat"])
        app.buttons["mode.chat"].tap()
        previewTutorial(app)
        let apply = app.buttons["chat.apply"]
        waitEnabled(apply, timeout: 20)
        let timeline = app.scrollViews["chat.timeline"]
        for _ in 0..<3 where !apply.isHittable { timeline.swipeUp() }
        XCTAssertTrue(apply.isHittable)
        try audit(app, screen: "\(language) proposal")

        app.buttons["editor.export"].tap()
        waitEnabled(app.buttons["export.useSaved"])
        try audit(app, screen: "\(language) version choice")
        app.buttons["export.inspect.draft"].tap()
        let proof = app.descendants(matching: .any)["export.inspection.canvas"].firstMatch
        waitForLabel(english ? "Draft" : "草稿", on: proof)
        try audit(app, screen: "\(language) inspect")
        app.navigationBars.buttons.firstMatch.tap()
        waitEnabled(app.buttons["export.useSaved"])
        app.buttons["export.useSaved"].tap()
        waitEnabled(app.buttons["export.save-files"])
        try audit(app, screen: "\(language) export")
    }

    private func audit(_ app: XCUIApplication, screen: String) throws {
        var findings: [String] = []
        var regressions: [String] = []
        try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .textClipped,
                                                .dynamicType, .trait]) { issue in
            let element = issue.element
            let line = "\(issue.auditType.rawValue) | \(element?.identifier ?? "") | \(element?.label ?? "") | " +
                "\(issue.compactDescription) | \(issue.detailedDescription)"
            findings.append(line)
            if issue.auditType != .contrast && issue.auditType != .dynamicType {
                regressions.append(line)
            }
            print("ACCESSIBILITY AUDIT \(screen) | \(line)")
            return true
        }
        // Keep the visible context next to the opt-in report. Photo-backed controls and system
        // navigation items in particular need a manual pass at their actual size.
        captureAccessibilityState(app, name: "Audit display · \(screen)")
        let report = XCTAttachment(string: ([screen] + findings).joined(separator: "\n"))
        report.name = "Accessibility audit · \(screen)"
        report.lifetime = .keepAlways
        add(report)
        print("ACCESSIBILITY AUDIT \(screen) | \(findings.count) findings")
        XCTAssertTrue(regressions.isEmpty, "\(screen) · \(regressions.joined(separator: "\n"))")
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
        for _ in 0..<3 where !apply.isHittable || apply.frame.maxY > timeline.frame.maxY + 1 { timeline.swipeUp() }
        XCTAssertLessThanOrEqual(apply.frame.maxY, timeline.frame.maxY + 1)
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
        // app.screenshot() can return a portrait crop after rotation. Capture the simulator display in landscape.
        let screen = XCUIDevice.shared.orientation.isLandscape ? XCUIScreen.main.screenshot() : app.screenshot()
        let attachment = XCTAttachment(screenshot: screen)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testLooksAndVersionChoiceAtAccessibilityTextSize() throws {
        try checkLooksAndVersionChoice(language: "en")
    }

    func testChineseLooksAndVersionChoiceAtAccessibilityTextSize() throws {
        try checkLooksAndVersionChoice(language: "zh-CN")
    }

    private func checkLooksAndVersionChoice(language: String) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_ACCESSIBILITY_WORKFLOW"] == "1")
        let app = launch(language: language)
        let english = language == "en"
        openSample(app)
        app.buttons["mode.looks"].tap()
        waitEnabled(app.buttons["look.browse"])
        app.buttons["look.browse"].tap()
        let look = app.buttons["look.browse.ins-oat"]
        waitEnabled(look)
        let category = app.buttons["look.browse.category"]
        let favorites = app.buttons["look.browse.favorites"]
        XCTAssertTrue(category.isHittable)
        XCTAssertTrue(favorites.isHittable)
        XCTAssertEqual(favorites.label, english ? "Favorites" : "收藏")
        XCTAssertLessThanOrEqual(favorites.frame.height, 65)
        XCTAssertLessThanOrEqual(category.frame.height, 65)
        XCTAssertTrue(look.isHittable)
        captureAccessibilityState(app, name: "\(language) · Large text gallery")
        look.tap()
        let pin = app.buttons["compare.pin"]
        waitEnabled(pin)
        pin.tap()
        let apply = app.buttons["look.apply"]
        waitEnabled(apply)
        XCTAssertTrue(app.buttons["editor.export"].isHittable)
        XCTAssertTrue(app.buttons["compare.restore"].isHittable)
        XCTAssertTrue(apply.isHittable)
        let controls = [app.buttons[english ? "Cancel" : "取消"], app.buttons["look.recipe"], app.buttons["compare.restore"], apply]
        XCTAssertEqual(apply.label, english ? "Apply B" : "应用 B")
        XCTAssertEqual(app.buttons["compare.restore"].label, english ? "Use A" : "用 A")
        XCTAssertGreaterThanOrEqual(app.buttons["compare.restore"].frame.width, 80)
        for (left, right) in zip(controls, controls.dropFirst()) {
            XCTAssertLessThanOrEqual(left.frame.maxX, right.frame.minX)
        }
        for button in controls {
            XCTAssertGreaterThanOrEqual(button.frame.width, 44, button.label)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, button.label)
        }
        let strip = app.scrollViews["look.strip"]
        let tile = app.buttons["look.ins-oat"]
        XCTAssertLessThanOrEqual(tile.frame.maxY, strip.frame.maxY + 1)
        XCTAssertLessThanOrEqual(tile.frame.maxX, strip.frame.maxX + 1)
        XCTAssertGreaterThanOrEqual(tile.frame.minX, strip.frame.minX - 1)
        XCTAssertGreaterThan(tile.frame.height, 110)
        XCTAssertGreaterThan(app.sliders["look.strength"].frame.width, app.frame.width * 0.7)
        captureAccessibilityState(app, name: "\(language) · Large text comparison")
        app.buttons["editor.export"].tap()
        let draft = app.buttons["export.applyDraft"]
        let saved = app.buttons["export.useSaved"]
        waitEnabled(draft)
        XCTAssertTrue(saved.isHittable)
        XCTAssertTrue(draft.isHittable)
        XCTAssertGreaterThanOrEqual(saved.frame.minY, draft.frame.maxY)
        XCTAssertEqual(draft.label, english ? "Apply draft and continue" : "应用草稿并继续")
        XCTAssertEqual(saved.label, english ? "Use saved revision 0" : "使用已保存版本 0")
        let originalSize = app.staticTexts["export.dimensions"]
        let draftSize = app.staticTexts["export.draftDimensions"]
        XCTAssertTrue(originalSize.isHittable && draftSize.isHittable)
        XCTAssertLessThan(originalSize.frame.maxX, draftSize.frame.minX)
        XCTAssertLessThanOrEqual(max(originalSize.frame.maxY, draftSize.frame.maxY), draft.frame.minY)
        XCTAssertEqual(draftSize.label, "1120 × 1400 px")
        XCTAssertLessThanOrEqual(app.staticTexts["export.draftNotice"].frame.maxY, draft.frame.minY)
        captureAccessibilityState(app, name: "\(language) · Large text version choice")
        app.buttons["export.inspect.saved"].tap()
        let proof = app.descendants(matching: .any)["export.inspection.canvas"].firstMatch
        waitForLabel(english ? "Saved 0" : "已存 0", on: proof)
        let draftButton = app.buttons[english ? "Draft" : "草稿"]
        let savedButton = app.buttons[english ? "Saved 0" : "已存 0"]
        XCTAssertTrue(draftButton.isHittable && savedButton.isHittable)
        XCTAssertGreaterThan(proof.frame.height, app.frame.height * 0.4)
        XCTAssertLessThanOrEqual(savedButton.frame.maxX, draftButton.frame.minX)
        XCTAssertGreaterThanOrEqual(min(draftButton.frame.height, savedButton.frame.height), 44)
        XCTAssertTrue(savedButton.isSelected)
        draftButton.tap()
        waitForLabel(english ? "Draft" : "草稿", on: proof)
        XCTAssertTrue(draftButton.isSelected)
        XCTAssertFalse(savedButton.isSelected)
        captureAccessibilityState(app, name: "\(language) · Large text preview")
        app.navigationBars.buttons.firstMatch.tap()
        waitEnabled(saved)
        saved.tap()
        let file = app.buttons["export.save-files"]
        waitEnabled(file)
        XCTAssertTrue(file.isHittable)
        let notice = app.staticTexts["export.savedOnly"]
        XCTAssertTrue(notice.isHittable)
        let checkSize = app.buttons["export.render"]
        let share = app.buttons["export.share"]
        XCTAssertTrue(checkSize.isHittable && share.isHittable)
        XCTAssertLessThanOrEqual(checkSize.frame.maxY, notice.frame.minY)
        assertPairedDestinations(file, share, filesLabel: english ? "Save to Files" : "存储到文件")
        let change = app.buttons["export.chooseVersion"]
        XCTAssertTrue(change.isHittable)
        XCTAssertLessThanOrEqual(change.frame.maxY, notice.frame.minY)
        XCTAssertTrue(app.staticTexts["export.revision"].isHittable)
        XCTAssertLessThanOrEqual(originalSize.frame.maxY, notice.frame.minY)
        captureAccessibilityState(app, name: "\(language) · Large text saved version")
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
        XCTAssertTrue(histogram.label.contains("Y 近黑"))
        XCTAssertTrue(histogram.label.contains("Y 近白"))
        let slider = app.sliders["adjust.slider"]
        waitEnabled(slider)
        XCTAssertTrue(slider.isHittable)
        XCTAssertGreaterThanOrEqual(slider.frame.height, 30)
        XCTAssertLessThanOrEqual(slider.frame.maxY, app.buttons["adjust.cancel"].frame.minY)
        let original = app.staticTexts["adjust.value"].label
        app.buttons["adjust.increase"].tap()
        XCTAssertNotEqual(app.staticTexts["adjust.value"].label, original)
        let channels = app.buttons["histogram.channels"]
        waitEnabled(channels)
        channels.tap()
        app.buttons["亮度"].firstMatch.tap()
        XCTAssertEqual(histogram.value as? String, "亮度")
        captureAccessibilityState(app, name: "Phone luma histogram")
        channels.tap()
        app.buttons["全部通道"].firstMatch.tap()
        XCTAssertEqual(histogram.value as? String, "全部通道")
        let pin = app.buttons["compare.pin"]
        waitEnabled(pin)
        pin.tap()
        XCTAssertTrue(histogram.label.contains("B · sRGB 预览"))
        app.buttons["histogram.toggle"].tap()
        XCTAssertTrue(histogram.waitForNonExistence(timeout: 6))
        XCTAssertTrue(app.buttons["compare.split"].isSelected)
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

    func testBrowseFavoriteAndPinLookWithoutCommitting() {
        checkFavoriteAndPin(language: "en")
    }

    func testChineseBrowseFavoriteAndPinLookWithoutCommitting() {
        checkFavoriteAndPin(language: "zh-CN")
    }

    private func checkFavoriteAndPin(language: String) {
        let english = language == "en"
        let app = launch(language: language)
        openSample(app)
        captureAccessibilityState(app, name: english ? "Phone tools" : "照片调节")
        app.buttons["mode.looks"].tap()
        waitEnabled(app.buttons["look.ins-oat"])
        app.buttons["look.ins-oat"].tap()
        let pin = app.buttons["compare.pin"]
        waitEnabled(pin)
        pin.tap()
        let canvas = app.descendants(matching: .any)["editor.canvas"].firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "A 50%"), object: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        app.buttons["look.browse"].tap()
        let search = app.searchFields.firstMatch
        waitEnabled(search)
        captureAccessibilityState(app, name: english ? "Phone gallery" : "风格库")
        search.tap()
        search.typeText("B01")
        let favorite = app.buttons["look.favorite.leiter-umbrella"]
        waitEnabled(favorite)
        let initiallySaved = favorite.label.hasPrefix(english ? "Unfavorite" : "取消收藏")
        if !initiallySaved { favorite.tap() }
        app.buttons["look.browse.favorites"].tap()
        let match = app.buttons["look.browse.leiter-umbrella"]
        waitEnabled(match)
        XCTAssertFalse(app.buttons["look.browse.ins-oat"].exists)
        if !initiallySaved {
            app.buttons["look.browse.favorites"].tap()
            favorite.tap()
        }
        match.tap()
        waitEnabled(app.buttons["look.apply"])
        XCTAssertEqual(canvas.value as? String, "A 50%")
        captureAccessibilityState(app, name: english ? "Phone A B" : "风格对比")
        pin.tap()
        XCTAssertFalse(app.buttons["compare.split"].isSelected)
        app.buttons[english ? "Cancel" : "取消"].tap()
        app.buttons["editor.history"].tap()
        XCTAssertTrue(app.staticTexts[english ? "Revision 0" : "版本 0"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts[english ? "Revision 1" : "版本 1"].exists)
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
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "调色前 50%"), object: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        captureAccessibilityState(app, name: "Split preview")
        let center = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let left = center.withOffset(CGVector(dx: -84, dy: 0))
        let right = center.withOffset(CGVector(dx: 84, dy: 0))
        center.press(forDuration: 0.15, thenDragTo: right)
        let rightValue = canvas.value as? String
        XCTAssertNotEqual(rightValue, "调色前 50%")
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

    private func waitForLandscapePanel(_ app: XCUIApplication, item: XCUIElement) {
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            MainActor.assumeIsolated {
                let frame = app.frame
                return frame.width > frame.height && item.exists && item.isHittable && item.frame.midX > frame.midX
            }
        }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 12), .completed)
    }

    func testLandscapeLooksAndAgentKeepPhotoVisible() {
        let app = launch(clearAgentSettings: true)
        openSample(app)
        app.buttons["mode.looks"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let look = app.buttons["look.ins-oat"]
        waitForLandscapePanel(app, item: look)
        look.tap()
        waitEnabled(app.buttons["look.apply"])
        app.buttons["histogram.toggle"].tap()
        let histogram = app.descendants(matching: .any)["editor.histogram.data"].firstMatch
        XCTAssertTrue(histogram.waitForExistence(timeout: 10))
        let canvas = app.descendants(matching: .any)["editor.canvas"].firstMatch
        XCTAssertGreaterThan(canvas.frame.height, 155)
        XCTAssertTrue(app.sliders["look.strength"].isHittable)
        XCTAssertTrue(app.buttons["look.apply"].isHittable)
        captureAccessibilityState(app, name: "Landscape looks")
        app.buttons["Cancel"].tap()
        app.buttons["mode.chat"].tap()
        let skills = app.buttons["agent.skills"]
        waitForLandscapePanel(app, item: skills)
        XCTAssertTrue(histogram.exists)
        XCTAssertTrue(app.buttons["histogram.toggle"].isHittable)
        captureAccessibilityState(app, name: "Landscape Agent histogram")
        app.buttons["histogram.toggle"].tap()
        XCTAssertTrue(histogram.waitForNonExistence(timeout: 6))
        XCTAssertGreaterThan(canvas.frame.height, 155)
        captureAccessibilityState(app, name: "Landscape Agent")
    }

    func testLandscapeAdjustmentControlsStayOnScreen() {
        let app = launch(language: "zh-CN")
        openSample(app)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let warmth = app.buttons["quick.color.warmth"]
        waitForLandscapePanel(app, item: warmth)
        warmth.tap()
        waitEnabled(app.sliders["adjust.slider"])
        app.buttons["histogram.toggle"].tap()
        let histogram = app.descendants(matching: .any)["editor.histogram.data"].firstMatch
        XCTAssertTrue(histogram.waitForExistence(timeout: 10))
        let slider = app.sliders["adjust.slider"]
        XCTAssertLessThanOrEqual(slider.frame.maxY, app.buttons["adjust.cancel"].frame.minY)
        XCTAssertTrue(slider.isHittable)
        captureAccessibilityState(app, name: "Landscape histogram")
        app.buttons["histogram.toggle"].tap()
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
