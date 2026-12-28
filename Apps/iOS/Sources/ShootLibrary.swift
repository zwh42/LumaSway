import Foundation
import CryptoKit
import ImageIO
import CoreImage

typealias ReviewProgress = @Sendable (Int, Int) -> Void

final class ReviewSource: Identifiable, Sendable {
    let id = UUID()
    let folder: URL?
    private let scoped: Bool

    init(folder: URL? = nil) {
        self.folder = folder
        scoped = folder?.startAccessingSecurityScopedResource() == true
    }

    deinit {
        if scoped { folder?.stopAccessingSecurityScopedResource() }
    }

    @concurrent func scan(_ projects: [MobileProject], in library: ProjectLibrary,
                          progress: ReviewProgress? = nil) async throws -> ShootLibrary {
        guard let folder else { return try await ShootLibrary.read(projects, in: library, progress: progress) }
        // Only immediate files are in scope. Keep RAW and JPEG independently selectable.
        let options = ScanOptions(recursive: false, pairRawJpeg: false, findDuplicates: true)
        let catalog = try RustSession.ingestScan(sourceDir: folder, options: options, progress: progress)
        return ShootLibrary(catalog: catalog, missing: [])
    }
}

extension MobileProject {
    // The application container prefix can change on update.
    var reviewID: String { directory.lastPathComponent }
}

struct ShootLibrary: Sendable {
    let catalog: IngestCatalog
    let missing: [String]

    @concurrent static func read(_ projects: [MobileProject], in library: ProjectLibrary,
                                 progress: ReviewProgress?) async throws -> Self {
        var seed: IngestCatalog?
        var frames = [IngestPhotoItem]()
        var failures = [String]()
        var hashes = [String: [IngestPhotoItem]]()
        let options = ScanOptions(recursive: false, pairRawJpeg: false)
        // Selected-file scans only accept immediate children. Never recursively scan
        // Projects, which would include masks, LUTs and history assets.
        for (index, project) in projects.enumerated() {
            defer { progress?(index + 1, projects.count) }
            try Task.checkCancellation()
            do {
                let source = try library.original(for: project)
                let scan = try RustSession.ingestScan(sourceDir: source.file.deletingLastPathComponent(),
                                                      options: options, selectedFiles: [source.file])
                guard var item = scan.items.first else { throw ProjectTransferError.invalidPackage }
                if seed == nil { seed = scan }
                item.id = project.reviewID
                frames.append(item)
                hashes[source.digest, default: []].append(item)
            } catch { failures.append(project.name) }
        }
        guard var catalog = seed else { throw ProjectTransferError.invalidPackage }
        catalog.items = frames.sorted {
            ($0.metadata.captureEpochMs ?? 0, $0.displayName, $0.id) < ($1.metadata.captureEpochMs ?? 0, $1.displayName, $1.id)
        }
        catalog.groups = []
        var copies = DuplicateCheck(sets: [], unreadable: [])
        for (digest, candidates) in hashes where candidates.count > 1 {
            var verified: [DuplicateCheck.Component] = []
            for item in candidates {
                try Task.checkCancellation()
                let part = DuplicateCheck.Component(itemId: item.id, companion: false)
                if try verifyDigest(item.primaryURL, digest) { verified.append(part) }
                else { copies.unreadable.append(part) }
            }
            if verified.count > 1 { copies.sets.append(verified) }
        }
        catalog.duplicateCheck = copies
        return Self(catalog: catalog, missing: failures)
    }

    private static func verifyDigest(_ url: URL, _ digest: String) throws -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        var hash = SHA256()
        do {
            while let bytes = try file.read(upToCount: 1024 * 1024), !bytes.isEmpty {
                try Task.checkCancellation()
                hash.update(data: bytes)
            }
            return hash.finalize().map { String(format: "%02x", $0) }.joined() == digest
        } catch is CancellationError { throw CancellationError() }
        catch { return false }
    }

    @concurrent static func preview(_ item: IngestPhotoItem, edge: Int) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if item.previewURL.pathExtension.lowercased() == "cr3",
           let frame = RawEmbeddedPreview.thumbnail(item.previewURL, maxEdge: edge),
           max(frame.image.width, frame.image.height) >= min(edge, 960) {
            if frame.orientation == .up { return frame.image }
            let oriented = CIImage(cgImage: frame.image).oriented(frame.orientation)
            if let image = CIContext().createCGImage(oriented, from: oriented.extent) { return image }
        }
        guard let source = CGImageSourceCreateWithURL(item.previewURL as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: edge,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }
}

