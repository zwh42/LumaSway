import Foundation
@testable import LumaSwayCore
import Synchronization
import Testing

/// These are file stubs for metadata-only scans and byte copies, never decoded as images.
private func scanCard(in root: URL) throws -> IngestCatalog {
    let card = root.appendingPathComponent("Card", isDirectory: true)
    try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
    for name in ["01.ARW", "01.JPG", "02.JPG", "03.JPG"] {
        try Data(name.utf8).write(to: card.appendingPathComponent(name))
    }
    return try RustSession.ingestScan(sourceDir: card, options: ScanOptions(metadataOnly: true))
}

@Test @MainActor func importingPathsKeepsTheBatchFirstAndReportsProgressByPhoto() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let catalog = try scanCard(in: root)
    try #require(catalog.items.count == 3)
    let file = root.appendingPathComponent("favorite-library.json")
    let library = FavoritePhotoLibrary(storageURL: file)
    let ticks = Mutex<[(Int, Int)]>([])
    let initial = try await library.importFavorites(
        items: catalog.items, decisions: [:], sourceDir: catalog.sourceDir, groups: catalog.groups
    ) { done, total in
        ticks.withLock { $0.append((done, total)) }
    }
    let progress = ticks.withLock { $0 }
    #expect(progress.map { $0.0 } == [0, 1, 2, 3])
    #expect(progress.allSatisfy { $0.1 == 3 })
    #expect(initial.added == 3 && initial.updated == 0)
    #expect(library.entries.map(\.primaryPath) == catalog.items.map(\.primaryPath))

    let last = catalog.items[2]
    let repeated = try await library.importFavorites(
        items: [last, catalog.items[0], last],
        decisions: [last.id: CullDecision(itemId: last.id, flag: .picked, rating: 4, colorLabel: .blue)],
        sourceDir: catalog.sourceDir, groups: catalog.groups
    )
    #expect(repeated.added == 0 && repeated.updated == 2)
    #expect(library.entries.map(\.primaryPath) == [last, catalog.items[0], catalog.items[1]].map(\.primaryPath))
    #expect(library.entries.first?.rating == 4)
    #expect(library.entries.first?.colorLabel == .blue)
    #expect(library.pickedPaths.isEmpty)
    #expect(FavoritePhotoLibrary(storageURL: file).entries == library.entries)
}

@Test @MainActor func picksAreIndependentOfImportBatchesAndReviewDecisions() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let catalog = try scanCard(in: root)
    let file = root.appendingPathComponent("library.json")
    let library = FavoritePhotoLibrary(storageURL: file)
    let item = try #require(catalog.items.first)
    let decision = CullDecision(itemId: item.id, flag: .picked, rating: 4, colorLabel: .blue)
    try await library.importFavorites(
        items: catalog.items, decisions: [item.id: decision], sourceDir: catalog.sourceDir, groups: catalog.groups
    )
    let oldLibrary = FavoritePhotoLibrary(storageURL: file)
    #expect(oldLibrary.pickedPaths.isEmpty)
    let entries = oldLibrary.entries
    let entry = try #require(entries.first)
    let snapshot = try Data(contentsOf: file)
    let original = try Data(contentsOf: entry.primaryURL)
    try oldLibrary.togglePick(for: entry)
    #expect(oldLibrary.entries == entries)
    #expect(try Data(contentsOf: file) == snapshot)
    let restored = FavoritePhotoLibrary(storageURL: file)
    #expect(restored.pickedPaths == [entry.primaryPath])
    try await restored.importFavorites(items: [item], decisions: [:], sourceDir: nil, groups: []) { done, _ in
        // The initial callback runs synchronously before handing off to the import worker.
        if done == 0 {
            MainActor.assumeIsolated { () -> Void in
                #expect(throws: CocoaError(.fileLocking)) { try restored.togglePick(for: entry) }
                #expect(throws: CocoaError(.fileLocking)) { try restored.setRating(3, for: entry) }
            }
        }
    }
    let updated = try #require(restored.entries.first)
    #expect(updated.importBatchID != entry.importBatchID)
    #expect(updated.rating == 4 && updated.colorLabel == .blue)
    #expect(restored.pickedPaths == [entry.primaryPath])
    try restored.togglePick(for: updated)
    #expect(FavoritePhotoLibrary(storageURL: file).pickedPaths.isEmpty)
    #expect(restored.count == catalog.items.count)
    #expect(try Data(contentsOf: entry.primaryURL) == original)
}

