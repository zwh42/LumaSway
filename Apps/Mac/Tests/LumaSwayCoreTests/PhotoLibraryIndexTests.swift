import Foundation
@testable import LumaSwayCore
import Testing

private func libraryEntry(_ source: URL, companion: URL? = nil) -> FavoritePhotoEntry {
    FavoritePhotoEntry(
        id: source.path, primaryPath: source.path, companionPath: companion?.path,
        displayName: source.lastPathComponent, isRaw: MacAppleImageDecoder.isRaw(source),
        isRawJpegPair: companion != nil, totalBytes: 1, sourceFolder: source.deletingLastPathComponent().path,
        groupLabel: nil, captureTimeIso: nil, telemetrySummary: "", rating: 4, colorLabel: .blue, addedAtIso: ""
    )
}

/// Only the manifest fields consumed by the read-only index. No image decoding is needed.
@discardableResult
private func libraryProject(
    _ directory: URL, name: String, path: String, portable: Bool = false,
    revision: Int = 0, modified: TimeInterval = 100
) throws -> URL {
    let project = directory.appendingPathComponent("\(name).photoproj", isDirectory: true)
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    let file = project.appendingPathComponent("manifest.json")
    let manifest: [String: Any] = ["originalPath": path, "portable": portable, "currentRevision": revision]
    try JSONSerialization.data(withJSONObject: manifest).write(to: file)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: modified)], ofItemAtPath: file.path)
    return project
}

@Test func libraryMergesOnlyIdenticalPathsAndPrefersExplicitlyReopenedProjects() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    let projects = root.appendingPathComponent("Projects")
    let raw = root.appendingPathComponent("001.ARW")
    let companion = root.appendingPathComponent("001.JPG")
    let secondShoot = root.appendingPathComponent("B/001.ARW")
    let offline = root.appendingPathComponent("missing.jpg")
    let external = try libraryProject(root, name: "recent", path: raw.path, revision: 2)
    let local = try libraryProject(projects, name: "local", path: raw.path, modified: 400)
    let latest = try libraryProject(projects, name: "different", path: secondShoot.path, modified: 300)
    try libraryProject(projects, name: "older", path: secondShoot.path, revision: 1, modified: 50)
    try libraryProject(projects, name: "other", path: root.appendingPathComponent("new.heic").path, modified: 200)
    try libraryProject(root, name: "unknown", path: root.appendingPathComponent("unlisted.png").path)
    try Data([1]).write(to: raw)
    try Data([2]).write(to: companion)

    let pair = libraryEntry(raw, companion: companion)
    let photos = await PhotoLibraryIndex.load(
        imports: [libraryEntry(offline), pair, pair],
        recent: [RecentProject(url: external, photoName: "001.ARW"), RecentProject(url: local, photoName: "001.ARW")],
        projectsRoot: projects
    )
    try #require(photos.count == 4)
    #expect(photos.map(\.typeName) == ["JPEG", "RAW", "RAW", "HEIF"])
    #expect(photos[0].id == offline.path && !photos[0].isAvailable)
    #expect(photos[1].id == raw.path && photos[1].isAvailable && photos[1].isRawJpegPair)
    #expect(photos[1].imported == pair)
    #expect(photos[1].previewURL.path == companion.path)
    #expect(photos[1].projectURL?.path == external.path && photos[1].isEdited)
    #expect(photos[2].id == secondShoot.path && photos[2].imported == nil)
    #expect(photos[2].folderURL.path == secondShoot.deletingLastPathComponent().path)
    #expect(!photos[2].isEdited && photos[2].projectURL?.path == latest.path)
    #expect(try Data(contentsOf: raw) == Data([1]))
}

