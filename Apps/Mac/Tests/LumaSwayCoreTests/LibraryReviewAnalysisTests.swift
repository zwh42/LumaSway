import Foundation
@testable import LumaSwayCore
import Testing

private func reviewJPEG() throws -> Data {
    var repo = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { repo.deleteLastPathComponent() }
    return try Data(contentsOf: repo.appendingPathComponent("docs/planning/ios-prototype/rainy-street.jpg"))
}

@Test @MainActor func replacingAFileInvalidatesReviewAndConfirmationThumbnails() async throws {
    let fm = FileManager.default
    let file = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg").standardizedFileURL
    defer { try? fm.removeItem(at: file) }
    try reviewJPEG().write(to: file)
    let original = try LibraryDeletion.File(file.path)
    let cache = IngestThumbnailCache.shared
    let image = await cache.loadImage(url: file, maxEdge: 160, sourceVersion: original.cacheVersion)
    try #require(image != nil)
    try Data("new file".utf8).write(to: file, options: .atomic)
    let replacement = try LibraryDeletion.File(file.path)
    #expect(replacement.cacheVersion != original.cacheVersion)
    #expect(cache.cachedImage(for: file, maxEdge: 160, sourceVersion: replacement.cacheVersion) == nil)
    #expect(await cache.loadImage(url: file, maxEdge: 160, sourceVersion: replacement.cacheVersion) == nil)
}

@Test @MainActor func libraryReviewMatchesRustWithinEachImportedFolder() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    let a = root.appendingPathComponent("A", isDirectory: true)
    let b = root.appendingPathComponent("B", isDirectory: true)
    for folder in [a, b] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
    let jpeg = try reviewJPEG()
    let raw = a.appendingPathComponent("01.ARW")
    let companion = a.appendingPathComponent("01.JPG")
    let second = a.appendingPathComponent("02.JPG")
    let other = b.appendingPathComponent("02.JPG")
    try Data("RAW stub".utf8).write(to: raw)
    for file in [companion, second, a.appendingPathComponent("03.JPG"), other] {
        try jpeg.write(to: file)
    }

    // The third JPEG in A is not imported. Folder B reuses a filename and scan-local ID.
    let options = ScanOptions(recursive: false)
    let reference = try RustSession.ingestScan(sourceDir: a, options: options, selectedFiles: [raw, companion, second])
    let separate = try RustSession.ingestScan(sourceDir: b, options: options, selectedFiles: [other])
    let group = try #require(reference.groups.first { $0.itemIds.count == 2 })
    let winner = try #require(reference.items.first { $0.id == group.recommendedCoverId })
    let imports = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json"))
    try await imports.importFavorites(items: reference.items + separate.items, decisions: [:], sourceDir: nil, groups: [])
    let photos = await PhotoLibraryIndex.load(imports: imports.entries, recent: [], projectsRoot: root)
    try #require(photos.count == 3)
    let analysis = LibraryReviewAnalysis()
    await analysis.analyze(photos, startingAt: second.path)
    #expect(!analysis.running)
    for photo in photos {
        let result = try #require(analysis.result(for: photo))
        #expect(result.item.primaryPath == photo.id)
        if photo.id == other.path {
            #expect(result.groupCount == 1)
            #expect(result.recommendedID == nil)
            #expect(!result.isRecommended)
            continue
        }
        let expected = try #require(reference.items.first { $0.primaryPath == photo.id })
        #expect(result.item.fingerprint == expected.fingerprint)
        #expect(result.item.triage == expected.triage)
        #expect(result.groupCount == 2)
        #expect(result.groupPhotos.map(\.id) == reference.items.map(\.primaryPath))
        #expect(result.groupKind == group.kind)
        #expect(result.recommendedID == winner.primaryPath)
        #expect(result.isRecommended == (winner.primaryPath == photo.id))
        #expect(result.guidance(.zhCN)?.isEmpty == false)
        #expect(result.guidance(.en)?.isEmpty == false)
        var detection = QualityTriage(focusRoiSharpness: 1, subjectBoxNorm: [0, 0, 1, 1],
                                      eyePointNorm: [0.4, 0.25])
        detection.eyeDetail = EyeDetail(sharpness: 83, openness: nil)
        let display = result.displayingFocus(detection)
        #expect(display.item.triage.eyePointNorm == detection.eyePointNorm)
        #expect(display.item.triage.eyeDetail?.sharpness == 83)
        #expect(display.item.triage.subjectBoxNorm == nil)
        #expect(display.item.triage.focusRoiSharpness == expected.triage.focusRoiSharpness)
        #expect(display.recommendedID == result.recommendedID)
        #expect(analysis.result(for: photo)?.item == result.item)
        if photo.id == raw.path {
            #expect(result.item.isRawJpegPair)
            #expect(result.item.fingerprint.fingerprintSource == "companion-jpeg")
        }
    }
    #expect(imports.pickedPaths.isEmpty)
    // Narrowing the review must not retain another folder's result or a hidden peer.
    let subset = photos.filter { $0.id == second.path }
    await analysis.analyze(subset, startingAt: second.path)
    for photo in photos {
        if photo.id == second.path {
            #expect(analysis.result(for: photo)?.groupCount == 1)
            #expect(analysis.result(for: photo)?.recommendedID == nil)
        } else {
            #expect(analysis.result(for: photo) == nil)
        }
    }
    analysis.reset()
    for photo in photos { #expect(analysis.result(for: photo) == nil) }
}

@Test @MainActor func missingMeasurementsAndUnimportedCompanionsCannotRecommendAFrame() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    let jpeg = try reviewJPEG()
    let files = ["01.ARW", "02.ARW", "03.ARW"].map { root.appendingPathComponent($0) }
    for file in files {
        try Data("RAW stub without a preview".utf8).write(to: file)
        try jpeg.write(to: file.deletingPathExtension().appendingPathExtension("JPG"))
    }
    let catalog = try RustSession.ingestScan(
        sourceDir: root, options: ScanOptions(recursive: false, metadataOnly: true), selectedFiles: files
    )
    let imports = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json"))
    try await imports.importFavorites(items: catalog.items, decisions: [:], sourceDir: nil, groups: [])
    try fm.removeItem(at: files[2])
    let photos = await PhotoLibraryIndex.load(imports: imports.entries, recent: [], projectsRoot: root)
    try #require(photos.count == 3)
    let analysis = LibraryReviewAnalysis()
    await analysis.analyze(photos, startingAt: nil)
    for photo in photos {
        let result = analysis.result(for: photo)
        #expect(result?.item.fingerprint.hasVisualFeatures != true)
        #expect(result?.recommendedID == nil)
        #expect(result?.isRecommended != true)
    }
}
