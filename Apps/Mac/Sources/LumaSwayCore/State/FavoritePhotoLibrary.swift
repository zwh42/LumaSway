import Foundation
import Observation

/// A reference to the original or the local copy chosen at import.
public struct FavoritePhotoEntry: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let primaryPath: String
    public let companionPath: String?
    public let displayName: String
    public let isRaw: Bool
    public let isRawJpegPair: Bool
    public let totalBytes: UInt64
    public let sourceFolder: String
    public let groupLabel: String?
    public let captureTimeIso: String?
    public let telemetrySummary: String
    public var rating: UInt8
    public var colorLabel: ColorLabel
    public let addedAtIso: String
    // Optional so that existing libraries still load without inventing a batch.
    var importBatchID: UUID?
    // A first mark made on a project copy belongs to that copy, even if
    // a different card later mounts at the source's former path.
    var portableProjectPath: String?

    public var primaryURL: URL { URL(fileURLWithPath: primaryPath) }
    public var companionURL: URL? { companionPath.map { URL(fileURLWithPath: $0) } }
    public var previewURL: URL {
        guard let companionURL, FileManager.default.fileExists(atPath: companionURL.path) else { return primaryURL }
        return companionURL
    }
    public var fileExists: Bool { FileManager.default.fileExists(atPath: primaryPath) }
}

/// Imports keep their historical filename. Picks are a separate subset of those references.
@MainActor
@Observable
public final class FavoritePhotoLibrary {
    public private(set) var entries: [FavoritePhotoEntry] = [] {
        didSet { reviewGeneration &+= 1 }
    }
    // An undo must not overwrite a later pick, a new import or a re-paired source.
    private(set) var reviewGeneration: UInt64 = 0
    struct Marks: Codable, Equatable, Sendable {
        var pickedPaths = Set<String>()
        // Missing means inherit the import rating. Zero explicitly clears it.
        var ratings = [String: UInt8]()
    }
    private(set) var marks = Marks() {
        didSet { reviewGeneration &+= 1 }
    }
    var pickedPaths: Set<String> { marks.pickedPaths }
    private let storageURL: URL
    private var marksURL: URL { storageURL.deletingPathExtension().appendingPathExtension("picks.json") }
    let sceneIndex: LibrarySceneIndex
    @ObservationIgnored private var isImporting = false