@Test func portableSourceKeepsIdentityAfterCardRemovalWithoutMatchingByFilename() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    let source = root.appendingPathComponent("Card/IMG.HEIC")
    let path = "assets/original/IMG.HEIC"
    let project = try libraryProject(root, name: "portable", path: path, portable: true)
    let copy = project.appendingPathComponent(path)
    try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data([1]).write(to: copy)
    let imports = [libraryEntry(source)]
    let standalone = await PhotoLibraryIndex.load(imports: imports, recent: [], projectsRoot: root)
    #expect(standalone.map(\.id) == [source.path, copy.path])
    let linked = await PhotoLibraryIndex.load(
        imports: imports, recent: [], originals: [project: source], projectsRoot: root
    )
    try #require(linked.count == 1)
    let photo = linked[0]
    #expect(photo.id == source.path && photo.folderURL.path == source.deletingLastPathComponent().path)
    #expect(photo.isAvailable && photo.primaryURL.path == copy.path && photo.previewURL.path == copy.path)
    #expect(photo.projectURL?.path == project.path)
    try fm.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data([1]).write(to: source)
    let online = await PhotoLibraryIndex.load(imports: imports, recent: [], originals: [project: source], projectsRoot: root)
    #expect(online.map(\.previewURL.path) == [copy.path])
    try Data([2, 3]).write(to: source)
    let reused = await PhotoLibraryIndex.load(imports: imports, recent: [], originals: [project: source], projectsRoot: root)
    #expect(reused.map(\.previewURL.path) == [source.path, copy.path])
    #expect(reused.first?.projectURL == nil)
}

@Test func librarySkipsMalformedManifestsAndPortableSymlinks() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? fm.removeItem(at: root) }
    try libraryProject(root, name: "relative", path: "outside.jpg")
    try libraryProject(root, name: "traversal", path: "../outside.jpg", portable: true)
    let linked = try libraryProject(root, name: "symlink", path: "assets/original/link.jpg", portable: true)
    let assets = linked.appendingPathComponent("assets/original")
    try fm.createDirectory(at: assets, withIntermediateDirectories: true)
    let outside = root.appendingPathComponent("outside.jpg")
    try Data([2]).write(to: outside)
    try fm.createSymbolicLink(at: assets.appendingPathComponent("link.jpg"), withDestinationURL: outside)
    let broken = try libraryProject(root, name: "broken", path: outside.path)
    try Data("not JSON".utf8).write(to: broken.appendingPathComponent("manifest.json"))
    let photos = await PhotoLibraryIndex.load(imports: [], recent: [], projectsRoot: root)
    #expect(photos.isEmpty)
}

@Test @MainActor func libraryFiltersAndSelectionSurviveReturningFromTheEditor() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let one = root.appendingPathComponent("A/001.jpg")
    let two = root.appendingPathComponent("B/001.jpg")
    let raw = root.appendingPathComponent("A/002.arw")
    defer { try? FileManager.default.removeItem(at: root) }
    try libraryProject(root, name: "edited", path: two.path, revision: 1)
    let photos = await PhotoLibraryIndex.load(imports: [libraryEntry(one), libraryEntry(raw)], recent: [], projectsRoot: root)
    let library = LibraryBrowser()
    library.replace(with: photos)
    #expect(library.counts[.all] == 3)
    #expect(library.counts[.type("JPEG")] == 2)
    #expect(library.counts[.imported] == 2)
    #expect(library.counts[.edited] == 1)
    #expect(library.counts[.rated] == 2)
    library.choose(.folder(one.deletingLastPathComponent()))
    #expect(library.visible.map(\.id) == [one.path, raw.path])
    library.move(by: 1)
    library.replace(with: photos)
    #expect(library.selected?.id == raw.path)
    library.choose(.type("JPEG"))
    library.query = "B"
    #expect(library.visible.map(\.id) == [two.path])
    library.choose(.imported)
    #expect(library.query.isEmpty)
    #expect(library.selected?.id == one.path)
    library.choose(.edited)
    #expect(library.selected?.id == two.path)
}

