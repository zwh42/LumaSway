import Foundation
@testable import LumaSwayCore
import Testing

@MainActor
private func finish(_ importer: LibraryImport) async throws -> LibraryImport.Result {
    let deadline = ContinuousClock.now + .seconds(30)
    while importer.isRunning && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(importer.progress == nil)
    return try #require(importer.result)
}

@Test @MainActor func directImportRespectsFileSelectionAndKeepsFolderMetadata() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? fm.removeItem(at: root) }
    for folder in ["A", "B"] {
        try fm.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        for name in ["frame.JPG", "frame.ARW", "other.JPG", "readme.txt"] {
            // Metadata-only file stubs, never decoded.
            try Data(name.utf8).write(to: root.appendingPathComponent("\(folder)/\(name)"))
        }
    }
    let store = root.appendingPathComponent("library.json")
    let library = FavoritePhotoLibrary(storageURL: store)
    let importer = LibraryImport()
    let a = root.appendingPathComponent("A/frame.JPG")
    let b = root.appendingPathComponent("B/frame.JPG")
    let raw = root.appendingPathComponent("B/frame.ARW")
    importer.start(urls: [a, b, raw, b, root.appendingPathComponent("A/readme.txt")], library: library, language: .zhCN)
    #expect(importer.isRunning)
    let report = try await finish(importer)
    #expect(report.errors.isEmpty && report.added == 2)
    let saved = FavoritePhotoLibrary(storageURL: store)
    #expect(saved.entries.map(\.primaryURL.lastPathComponent) == ["frame.JPG", "frame.ARW"])
    #expect(saved.entries.map(\.isRawJpegPair) == [false, true])
    #expect(saved.entries.map { URL(fileURLWithPath: $0.sourceFolder).lastPathComponent } == ["A", "B"])
    #expect(saved.entries.last?.companionURL?.lastPathComponent == "frame.JPG")

    importer.start(urls: [b, root.appendingPathComponent("B")], library: library, language: .en)
    let repeated = try await finish(importer)
    #expect(repeated.errors.isEmpty && repeated.added == 1 && repeated.updated == 1)
    #expect(library.count == 3)
    #expect(try Data(contentsOf: raw) == Data("frame.ARW".utf8))

    // The JPEG selected on its own earlier now belongs to a pair.
    importer.start(urls: [root.appendingPathComponent("A")], library: library, language: .en)
    let upgraded = try await finish(importer)
    #expect(upgraded.added == 1 && upgraded.updated == 1)
    #expect(library.count == 4)
    #expect(library.entries.filter(\.isRawJpegPair).count == 2)
}

@Test @MainActor func directImportReportsMissingSourcesAndPreservesReviewRatings() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    let library = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json"))
    let importer = LibraryImport()
    importer.start(urls: [root], library: library, language: .zhCN)
    let empty = try await finish(importer)
    #expect(empty.added == 0 && empty.errors.first?.contains("请选择") == true)

    let photo = root.appendingPathComponent("selected.JPG")
    try Data("metadata-only".utf8).write(to: photo)
    let catalog = try RustSession.ingestScan(sourceDir: root, options: ScanOptions(metadataOnly: true))
    let id = try #require(catalog.items.first?.id)
    try await library.importFavorites(
        items: catalog.items, decisions: [id: CullDecision(itemId: id, flag: .picked, rating: 5, colorLabel: .red)],
        sourceDir: root.path, groups: catalog.groups
    )
    importer.start(urls: [photo, root.appendingPathComponent("missing.jpg")], library: library, language: .en)
    let report = try await finish(importer)
    #expect(report.updated == 1 && report.errors.count == 1)
    #expect(library.entries.first?.rating == 5 && library.entries.first?.colorLabel == .red)
}

@Test @MainActor func repeatImportCreatesANewBatchWithoutDuplicatingThePhoto() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    let first = root.appendingPathComponent("one.jpg")
    let second = root.appendingPathComponent("two.jpg")
    for url in [first, second] { try Data("fixture".utf8).write(to: url) }
    let store = root.appendingPathComponent("imports.json")
    let library = FavoritePhotoLibrary(storageURL: store)
    let importer = LibraryImport()
    importer.start(urls: [first, second], library: library, language: .en)
    let initial = try await finish(importer)
    #expect(initial.added == 2)
    let batch = try #require(library.entries.first?.importBatchID)
    #expect(library.entries.last?.importBatchID == batch)
    importer.start(urls: [second], library: library, language: .en)
    let repeated = try await finish(importer)
    #expect(repeated.added == 0 && repeated.updated == 1)
    let saved = FavoritePhotoLibrary(storageURL: store)
    #expect(saved.entries.count == 2 && saved.entries.first?.displayName == "two.jpg")
    #expect(saved.entries.first?.importBatchID != batch && saved.entries.last?.importBatchID == batch)
}
