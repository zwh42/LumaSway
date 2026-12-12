import Foundation
import SwiftUI
@testable import LumaSwayCore
import Testing

@Test func libraryDeleteShortcutSeparatesMarkingFromBatchConfirmation() {
    for key: KeyEquivalent in ["\u{7f}", .delete, .deleteForward] {
        for collection: LibraryCollection in [.all, .imported, .picked, .marked] {
            #expect(LibraryDeleteCommand(key: key, modifiers: [], collection: collection) == .toggleMark)
            #expect(LibraryDeleteCommand(key: key, modifiers: .command, collection: collection)
                    == (collection == .marked ? .reviewAll : nil))
            #expect(LibraryDeleteCommand(key: key, modifiers: [.command, .shift], collection: collection) == nil)
            #expect(LibraryDeleteCommand(key: key, modifiers: .option, collection: collection) == nil)
        }
    }
    #expect(LibraryDeleteCommand(key: "p", modifiers: [], collection: .marked) == nil)
}

/// Synthetic metadata-only files inside a fresh temporary directory. Never use the user's Trash.
@MainActor private func deletionFixture(_ root: URL) async throws -> (FavoritePhotoLibrary, LibraryPhoto, LibraryPhoto) {
    let fm = FileManager.default
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    for name in ["pair.ARW", "pair.jpg", "other.jpg"] {
        try Data(name.utf8).write(to: root.appendingPathComponent(name))
    }
    let catalog = try RustSession.ingestScan(sourceDir: root, options: ScanOptions(metadataOnly: true))
    let library = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("imports.json"))
    try await library.importFavorites(items: catalog.items, decisions: [:], sourceDir: nil, groups: [])
    let photos = await PhotoLibraryIndex.load(imports: library.entries, recent: [], projectsRoot: root)
    return (library, try #require(photos.first { $0.isRawJpegPair }), try #require(photos.first { !$0.isRawJpegPair }))
}

@Test @MainActor func markingAndKeepingDoNotTouchFilesOrImports() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let (library, pair, other) = try await deletionFixture(root)
    let before = library.entries
    let deletion = LibraryDeletion()
    try deletion.toggle(pair)
    #expect(deletion.markedPaths == [try #require(pair.imported).primaryPath])
    #expect(deletion.pending.first?.files.count == 2)
    try deletion.toggle(pair)
    #expect(deletion.markedPaths.isEmpty)
    try deletion.toggle(other)
    #expect(await deletion.apply(.keepUntouched, to: library, language: .zhCN))
    #expect(deletion.pending.isEmpty)
    #expect(library.entries == before)
    for name in ["pair.ARW", "pair.jpg", "other.jpg"] {
        #expect(try Data(contentsOf: root.appendingPathComponent(name)) == Data(name.utf8))
    }
    try deletion.toggle(pair)
    deletion.reconcile([try #require(other.imported)])
    #expect(deletion.markedPaths.isEmpty)
}

@Test @MainActor func markedCollectionReviewsAllFilesEvenWhenSearchHidesAPair() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let (imports, pair, other) = try await deletionFixture(root)
    let browser = LibraryBrowser(imports: imports)
    browser.replace(with: [pair, other])
    try browser.toggleDeletion(pair)
    try browser.toggleDeletion(other)
    browser.choose(.marked)
    browser.query = "other.jpg"
    #expect(browser.visible == [other])
    #expect(browser.deletion.markedPaths.count == 2)
    #expect(browser.deletion.pending.flatMap(\.files).count == 3)

    // Rescuing the last search result must leave the hidden pair in the review queue.
    try browser.togglePick(other)
    #expect(browser.visible.isEmpty && browser.isPicked(other))
    #expect(browser.deletion.pending.map(\.id) == [pair.id])
    #expect(await browser.deletion.apply(.keepUntouched, to: imports, language: .en))
    browser.finishReview()
    #expect(browser.collection == .picked && browser.visible == [other])
    #expect(browser.counts[.marked] == 0 && imports.count == 2)
    for file in pair.sourceFiles + other.sourceFiles { try file.verify() }
}

@Test @MainActor func confirmedDeletionRemovesOnlyMarkedOriginalsAndTheirCompanions() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let (library, pair, other) = try await deletionFixture(root)
    let copy = root.appendingPathComponent("safe.photoproj/assets/original/pair.ARW")
    try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.copyItem(at: pair.primaryURL, to: copy)
    let deletion = LibraryDeletion()
    try deletion.toggle(pair)
    #expect(await deletion.apply(.permanentlyDelete, to: library, language: .zhCN))
    #expect(!fm.fileExists(atPath: pair.primaryURL.path))
    #expect(!fm.fileExists(atPath: pair.previewURL.path))
    #expect(try Data(contentsOf: copy) == Data("pair.ARW".utf8))
    #expect(try Data(contentsOf: other.primaryURL) == Data("other.jpg".utf8))
    #expect(library.entries == [try #require(other.imported)])
    #expect(deletion.pending.isEmpty && !deletion.isRunning)
}