@Test @MainActor func firstOpenKeepsTheFilmstripSelectionAndProjectLink() async throws {
    let root = URL(fileURLWithPath: "/tmp", isDirectory: true).appendingPathComponent(UUID().uuidString)
    let fm = FileManager.default
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let first = root.appendingPathComponent("01.png")
    let second = root.appendingPathComponent("02.png")
    try RustSession.createDemoPhoto(at: second)
    let browser = LibraryBrowser()
    let photos = await PhotoLibraryIndex.load(imports: [libraryEntry(first), libraryEntry(second)], recent: [], projectsRoot: root)
    browser.replace(with: photos)
    let project = root.appendingPathComponent("02.photoproj", isDirectory: true)
    let session = try RustSession.create(inputURL: second, projectDir: project, portable: false)
    let inspect = try session.inspect(includeStats: false).project
    browser.track(inspect, source: second)
    #expect(browser.editingID == photos[1].id && browser.selected?.id == photos[1].id)
    #expect(browser.project(for: photos[1])?.path == project.standardizedFileURL.path)
    let review = LibraryBrowser()
    review.track(inspect, source: second)
    #expect(review.openedProject(for: second)?.path == project.standardizedFileURL.path)
    browser.track(nil, source: nil)
    #expect(browser.editingID == nil)
    browser.track(inspect, source: nil)
    #expect(browser.editingID == photos[1].id)
}

@Test @MainActor func topicFiltersFollowImportsAndKeepTheSelectionDuringAnalysis() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let quick = root.appendingPathComponent("quick.jpg")
    try libraryProject(root, name: "standalone", path: quick.path, revision: 1)
    var first = libraryEntry(root.appendingPathComponent("first.jpg"))
    var second = libraryEntry(root.appendingPathComponent("second.jpg"))
    first.importBatchID = UUID()
    second.importBatchID = UUID()
    let browser = LibraryBrowser()
    let photos = await PhotoLibraryIndex.load(imports: [first, second], recent: [], projectsRoot: root)
    browser.replace(with: photos)
    #expect(browser.counts[.unimported] == 1)
    browser.choose(.unimported)
    #expect(browser.selected?.id == quick.standardizedFileURL.path)
    browser.choose(try #require(browser.lastImport))
    #expect(browser.visible.map(\.id) == [first.id])

    let street = LibraryTopic.scene(.street)
    let architecture = LibraryTopic.scene(.architecture)
    var snapshot = LibrarySceneIndex.Snapshot(
        topics: [second.primaryPath: [street, architecture], quick.path: [street]], completed: 1, total: 2
    )
    browser.updateClassification(snapshot)
    browser.choose(.topic(street))
    #expect(browser.counts[.topic(street)] == 1)
    #expect(browser.selected?.id == second.id)
    snapshot.topics[first.primaryPath] = [street]
    snapshot.completed = 2
    browser.updateClassification(snapshot)
    #expect(browser.visible.map(\.id) == [first.id, second.id])
    #expect(browser.selected?.id == second.id)
    #expect(browser.counts[.topic(architecture)] == 1)
    #expect(browser.counts[.topic(street)] == 2)
    browser.query = "second"
    browser.replace(with: photos)
    #expect(browser.collection == .topic(street) && browser.selected?.id == second.id)
    #expect(browser.query == "second")

    // The scene cache can arrive before or after the updated library.
    browser.replace(with: photos.filter { $0.imported == nil })
    #expect(browser.counts[.topic(street)] == nil && browser.lastImport == nil)
    #expect(browser.collection == .all)
}