struct ReviewSettings: Equatable {
    var clockAnchors: [String]?
    var grouping = GroupingPreset.balanced
    var options = ShootReviewOptions()

    mutating func mark(_ id: String, as flag: CullFlag) {
        options.locked.removeAll { $0 == id }
        options.excluded.removeAll { $0 == id }
        switch flag {
        case .picked: options.locked.append(id)
        case .rejected: options.excluded.append(id)
        case .unflagged: break
        }
    }

    mutating func reference(_ id: String?) {
        options.referenceId = id
        options.colorWeight = id == nil ? nil : 50
    }
}

struct ReviewResult: Sendable {
    let settings: ReviewSettings
    let catalog: IngestCatalog
    let report: ShootReport
    let frames: [String: ShootReport.Frame]
    let hits: [String: ShootReport.Hit]
    let items: [String: IngestPhotoItem]
    let groups: [String: PhotoGroup]
    let selected: Set<String>
    let copies: Set<String>

    @concurrent static func measure(_ input: IngestCatalog, settings: ReviewSettings) async throws -> Self {
        let catalog = try RustSession.ingestRegroup(catalog: input, grouping: settings.grouping.defaultOptions(), modelFree: true, clockAnchors: settings.clockAnchors)
        try Task.checkCancellation()
        let report = try RustSession.reviewShoot(catalog, options: settings.options)
        let pairs = catalog.groups.flatMap { group in group.itemIds.map { ($0, group) } }
        let copies = catalog.duplicateCheck?.sets.flatMap { $0.map(\.itemId) } ?? []
        return Self(settings: settings, catalog: catalog, report: report, frames: Dictionary(uniqueKeysWithValues: report.frames.map { ($0.id, $0) }),
                    hits: Dictionary(uniqueKeysWithValues: (report.referenceHits ?? []).map { ($0.itemId, $0) }),
                    items: Dictionary(uniqueKeysWithValues: catalog.items.map { ($0.id, $0) }),
                    groups: Dictionary(uniqueKeysWithValues: pairs), selected: Set(report.selectedIds), copies: Set(copies))
    }
}

struct VisionReview {
    var subjects = [String: [LibraryScene]]()
    var details = [String: QualityTriage]()

    @concurrent static func read(_ items: [IngestPhotoItem]) async throws -> Self {
        var result = Self()
        for item in items {
            try Task.checkCancellation()
            result.subjects[item.id] = LibrarySceneAnalyzer.analyze(primary: item.primaryURL, companion: item.companionURL)
            result.details[item.id] = await MacVisionCullingAnalyzer.refineSingle(item: item)
        }
        return result
    }
}

extension LibraryScene {
    func title(_ zh: Bool) -> String {
        if !zh { return self == .stillLife ? "Still life" : rawValue.capitalized }
        return switch self {
        case .landscape: "风光"
        case .street: "街头"
        case .architecture: "建筑"
        case .people: "人物"
        case .animals: "动物"
        case .plants: "植物"
        case .food: "美食"
        case .stillLife: "静物"
        }
    }
}

/// A confirmed list is immutable. A retry skips every file already copied.
struct ReviewImport {
    let files: [IngestPhotoItem]
    private(set) var completed: [String: MobileProject] = [:]
    private(set) var failures: [String: String] = [:]

    mutating func copy(using opener: ProjectOpener, progress: @MainActor (Int) -> Void) async {
        for (index, item) in files.enumerated() where completed[item.id] == nil {
            if Task.isCancelled { break }
            await progress(index + 1)
            do {
                completed[item.id] = try await opener.importIntoLibrary(item.primaryURL, scoped: false)
                failures.removeValue(forKey: item.id)
            } catch is CancellationError { break }
            catch { failures[item.id] = error.localizedDescription }
        }
    }
}
