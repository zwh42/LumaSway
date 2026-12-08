import XCTest

@MainActor final class CameraTransferUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testCameraOffersRetryWithoutIPv4WiFi() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAMERA_IMPORT_NO_WIFI_UI"] == "1",
                          "Run in a simulator without an IPv4 Wi-Fi path.")
        let english: Bool
        if #available(iOS 26.0, *) { english = true } else { english = false }
        let language = english ? "en" : "zh-CN"
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", english ? "en_US" : "zh_CN",
                               "-ios.language", language]
        app.launch()
        openCameraImport(in: app, label: english ? "From camera" : "从相机导入")
        let start = app.buttons["camera.start"]
        waitFor(NSPredicate(format: "exists == YES AND enabled == YES"), on: start)
        start.tap()
        let guidance = english ? "Join a Wi-Fi network with an IPv4 address, then try again."
            : "请连接可以取得 IPv4 地址的 Wi‑Fi，再试一次。"
        XCTAssertTrue(app.staticTexts[guidance].waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["camera.connection.host"].firstMatch.exists)
        waitFor(NSPredicate(format: "exists == YES AND enabled == YES"), on: start)
        start.tap()
        XCTAssertTrue(app.staticTexts[guidance].waitForExistence(timeout: 8))
    }

    func testPhotoSelectionPersistsAfterWiFiTransfer() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["CAMERA_IMPORT_UI"] == "1",
                          "Run the camera workflow on a dedicated simulator.")
        let jpeg = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "rainy-street", withExtension: "jpg"))
        let raw = environment["CAMERA_IMPORT_ARW_PATH"].map { URL(filePath: $0) }
        if let raw {
            XCTAssertTrue(FileManager.default.isReadableFile(atPath: raw.path), "Stage the pinned ARW fixture.")
        }

        let prefix = "camera-ui-\(UUID().uuidString.lowercased().prefix(8))"
        let jpegName = "\(prefix)-jpeg.JPG"
        let rawName = "\(prefix)-raw.ARW"
        let ignoredName = "\(prefix)-skip.JPG"

        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ios.language", "en"]
        if environment["CAMERA_IMPORT_LAN"] != "1" {
            app.launchArguments.append("-camera-import-test-loopback")
        }
        app.launch()
        openCameraImport(in: app)

        let start = app.buttons["camera.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        let host = try connectionValue("host", in: app)
        let port = try XCTUnwrap(UInt16(connectionValue("port", in: app)))
        let user = try connectionValue("user", in: app)
        let password = try connectionValue("password", in: app)

        let ftp = try FTPTestClient(host: host, port: port)
        try ftp.expect("220")
        try ftp.signIn(username: user, password: password)
        let active = environment["CAMERA_IMPORT_ACTIVE_UI"] == "1"
        func store(_ photo: URL, name: String, extended: Bool) throws {
            if active { try ftp.storeActive(photo, name: name, extended: extended) }
            else { try ftp.store(photo, name: name, extendedPassive: extended) }
        }

        let interruptedName = jpegName
        let incompleteUpload = try ftp.dataChannel(extended: false)
        try ftp.send("STOR \(interruptedName)")
        try ftp.expect("150")
        try incompleteUpload.sendBytes(Data(repeating: 0x78, count: 512_000))
        let progress = app.descendants(matching: .any)["camera.transfer-progress"].firstMatch
        let bytesReported = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == YES AND value BEGINSWITH %@", "512"),
            object: progress
        )
        let progressResult = XCTWaiter.wait(for: [bytesReported], timeout: 20)
        XCTAssertEqual(progressResult, .completed,
                       "The incomplete upload should show 512 KB. Visible transfer value: \(progress.exists ? progress.value as? String ?? "empty" : "missing").")
        XCTAssertTrue(progress.label.contains(interruptedName))
        let progressAttachment = XCTAttachment(screenshot: progress.screenshot())
        progressAttachment.name = "Camera transfer progress"
        progressAttachment.lifetime = .keepAlways
        add(progressAttachment)
        try ftp.send("ABOR")
        try ftp.expect("226")
        incompleteUpload.finishSending()
        let interruption = app.descendants(matching: .any)["camera.transfer-interrupted"].firstMatch
        XCTAssertTrue(interruption.waitForExistence(timeout: 5))
        XCTAssertTrue(progress.waitForNonExistence(timeout: 5))
        XCTAssertFalse(receipt(interruptedName, in: app).exists)

        try store(jpeg, name: jpegName, extended: false)
        XCTAssertTrue(interruption.waitForNonExistence(timeout: 5))
        if let raw {
            let bytes = try Data(contentsOf: raw, options: .alwaysMapped)
            let partialRAW = try ftp.dataChannel(extended: true)
            try ftp.send("STOR \(rawName)")
            try ftp.expect("150")
            try partialRAW.sendBytes(bytes.prefix(bytes.count / 2))
            partialRAW.finishSending()
            try ftp.expect("426")
            waitFor(NSPredicate(format: "exists == YES AND label CONTAINS %@", rawName), on: interruption)
            XCTAssertFalse(receipt(rawName, in: app).exists)

            try ftp.send("ALLO \(bytes.count)")
            try ftp.expect("200")
            try store(raw, name: rawName, extended: true)
            XCTAssertTrue(interruption.waitForNonExistence(timeout: 5))
        }
        try store(jpeg, name: ignoredName, extended: false)
        try ftp.send("QUIT")
        try ftp.expect("221")

        let ignored = receipt(ignoredName, in: app)
        reveal(ignored, in: app)
        let importButton = app.buttons["camera.import-selected"]
        XCTAssertFalse(importButton.exists)

        let closePreview = app.buttons["camera.preview.close"]
        let previewImage = app.images["camera.preview.image"]
        let jpegPreview = preview(jpegName, in: app)
        reveal(jpegPreview, in: app)
        jpegPreview.tap()
        XCTAssertTrue(previewImage.waitForExistence(timeout: 8))
        closePreview.tap()
        XCTAssertTrue(closePreview.waitForNonExistence(timeout: 5))
        XCTAssertFalse(importButton.exists)

        let selectedJPEG = receipt(jpegName, in: app)
        reveal(selectedJPEG, in: app)
        selectedJPEG.tap()
        var count = 1
        if raw != nil {
            let rawPreview = preview(rawName, in: app)
            reveal(rawPreview, in: app)
            rawPreview.tap()
            XCTAssertTrue(previewImage.waitForExistence(timeout: 8))
            XCTAssertTrue(app.staticTexts["Camera-embedded preview"].exists)
            let rawAttachment = XCTAttachment(screenshot: app.screenshot())
            rawAttachment.name = "Received Sony RAW preview"
            rawAttachment.lifetime = .keepAlways
            add(rawAttachment)
            app.buttons["camera.preview.select"].tap()
            closePreview.tap()
            XCTAssertTrue(closePreview.waitForNonExistence(timeout: 5))
            count += 1
        }
        XCTAssertEqual(importButton.label, "Import selected (\(count))")
        importButton.tap()
        let summary = app.staticTexts["camera.imported-count"]
        reveal(summary, in: app)
        XCTAssertEqual(summary.label, "\(count) added to Recent Projects")
        XCTAssertTrue(ignored.exists)

        let stop = app.buttons["Stop receiving"]
        for _ in 0..<4 where !stop.isHittable { app.swipeDown() }
        XCTAssertTrue(stop.isHittable)
        stop.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let restartedHost = try connectionValue("host", in: app)
        let restartedPort = try XCTUnwrap(UInt16(connectionValue("port", in: app)))
        let restartedPassword = try connectionValue("password", in: app)
        XCTAssertTrue(restartedPassword == password, "Stopping and starting the same sheet keeps its password.")
        let retry = try FTPTestClient(host: restartedHost, port: restartedPort)
        try retry.expect("220")
        try retry.signIn(username: user, password: restartedPassword)
        try retry.store(jpeg, name: jpegName, extendedPassive: true)
        try retry.store(jpeg, name: ignoredName, extendedPassive: false)
        let newName = "\(prefix)-new.JPG"
        try retry.store(jpeg, name: newName, extendedPassive: true)
        try retry.send("QUIT")
        try retry.expect("221")
        reveal(receipt(newName, in: app), in: app)
        XCTAssertFalse(receipt(jpegName, in: app).exists)
        XCTAssertEqual(receipts(ignoredName, in: app).count, 1)

        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Camera import"].waitForNonExistence(timeout: 8))

        let latest = app.buttons["library.latest"]
        let source = raw == nil ? "JPEG" : "RAW"
        let name = raw == nil ? "\(prefix)-jpeg" : "\(prefix)-raw"
        XCTAssertTrue(latest.waitForExistence(timeout: 12))
        XCTAssertTrue(latest.label.contains(name))
        latest.tap()
        let sourceType = app.staticTexts["editor.source"]
        XCTAssertTrue(sourceType.waitForExistence(timeout: 12))
        XCTAssertEqual(sourceType.label, source)

        // Relaunch to confirm the editor opens the persisted project, including the correct source type.
        app.terminate()
        app.launch()
        XCTAssertTrue(latest.waitForExistence(timeout: 12))
        XCTAssertTrue(latest.label.contains(name))
        XCTAssertFalse(app.staticTexts["\(prefix)-skip"].exists)
        latest.tap()
        XCTAssertTrue(sourceType.waitForExistence(timeout: 12))
        XCTAssertEqual(sourceType.label, source)
        print("CAMERA UI persisted \(prefix) \(count) selected files")
    }

    func testBackgroundedCameraTransferCanBeRetried() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["CAMERA_IMPORT_UI"] == "1", let rawPath = environment["CAMERA_IMPORT_ARW_PATH"] else {
            throw XCTSkip("Stage the pinned Sony ARW and run on a dedicated simulator.")
        }
        let raw = URL(filePath: rawPath)
        let jpeg = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "rainy-street", withExtension: "jpg"))
        let size = try XCTUnwrap(raw.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let prefix = "camera-background-\(UUID().uuidString.lowercased().prefix(8))"
        let jpegName = "\(prefix).JPG"
        let rawName = "\(prefix).ARW"

        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ios.language", "en",
                               "-camera-import-test-loopback"]
        app.launch()
        openCameraImport(in: app)
        let start = app.buttons["camera.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let user = try connectionValue("user", in: app)
        let password = try connectionValue("password", in: app)
        let first = try connect(in: app)
        try first.signIn(username: user, password: password)
        try first.store(jpeg, name: jpegName, extendedPassive: false)

        try first.send("ALLO \(size)")
        try first.expect("200")
        let inFlight = try first.dataChannel(extended: true)
        try first.send("STOR \(rawName)")
        try first.expect("150")
        let rawFile = try FileHandle(forReadingFrom: raw)
        defer { try? rawFile.close() }
        try inFlight.sendBytes(try XCTUnwrap(rawFile.read(upToCount: 524_288)))
        let progress = app.descendants(matching: .any)["camera.transfer-progress"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 8))
        XCTAssertTrue(progress.label.contains(rawName))

        XCUIDevice.shared.press(.home)
        let inBackground = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.state == .runningBackground || app.state == .runningBackgroundSuspended
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [inBackground], timeout: 8), .completed)
        app.activate()
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        inFlight.finishSending()
        let interrupted = app.descendants(matching: .any)["camera.transfer-interrupted"].firstMatch
        XCTAssertTrue(interrupted.waitForExistence(timeout: 8))
        XCTAssertTrue(interrupted.label.contains(rawName))
        XCTAssertFalse(receipt(rawName, in: app).exists)

        start.tap()
        let retry = try connect(in: app)
        try retry.signIn(username: user, password: password)
        let laterJPEG = "\(prefix)-later.JPG"
        try retry.store(jpeg, name: laterJPEG, extendedPassive: false)
        waitFor(NSPredicate(format: "label CONTAINS %@", rawName), on: interrupted)

        let secondInterruptedName = jpegName
        let second = try retry.dataChannel(extended: false)
        try retry.send("STOR \(secondInterruptedName)")
        try retry.expect("150")
        try second.send("unfinished JPEG")
        try retry.send("ABOR")
        try retry.expect("226")
        waitFor(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", rawName, secondInterruptedName), on: interrupted)

        try retry.store(raw, name: rawName, extendedPassive: true)
        waitFor(NSPredicate(format: "NOT (label CONTAINS %@) AND label CONTAINS %@", rawName, secondInterruptedName), on: interrupted)
        try retry.store(jpeg, name: secondInterruptedName, extendedPassive: false)
        try retry.send("QUIT")
        try retry.expect("221")
        XCTAssertTrue(interrupted.waitForNonExistence(timeout: 8))

        let retainedJPEG = receipt(jpegName, in: app)
        reveal(retainedJPEG, in: app)
        XCTAssertEqual(receipts(jpegName, in: app).count, 1)
        retainedJPEG.tap()
        let receivedRAW = receipt(rawName, in: app)
        reveal(receivedRAW, in: app)
        receivedRAW.tap()
        let importSelected = app.buttons["camera.import-selected"]
        XCTAssertEqual(importSelected.label, "Import selected (2)")
        importSelected.tap()
        let summary = app.staticTexts["camera.imported-count"]
        reveal(summary, in: app)
        XCTAssertEqual(summary.label, "2 added to Recent Projects")
        XCTAssertTrue(receipt(laterJPEG, in: app).exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Camera import"].waitForNonExistence(timeout: 8))
    }

    func testCameraBatchStopsAndRetriesOnlyUnfinishedPhotos() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["CAMERA_IMPORT_UI"] == "1", let rawPath = environment["CAMERA_IMPORT_ARW_PATH"] else {
            throw XCTSkip("Stage the pinned Sony ARW and run on a dedicated simulator.")
        }
        let raw = URL(filePath: rawPath)
        // Include a cold-decoded RAW so the mid-batch Stop button is exercisable by UI automation.
        let canon = raw.deletingLastPathComponent().appending(path: "cr3-canon-r6m2-craw.cr3")
        try XCTSkipUnless(FileManager.default.isReadableFile(atPath: canon.path), "Stage the Canon CR3 beside the Sony ARW.")
        let jpeg = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "rainy-street", withExtension: "jpg"))
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let damaged = folder.appending(path: "damaged.ARW")
        try Data("invalid camera RAW".utf8).write(to: damaged)

        let prefix = "camera-batch-\(UUID().uuidString.lowercased().prefix(8))"
        let jpegName = "\(prefix).JPG"
        let rawNames = ["\(prefix)-sony.ARW"] + (1...7).map { "\(prefix)-\($0).CR3" }
        let damagedName = "\(prefix)-damaged.ARW"
        let total = 2 + rawNames.count
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ios.language", "en",
                               "-camera-import-test-loopback"]
        app.launch()
        openCameraImport(in: app)
        let start = app.buttons["camera.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 8))
        start.tap()
        let sender = try connect(in: app)
        try sender.signIn(username: connectionValue("user", in: app), password: connectionValue("password", in: app))
        try sender.store(jpeg, name: jpegName, extendedPassive: false)
        for name in rawNames {
            try sender.store(name.hasSuffix(".ARW") ? raw : canon, name: name, extendedPassive: true)
        }
        try sender.store(damaged, name: damagedName, extendedPassive: true)
        try sender.send("QUIT")
        try sender.expect("221")
        app.buttons["Stop receiving"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 8))

        let importSelected = app.buttons["camera.import-selected"]
        let selectAll = app.buttons["camera.select-all"]
        reveal(selectAll, in: app)
        XCTAssertEqual(selectAll.label, "Select all")
        selectAll.tap()
        XCTAssertEqual(selectAll.label, "Clear selection")
        selectAll.tap()
        XCTAssertFalse(importSelected.exists)
        selectAll.tap()
        XCTAssertEqual(importSelected.label, "Import selected (\(total))")
        importSelected.tap()
        let stopImport = app.buttons["camera.stop-import"]
        XCTAssertTrue(stopImport.waitForExistence(timeout: 8))
        let progress = app.descendants(matching: .any)["camera.import-progress"].firstMatch
        waitFor(NSPredicate(format: "value MATCHES %@", "[1-9][0-9]* of \(total)"), on: progress)
        stopImport.tap()
        XCTAssertTrue(importSelected.waitForExistence(timeout: 12))
        XCTAssertFalse(receipt(jpegName, in: app).exists)
        let countText = importSelected.label.split(whereSeparator: { !$0.isNumber }).last
        let remaining = try XCTUnwrap(countText.flatMap { Int($0) })
        XCTAssertLessThan(remaining, total)
        XCTAssertGreaterThan(remaining, 1)

        importSelected.tap()
        waitFor(NSPredicate(format: "label == %@", "Import selected (1)"), on: importSelected, timeout: 45)
        let failed = receipt(damagedName, in: app)
        reveal(failed, in: app)
        XCTAssertEqual(failed.value as? String, "Import failed")
        XCTAssertFalse(receipt(rawNames[0], in: app).exists)
        let summary = app.staticTexts["camera.imported-count"]
        reveal(summary, in: app)
        XCTAssertEqual(summary.label, "\(total - 1) added to Recent Projects")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Camera import"].waitForNonExistence(timeout: 8))
        print("CAMERA BATCH \(prefix) valid originals=\(total - 1)")
    }

    func testRememberCameraPasswordReconnectsAfterRelaunchAndCanBeCleared() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAMERA_IMPORT_UI"] == "1",
                          "Run the camera workflow on a dedicated simulator.")
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-ios.language", "en",
                               "-camera-import-test-loopback"]
        app.launch()
        openCameraImport(in: app)
        let remember = app.switches["camera.reuse-password"].firstMatch
        XCTAssertTrue(remember.waitForExistence(timeout: 5))
        let disabled = NSPredicate(format: "value == %@", "0")
        let enabled = NSPredicate(format: "value == %@", "1")
        if enabled.evaluate(with: remember) {
            changePasswordReuse(remember, expecting: disabled)
        }
        changePasswordReuse(remember, expecting: enabled)

        let start = app.buttons["camera.start"]
        start.tap()
        let firstPassword = try connectionValue("password", in: app)
        let firstClient = try connect(in: app)
        let user = try connectionValue("user", in: app)
        try firstClient.signIn(username: user, password: firstPassword)
        try firstClient.send("QUIT")
        try firstClient.expect("221")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Camera import"].waitForNonExistence(timeout: 8))
        app.terminate()
        app.launch()

        openCameraImport(in: app)
        waitFor(enabled, on: remember)
        start.tap()
        let savedPassword = try connectionValue("password", in: app)
        XCTAssertTrue(firstPassword == savedPassword, "The camera profile should reconnect unchanged.")
        let savedClient = try connect(in: app)
        try savedClient.signIn(username: user, password: firstPassword)
        try savedClient.send("QUIT")
        try savedClient.expect("221")
        let stop = app.buttons["Stop receiving"]
        reveal(stop, in: app)
        stop.tap()
        XCTAssertTrue(remember.waitForExistence(timeout: 8))
        changePasswordReuse(remember, expecting: disabled)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Camera import"].waitForNonExistence(timeout: 8))
        app.terminate()
        app.launch()

        openCameraImport(in: app)
        waitFor(disabled, on: remember)
        start.tap()
        let nextPassword = try connectionValue("password", in: app)
        XCTAssertFalse(firstPassword == nextPassword, "Clearing the saved setup must invalidate its password.")
        let nextClient = try connect(in: app)
        try nextClient.send("USER \(user)")
        try nextClient.expect("331")
        try nextClient.send("PASS \(firstPassword)")
        try nextClient.expect("530")
        let rejected = app.staticTexts["camera.sign-in-rejected"]
        XCTAssertTrue(rejected.waitForExistence(timeout: 5))
        try nextClient.signIn(username: user, password: nextPassword)
        XCTAssertTrue(rejected.waitForNonExistence(timeout: 5))
        try nextClient.send("QUIT")
        try nextClient.expect("221")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Camera import"].waitForNonExistence(timeout: 8))
    }

    private func openCameraImport(in app: XCUIApplication, label: String = "From camera") {
        let more = app.buttons["library.more-import"]
        waitFor(NSPredicate(format: "exists == YES AND enabled == YES"), on: more, timeout: 12)
        more.tap()
        let camera = app.buttons[label]
        XCTAssertTrue(camera.waitForExistence(timeout: 5))
        camera.tap()
    }

    private func waitFor(_ predicate: NSPredicate, on element: XCUIElement, timeout: TimeInterval = 6) {
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed)
    }

    private func changePasswordReuse(_ control: XCUIElement, expecting state: NSPredicate) {
        waitFor(NSPredicate(format: "enabled == YES"), on: control)
        // SwiftUI can expose the label and the trailing switch as a single full-width control.
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        let expectation = XCTNSPredicateExpectation(predicate: state, object: control)
        let result = XCTWaiter.wait(for: [expectation], timeout: 6)
        if result != .completed {
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "Camera password switch"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        XCTAssertEqual(result, .completed)
    }

    private func connect(in app: XCUIApplication) throws -> FTPTestClient {
        let host = try connectionValue("host", in: app)
        let port = try XCTUnwrap(UInt16(connectionValue("port", in: app)))
        let client = try FTPTestClient(host: host, port: port)
        try client.expect("220")
        return client
    }

    private func connectionValue(_ name: String, in app: XCUIApplication) throws -> String {
        let field = app.descendants(matching: .any)["camera.connection.\(name)"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        return try XCTUnwrap(field.value as? String)
    }

    private func receipt(_ name: String, in app: XCUIApplication) -> XCUIElement {
        receipts(name, in: app).firstMatch
    }

    private func receipts(_ name: String, in app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(identifier: "camera.receipt").matching(NSPredicate(format: "label == %@", name))
    }

    private func preview(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: "camera.preview").matching(NSPredicate(format: "label == %@", "Preview \(name)")).firstMatch
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 {
            if element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }
}