@Test @MainActor func reviewKeepsTheFilteredCollectionAndEditedPicksAcrossRelaunch() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    let paths = ["frame01.jpg", "frame02.jpg", "frame03.jpg", "other.jpg"].map { root.appendingPathComponent($0) }
    for url in paths { try Data(url.lastPathComponent.utf8).write(to: url) }
    let editedProject = try libraryProject(root, name: "edit", path: paths[1].path, revision: 2)
    try libraryProject(root, name: "quick", path: paths[2].path)
    let file = root.appendingPathComponent("library.json")
    let imports = FavoritePhotoLibrary(storageURL: file)
    let scan = try RustSession.ingestScan(sourceDir: root, options: ScanOptions(metadataOnly: true),
                                          selectedFiles: [paths[0], paths[1], paths[3]])
    try await imports.importFavorites(items: scan.items, decisions: [:], sourceDir: nil, groups: [])
    let browser = LibraryBrowser(imports: imports)
    let photos = await PhotoLibraryIndex.load(imports: imports.entries, recent: [], projectsRoot: root)
    browser.replace(with: photos)
    browser.choose(.type("JPEG"))
    browser.query = "frame"
    browser.alphabetical = true
    browser.selection = paths[1].path
    browser.startReview()
    #expect(browser.presentation == .review && browser.selection == paths[1].path)
    #expect(browser.visible.map(\.id) == paths.prefix(3).map(\.path))
    #expect(imports.count == 3 && browser.visible.last?.imported == nil)
    let second = try #require(browser.selected)
    try browser.setRating(5, for: second)
    #expect(!browser.isPicked(second))
    try browser.togglePick(second)
    browser.move(by: -1)
    let first = try #require(browser.selected)
    try browser.setRating(4, for: first)
    try browser.togglePick(first)
    browser.showGrid()
    #expect(browser.query == "frame" && browser.collection == .type("JPEG"))
    #expect(browser.visible.map(\.id) == paths.prefix(3).map(\.path))
    browser.finishReview()
    #expect(browser.collection == .picked && browser.visible.map(\.id) == [first.id, second.id])
    #expect(browser.counts[.stars(4)] == 1 && browser.counts[.stars(5)] == 1)
    #expect(browser.counts[.rated] == 2 && browser.counts[.imported] == 3)
    #expect(browser.project(for: second)?.path == editedProject.path)

    let reloaded = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: file))
    reloaded.replace(with: photos)
    reloaded.choose(.stars(5))
    #expect(reloaded.visible.map(\.id) == [second.id])
    try reloaded.setRating(0, for: second)
    #expect(reloaded.visible.isEmpty && reloaded.isPicked(second))
    reloaded.choose(.picked)
    reloaded.selection = first.id
    reloaded.startReview()
    try reloaded.togglePick(first)
    #expect(reloaded.selected?.id == second.id && reloaded.rating(for: first) == 4)
    try reloaded.togglePick(second)
    reloaded.replace(with: photos)
    #expect(reloaded.collection == .picked && reloaded.visible.isEmpty && !reloaded.isPreviewing)
    reloaded.startReview()
    #expect(reloaded.collection == .picked && reloaded.visible.isEmpty && !reloaded.isPreviewing)
    #expect(reloaded.project(for: second)?.path == editedProject.path)
}

