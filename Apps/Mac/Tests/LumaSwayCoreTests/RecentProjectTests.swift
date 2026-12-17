import Foundation
@testable import LumaSwayCore
import Testing

@Test @MainActor func recentProjectsPersistByProjectAndForgetWithoutDeletingFiles() throws {
    let suite = "LumaSway.Tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = RecentProjectStore(defaults: defaults)
    let projects = (0..<8).map { root.appendingPathComponent("\($0).photoproj", isDirectory: true) }
    for project in projects {
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        // Two projects can have the same original name.
        store.record(url: project, photoName: "街角.heic")
    }
    store.record(url: projects[3], photoName: "新版.heic")
    #expect(store.items.map(\.url.lastPathComponent) == [3, 7, 6, 5, 4, 2].map { "\($0).photoproj" })
    #expect(store.items.first?.photoName == "新版.heic")
    let restored = RecentProjectStore(defaults: defaults)
    #expect(restored.items == store.items)
    restored.remove(try #require(restored.items.first))
    #expect(RecentProjectStore(defaults: defaults).items == Array(store.items.dropFirst()))
    restored.clear()
    #expect(RecentProjectStore(defaults: defaults).items.isEmpty)
    #expect(projects.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
}

private var orientationHEIC: URL {
    var repo = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { repo.deleteLastPathComponent() }
    return repo.appendingPathComponent("fixtures/ios/orientation.heic")
}

@Test func portableHEICReopensWithItsOriginalDecoderAndHistory() throws {
    let input = orientationHEIC
    let project = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).photoproj")
    defer { try? FileManager.default.removeItem(at: project) }
    let session = try #require(try MacAppleImageDecoder.createSessionIfNeeded(inputURL: input, projectDir: project))
    let original = try session.inspect(includeStats: false).project
    #expect(original.portable && original.decoder == "apple-imageio")
    #expect(original.width == 64 && original.height == 48)
    let plan = EditPlanPayload(
        schemaVersion: 1, assetId: original.assetId, baseRevision: 0, requestId: "heic-reopen",
        summary: "Exposure", intentUnderstanding: nil,
        operations: [EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.5))]
    )
    _ = try session.applyPlan(plan, strength: 1)
    let before = try session.inspect(includeStats: false)
    let reopened = try MacAppleImageDecoder.openSession(projectDir: project)
    let after = try reopened.inspect(includeStats: false)
    #expect(after.project == before.project && after.history == before.history)
    #expect(after.project.currentRevision == 1 && after.project.recipe.lightExposure == 0.5)
    #expect(try Data(contentsOf: project.appendingPathComponent(original.originalPath)) == Data(contentsOf: input))
    #expect(try reopened.undo().recipe.lightExposure == 0)
}

@Test func portableProjectCannotRedirectImageIOOutsideItsAssets() throws {
    let manager = FileManager.default
    let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let project = root.appendingPathComponent("test.photoproj")
    let assets = project.appendingPathComponent("assets/original")
    try manager.createDirectory(at: assets, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: root) }
    let external = root.appendingPathComponent("outside.heic")
    try manager.copyItem(at: orientationHEIC, to: external)
    try manager.createSymbolicLink(at: assets.appendingPathComponent("link.heic"), withDestinationURL: external)
    for path in ["../outside.heic", external.path, "assets/original/link.heic"] {
        let manifest: [String: Any] = [
            "decoder": "apple-imageio", "originalPath": path, "portable": true, "width": 64, "height": 48
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: project.appendingPathComponent("manifest.json"))
        #expect(throws: CocoaError(.fileReadCorruptFile)) {
            try MacAppleImageDecoder.openSession(projectDir: project)
        }
    }
}

@Test func misleadingRawExtensionCannotClaimSensorData() throws {
    var repo = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { repo.deleteLastPathComponent() }
    let path = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).arw")
    try FileManager.default.copyItem(at: repo.appending(path: "docs/planning/ios-prototype/rainy-street.jpg"), to: path)
    defer { try? FileManager.default.removeItem(at: path) }
    #expect(ApplePhotoSource.decodeRaw(path) == nil)
}
