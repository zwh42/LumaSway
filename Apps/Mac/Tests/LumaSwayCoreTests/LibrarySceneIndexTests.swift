import Foundation
@testable import LumaSwayCore
import Synchronization
import Testing

/// Small text files stand in for image bytes. Each freshly created index uses
/// the same disk cache, but none of the previous actor's in-memory state.
private final class SceneIndexFixture: Sendable {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var cacheURL: URL { root.appendingPathComponent("topics.json") }
    private let calls = Mutex<[String]>([])
    var analyzed: [String] { calls.withLock { $0 } }

    init() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func index() -> LibrarySceneIndex {
        LibrarySceneIndex(cacheURL: cacheURL) { [self] primary, companion in
            let source = companion ?? primary
            let firstAttempt = calls.withLock { paths in
                defer { paths.append(source.path) }
                return !paths.contains(source.path)
            }
            switch try? String(contentsOf: source, encoding: .utf8) {
            case "street": return [.street, .architecture]
            case "plants": return [.plants]
            case "empty": return []
            case "retry": return firstAttempt ? nil : [.people]
            default: return nil
            }
        }
    }

    func entry(_ name: String, companion: String? = nil) -> FavoritePhotoEntry {
        let path = root.appendingPathComponent(name).path
        return FavoritePhotoEntry(
            id: path, primaryPath: path, companionPath: companion.map { root.appendingPathComponent($0).path },
            displayName: name, isRaw: companion != nil, isRawJpegPair: companion != nil,
            totalBytes: 0, sourceFolder: root.path, groupLabel: nil, captureTimeIso: nil,
            telemetrySummary: "", rating: 0, colorLabel: .none, addedAtIso: ""
        )
    }
}

@MainActor
private func sceneUpdate(
    _ index: LibrarySceneIndex, _ entries: [FavoritePhotoEntry]
) async throws -> LibrarySceneIndex.Snapshot {
    var snapshots: [LibrarySceneIndex.Snapshot] = []
    await index.update(entries) { snapshots.append($0) }
    let first = try #require(snapshots.first)
    let last = try #require(snapshots.last)
    #expect(first.completed == 0)
    #expect(first.running == (last.total > 0))
    #expect(!last.running && last.completed == last.total)
    return last
}

@Test func librarySceneIndexReusesHardLinksButInvalidatesOnlyTheReplacedPath() async throws {
    let fixture = try SceneIndexFixture()
    let first = fixture.entry("first.jpg")
    let second = fixture.entry("second.jpg")
    try Data("street".utf8).write(to: first.primaryURL)
    try FileManager.default.linkItem(at: first.primaryURL, to: second.primaryURL)
    let imported = try await sceneUpdate(fixture.index(), [first, second])
    #expect(imported.completed == 2)
    #expect(imported.topics[first.id] == [.scene(.street), .scene(.architecture)])
    #expect(imported.topics[second.id] == imported.topics[first.id])
    #expect(fixture.analyzed == [first.primaryPath])

    let restored = try await sceneUpdate(fixture.index(), [second, first])
    #expect(restored.total == 0 && restored.topics == imported.topics)
    // Different inode with the same filename, size and modification time.
    let attributes = try FileManager.default.attributesOfItem(atPath: second.primaryPath)
    let modified = try #require(attributes[.modificationDate] as? Date)
    try Data("plants".utf8).write(to: second.primaryURL, options: .atomic)
    try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: second.primaryPath)
    let changed = try await sceneUpdate(fixture.index(), [first, second])
    #expect(changed.completed == 1)
    #expect(changed.topics[first.id] == imported.topics[first.id])
    #expect(changed.topics[second.id] == [.scene(.plants)])
    #expect(fixture.analyzed == [first.primaryPath, second.primaryPath])
}