@Test @MainActor func projectReviewKeepsTheScopeAndReferencesOnlyTheMarkedFrame() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    let source = root.appendingPathComponent("frame.png")
    let project = try libraryProject(root, name: "linked", path: source.path, revision: 2)
    try RustSession.createDemoPhoto(at: source)
    let original = try Data(contentsOf: source)
    let unlisted = root.appendingPathComponent("frame.ARW")
    try Data("unlisted".utf8).write(to: unlisted)
    let file = root.appendingPathComponent("library.json")
    let browser = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: file))
    browser.replace(with: await PhotoLibraryIndex.load(imports: [], recent: [], projectsRoot: root))
    let standalone = try #require(browser.selected)
    #expect(standalone.canReview && standalone.canMarkForDeletion)
    for scope in [LibraryCollection.all, .edited, .type("PNG"), .folder(standalone.folderURL), .unimported] {
        browser.choose(scope)
        browser.query = "frame"
        browser.startReview()
        #expect(browser.presentation == .review && browser.collection == scope)
        #expect(browser.query == "frame" && browser.visible == [standalone])
        browser.showGrid()
    }
    await browser.analysis.analyze(browser.visible, startingAt: source.path)
    #expect(browser.analysis.result(for: standalone)?.item.primaryPath == source.path)
    #expect(browser.imports.entries.isEmpty)
    let referenced = try await browser.referenceProjectPhoto(standalone)
    try browser.toggleDeletion(referenced)
    #expect(browser.collection == .unimported && browser.visible.isEmpty)
    #expect(browser.imports.entries.map(\.primaryPath) == [source.path])
    #expect(browser.deletion.pending.flatMap(\.files) == standalone.sourceFiles)
    browser.replace(with: await PhotoLibraryIndex.load(imports: browser.imports.entries, recent: [], projectsRoot: root))
    #expect(browser.collection == .unimported && browser.query == "frame")
    let street = LibraryTopic.scene(.street)
    browser.updateClassification(.init(topics: [source.path: [street]]))
    browser.choose(.marked)
    browser.startReview()
    let current = try #require(browser.selected)
    #expect(browser.project(for: current)?.path == project.path)
    try browser.setRating(5, for: current)
    try browser.togglePick(current)
    #expect(browser.deletion.markedPaths.isEmpty && browser.visible.isEmpty)
    let reloaded = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: file))
    reloaded.replace(with: await PhotoLibraryIndex.load(imports: reloaded.imports.entries, recent: [], projectsRoot: root))
    reloaded.updateClassification(.init(topics: [source.path: [street]]))
    for scope in [LibraryCollection.topic(street), .rated, .stars(5), .picked, .imported, .edited] {
        reloaded.choose(scope)
        reloaded.startReview()
        #expect(reloaded.collection == scope && reloaded.selected?.id == source.path)
        #expect(reloaded.project(for: current)?.path == project.path)
    }
    reloaded.query = "no-match"
    reloaded.startReview()
    #expect(!reloaded.isPreviewing && reloaded.query == "no-match" && reloaded.collection == .edited)
    #expect(try Data(contentsOf: source) == original)
    #expect(try Data(contentsOf: unlisted) == Data("unlisted".utf8))
}

@Test @MainActor func projectReviewRejectsStaleOrOfflineFilesBeforeReferencing() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    let source = root.appendingPathComponent("frame.jpg")
    try libraryProject(root, name: "linked", path: source.path)
    let browser = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json")))
    browser.replace(with: await PhotoLibraryIndex.load(imports: [], recent: [], projectsRoot: root))
    let offline = try #require(browser.selected)
    #expect(!offline.canReview && !offline.canMarkForDeletion)
    try Data("before".utf8).write(to: source)
    browser.replace(with: await PhotoLibraryIndex.load(imports: [], recent: [], projectsRoot: root))
    let stale = try #require(browser.selected)
    try Data("change".utf8).write(to: source, options: .atomic)
    await #expect(throws: (any Error).self) { try await browser.referenceProjectPhoto(stale) }
    #expect(browser.imports.entries.isEmpty && browser.deletion.markedPaths.isEmpty)
}

@Test @MainActor func portableProjectCanBeRatedAndPickedWithoutExposingItsCopyForDeletion() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    let relative = "assets/original/photo.jpg"
    let source = root.appendingPathComponent("offline/photo.jpg")
    let project = try libraryProject(root, name: "portable", path: relative, portable: true)
    let copy = project.appendingPathComponent(relative)
    try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("copy".utf8).write(to: copy)
    let browser = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json")))
    browser.replace(with: await PhotoLibraryIndex.load(imports: [], recent: [], originals: [project: source], projectsRoot: root))
    let standalone = try #require(browser.selected)
    #expect(standalone.canReview && !standalone.canMarkForDeletion)
    #expect(standalone.sourceFiles.isEmpty && standalone.previewFiles.first?.id == copy.path)
    browser.choose(.folder(standalone.folderURL))
    let referenced = try await browser.referenceProjectPhoto(standalone)
    #expect(browser.selection == copy.path && referenced.imported?.primaryPath == copy.path)
    try browser.setRating(4, for: referenced)
    try browser.togglePick(referenced)
    #expect(browser.imports.pruneMissing() == 0)
    browser.replace(with: await PhotoLibraryIndex.load(imports: browser.imports.entries, recent: [],
                                                        originals: [project: source], projectsRoot: root))
    let current = try #require(browser.selected)
    #expect(browser.collection == .folder(standalone.folderURL))
    #expect(browser.visible.count == 1 && current.id == copy.path && current.primaryURL.path == copy.path)
    #expect(browser.rating(for: current) == 4 && browser.isPicked(current) && !current.canMarkForDeletion)
    #expect(throws: (any Error).self) { try browser.toggleDeletion(current) }
    #expect(browser.deletion.markedPaths.isEmpty && browser.isPicked(current))
    #expect(try Data(contentsOf: copy) == Data("copy".utf8))
    try Data("next".utf8).write(to: copy, options: .atomic)
    let refreshed = await PhotoLibraryIndex.load(imports: browser.imports.entries, recent: [],
                                                  originals: [project: source], projectsRoot: root)
    let replacement = try #require(refreshed.first)
    #expect(replacement.previewFiles != current.previewFiles && replacement.sourceFiles.isEmpty)
    #expect(!replacement.canMarkForDeletion)
}