@Test @MainActor func libraryRatingsOverrideOrClearImportStarsWithoutChangingPicksOrImports() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let catalog = try scanCard(in: root)
    let file = root.appendingPathComponent("library.json")
    let library = FavoritePhotoLibrary(storageURL: file)
    let item = try #require(catalog.items.first)
    let decision = CullDecision(itemId: item.id, flag: .picked, rating: 4, colorLabel: .blue)
    try await library.importFavorites(
        items: catalog.items, decisions: [item.id: decision], sourceDir: catalog.sourceDir, groups: catalog.groups
    )
    let entry = try #require(library.entries.first)
    let snapshot = try Data(contentsOf: file)
    let original = try Data(contentsOf: entry.primaryURL)
    // A pick saved before library stars were supported must still work.
    try JSONEncoder().encode([entry.primaryPath]).write(to: root.appendingPathComponent("library.picks.json"))
    let migrated = FavoritePhotoLibrary(storageURL: file)
    #expect(migrated.rating(for: entry) == 4)
    try migrated.setRating(0, for: entry)
    #expect(migrated.pickedPaths == [entry.primaryPath])
    let restored = FavoritePhotoLibrary(storageURL: file)
    #expect(restored.rating(for: entry) == 0)
    try restored.togglePick(for: entry)
    #expect(restored.rating(for: entry) == 0)
    for stars in UInt8(1)...5 {
        try restored.setRating(stars, for: entry)
        #expect(restored.rating(for: entry) == stars)
    }
    #expect(throws: CocoaError.self) { try restored.setRating(6, for: entry) }
    #expect(restored.rating(for: entry) == 5)
    #expect(restored.pickedPaths.isEmpty)
    #expect(restored.entries == library.entries)
    #expect(try Data(contentsOf: file) == snapshot)
    #expect(try Data(contentsOf: entry.primaryURL) == original)
    try await restored.importFavorites(items: [item], decisions: [:], sourceDir: nil, groups: [])
    let reopened = FavoritePhotoLibrary(storageURL: file)
    let updated = try #require(reopened.entries.first)
    #expect(reopened.rating(for: updated) == 5)
    #expect(updated.rating == 4 && updated.colorLabel == .blue)
    reopened.remove(id: updated.id)
    #expect(throws: CocoaError.self) { try reopened.setRating(2, for: updated) }
    try await reopened.importFavorites(items: [item], decisions: [:], sourceDir: nil, groups: [])
    let fresh = try #require(reopened.entries.first)
    #expect(reopened.rating(for: fresh) == 0)
}

@Test @MainActor func picksFollowPairsAndDisappearOnlyWhenImportsAreRemoved() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let catalog = try scanCard(in: root)
    let pair = try #require(catalog.items.first { $0.isRawJpegPair })
    let jpeg = try #require(pair.companionURL)
    let single = try RustSession.ingestScan(
        sourceDir: jpeg.deletingLastPathComponent(), options: ScanOptions(metadataOnly: true), selectedFiles: [jpeg]
    )
    let file = root.appendingPathComponent("library.json")
    let library = FavoritePhotoLibrary(storageURL: file)
    try await library.importFavorites(items: single.items, decisions: [:], sourceDir: nil, groups: [])
    let standalone = try #require(library.entries.first)
    try library.togglePick(for: standalone)
    try library.setRating(3, for: standalone)
    try await library.importFavorites(items: catalog.items, decisions: [:], sourceDir: nil, groups: [])
    let paired = try #require(library.entries.first { $0.isRawJpegPair })
    #expect(library.rating(for: paired) == 3)
    #expect(library.pickedPaths == [pair.primaryPath])
    #expect(FavoritePhotoLibrary(storageURL: file).pickedPaths == [pair.primaryPath])
    #expect(throws: CocoaError.self) { try library.togglePick(for: standalone) }

    let others = library.entries.filter { !$0.isRawJpegPair }
    try #require(others.count == 2)
    for entry in others { try library.togglePick(for: entry) }
    library.remove(id: others[0].id)
    library.removeMatching(paths: [others[1].primaryPath])
    try fm.removeItem(at: pair.primaryURL)
    let offline = FavoritePhotoLibrary(storageURL: file)
    #expect(offline.pickedPaths == [pair.primaryPath])
    #expect(offline.rating(for: paired) == 3)
    #expect(offline.pruneMissing() == 1)
    #expect(offline.pickedPaths.isEmpty)
    #expect(offline.rating(for: paired) == 0)
    try await offline.importFavorites(items: single.items, decisions: [:], sourceDir: nil, groups: [])
    #expect(offline.pickedPaths.isEmpty)
    try offline.togglePick(for: standalone)
    offline.clearAll()
    #expect(offline.pickedPaths.isEmpty)
    #expect(FavoritePhotoLibrary(storageURL: file).pickedPaths.isEmpty)
}

