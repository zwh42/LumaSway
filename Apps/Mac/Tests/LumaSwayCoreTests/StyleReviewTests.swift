import Foundation
import Testing
@testable import LumaSwayCore

@Test @MainActor func styleReviewUsesSavedVersionAndRespectsStrength() async throws {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { root.deleteLastPathComponent() }
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let photo = root.appending(path: "docs/planning/ios-prototype/rainy-street.jpg")
    let session = try RustSession.create(inputURL: photo, projectDir: folder.appending(path: "sample.photoproj"))
    let ids = ["fuji-classic-chrome", "atlas-night-ferry"]
    let request = StyleRequest(presets: ids, preference: .init(order: ids.reversed(), reason: "暖光"))
    let original = try session.inspect().project.recipe
    let review = try session.styleReview(request)
    #expect(review.fits.count == 100)
    #expect(review.candidates.map(\.id) == ids)
    #expect(review.preference?.reason == "暖光")
    #expect(review.before.detail.inside == nil)
    let choice = try #require(review.candidates.last)
    let expected = try session.previewPlan(choice.plan, strength: choice.strength)
    print("Style parity", choice.strength, choice.after.median, choice.after.chroma)
    #expect(try review.matches(session.inspect().project))
    let result = try session.applyPlan(choice.plan, strength: choice.strength, dryRun: false)
    #expect(result.recipe == expected.recipe)
    #expect(try !review.matches(session.inspect().project))
    let undone = try session.undo()
    #expect(undone.recipe == original)
    #expect(undone.currentRevision == 2)
    #expect(!review.matches(undone))
    #expect(throws: (any Error).self) {
        try session.styleReview(.init(presets: ids, preference: .init(order: [ids[0], ids[0]], reason: "")))
    }
    let blank = try MaskBrush.blank(width: 32, height: 32)
    #expect(try RustSession.selectionQuality(blank).skip == "tooSmall")
}