@Test @MainActor func portablePicksSurviveRelaunchAndNeverFollowAReusedCardPath() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    let relative = "assets/original/photo.jpg"
    let source = root.appendingPathComponent("card/photo.jpg")
    let project = try libraryProject(root, name: "portable", path: relative, portable: true)
    let copy = project.appendingPathComponent(relative)
    try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("copy".utf8).write(to: copy)
    let storage = root.appendingPathComponent("library.json")
    let browser = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: storage))
    browser.replace(with: await PhotoLibraryIndex.load(imports: [], recent: [], originals: [project: source], projectsRoot: root))
    let reference = try await browser.referenceProjectPhoto(try #require(browser.selected))
    try browser.togglePick(reference)
    try browser.setRating(5, for: reference)

    // The project is external and no longer in Recents. The card is still offline.
    let otherRoot = root.appendingPathComponent("Projects")
    let restored = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: storage))
    #expect(restored.imports.pruneMissing() == 0)
    #expect(restored.imports.pickedPaths == [copy.path])
    try fm.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
    for contents in ["new!", "another photo"] {
        try Data(contents.utf8).write(to: source, options: .atomic)
        let scan = try RustSession.ingestScan(sourceDir: source.deletingLastPathComponent(),
                                              options: ScanOptions(metadataOnly: true), selectedFiles: [source])
        try await restored.imports.importFavorites(items: scan.items, decisions: [:], sourceDir: nil, groups: [])
        let reopened = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: storage))
        reopened.replace(with: await PhotoLibraryIndex.load(imports: reopened.imports.entries, recent: [],
                                                             originals: [project: source], projectsRoot: otherRoot))
        #expect(reopened.visible.count == 2)
        let saved = try #require(reopened.photos.first { $0.id == copy.path })
        let card = try #require(reopened.photos.first { $0.id == source.path })
        #expect(saved.projectURL?.path == project.path && saved.sourceFiles.isEmpty && !saved.canMarkForDeletion)
        #expect(reopened.isPicked(saved) && reopened.rating(for: saved) == 5)
        #expect(!reopened.isPicked(card) && reopened.rating(for: card) == 0 && card.projectURL == nil)
        #expect(throws: (any Error).self) { try reopened.toggleDeletion(saved) }
        #expect(reopened.deletion.markedPaths.isEmpty)
        #expect(try Data(contentsOf: source) == Data(contents.utf8))
    }
    try fm.removeItem(at: source)
    #expect(restored.imports.pruneMissing() == 1)
    #expect(restored.imports.entries.map(\.primaryPath) == [copy.path] && restored.imports.pickedPaths == [copy.path])
    #expect(try Data(contentsOf: copy) == Data("copy".utf8))
}