@Test @MainActor func failedPickWriteLeavesTheCurrentSelectionIntact() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let catalog = try scanCard(in: root)
    let library = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json"))
    try await library.importFavorites(items: catalog.items, decisions: [:], sourceDir: nil, groups: [])
    let entry = try #require(library.entries.first)
    try library.togglePick(for: entry)
    try library.setRating(2, for: entry)
    let picks = root.appendingPathComponent("library.picks.json")
    try fm.removeItem(at: picks)
    try fm.createDirectory(at: picks, withIntermediateDirectories: false)
    #expect(throws: (any Error).self) { try library.togglePick(for: entry) }
    #expect(throws: (any Error).self) { try library.setRating(5, for: entry) }
    #expect(library.pickedPaths == [entry.primaryPath])
    #expect(library.rating(for: entry) == 2)
}

@Test @MainActor func importedCopiesUseActualPairedDestinationsEvenWhenTheCardIsOffline() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let catalog = try scanCard(in: root)
    let dest = root.appendingPathComponent("Copies", isDirectory: true)
    try fm.createDirectory(at: dest, withIntermediateDirectories: true)
    try Data("different".utf8).write(to: dest.appendingPathComponent("01.ARW"))
    let request = BatchCopyRequest(
        destinationDir: dest.path, layout: .flat, scope: .all, skipExisting: true,
        writeXmpSidecars: false, writeCullManifest: false, catalog: catalog, decisions: []
    )
    let copies = try RustSession.ingestCopy(request: request)
    let repeats = try RustSession.ingestCopy(request: request)
    try fm.removeItem(at: root.appendingPathComponent("Card"))

    let file = root.appendingPathComponent("favorite-library.json")
    let library = FavoritePhotoLibrary(storageURL: file)
    for report in [copies, repeats] {
        let result = try await library.importFavorites(
            items: catalog.items, decisions: [:], sourceDir: catalog.sourceDir,
            groups: catalog.groups, copies: report.records
        )
        #expect(result.added == (report.copiedFiles == 0 ? 0 : 3))
        #expect(result.updated == (report.copiedFiles == 0 ? 3 : 0))
        #expect(library.count == 3)
    }

    let restored = FavoritePhotoLibrary(storageURL: file)
    #expect(restored.entries.allSatisfy { $0.fileExists })
    let pair = try #require(restored.entries.first { $0.isRawJpegPair })
    #expect(pair.primaryURL.lastPathComponent == "01_2.ARW")
    #expect(pair.previewURL.lastPathComponent == "01_2.JPG")
    #expect(pair.displayName == "01_2.ARW+JPG")
    try fm.removeItem(at: pair.previewURL)
    #expect(pair.previewURL == pair.primaryURL)
}

@Test @MainActor func failedCopiesAndLibraryWritesDoNotCreatePhantomImports() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let catalog = try scanCard(in: root)
    let first = try #require(catalog.items.first)
    let failed = CopiedItemRecord(
        itemId: first.id, groupId: "", sourcePrimary: first.primaryPath, destPrimary: first.primaryPath,
        sourceCompanion: nil, destCompanion: nil, xmpPath: nil, status: "failed", bytesCopied: 0
    )
    let file = root.appendingPathComponent("favorite-library.json")
    let library = FavoritePhotoLibrary(storageURL: file)
    let result = try await library.importFavorites(
        items: catalog.items, decisions: [:], sourceDir: catalog.sourceDir, groups: catalog.groups, copies: [failed]
    )
    #expect(result.added == 0 && result.updated == 0)
    #expect(library.entries.isEmpty)

    // A directory at the intended JSON path makes the atomic write fail.
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
    let completed = Mutex(false)
    do {
        try await library.importFavorites(
            items: catalog.items, decisions: [:], sourceDir: catalog.sourceDir, groups: catalog.groups
        ) { done, total in
            if done == total { completed.withLock { $0 = true } }
        }
        Issue.record("Expected the write to fail")
    } catch {
        #expect(library.entries.isEmpty)
        #expect(!completed.withLock { $0 })
    }
}
