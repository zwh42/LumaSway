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
    let merged = try #require(analysis.shortlistCatalog(for: photos))
    #expect(Set(merged.items.map(\.id)) == Set(photos.map(\.id)))
    #expect(merged.groups.count == 2)
    let report = try RustSession.reviewShoot(merged, options: ShootReviewOptions(limit: 1))
    #expect(report.selectedIds.count == 1)
    #expect(report.links.contains { $0.crossGroup })
    #expect(analysis.shortlistCatalog(for: [photos[0]])?.items.count == 1)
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

@Test @MainActor func explicitPairDoesNotMergeIndependentNamesakesInTheSameFolder() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    let jpeg = try reviewJPEG()
    let aRaw = root.appendingPathComponent("01.ARW")
    let aPreview = root.appendingPathComponent("01.JPG")
    let bRaw = root.appendingPathComponent("02.ARW")
    let bRaster = root.appendingPathComponent("02.JPG")
    let peer = root.appendingPathComponent("03.JPG")
    for url in [aRaw, bRaw] { try Data("RAW without an embedded preview".utf8).write(to: url) }
    for url in [aPreview, bRaster, peer] { try jpeg.write(to: url) }

    let paired = try RustSession.ingestScan(
        sourceDir: root, options: ScanOptions(recursive: false), selectedFiles: [aRaw, aPreview, peer]
    )
    let singles = try RustSession.ingestScan(
        sourceDir: root, options: ScanOptions(recursive: false, pairRawJpeg: false), selectedFiles: [bRaw, bRaster]
    )
    let expected = paired.items + singles.items
    let imports = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json"))
    try await imports.importFavorites(items: expected, decisions: [:], sourceDir: nil, groups: [])
    let photos = await PhotoLibraryIndex.load(imports: imports.entries, recent: [], projectsRoot: root)
    try #require(photos.count == 4)
    let analysis = LibraryReviewAnalysis()
    await analysis.analyze(photos, startingAt: bRaw.path)
    for photo in photos {
        let result = try #require(analysis.result(for: photo))
        let reference = try #require(expected.first { $0.primaryPath == photo.primaryURL.path })
        #expect(result.item.previewURL == photo.previewURL)
        #expect(result.item.companionPath == reference.companionPath)
        #expect(result.item.metadata == reference.metadata)
        #expect(result.item.fingerprint == reference.fingerprint)
        if photo.primaryURL == aRaw {
            #expect(Set(result.groupPhotos.map(\.id)) == [aRaw.path, peer.path])
            // A different filter or a missing companion can show the same primary by itself.
            let standalone = LibraryPhoto(
                id: photo.id, primaryURL: aRaw, previewURL: aRaw, displayName: "01.ARW", isRaw: true,
                isRawJpegPair: false, imported: nil, projectURL: nil, isEdited: false, isAvailable: true,
                folderURL: root
            )
            #expect(analysis.result(for: standalone) == nil)
        }
    }
}

