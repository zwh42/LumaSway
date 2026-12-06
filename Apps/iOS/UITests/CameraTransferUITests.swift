import XCTest

@MainActor final class CameraTransferUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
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
        let more = app.buttons["library.more-import"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == YES AND enabled == YES"),
                                                object: more)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 12), .completed)
        more.tap()
        let camera = app.buttons["From camera"]
        XCTAssertTrue(camera.waitForExistence(timeout: 5))
        camera.tap()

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
        try ftp.store(jpeg, name: jpegName, extendedPassive: false)
        if let raw { try ftp.store(raw, name: rawName, extendedPassive: true) }
        try ftp.store(jpeg, name: ignoredName, extendedPassive: false)
        try ftp.send("QUIT")
        try ftp.expect("221")

        let ignored = receipt(ignoredName, in: app)
        reveal(ignored, in: app)
        let importButton = app.buttons["camera.import-selected"]
        XCTAssertFalse(importButton.exists)

        let selectedJPEG = receipt(jpegName, in: app)
        reveal(selectedJPEG, in: app)
        selectedJPEG.tap()
        var count = 1
        if raw != nil {
            let selectedRAW = receipt(rawName, in: app)
            reveal(selectedRAW, in: app)
            selectedRAW.tap()
            count += 1
        }
        XCTAssertEqual(importButton.label, "Import selected (\(count))")
        importButton.tap()
        let summary = app.staticTexts["camera.imported-count"]
        reveal(summary, in: app)
        XCTAssertEqual(summary.label, "\(count) added to Recent Projects")
        XCTAssertTrue(ignored.exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Camera import"].waitForNonExistence(timeout: 8))

        // Relaunch to confirm the editor opens the persisted project, including the correct source type.
        app.terminate()
        app.launch()
        let latest = app.buttons["library.latest"]
        XCTAssertTrue(latest.waitForExistence(timeout: 12))
        let source = raw == nil ? "JPEG" : "RAW"
        let name = raw == nil ? "\(prefix)-jpeg" : "\(prefix)-raw"
        XCTAssertTrue(latest.label.contains(name))
        XCTAssertFalse(app.staticTexts["\(prefix)-skip"].exists)
        latest.tap()
        let sourceType = app.staticTexts["editor.source"]
        XCTAssertTrue(sourceType.waitForExistence(timeout: 12))
        XCTAssertEqual(sourceType.label, source)
        print("CAMERA UI persisted \(prefix) \(count) selected files")
    }

    private func connectionValue(_ name: String, in app: XCUIApplication) throws -> String {
        let field = app.descendants(matching: .any)["camera.connection.\(name)"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        return try XCTUnwrap(field.value as? String)
    }

    private func receipt(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: "camera.receipt").matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 {
            if element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }
}
