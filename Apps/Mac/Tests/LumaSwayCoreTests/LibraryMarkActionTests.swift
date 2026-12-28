import Foundation
import Testing
@testable import LumaSwayCore

@MainActor
private func markBrowser(root: URL, files: [String], missing: Set<String> = []) async throws -> LibraryBrowser {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let entries = try files.enumerated().map { offset, name in
        let url = root.appendingPathComponent(name)
        if !missing.contains(name) { try Data([1]).write(to: url) }
        return FavoritePhotoEntry(
            id: url.path, primaryPath: url.path, companionPath: nil,
            displayName: name, isRaw: false, isRawJpegPair: false, totalBytes: 1,
            sourceFolder: root.path, groupLabel: nil, captureTimeIso: nil, telemetrySummary: "",
            rating: UInt8(offset % 6), colorLabel: .none, addedAtIso: ""
        )
    }
    let storage = root.appendingPathComponent("imports.json")
    try JSONEncoder().encode(entries).write(to: storage)
    let browser = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: storage))
    browser.replace(with: await PhotoLibraryIndex.load(imports: entries, recent: [], projectsRoot: root))
    return browser
}

@Test @MainActor func bulkFlagsStayInTheFilterAndNeverDeleteFiles() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    let browser = try await markBrowser(root: root, files: ["frame1.jpg", "frame2.jpg", "other.jpg", "frame3.jpg"],
                                        missing: ["frame3.jpg"])
    let indexed = browser.photos
    try browser.togglePick(indexed[0])
    try browser.togglePick(indexed[2])
    browser.query = "frame"
    browser.selectAll()
    let initial = browser.selectedPhotos
    try #require(initial.count == 3)
    try await browser.applyMark(.pick, to: initial)
    #expect(browser.counts[.picked] == 4)
    #expect(browser.selectedPhotos == initial)
    try await browser.applyMark(.pick, to: initial)
    #expect(browser.imports.pickedPaths == [indexed[2].id])
    try browser.toggleDeletion(indexed[0])
    try await browser.applyMark(.deletion, to: initial)
    #expect(browser.deletion.markedPaths == [indexed[0].id, indexed[1].id])
    #expect(browser.counts[.marked] == 2)
    try await browser.applyMark(.deletion, to: initial)
    #expect(browser.deletion.markedPaths.isEmpty)
    try await browser.applyMark(.deletion, to: initial)
    try browser.togglePick(indexed[3])
    try await browser.applyMark(.clearFlags, to: initial)
    #expect(browser.imports.pickedPaths == [indexed[2].id])
    #expect(browser.deletion.markedPaths.isEmpty)
    try await browser.applyMark(.deletion, to: initial)
    browser.choose(.marked)
    browser.selectAll()
    try await browser.applyMark(.pick, to: browser.selectedPhotos)
    #expect(browser.visible.isEmpty && browser.deletion.markedPaths.isEmpty)
    #expect(browser.counts[.picked] == 3)
    let reloaded = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("imports.json"))
    #expect(reloaded.pickedPaths == [indexed[0].id, indexed[1].id, indexed[2].id])
    for photo in indexed where photo.isAvailable { #expect(try Data(contentsOf: photo.primaryURL) == Data([1])) }
}

@Test @MainActor func relativeRatingsClampIndependentlyAndNeverApplyToNewRows() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    let browser = try await markBrowser(root: root, files: (0..<6).map { "\($0).jpg" })
    let all = browser.photos
    try await browser.applyMark(.adjustRating(1), to: all)
    #expect(all.map { browser.rating(for: $0) } == [1, 2, 3, 4, 5, 5])
    browser.choose(.stars(5))
    browser.selectAll()
    try await browser.applyMark(.rating(0), to: browser.selectedPhotos)
    #expect(browser.visible.isEmpty)
    #expect(browser.counts[.rated] == 4)
    #expect(all.map { browser.rating(for: $0) } == [1, 2, 3, 4, 0, 0])
    browser.choose(.all)
    try await browser.applyMark(.adjustRating(-1), to: all)
    #expect(all.map { browser.rating(for: $0) } == [0, 1, 2, 3, 0, 0])
    let reloaded = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("imports.json"))
    #expect(reloaded.entries.map { reloaded.rating(for: $0) } == [0, 1, 2, 3, 0, 0])
}