@Test @MainActor func modelFreeReviewAndCrossGroupCopies() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    var repo = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { repo.deleteLastPathComponent() }
    let png = try Data(contentsOf: repo.appendingPathComponent("docs/guides/assets/grading-source.png"))
    try png.write(to: root.appendingPathComponent("01.png"))
    try reviewJPEG().write(to: root.appendingPathComponent("02.jpg"))
    try png.write(to: root.appendingPathComponent("03.png"))
    var catalog = try RustSession.ingestScan(sourceDir: root, options: ScanOptions(findDuplicates: true))
    let batch = BatchImportViewModel()
    #expect(!batch.enableVisionRefinement)
    batch.catalog = catalog
    #expect(catalog.groups.count == 3)
    #expect(batch.duplicateSimilarItemIds == [catalog.items[0].id, catalog.items[2].id])
    #expect(catalog.duplicateCheck?.sets.first?.map(\.itemId) == ["photo-00001", "photo-00003"])
    let options = ShootReviewOptions(limit: 2)
    let report = try RustSession.reviewShoot(catalog, options: options)
    #expect(report.selectedIds == ["photo-00001", "photo-00002"])
    #expect(report.links.first?.crossGroup == true)
    #expect(report.links.first?.alignment?.agreementPct == 100)
    #expect(report.frames.first?.alternativeId == "photo-00003")
    let search = try RustSession.reviewShoot(catalog, options: ShootReviewOptions(limit: 2, referenceId: "photo-00001", colorWeight: 25))
    #expect(search.referenceHits?.first?.itemId == "photo-00003")
    #expect(search.referenceHits?.first?.scorePct == 100)
    #expect(search.selectedIds == report.selectedIds)
    batch.showShortlist(report.selectedIds, options: options)
    #expect(batch.visibleItems.map(\.id) == report.selectedIds)
    #expect(batch.decisions.isEmpty)
    batch.resetAllFilters()
    #expect(batch.visibleItems.count == 3)
    let fast = try RustSession.ingestScan(sourceDir: root, options: ScanOptions(metadataOnly: true))
    var progressive = fast
    progressive.items = try RustSession.ingestAnalyzeItems(items: fast.items)
    let background = try RustSession.reviewShoot(progressive, options: options)
    #expect(background.selectedIds == report.selectedIds)
    #expect(background.links.first?.alignment?.agreementPct == 100)
    catalog.items[0].triage.analysisSource = "rust-core+apple-vision"
    let clean = try RustSession.ingestRegroup(catalog: catalog, grouping: catalog.grouping,
                                               preserveGroups: true, modelFree: true)
    #expect(clean.items[0].triage.analysisSource == "unknown-rescan-required")
    #expect(!clean.items[0].fingerprint.hasVisualFeatures)
    #expect(clean.duplicateCheck == catalog.duplicateCheck)
    #expect(clean.groups.map(\.itemIds) == catalog.groups.map(\.itemIds))
    batch.enableVisionRefinement = true
    batch.catalog = catalog
    batch.smartFilter = .people
    batch.triageFilter = .possibleClosedEyes
    batch.enableVisionRefinement = false
    #expect(batch.smartFilter == .all)
    #expect(batch.triageFilter == .all)
    #expect(batch.catalog == clean)
    #expect(batch.passedTriageCount <= 2)
    batch.catalog = nil
}

@Test @MainActor func inferredBracketsShowEvidenceWithoutClaimingARecommendedShot() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let jpeg = try reviewJPEG()
    for i in 0..<3 { try jpeg.write(to: root.appendingPathComponent("\(i).jpg")) }
    var catalog = try RustSession.ingestScan(sourceDir: root, options: ScanOptions(recursive: false))
    let imports = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("imports.json"))
    try await imports.importFavorites(items: catalog.items, decisions: [:], sourceDir: nil, groups: [])
    let photos = await PhotoLibraryIndex.load(imports: imports.entries, recent: [], projectsRoot: root)
    let index = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) })
    let key = try #require(photos.first?.id)
    // Model the contract explicitly, including the case where only preview similarity triggered grouping.
    let encoder = JSONEncoder(), decoder = JSONDecoder()
    let group = try #require(catalog.groups.first { $0.itemIds.count == 3 })
    var raw = try #require(JSONSerialization.jsonObject(with: encoder.encode(group)) as? [String: Any])
    raw["kind"] = "bracket"
    raw["labelZh"] = "包围曝光 · 3 张"
    raw["reasonZh"] = "构图一致 (94%) · 亮度跨度 28%"
    catalog.groups = [try decoder.decode(PhotoGroup.self, from: JSONSerialization.data(withJSONObject: raw))]
    func review() throws -> LibraryReviewResult {
        try #require(LibraryReviewResult.results(catalog, photos: index, measured: true)[key])
    }
    let inferred = try review()
    #expect(inferred.groupKind == .bracket && !inferred.hasBracketRecord)
    #expect(inferred.groupTitle(.zhCN) == "亮度差异")
    #expect(inferred.guidance(.zhCN)?.contains("亮度跨度 28%") == true)
    #expect(inferred.guidance(.en)?.contains("No camera") == true)
    #expect(inferred.recommendedID == nil && !inferred.isRecommended)
    #expect(catalog.groups[0].reviewLabel(.en, members: catalog.items) == "Luma variation · 3")
    for (field, code) in [("exposureMode", 2 as Any), ("releaseMode", "exposure-bracketing" as Any)] {
        var tags = try #require(JSONSerialization.jsonObject(with: encoder.encode(inferred.item.metadata)) as? [String: Any])
        tags[field] = code
        catalog.items[0].metadata = try decoder.decode(IngestPhotoMetadata.self, from: JSONSerialization.data(withJSONObject: tags))
        let documented = try review()
        #expect(documented.groupTitle(.zhCN) == "包围曝光")
        #expect(documented.guidance(.zhCN)?.contains("相机记录") == true)
        #expect(documented.recommendedID == nil)
    }
}