@Test func librarySceneIndexKeepsKnownOfflineTopicsOnlyUntilTheEntryIsRemoved() async throws {
    let fixture = try SceneIndexFixture()
    let entry = fixture.entry("card.jpg")
    let unknown = fixture.entry("never-seen.jpg")
    try Data("plants".utf8).write(to: entry.primaryURL)
    let original = try await sceneUpdate(fixture.index(), [entry])
    let disconnected = fixture.root.appendingPathComponent("disconnected")
    try FileManager.default.moveItem(at: entry.primaryURL, to: disconnected)
    let reopened = fixture.index()
    let offline = try await sceneUpdate(reopened, [entry, unknown])
    #expect(offline.total == 0 && offline.topics == original.topics)
    let removed = try await sceneUpdate(reopened, [unknown])
    #expect(removed.topics.isEmpty)
    let readded = try await sceneUpdate(fixture.index(), [entry])
    #expect(readded.topics.isEmpty && fixture.analyzed == [entry.primaryPath])
    try FileManager.default.moveItem(at: disconnected, to: entry.primaryURL)
    let available = try await sceneUpdate(fixture.index(), [entry])
    #expect(available.completed == 1 && available.topics == original.topics)
}

@Test func librarySceneIndexPersistsEmptyMatchesAndRetriesTransientFailures() async throws {
    let fixture = try SceneIndexFixture()
    let empty = fixture.entry("blank.png")
    let retry = fixture.entry("busy.jpg")
    try Data("empty".utf8).write(to: empty.primaryURL)
    try Data("retry".utf8).write(to: retry.primaryURL)
    let initial = try await sceneUpdate(fixture.index(), [empty, retry])
    #expect(initial.topics[empty.id] == [.other])
    #expect(initial.topics[retry.id] == [.unavailable])
    let reopened = fixture.index()
    let next = try await sceneUpdate(reopened, [empty, retry])
    #expect(next.completed == 1 && next.topics[empty.id] == [.other])
    #expect(next.topics[retry.id] == [.scene(.people)])
    let refreshed = try await sceneUpdate(reopened, [empty, retry])
    #expect(refreshed.total == 0 && refreshed.topics == next.topics)
    #expect(fixture.analyzed == [empty.primaryPath, retry.primaryPath, retry.primaryPath])
}

@Test func librarySceneIndexRefreshesWhenTheCompanionChangesOrDisconnects() async throws {
    let fixture = try SceneIndexFixture()
    let pair = fixture.entry("frame.ARW", companion: "frame.JPG")
    let jpeg = try #require(pair.companionURL)
    try Data("plants".utf8).write(to: pair.primaryURL)
    try Data("street".utf8).write(to: jpeg)
    let index = fixture.index()
    let initial = try await sceneUpdate(index, [pair])
    #expect(initial.topics == [pair.id: [.scene(.street), .scene(.architecture)]])
    try Data("empty".utf8).write(to: jpeg)
    let changed = try await sceneUpdate(index, [pair])
    #expect(changed.topics == [pair.id: [.other]])
    try FileManager.default.removeItem(at: jpeg)
    let fallback = try await sceneUpdate(index, [pair])
    #expect(fallback.topics == [pair.id: [.scene(.plants)]])
    #expect(fixture.analyzed == [jpeg.path, jpeg.path, pair.primaryPath])
}

@Test func librarySceneIndexRebuildsCorruptCacheWithoutChangingOriginals() async throws {
    let fixture = try SceneIndexFixture()
    let entry = fixture.entry("untouched.jpg")
    let original = Data("plants".utf8)
    try original.write(to: entry.primaryURL)
    try Data("{".utf8).write(to: fixture.cacheURL)
    let rebuilt = try await sceneUpdate(fixture.index(), [entry])
    #expect(rebuilt.topics == [entry.id: [.scene(.plants)]])
    let restored = try await sceneUpdate(fixture.index(), [entry])
    #expect(restored.total == 0 && restored.topics == rebuilt.topics)
    #expect(fixture.analyzed == [entry.primaryPath])
    #expect(try Data(contentsOf: entry.primaryURL) == original)
}