@Test @MainActor func changedCompanionProtectsWholePairAndOnlyFailuresStayMarked() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let (library, pair, other) = try await deletionFixture(root)
    let deletion = LibraryDeletion()
    try deletion.toggle(pair)
    try deletion.toggle(other)
    try Data("new!.jpg".utf8).write(to: pair.previewURL, options: .atomic)
    #expect(!(await deletion.apply(.permanentlyDelete, to: library, language: .en)))
    #expect(deletion.pending.count == 1)
    #expect(deletion.pending.first?.failure?.contains("changed") == true)
    #expect(try Data(contentsOf: pair.primaryURL) == Data("pair.ARW".utf8))
    #expect(try Data(contentsOf: pair.previewURL) == Data("new!.jpg".utf8))
    #expect(!fm.fileExists(atPath: other.primaryURL.path))
    #expect(library.entries == [try #require(pair.imported)])
    try fm.removeItem(at: pair.previewURL)
    try deletion.toggle(pair) // Even offline pairs can be unmarked.
    #expect(deletion.markedPaths.isEmpty)
    #expect(throws: (any Error).self) { try deletion.toggle(pair) }
}

@Test @MainActor func deletionBlocksLinksPackagesAndDirectories() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let (library, pair, other) = try await deletionFixture(root)
    let deletion = LibraryDeletion()
    try deletion.toggle(other)
    try fm.removeItem(at: other.primaryURL)
    try fm.createSymbolicLink(at: other.primaryURL, withDestinationURL: pair.primaryURL)
    #expect(!(await deletion.apply(.permanentlyDelete, to: library, language: .en)))
    #expect(try Data(contentsOf: pair.primaryURL) == Data("pair.ARW".utf8))
    #expect(try fm.destinationOfSymbolicLink(atPath: other.primaryURL.path) == pair.primaryURL.path)
    deletion.clear()
    #expect(throws: (any Error).self) { try deletion.toggle(other) }
    #expect(throws: (any Error).self) { try LibraryDeletion.File(root.path) }
    let copy = root.appendingPathComponent("test.PhotoProj/assets/original/file.jpg")
    try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.copyItem(at: pair.primaryURL, to: copy)
    #expect(throws: (any Error).self) { try LibraryDeletion.File(copy.path) }
    #expect(library.count == 2 && deletion.markedPaths.isEmpty)
}

@Test @MainActor func replacingEitherImportedFileAfterIndexingPreventsNewDeletionMarks() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let (library, pair, other) = try await deletionFixture(root)
    let deletion = LibraryDeletion()
    #expect(pair.sourceFiles.count == 2)
    #expect(other.sourceFiles.count == 1)
    // Same paths, same byte counts, different files. The old previews are stale.
    try Data("new!.jpg".utf8).write(to: pair.previewURL, options: .atomic)
    try Data("new!!.jpg".utf8).write(to: other.primaryURL, options: .atomic)
    #expect(throws: (any Error).self) { try deletion.toggle(pair) }
    #expect(throws: (any Error).self) { try deletion.toggle(other) }
    #expect(deletion.markedPaths.isEmpty)
    let refreshed = await PhotoLibraryIndex.load(imports: library.entries, recent: [], projectsRoot: root)
    let current = try #require(refreshed.first { $0.isRawJpegPair })
    #expect(current.sourceFiles.last?.cacheVersion != pair.sourceFiles.last?.cacheVersion)
    try deletion.toggle(current)
    #expect(deletion.pending.count == 1)
    try deletion.toggle(current)
    try Data("new!.ARW".utf8).write(to: pair.primaryURL, options: .atomic)
    #expect(throws: (any Error).self) { try deletion.toggle(current) }
    #expect(deletion.markedPaths.isEmpty && library.count == 2)
}

@Test @MainActor func portablePreviewCannotMarkAnExternalOriginalButCanUnmarkIt() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let (library, _, other) = try await deletionFixture(root)
    let project = root.appendingPathComponent("safe.photoproj", isDirectory: true)
    let relative = "assets/original/other.jpg"
    let copy = project.appendingPathComponent(relative)
    try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("saved.jpg".utf8).write(to: copy)
    let manifest: [String: Any] = ["originalPath": relative, "portable": true, "currentRevision": 1]
    try JSONSerialization.data(withJSONObject: manifest).write(to: project.appendingPathComponent("manifest.json"))
    let photos = await PhotoLibraryIndex.load(imports: library.entries, recent: [],
                                              originals: [project: other.primaryURL], projectsRoot: root)
    let preview = try #require(photos.first { $0.id == other.id })
    #expect(preview.primaryURL.path == copy.standardizedFileURL.path)
    #expect(preview.sourceFiles.isEmpty)
    let deletion = LibraryDeletion()
    #expect(throws: (any Error).self) { try deletion.toggle(preview) }
    try deletion.toggle(other)
    try deletion.toggle(preview)
    #expect(deletion.markedPaths.isEmpty)
    #expect(try Data(contentsOf: other.primaryURL) == Data("other.jpg".utf8))
    #expect(try Data(contentsOf: copy) == Data("saved.jpg".utf8))
}