@Test @MainActor func bulkDeletionRejectsStaleFilesAndFailedPicksWritesWithoutPartialFlags() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    let browser = try await markBrowser(root: root, files: ["one.jpg", "two.jpg"])
    let photos = browser.photos
    try await browser.applyMark(.pick, to: photos)
    let marks = root.appendingPathComponent("imports.picks.json")
    try fm.removeItem(at: marks)
    try fm.createDirectory(at: marks, withIntermediateDirectories: false)
    await #expect(throws: (any Error).self) { try await browser.applyMark(.deletion, to: photos) }
    #expect(browser.deletion.markedPaths.isEmpty && browser.imports.pickedPaths.count == 2)
    try fm.removeItem(at: marks)
    try Data("new file".utf8).write(to: photos[1].primaryURL, options: .atomic)
    await #expect(throws: (any Error).self) { try await browser.applyMark(.deletion, to: photos) }
    #expect(browser.deletion.markedPaths.isEmpty && browser.imports.pickedPaths.count == 2)
    #expect(try Data(contentsOf: photos[1].primaryURL) == Data("new file".utf8))
}

@Test @MainActor func bulkFirstMarkReferencesOnlyChangedProjects() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    for name in ["frame1", "frame2", "other"] {
        let project = root.appendingPathComponent("\(name).photoproj")
        try fm.createDirectory(at: project, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("\(name).png")
        try RustSession.createDemoPhoto(at: file)
        let manifest: [String: Any] = ["originalPath": file.path, "portable": false, "currentRevision": 1]
        try JSONSerialization.data(withJSONObject: manifest).write(to: project.appendingPathComponent("manifest.json"))
    }
    let browser = try await markBrowser(root: root, files: ["frame3.jpg"])
    browser.choose(.unimported)
    browser.query = "frame"
    browser.selectAll()
    try #require(browser.selectedPhotos.count == 2)
    try await browser.applyMark(.adjustRating(-1), to: browser.selectedPhotos)
    try await browser.applyMark(.clearFlags, to: browser.selectedPhotos)
    #expect(browser.imports.count == 1)
    try await browser.applyMark(.rating(5), to: browser.selectedPhotos)
    #expect(browser.visible.isEmpty)
    #expect(browser.imports.count == 3 && browser.counts[.unimported] == 1)
    browser.choose(.stars(5))
    #expect(browser.visible.count == 2 && browser.visible.allSatisfy(\.isEdited))
}

@Test func reviewShortcutsResolveBeforeTheRatingMenuIsOpened() {
    for advance in [false, true] {
        for value in 0...5 {
            #expect(LibraryMarkAction.shortcut(String(value), advancing: advance) == .rating(UInt8(value)))
        }
        #expect(LibraryMarkAction.shortcut("p", advancing: advance) == .pick)
        #expect(LibraryMarkAction.shortcut("x", advancing: advance) == .deletion)
        #expect(LibraryMarkAction.shortcut("u", advancing: advance) == .clearFlags)
        #expect(LibraryMarkAction.shortcut("6", advancing: advance) == nil)
    }
    #expect(LibraryMarkAction.shortcut("]", advancing: false) == .adjustRating(1))
    #expect(LibraryMarkAction.shortcut("[", advancing: false) == .adjustRating(-1))
    #expect(LibraryMarkAction.shortcut("[", advancing: true) == nil)
}