@Test @MainActor func manualDeletionAndPicksCannotOverlapOrRemoveAnythingOnMark() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    let source = root.appendingPathComponent("photo.jpg")
    let bytes = Data("untouched".utf8)
    try bytes.write(to: source)
    let scan = try RustSession.ingestScan(sourceDir: root, options: ScanOptions(metadataOnly: true))
    let imports = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json"))
    try await imports.importFavorites(items: scan.items, decisions: [:], sourceDir: nil, groups: [])
    let browser = LibraryBrowser(imports: imports)
    let photos = await PhotoLibraryIndex.load(imports: imports.entries, recent: [], projectsRoot: root)
    browser.replace(with: photos)
    let photo = try #require(browser.selected)
    try browser.togglePick(photo)
    try browser.toggleDeletion(photo)
    #expect(browser.isMarked(photo) && !browser.isPicked(photo))
    browser.choose(.marked)
    #expect(browser.visible == [photo])
    try browser.togglePick(photo)
    #expect(browser.isPicked(photo) && browser.deletion.markedPaths.isEmpty && browser.visible.isEmpty)
    #expect(browser.collection == .marked && browser.counts[.marked] == 0)
    browser.choose(.all)
    try browser.toggleDeletion(photo)
    browser.choose(.marked)
    browser.startReview()
    try browser.toggleDeletion(photo)
    #expect(browser.collection == .marked && browser.counts[.marked] == 0)
    #expect(browser.visible.isEmpty && browser.selection == nil && browser.presentation == .grid)
    browser.replace(with: photos)
    #expect(browser.collection == .marked && browser.counts[.marked] == 0 && browser.visible.isEmpty)
    #expect(try Data(contentsOf: source) == bytes)
    #expect(imports.entries.count == 1)
}

@Test @MainActor func exitPreviewRestoresSidebarAndGridWithoutLosingTheReviewScope() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    let imports = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json"))
    let browser = LibraryBrowser(imports: imports)
    let entries = ["frame1.jpg", "frame2.jpg", "other.jpg"].map { libraryEntry(root.appendingPathComponent($0)) }
    browser.replace(with: await PhotoLibraryIndex.load(imports: entries, recent: [], projectsRoot: root))
    browser.choose(.type("JPEG"))
    browser.query = "frame"
    browser.selection = entries[1].primaryPath
    for reviewing in [false, true] {
        browser.sidebarVisible = false
        if reviewing { browser.startReview() } else { browser.togglePreview() }
        browser.zoom(by: 1)
        #expect(browser.isPreviewing && browser.previewScale > 1)
        browser.exitPreview()
        #expect(browser.presentation == .grid && browser.sidebarVisible && browser.previewScale == 1)
        #expect(browser.collection == .type("JPEG") && browser.query == "frame")
        #expect(browser.visible.map(\.id) == entries.prefix(2).map(\.primaryPath))
        #expect(browser.selected?.id == entries[1].primaryPath)
    }
}

@Test @MainActor func libraryZoomSeparatesPreviewFromSavedGridSize() async throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(276, forKey: "libraryThumbnailSize")
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    let imports = FavoritePhotoLibrary(storageURL: root.appendingPathComponent("imports.json"))
    let browser = LibraryBrowser(defaults: defaults, imports: imports)
    let entry = libraryEntry(root.appendingPathComponent("photo.jpg"))
    browser.replace(with: await PhotoLibraryIndex.load(imports: [entry], recent: [], projectsRoot: root))
    browser.gridWidth = 980
    #expect(browser.gridLayout.columns == 3)
    browser.zoom(by: 1)
    let saved = browser.thumbnailSize
    #expect(browser.gridLayout.columns == 2)
    #expect(saved > 276)
    browser.startReview()
    #expect(browser.presentation == .review)
    browser.zoom(by: 1)
    #expect(browser.previewScale == 1.25)
    for _ in 0...30 { browser.zoom(by: 1) }
    #expect(browser.previewScale == 6)
    browser.zoom(by: 0)
    #expect(browser.previewScale == 1)
    browser.toggleFocusZoom()
    #expect(browser.previewScale == 2.2)
    browser.showGrid()
    #expect(browser.previewScale == 1 && browser.thumbnailSize == saved)
    #expect(LibraryBrowser(defaults: defaults, imports: imports).thumbnailSize == saved)
    browser.zoom(by: 0)
    #expect(browser.thumbnailSize == LibraryGridLayout.defaultSize)
}
