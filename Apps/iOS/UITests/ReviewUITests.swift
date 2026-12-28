import XCTest

@MainActor final class ReviewUITests: XCTestCase {
    func testQuickAlbumPersistsAndRemovesOnlyMembership() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-ios.language", "zh-CN"]
        app.launch()
        app.openTestJPEG()
        XCTAssertTrue(app.buttons["editor.back"].waitForExistence(timeout: 15))
        app.buttons["editor.back"].tap()
        let toggle = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'quick.toggle.'")).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 12))
        let id = toggle.identifier
        let bookmark = app.buttons[id]
        if bookmark.value as? String == "1" { bookmark.tap() }
        bookmark.tap()
        XCTAssertEqual(bookmark.value as? String, "1")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["quick.filter"].waitForExistence(timeout: 10))
        app.buttons["quick.filter"].tap()
        XCTAssertTrue(bookmark.waitForExistence(timeout: 5))
        bookmark.tap()
        XCTAssertTrue(bookmark.waitForNonExistence(timeout: 5))
        app.buttons["quick.filter"].tap()
        XCTAssertTrue(bookmark.waitForExistence(timeout: 5))
        XCTAssertEqual(bookmark.value as? String, "0")
    }

    func testLockAndSaveShortlist() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-ios.language", "zh-CN"]
        app.launch()
        app.openTestJPEG()
        XCTAssertTrue(app.buttons["editor.back"].waitForExistence(timeout: 15))
        app.buttons["editor.back"].tap()
        let review = app.buttons["library.review"]
        XCTAssertTrue(review.waitForExistence(timeout: 10))
        review.tap()
        let photo = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'review.photo.'")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 30))
        photo.tap()
        let collect = app.buttons["review.collect"]
        XCTAssertTrue(collect.waitForExistence(timeout: 6))
        let initial = collect.label
        collect.tap()
        XCTAssertNotEqual(collect.label, initial)
        collect.tap()
        XCTAssertEqual(collect.label, initial)
        let lock = app.buttons["锁定"]
        XCTAssertTrue(lock.waitForExistence(timeout: 6))
        lock.tap()
        app.buttons["review.done"].tap()
        let locked = app.buttons.matching(NSPredicate(format: "label CONTAINS '已锁定'")).firstMatch
        XCTAssertTrue(locked.waitForExistence(timeout: 6))
        app.buttons["review.continue"].tap()
        let shortlist = app.segmentedControls["library.shortlist"]
        XCTAssertTrue(shortlist.waitForExistence(timeout: 8))
        XCTAssertTrue(shortlist.buttons.element(boundBy: 1).isSelected)
        app.terminate()
        app.launch()
        XCTAssertTrue(shortlist.waitForExistence(timeout: 10))
        shortlist.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(shortlist.buttons.element(boundBy: 1).isSelected)
    }
}