@Test @MainActor func batchUndoRestoresMixedFlagsAndRatingsAndCannotOverwriteLaterMarks() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    let browser = try await markBrowser(root: root, files: ["a.jpg", "b.jpg", "c.jpg"])
    let photos = browser.photos
    try browser.setRating(4, for: photos[0])
    try browser.togglePick(photos[1])
    try browser.toggleDeletion(photos[2])
    let prior = browser.imports.marks
    try await browser.applyMark(.rating(5), to: photos)
    #expect(browser.bulkMarkUndo?.changedCount == 3)
    try await browser.undoBulkMark()
    #expect(browser.imports.marks == prior)
    #expect(browser.isPicked(photos[1]) && browser.isMarked(photos[2]))
    try await browser.applyMark(.pick, to: photos)
    #expect(browser.imports.pickedPaths.count == 3 && browser.deletion.markedPaths.isEmpty)
    #expect(browser.bulkMarkUndo?.changedCount == 2)
    try await browser.undoBulkMark()
    #expect(browser.bulkMarkUndo == nil)
    #expect(browser.imports.marks == prior && browser.deletion.markedPaths == [photos[2].id])
    try await browser.applyMark(.deletion, to: photos)
    #expect(browser.deletion.markedPaths.count == 3 && browser.imports.pickedPaths.isEmpty)
    try await browser.undoBulkMark()
    #expect(browser.deletion.markedPaths == [photos[2].id])
    let reloaded = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("imports.json"))
    #expect(reloaded.marks == prior)
    try await browser.applyMark(.clearFlags, to: photos)
    try browser.setRating(5, for: photos[0])
    #expect(browser.bulkMarkUndo == nil)
    try await browser.undoBulkMark()
    #expect(browser.rating(for: photos[0]) == 5 && browser.imports.pickedPaths.isEmpty)
    for photo in photos { #expect(try Data(contentsOf: photo.primaryURL) == Data([1])) }
}

@Test @MainActor func failedBatchUndoKeepsPicksAndDoesNotRestoreAStaleDeletion() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    let browser = try await markBrowser(root: root, files: ["a.jpg", "b.jpg"])
    let photos = browser.photos
    try browser.toggleDeletion(photos[0])
    try await browser.applyMark(.pick, to: photos)
    let marks = root.appendingPathComponent("imports.picks.json")
    try fm.removeItem(at: marks)
    try fm.createDirectory(at: marks, withIntermediateDirectories: false)
    await #expect(throws: (any Error).self) { try await browser.undoBulkMark() }
    #expect(browser.deletion.markedPaths.isEmpty && browser.imports.pickedPaths.count == 2)
    try fm.removeItem(at: marks)
    try Data([9]).write(to: photos[0].primaryURL, options: .atomic)
    await #expect(throws: (any Error).self) { try await browser.undoBulkMark() }
    #expect(browser.deletion.markedPaths.isEmpty && browser.imports.pickedPaths.count == 2)
    #expect(try Data(contentsOf: photos[0].primaryURL) == Data([9]))
}

@Test @MainActor func quickCollectionRestoresNamesAndKeepsPicksSeparate() async throws {
    let suite = "album-test-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    defer { try? FileManager.default.removeItem(at: root) }
    let indexed = try await markBrowser(root: root, files: ["a.jpg", "b.jpg", "c.jpg"])
    let browser = LibraryBrowser(defaults: defaults, imports: indexed.imports)
    browser.replace(with: indexed.photos)
    let album = browser.quick
    let first = album.target.id
    let paths = browser.photos.map(\.id)
    let picks = browser.imports.pickedPaths
    browser.select(paths[0])
    browser.toggleQuickSelection()
    #expect(browser.counts[.quick] == 1)
    browser.selectAll()
    browser.toggleQuickSelection()
    #expect(album.target.members == Set(paths))
    browser.choose(.quick)
    #expect(browser.visible.count == 3)
    browser.selectAll()
    browser.toggleQuickSelection()
    #expect(browser.visible.isEmpty)
    #expect(browser.imports.pickedPaths == picks)
    album.nameAlbum("  旅途  ", renaming: false)
    #expect(album.target.title(false) == "旅途")
    #expect(!album.validName("旅途", renaming: false))
    #expect(!album.validName("    ", renaming: false))
    #expect(!album.validName("Quick Collection", renaming: false))
    browser.toggleQuick([paths[1]])
    #expect(browser.visible.map(\.id) == [paths[1]])
    album.nameAlbum("Trip", renaming: true)
    let restored = QuickAlbums(defaults: defaults)
    #expect(restored.target.title(true) == "Trip")
    #expect(restored.target.members == [paths[1]])
    let trip = restored.target.id
    restored.select(first)
    #expect(restored.target.members.isEmpty)
    restored.toggle([paths[1]])
    restored.replace(paths[1], with: "remapped")
    #expect(restored.albums.allSatisfy { $0.members == ["remapped"] })
    restored.select(trip)
    restored.deleteTarget()
    #expect(restored.target.id == first)
    restored.replace("remapped")
    #expect(QuickAlbums(defaults: defaults).target.members.isEmpty)
    #expect(paths.allSatisfy { FileManager.default.fileExists(atPath: $0) })
}