    public init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.storageURL = appSupport
                .appendingPathComponent("LumaSway", isDirectory: true)
                .appendingPathComponent("favorite-library.json")
        }
        sceneIndex = LibrarySceneIndex(cacheURL: self.storageURL.deletingLastPathComponent()
            .appendingPathComponent("library-scenes-v1.json"))
        load()
    }

    public var count: Int { entries.count }

    public func contains(primaryPath: String) -> Bool {
        entries.contains { $0.primaryPath == primaryPath }
    }

    func togglePick(for entry: FavoritePhotoEntry) throws {
        try updateMarks(for: entry) { $0.pickedPaths.formSymmetricDifference([entry.primaryPath]) }
    }

    func rating(for entry: FavoritePhotoEntry) -> UInt8 {
        marks.ratings[entry.primaryPath] ?? min(5, entry.rating)
    }

    func setRating(_ stars: UInt8, for entry: FavoritePhotoEntry) throws {
        guard stars <= 5 else { throw CocoaError(.coderInvalidValue) }
        try updateMarks(for: entry) { $0.ratings[entry.primaryPath] = stars }
    }

    /// Keep the import snapshot stable so marks never restart indexing or scene analysis.
    private func updateMarks(for entry: FavoritePhotoEntry, change: (inout Marks) -> Void) throws {
        guard !isImporting else { throw CocoaError(.fileLocking) }
        guard contains(primaryPath: entry.primaryPath) else { throw CocoaError(.fileNoSuchFile) }
        var next = marks
        change(&next)
        guard next != marks else { return }
        try Self.persistMarks(next, to: marksURL)
        marks = next
    }

    /// Verify the selected import identities and save all picks/ratings in a
    /// single atomic write. No per-photo serialization on the main thread.
    func updateReviewMarks(for selected: [FavoritePhotoEntry], picked: Bool?, ratings: [String: UInt8]) async throws {
        guard !isImporting else { throw CocoaError(.fileLocking) }
        isImporting = true
        defer { isImporting = false }
        let next = try await Task.detached(priority: .userInitiated) { [entries, marks, marksURL] in
            let current = Dictionary(entries.map { ($0.primaryPath, $0) }, uniquingKeysWith: { first, _ in first })
            var next = marks
            for entry in selected {
                let path = entry.primaryPath
                guard current[path] == entry else { throw CocoaError(.fileReadUnknown) }
                if let picked {
                    if picked { next.pickedPaths.insert(path) }
                    else { next.pickedPaths.remove(path) }
                }
                if let stars = ratings[path] {
                    guard stars <= 5 else { throw CocoaError(.coderInvalidValue) }
                    next.ratings[path] = stars
                }
            }
            if next != marks { try Self.persistMarks(next, to: marksURL) }
            return next
        }.value
        marks = next
    }

    func restoreReviewMarks(_ saved: Marks, after generation: UInt64) async throws {
        guard !isImporting, reviewGeneration == generation else { throw CocoaError(.fileLocking) }
        guard marks != saved else { return }
        isImporting = true
        defer { isImporting = false }
        try await Task.detached(priority: .userInitiated) { [marksURL] in
            try Self.persistMarks(saved, to: marksURL)
        }.value
        marks = saved
    }

    func referenceProjectPhoto(_ photo: LibraryPhoto) async throws -> FavoritePhotoEntry {
        guard let entry = try await referenceProjectPhotos([photo])[photo.id] else { throw CocoaError(.fileReadUnknown) }
        return entry
    }

    /// Add only the project photos being reviewed, preserving Last Import,
    /// RAW/JPEG pairs and the identity of each file actually being reviewed.
    func referenceProjectPhotos(_ photos: [LibraryPhoto]) async throws -> [String: FavoritePhotoEntry] {
        guard !photos.isEmpty else { return [:] }
        guard !isImporting else { throw CocoaError(.fileLocking) }
        isImporting = true
        defer { isImporting = false }
        let additions = try await Task.detached(priority: .userInitiated) { [entries, storageURL] in
            var paths = Set(entries.map(\.primaryPath))
            let additions = try photos.map { photo in
                guard photo.imported == nil, photo.projectURL != nil, photo.isAvailable,
                      paths.insert(photo.primaryURL.path).inserted else { throw CocoaError(.fileReadUnknown) }
                return try Self.projectEntry(photo)
            }
            try Self.persist(entries + additions, to: storageURL)
            return additions
        }.value
        entries.append(contentsOf: additions)
        return Dictionary(uniqueKeysWithValues: zip(photos.map(\.id), additions))
    }

    private nonisolated static func projectEntry(_ photo: LibraryPhoto) throws -> FavoritePhotoEntry {
        let url = photo.primaryURL
        func verifySource() throws {
            if let copy = photo.portableFile {
                guard try LibraryDeletion.File(url.path, checkParents: false) == copy else {
                    throw CocoaError(.fileReadUnknown)
                }
            } else {
                guard let source = photo.sourceFiles.first, source.id == photo.id, url.path == photo.id else {
                    throw CocoaError(.fileReadNoPermission)
                }
                try source.verify()
            }
        }
        try verifySource()
        let scan = try RustSession.ingestScan(
            sourceDir: url.deletingLastPathComponent(),
            options: ScanOptions(recursive: false, pairRawJpeg: false, metadataOnly: true),
            selectedFiles: [url]
        )
        guard let item = scan.items.first, item.primaryPath == url.path else {
            throw CocoaError(.fileReadUnknown)
        }
        // A portable project supplies its own pixels even with the card
        // disconnected. Its working copy never becomes a deletion target.
        let entry = FavoritePhotoEntry(
            id: url.path, primaryPath: url.path, companionPath: nil, displayName: photo.displayName,
            isRaw: photo.isRaw, isRawJpegPair: false, totalBytes: item.totalBytes,
            sourceFolder: photo.folderURL.path, groupLabel: nil,
            captureTimeIso: item.metadata.captureTimeIso, telemetrySummary: item.metadata.telemetrySummary,
            rating: 0, colorLabel: .none, addedAtIso: ISO8601DateFormatter().string(from: Date()),
            portableProjectPath: photo.isPortableCopy ? photo.projectURL?.path : nil
        )
        try verifySource()
        return entry
    }

    /// Keep each batch together in review order. A non-nil copy report limits the import to
    /// successful destinations, including files that matched an existing copy.
    /// Direct imports span folders and omit sourceDir. Preserve prior review marks in that case.
    @discardableResult
    public func importFavorites(
        items: [IngestPhotoItem],
        decisions: [String: CullDecision],
        sourceDir: String?,
        groups: [PhotoGroup],
        copies: [CopiedItemRecord]? = nil,
        progress: (@Sendable (Int, Int) -> Void)? = nil
    ) async throws -> (added: Int, updated: Int) {
        guard !isImporting else { throw CocoaError(.fileLocking) }
        isImporting = true
        defer { isImporting = false }
        progress?(0, items.count)
        guard !items.isEmpty else { return (0, 0) }

        // Build, encode and atomically save one snapshot off the UI thread. Don't publish
        // partial results or report completion if writing the library fails.
        let result = try await Task.detached(priority: .userInitiated) { [entries, storageURL] in
            var groupLabels: [String: String] = [:]
            for group in groups {
                for id in group.itemIds { groupLabels[id] = group.labelZh }
            }
            var destinations: [String: CopiedItemRecord] = [:]
            for record in copies ?? [] where record.status == "copied" || record.status == "skipped-existing" {
                destinations[record.itemId] = record
            }
            let now = ISO8601DateFormatter().string(from: Date())
            let batchID = UUID()
            let interval = (items.count + 99) / 100
            var previousByPath: [String: FavoritePhotoEntry] = [:]
            var pairedJPEGs = Set<String>()
            if sourceDir == nil {
                for entry in entries { previousByPath[entry.primaryPath] = entry }
                // A JPEG may already be listed separately if the user selected
                // it on its own before importing the entire shoot.
                pairedJPEGs = Set(items.compactMap(\.companionPath))
            }
            var batch: [FavoritePhotoEntry] = []
            var paths = Set<String>()
            var upgraded = 0
            for (index, item) in items.enumerated() {
                defer {
                    let done = index + 1
                    if done < items.count && done.isMultiple(of: interval) { progress?(done, items.count) }
                }
                let primary: String
                let companion: String?
                let name: String
                if copies != nil {
                    guard let record = destinations[item.id], record.sourcePrimary == item.primaryPath else { continue }
                    primary = record.destPrimary
                    companion = record.destCompanion
                    name = URL(fileURLWithPath: primary).lastPathComponent
                        + (companion.map { "+" + URL(fileURLWithPath: $0).pathExtension.uppercased() } ?? "")
                } else {
                    primary = item.primaryPath
                    companion = item.companionPath
                    name = item.displayName
                }
                guard !pairedJPEGs.contains(primary), paths.insert(primary).inserted else { continue }
                let decision = decisions[item.id]
                let standalone = companion.flatMap { previousByPath[$0] }
                let previous = previousByPath[primary] ?? standalone
                if standalone != nil && previousByPath[primary] == nil { upgraded += 1 }
                batch.append(FavoritePhotoEntry(
                    id: primary, primaryPath: primary, companionPath: companion, displayName: name,
                    isRaw: item.isRaw, isRawJpegPair: item.isRawJpegPair && companion != nil,
                    totalBytes: item.totalBytes, sourceFolder: sourceDir ?? item.primaryURL.deletingLastPathComponent().path,
                    groupLabel: groupLabels[item.id] ?? previous?.groupLabel,
                    captureTimeIso: item.metadata.captureTimeIso, telemetrySummary: item.metadata.telemetrySummary,
                    rating: decision?.rating ?? previous?.rating ?? 0,
                    colorLabel: decision?.colorLabel ?? previous?.colorLabel ?? .none, addedAtIso: now,
                    importBatchID: batchID
                ))
            }
            let updated = paths.intersection(entries.lazy.map(\.primaryPath)).count + upgraded
            let merged = batch + entries.filter { !paths.contains($0.primaryPath) && !pairedJPEGs.contains($0.primaryPath) }
            if !batch.isEmpty { try Self.persist(merged, to: storageURL) }
            return (entries: merged, added: batch.count - updated, updated: updated)
        }.value
        if result.added + result.updated > 0 {
            entries = result.entries
            reconcileMarks(marks, afterPairing: true)
        }
        progress?(items.count, items.count)
        return (result.added, result.updated)
    }

    public func remove(id: String) {
        removeEntries { $0.id == id }
    }

    public func removeMatching(paths: Set<String>) {
        guard !paths.isEmpty else { return }
        removeEntries { paths.contains($0.primaryPath) }
    }

    public func pruneMissing() -> Int {
        removeEntries { !$0.fileExists }
    }

    public func clearAll() {
        removeEntries { _ in true }
    }

    @discardableResult
    private func removeEntries(where matches: (FavoritePhotoEntry) -> Bool) -> Int {
        guard !isImporting else { return 0 }
        let remaining = entries.filter { !matches($0) }
        let removed = entries.count - remaining.count
        guard removed > 0, (try? Self.persist(remaining, to: storageURL)) != nil else { return 0 }
        entries = remaining
        reconcileMarks(marks, afterPairing: false)
        return removed
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([FavoritePhotoEntry].self, from: data) else {
            return
        }
        self.entries = decoded
        guard let data = try? Data(contentsOf: marksURL) else { return }
        let decoder = JSONDecoder()
        if let saved = try? decoder.decode(Marks.self, from: data) {
            reconcileMarks(saved, afterPairing: true)
        } else if let paths = try? decoder.decode(Set<String>.self, from: data) {
            reconcileMarks(Marks(pickedPaths: paths), afterPairing: true)
        }
    }

    /// A JPEG imported by itself may become the companion of a RAW. Reconcile on load
    /// as well, in case the app exited between saving the imports and updating the marks.
    private func reconcileMarks(_ saved: Marks, afterPairing: Bool) {
        guard !saved.pickedPaths.isEmpty || !saved.ratings.isEmpty else { return }
        let imported = Set(entries.lazy.map(\.primaryPath))
        var next = Marks(
            pickedPaths: saved.pickedPaths.intersection(imported),
            ratings: saved.ratings.filter { imported.contains($0.key) && $0.value <= 5 }
        )
        if next != saved {
            if afterPairing {
                for entry in entries {
                    guard let jpeg = entry.companionPath, !imported.contains(jpeg) else { continue }
                    if saved.pickedPaths.contains(jpeg) { next.pickedPaths.insert(entry.primaryPath) }
                    if let stars = saved.ratings[jpeg], stars <= 5, next.ratings[entry.primaryPath] == nil {
                        next.ratings[entry.primaryPath] = stars
                    }
                }
            }
            try? Self.persistMarks(next, to: marksURL)
        }
        marks = next
    }

    private nonisolated static func persistMarks(_ value: Marks, to marksURL: URL) throws {
        try JSONEncoder().encode(value).write(to: marksURL, options: .atomic)
    }

    private nonisolated static func persist(_ entries: [FavoritePhotoEntry], to storageURL: URL) throws {
        let dir = storageURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(entries).write(to: storageURL, options: .atomic)
    }
}

/// Saved per-folder culling progress so pausing mid-review seamlessly restores Favorites,
/// Delete marks, Pending items, and the last viewed photo when reopening the same folder.
public struct SavedCullSession: Codable, Equatable, Sendable {
    public let sourcePath: String
    public var decisionsByPrimaryPath: [String: CullDecision]
    public var lastSelectedPrimaryPath: String?
    public var updatedAtIso: String
}

public final class CullSessionStore: @unchecked Sendable {
    private let storageURL: URL

    public init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.storageURL = appSupport
                .appendingPathComponent("LumaSway", isDirectory: true)
                .appendingPathComponent("cull-sessions.json")
        }
    }

    public func loadSession(for sourcePath: String) -> SavedCullSession? {
        let key = URL(fileURLWithPath: sourcePath).standardizedFileURL.path
        return loadAll()[key]
    }

    public func saveSession(
        sourcePath: String,
        items: [IngestPhotoItem],
        decisions: [String: CullDecision],
        selectedItemId: String?
    ) {
        let key = URL(fileURLWithPath: sourcePath).standardizedFileURL.path
        let itemById = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var byPath: [String: CullDecision] = [:]
        for (id, dec) in decisions {
            if dec.flag == .unflagged && dec.rating == 0 && dec.colorLabel == .none { continue }
            if let item = itemById[id] {
                byPath[item.primaryPath] = dec
            }
        }
        let selectedPath = selectedItemId.flatMap { itemById[$0]?.primaryPath }
        var all = loadAll()
        if byPath.isEmpty {
            all.removeValue(forKey: key)
        } else {
            all[key] = SavedCullSession(
                sourcePath: key,
                decisionsByPrimaryPath: byPath,
                lastSelectedPrimaryPath: selectedPath,
                updatedAtIso: ISO8601DateFormatter().string(from: Date())
            )
            // Keep store bounded to latest 40 folders
            if all.count > 40 {
                let oldest = all.values.sorted { $0.updatedAtIso < $1.updatedAtIso }.prefix(all.count - 40)
                for old in oldest { all.removeValue(forKey: old.sourcePath) }
            }
        }
        persist(all)
    }

    private func loadAll() -> [String: SavedCullSession] {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([String: SavedCullSession].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func persist(_ dict: [String: SavedCullSession]) {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(dict) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}

/// User choice for handling photos marked for deletion ("标记删除") at settlement time.
public enum RejectedDeletionAction: String, CaseIterable, Identifiable, Sendable {
    case keepUntouched = "keep-untouched"
    case moveToTrash = "move-to-trash"
    case permanentlyDelete = "permanently-delete"

    public var id: String { rawValue }
}

/// User choice for importing Favorited ("标记收藏") photos into LumaSway.
public enum FavoriteImportMode: String, CaseIterable, Identifiable, Sendable {
    case referencePathsOnly = "reference-paths-only"
    case copyFilesToFolder = "copy-files-to-folder"

    public var id: String { rawValue }
}

/// Outcome summary after settling a review session (favorites imported, deletes applied, pending untouched).
public struct ReviewSettlementReport: Equatable, Sendable {
    public let favoritesAdded: Int
    public let favoritesUpdated: Int
    public let copiedFiles: Int
    public let trashedItems: Int
    public let permanentlyDeletedItems: Int
    public let pendingUntouchedCount: Int
    public let errors: [String]
}
