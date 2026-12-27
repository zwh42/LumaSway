import CoreGraphics
import CoreTransferable
import Darwin
import Foundation
import ImageIO
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension AppLanguage {
    func text(_ english: String, _ chinese: String) -> String { self == .zhCN ? chinese : english }
}

struct MobileProject: Identifiable, Sendable {
    enum Source: Equatable, Sendable {
        case raw
        case embeddedPreview
        case other
    }

    var id: URL { directory }
    let directory: URL
    let name: String
    let modified: Date
    let thumbnail: URL
    let source: Source
    let canCreateFullRAWProject: Bool
}

extension Array where Element == MobileProject {
    func matchingProjectNames(_ search: String) -> [MobileProject] {
        let words = search.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return self }
        return filter { project in words.allSatisfy { project.name.localizedStandardContains($0) } }
    }

    mutating func updateRecent(_ id: URL, with project: MobileProject?) {
        if let index = firstIndex(where: { $0.id == id }) { remove(at: index) }
        if let project {
            let index = firstIndex(where: { $0.modified < project.modified }) ?? endIndex
            insert(project, at: index)
        }
    }
}

struct OpenProject: Sendable {
    static let previewMaxEdge: UInt32 = 1400

    let project: MobileProject
    let session: RustSession
    let inspection: SessionInspectEnvelope
    let frame: CGImage
    let originalVersion: ProjectFileVersion?
    let verifiedOriginalDigest: String?
}

struct VerifiedProjectPreview: Sendable {
    let session: RustSession
    let originalDigest: String
    let recipe: EditRecipe
    let frame: CGImage
}

struct ProjectFileVersion: Equatable, Sendable {
    private let device: dev_t
    private let inode: ino_t
    private let size: off_t
    private let modifiedSeconds: Int
    private let modifiedNanoseconds: Int
    private let changedSeconds: Int
    private let changedNanoseconds: Int

    init?(_ url: URL) {
        var metadata = stat()
        guard url.withUnsafeFileSystemRepresentation({ path in
            guard let path else { return false }
            return fstatat(AT_FDCWD, path, &metadata, 0) == 0
        }), metadata.st_mode & S_IFMT == S_IFREG else { return nil }
        device = metadata.st_dev
        inode = metadata.st_ino
        size = metadata.st_size
        modifiedSeconds = metadata.st_mtimespec.tv_sec
        modifiedNanoseconds = metadata.st_mtimespec.tv_nsec
        changedSeconds = metadata.st_ctimespec.tv_sec
        changedNanoseconds = metadata.st_ctimespec.tv_nsec
    }
}

// Foundation permits cancel() from any thread. All coordinated reads stay on the caller's thread.
private final class ProjectFileRead: @unchecked Sendable {
    let coordinator = NSFileCoordinator()
}

struct PickedPhoto: Transferable, Sendable {
    let file: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            try stage(received.file)
        }
    }

    private static func stage(_ file: URL) throws -> Self {
        let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        let copy = temporary.appending(path: file.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: file, to: copy)
            return Self(file: copy)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }
}

enum PhotoOriginalError: Error {
    case permissionRequired
    case limitedSelectionRequired
    case photoUnavailable
    case noRawOriginal

    func message(in language: AppLanguage) -> String {
        switch self {
        case .permissionRequired:
            language.text("Allow access to the photo in Settings, or import the RAW file from Files.",
                          "请在系统设置中允许访问这张照片，或从「文件」导入 RAW 原片。")
        case .limitedSelectionRequired:
            language.text("Add this photo to the photos LumaSway can access, then continue importing its RAW original.",
                          "请在允许弄影访问的范围内添加这张照片，再继续导入 RAW 原片。")
        case .photoUnavailable:
            language.text("LumaSway can’t access this photo’s original. If access is limited, add the photo in Settings and retry.",
                          "弄影无法读取这张照片的原片。如果相册权限受限，请在系统设置中添加这张照片后重试。")
        case .noRawOriginal:
            language.text("This photo has no RAW original in Photos. Use Photos to import the available image.",
                          "这张照片在相册中没有 RAW 原片。可以用「照片」入口导入现有照片。")
        }
    }
}

enum LocalPhotoSource: Sendable {
    case photos(PhotosPickerItem)
    case rawOriginal(PhotosPickerItem)
    case file(URL, scoped: Bool)
    case camera(ReceivedCameraPhoto)

    @MainActor
    func withFile<Result>(_ body: (URL, Bool) async throws -> Result) async throws -> Result {
        switch self {
        case .photos(let item):
            guard let transfer = try await item.loadTransferable(type: PickedPhoto.self) else {
                throw CocoaError(.fileReadUnknown)
            }
            defer { try? FileManager.default.removeItem(at: transfer.file.deletingLastPathComponent()) }
            return try await body(transfer.file, false)
        case .rawOriginal(let item):
            let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            try Task.checkCancellation()
            guard status == .authorized || status == .limited else { throw PhotoOriginalError.permissionRequired }
            guard let identifier = item.itemIdentifier else {
                throw PhotoOriginalError.photoUnavailable
            }
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
                throw status == .limited ? PhotoOriginalError.limitedSelectionRequired : PhotoOriginalError.photoUnavailable
            }
            guard let raw = PHAssetResource.assetResources(for: asset).first(where: {
                let photo = $0.type == .photo || $0.type == .alternatePhoto
                return photo && UTType($0.uniformTypeIdentifier)?.conforms(to: .rawImage) == true
            }) else { throw PhotoOriginalError.noRawOriginal }
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let originalName = ((raw.filename ?? "") as NSString).lastPathComponent
            let name = ["", ".", ".."].contains(originalName) ? "RAW Original.raw" : originalName
            let file = folder.appending(path: name, directoryHint: .notDirectory)
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            try await PHAssetResourceManager.default().writeData(for: raw, toFile: file, options: options)
            try Task.checkCancellation()
            return try await body(file, false)
        case .camera(let photo):
            return try await body(photo.file, false)
        case .file(let url, let scoped):
            return try await body(url, scoped)
        }
    }
}

enum LocalPhotoBatch {
    struct Failure {
        let source: LocalPhotoSource
        let index: Int
        let filename: String?
    }

    @MainActor
    static func run(_ sources: [LocalPhotoSource], opener: ProjectOpener,
                    isCurrent: () -> Bool, didProcess: (Int, MobileProject?) -> Void) async -> [Failure] {
        var failed: [Failure] = []
        for (index, source) in sources.enumerated() {
            guard !Task.isCancelled, isCurrent() else { break }
            var filename: String?
            do {
                let project = try await source.withFile { url, scoped in
                    filename = url.lastPathComponent
                    if case .camera(let photo) = source { return try await opener.importCameraPhoto(photo) }
                    return try await opener.importIntoLibrary(url, scoped: scoped)
                }
                guard !Task.isCancelled, isCurrent() else {
                    await opener.discardImport(project)
                    break
                }
                didProcess(index + 1, project)
            } catch {
                guard !Task.isCancelled, isCurrent() else { break }
                failed.append(Failure(source: source, index: index, filename: filename))
                didProcess(index + 1, nil)
            }
        }
        return failed
    }
}

struct ProjectLibrary: Sendable {
    private static let thumbnailMaxEdge: UInt32 = 360

    let root: URL

    static var application: Self {
        let root = URL.applicationSupportDirectory.appending(path: "LumaSway")
        return Self(root: root)
    }

    private var projects: URL { root.appending(path: "Projects") }
    private var thumbnails: URL { root.appending(path: "Thumbnails") }
    private var pendingDeletions: URL { root.appending(path: "PendingDeletion") }

    func list() throws -> [MobileProject] {
        if let pending = try? FileManager.default.contentsOfDirectory(at: pendingDeletions, includingPropertiesForKeys: nil) {
            for directory in pending where directory.pathExtension == "photoproj" {
                finishRemoval(directory)
            }
        }
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        let directories = try FileManager.default.contentsOfDirectory(
            at: projects, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )
        return directories.filter { $0.pathExtension == "photoproj" }
            .compactMap { try? summary(for: $0) }
            .sorted { $0.modified > $1.modified }
    }

    func refresh(_ project: MobileProject, in recents: [MobileProject]) -> [MobileProject] {
        var recents = recents
        recents.updateRecent(project.id, with: try? summary(for: project.directory))
        return recents
    }

    func create(from source: URL, decoder: String? = nil, recordTiming: ImportTiming? = nil) throws -> OpenProject {
        try withNewProject(from: source, decoder: decoder, recordTiming: recordTiming) { directory, session in
            let previewStarted = ContinuousClock.now
            let opened = try open(directory: directory, session: session)
            recordTiming?("first-preview", previewStarted.duration(to: .now))
            try Task.checkCancellation()
            let thumbnailStarted = ContinuousClock.now
            try? updateThumbnail(for: opened.project, with: opened.frame, revision: opened.inspection.project.currentRevision)
            recordTiming?("thumbnail", thumbnailStarted.duration(to: .now))
            return opened
        }
    }

    func createFullRAWProject(from project: MobileProject) throws -> OpenProject {
        let manifest = try readManifest(in: project.directory)
        guard manifest.canCreateFullRAWProject else { throw ProjectTransferError.invalidPackage }
        return try createFromSavedOriginal(in: project, manifest: manifest, decoder: "apple-raw")
    }

    func createEmbeddedPreviewProject(from project: MobileProject) throws -> OpenProject {
        let manifest = try readManifest(in: project.directory)
        guard PortableProject.supportedVersions.contains(manifest.formatVersion), manifest.portable, manifest.source == .raw else {
            throw ProjectTransferError.invalidPackage
        }
        return try createFromSavedOriginal(in: project, manifest: manifest, decoder: "apple-embedded-preview")
    }

    private func createFromSavedOriginal(in project: MobileProject, manifest: Manifest, decoder: String) throws -> OpenProject {
        try Task.checkCancellation()
        let staging = PortableProject.stagingRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: staging) }
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let original = try PortableProject.copyOriginal(from: project.directory, relativePath: manifest.originalPath,
                                                        digest: manifest.originalSha256, into: staging)
        return try create(from: original, decoder: decoder)
    }

    func createLibraryItem(from source: URL) throws -> (project: MobileProject, session: RustSession, info: ProjectInspect) {
        try withNewProject(from: source, recordTiming: nil) { directory, session in
            let inspection = try session.inspectRecent(includeStats: false)
            let frame = try session.renderPreview(recipe: inspection.project.recipe, maxEdge: Self.thumbnailMaxEdge)
            try Task.checkCancellation()
            let project = try summary(for: directory)
            try? updateThumbnail(for: project, with: frame, revision: inspection.project.currentRevision)
            return (project, session, inspection.project)
        }
    }

    func publishCameraProject(_ photo: ReceivedCameraPhoto, staged: ReceivedCameraPhoto.StagedProject) throws -> MobileProject? {
        // A cancelled import may have already consumed the staged copy. The inbox original can be retried.
        guard FileManager.default.fileExists(atPath: staged.directory.path) else { return nil }
        guard ProjectFileVersion(staged.original) == staged.originalVersion else { throw ProjectTransferError.checksumMismatch }
        let destination = projects.appending(path: "\(UUID().uuidString).photoproj", directoryHint: .isDirectory)
        let project = try summary(for: staged.directory, at: destination)
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: staged.directory, to: destination)
        // The first editor session replaces this camera JPEG with a rendered, revision-tagged thumbnail.
        if let thumbnail = photo.thumbnail {
            try? writeThumbnail(for: project, image: thumbnail.image, metadata: [
                kCGImagePropertyOrientation: thumbnail.orientation.rawValue
            ])
        }
        return project
    }

    private func withNewProject<Result>(
        from source: URL, decoder: String? = nil, recordTiming: ImportTiming?, _ body: (URL, RustSession) throws -> Result
    ) throws -> Result {
        try Task.checkCancellation()
        let directory = projects.appending(path: "\(UUID().uuidString).photoproj", directoryHint: .isDirectory)
        do {
            let session = try AppleImageDecoder.open(input: source, project: directory, importing: true, decoder: decoder,
                                                     recordTiming: recordTiming)
                ?? RustSession.create(inputURL: source, projectDir: directory, portable: true)
            try Task.checkCancellation()
            return try body(directory, session)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    func discardImport(_ project: MobileProject) {
        finishRemoval(project.directory)
    }

    func remove(_ project: MobileProject) throws {
        let directory = project.directory.standardizedFileURL
        guard directory.isFileURL, directory.pathExtension == "photoproj",
              directory.deletingLastPathComponent().path == projects.standardizedFileURL.path else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let files = FileManager.default
        try files.createDirectory(at: pendingDeletions, withIntermediateDirectories: true)
        let pending = pendingDeletions.appending(path: directory.lastPathComponent, directoryHint: .isDirectory)
        // Move the whole bundle out of the visible library before deleting its contents.
        try files.moveItem(at: directory, to: pending)
        finishRemoval(pending)
    }

    private func finishRemoval(_ pending: URL) {
        let files = FileManager.default
        try? files.removeItem(at: thumbnailURL(for: pending))
        try? files.removeItem(at: pending)
    }

    func open(project: MobileProject) throws -> OpenProject {
        let opened = try decodeProject(project.directory)
        let revision = opened.inspection.project.currentRevision
        if thumbnailRevision(for: opened.project) != revision {
            try? updateThumbnail(for: opened.project, with: opened.frame, revision: revision)
        }
        return opened
    }

    func restoreProject(
        from source: URL, coordinator: NSFileCoordinator = NSFileCoordinator(),
        reusing cachedPreview: consuming VerifiedProjectPreview? = nil
    ) throws -> (project: MobileProject, opened: OpenProject?) {
        try Task.checkCancellation()
        let files = FileManager.default
        try files.createDirectory(at: projects, withIntermediateDirectories: true)
        let name = "\(UUID().uuidString).photoproj"
        let destination = projects.appending(path: name, directoryHint: .isDirectory)
        let staging = PortableProject.stagingRoot.appending(path: "Restore-\(name)", directoryHint: .isDirectory)
        defer { try? files.removeItem(at: staging) }

        var coordinationError: NSError?
        var result: Result<Void, Error>?
        coordinator.coordinate(readingItemAt: source, options: .withoutChanges, error: &coordinationError) { url in
            result = Result { try PortableProject.copy(from: url, to: staging) }
        }
        try Task.checkCancellation()
        if let coordinationError { throw coordinationError }
        guard let result else { throw ProjectTransferError.invalidPackage }
        try result.get()
        let opened: OpenProject
        do {
            opened = try decodeProject(staging, reusing: consume cachedPreview)
        } catch ProjectTransferError.rawDecoderUnavailable {
            let manifest = try readManifest(in: staging)
            guard manifest.source == .raw, AppleImageDecoder.isRaw(URL(fileURLWithPath: manifest.originalPath)) else {
                throw ProjectTransferError.invalidPackage
            }
            // The portable copy has already passed original, LUT, mask, and history verification.
            let project = try summary(for: staging, at: destination)
            try Task.checkCancellation()
            try files.moveItem(at: staging, to: destination)
            try finishRestore(project)
            return (project, nil)
        }
        try Task.checkCancellation()
        let project = MobileProject(directory: destination, name: opened.project.name,
                                    modified: opened.project.modified, thumbnail: thumbnailURL(for: destination),
                                    source: opened.project.source, canCreateFullRAWProject: opened.project.canCreateFullRAWProject)
        try opened.session.publishStagedProject(to: destination)
        try? updateThumbnail(for: project, with: opened.frame, revision: opened.inspection.project.currentRevision)
        // The stored snapshot now includes the library path. A read failure should not undo publication.
        let inspection = (try? opened.session.inspectRecent()) ?? opened.inspection
        try finishRestore(project)
        return (project, OpenProject(project: project, session: opened.session, inspection: inspection,
                                     frame: opened.frame, originalVersion: opened.originalVersion,
                                     verifiedOriginalDigest: opened.inspection.project.originalSha256))
    }

    private func finishRestore(_ project: MobileProject) throws {
        if Task.isCancelled {
            discardImport(project)
            throw CancellationError()
        }
    }

    func prepareProjectCopy(_ project: MobileProject) throws -> URL {
        let staging = PortableProject.stagingRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let copy = staging.appending(path: "\(project.name).photoproj", directoryHint: .isDirectory)
        do {
            try PortableProject.copy(from: project.directory, to: copy)
            try Task.checkCancellation()
            return copy
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
    }

    private func decodeProject(
        _ directory: URL, reusing cachedPreview: consuming VerifiedProjectPreview? = nil
    ) throws -> OpenProject {
        var reusable = consume cachedPreview
        if let cached = reusable, let session = try cached.session.openVerifiedCopy(
            at: directory, originalSha256: cached.originalDigest
        ) {
            return try open(directory: directory, session: session, reusing: cached)
        }
        // Release the cache before a cold decode can allocate another full-size RAW buffer.
        reusable = nil
        let manifest = try readManifest(in: directory)
        let session = try AppleImageDecoder.open(input: directory.appending(path: manifest.originalPath),
                                                 project: directory, importing: false, decoder: manifest.decoder)
            ?? RustSession.open(projectDir: directory)
        return try open(directory: directory, session: session)
    }

    private func open(
        directory: URL, session: RustSession, reusing cachedPreview: VerifiedProjectPreview? = nil
    ) throws -> OpenProject {
        let inspection = try session.inspectRecent()
        let recipe = inspection.project.recipe
        let frame: CGImage
        if let cachedPreview, cachedPreview.recipe == recipe {
            frame = cachedPreview.frame
        } else {
            frame = try session.renderPreview(recipe: recipe, maxEdge: OpenProject.previewMaxEdge)
        }
        let original = directory.appending(path: inspection.project.originalPath)
        let version = inspection.project.portable ? ProjectFileVersion(original) : nil
        return OpenProject(project: try summary(for: directory), session: session, inspection: inspection, frame: frame,
                           originalVersion: version, verifiedOriginalDigest: nil)
    }

    private struct Manifest: Decodable {
        let formatVersion: UInt32
        let originalPath: String
        let originalSha256: String
        let portable: Bool
        let classification: String
        let decoder: String

        var source: MobileProject.Source {
            switch classification {
            case "linearRaw", "mosaicRaw": .raw
            case "embeddedPreview": .embeddedPreview
            default: .other
            }
        }

        var canCreateFullRAWProject: Bool {
            PortableProject.supportedVersions.contains(formatVersion) && portable && source == .embeddedPreview
        }
    }

    func original(for project: MobileProject) throws -> (file: URL, digest: String) {
        let manifest = try readManifest(in: project.directory)
        guard manifest.portable else { throw ProjectTransferError.needsPortableCopy }
        let file = try PortableProject.originalFile(in: project.directory, relativePath: manifest.originalPath)
        return (file, manifest.originalSha256)
    }

    private func readManifest(in directory: URL) throws -> Manifest {
        try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: directory.appending(path: "manifest.json")))
    }

    private func summary(for directory: URL, at destination: URL? = nil) throws -> MobileProject {
        let manifest = directory.appending(path: "manifest.json")
        let info = try readManifest(in: directory)
        let time = try manifest.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
        let projectDirectory = destination ?? directory
        return MobileProject(
            directory: projectDirectory, name: URL(fileURLWithPath: info.originalPath).deletingPathExtension().lastPathComponent,
            modified: time, thumbnail: thumbnailURL(for: projectDirectory), source: info.source,
            canCreateFullRAWProject: info.canCreateFullRAWProject
        )
    }

    private func thumbnailURL(for directory: URL) -> URL {
        thumbnails.appending(path: directory.deletingPathExtension().lastPathComponent + ".jpg")
    }

    func thumbnailRevision(for project: MobileProject) -> UInt64? {
        guard let source = CGImageSourceCreateWithURL(project.thumbnail as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let revision = exif[kCGImagePropertyExifUserComment] as? String else { return nil }
        return UInt64(revision)
    }

    static func loadThumbnail(at url: URL) async -> CGImage? {
        let decode = Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard !Task.isCancelled,
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailMaxEdge,
                kCGImageSourceShouldCacheImmediately: true
            ] as CFDictionary)
        }
        return await withTaskCancellationHandler { await decode.value } onCancel: { decode.cancel() }
    }

    func updateThumbnail(for project: MobileProject, with frame: CGImage, revision: UInt64) throws {
        let scale = min(1, Double(Self.thumbnailMaxEdge) / Double(max(frame.width, frame.height)))
        let width = max(1, Int(Double(frame.width) * scale))
        let height = max(1, Int(Double(frame.height) * scale))
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
        context?.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context?.makeImage() else { return }
        try writeThumbnail(for: project, image: image, metadata: [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: String(revision)]
        ])
    }

    private func writeThumbnail(for project: MobileProject, image: CGImage, metadata: [CFString: Any]) throws {
        try FileManager.default.createDirectory(at: thumbnails, withIntermediateDirectories: true)
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        var properties = metadata
        properties[kCGImageDestinationLossyCompressionQuality] = 0.82
        CGImageDestinationAddImage(output, image, properties as CFDictionary)
        if CGImageDestinationFinalize(output) { try (data as Data).write(to: project.thumbnail, options: .atomic) }
    }
}

actor ProjectOpener {
    private struct WarmProject {
        let project: MobileProject
        let session: RustSession
        let info: ProjectInspect
        let originalVersion: ProjectFileVersion
        let frame: CGImage?
        let verifiedOriginalDigest: String?
    }

    let library: ProjectLibrary
    private var warmProject: WarmProject?
    private var warmExpiry: Task<Void, Never>?

    init(library: ProjectLibrary) { self.library = library }

    func importFile(_ url: URL, scoped: Bool, recordTiming: ImportTiming? = nil) throws -> OpenProject {
        try withImportSource(url, scoped: scoped) {
            try library.create(from: url, recordTiming: recordTiming)
        }
    }

    func createFullRAWProject(from project: MobileProject) throws -> OpenProject {
        discardWarmProject()
        return try library.createFullRAWProject(from: project)
    }

    func createEmbeddedPreviewProject(from project: MobileProject) throws -> OpenProject {
        discardWarmProject()
        return try library.createEmbeddedPreviewProject(from: project)
    }

    func importCameraPhoto(_ photo: ReceivedCameraPhoto) async throws -> MobileProject {
        try Task.checkCancellation()
        discardWarmProject()
        let staged = await photo.preparation?.value
        try Task.checkCancellation()
        if let version = photo.fileVersion, ProjectFileVersion(photo.file) != version {
            throw ProjectTransferError.checksumMismatch
        }
        if let staged, let project = try library.publishCameraProject(photo, staged: staged) { return project }
        return try importIntoLibrary(photo.file, scoped: false)
    }

    func importIntoLibrary(_ url: URL, scoped: Bool) throws -> MobileProject {
        try withImportSource(url, scoped: scoped) {
            let imported = try library.createLibraryItem(from: url)
            let original = imported.project.directory.appending(path: imported.info.originalPath)
            remember(project: imported.project, session: imported.session, info: imported.info,
                     originalVersion: ProjectFileVersion(original), frame: nil)
            return imported.project
        }
    }

    func restoreProject(_ url: URL) async throws -> (project: MobileProject, needsRAWDecoder: Bool) {
        let reading = ProjectFileRead()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let restored = try library.restoreProject(from: url, coordinator: reading.coordinator,
                                                      reusing: takeVerifiedPreview())
            if let opened = restored.opened { remember(opened) }
            return (restored.project, restored.opened == nil)
        } onCancel: {
            reading.coordinator.cancel()
        }
    }

    private func takeVerifiedPreview() -> VerifiedProjectPreview? {
        defer { discardWarmProject() }
        guard let cached = warmProject, let digest = cached.verifiedOriginalDigest, let frame = cached.frame,
              digest == cached.info.originalSha256,
              cached.originalVersion == ProjectFileVersion(cached.project.directory.appending(path: cached.info.originalPath))
        else { return nil }
        return VerifiedProjectPreview(session: cached.session, originalDigest: digest, recipe: cached.info.recipe,
                                      frame: frame)
    }

    func prepareProjectCopy(_ project: MobileProject) throws -> URL {
        try library.prepareProjectCopy(project)
    }

    func discardProjectCopy(_ copy: URL) {
        try? FileManager.default.removeItem(at: copy.deletingLastPathComponent())
    }

    private func withImportSource<Result>(_ url: URL, scoped: Bool, _ body: () throws -> Result) throws -> Result {
        try Task.checkCancellation()
        discardWarmProject()
        let accessed = scoped && url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    func resume(_ project: MobileProject) throws -> OpenProject {
        try Task.checkCancellation()
        if let cached = warmProject, cached.project.id == project.id {
            discardWarmProject()
            if let inspection = try? cached.session.inspectRecent(),
               inspection.project == cached.info,
               cached.originalVersion == ProjectFileVersion(project.directory.appending(path: inspection.project.originalPath)) {
                let frame = try cached.frame ?? cached.session.renderPreview(
                    recipe: inspection.project.recipe, maxEdge: OpenProject.previewMaxEdge
                )
                return OpenProject(project: project, session: cached.session, inspection: inspection,
                                   frame: frame, originalVersion: cached.originalVersion,
                                   verifiedOriginalDigest: cached.verifiedOriginalDigest)
            }
        } else {
            discardWarmProject()
        }
        return try library.open(project: project)
    }

    func remember(_ project: OpenProject) {
        remember(project: project.project, session: project.session, info: project.inspection.project,
                 originalVersion: project.originalVersion, frame: project.frame,
                 verifiedOriginalDigest: project.verifiedOriginalDigest)
    }

    private func remember(project: MobileProject, session: RustSession, info: ProjectInspect,
                          originalVersion: ProjectFileVersion?, frame: CGImage?, verifiedOriginalDigest: String? = nil) {
        discardWarmProject()
        // Retain one session briefly. Limit newly eligible raster images to smaller files.
        let pixelLimit: UInt64 = info.isRaw ? 36_000_000 : 8_000_000
        guard info.portable, UInt64(info.width) * UInt64(info.height) <= pixelLimit, let originalVersion else { return }
        warmProject = WarmProject(project: project, session: session, info: info, originalVersion: originalVersion,
                                  frame: frame, verifiedOriginalDigest: verifiedOriginalDigest)
        warmExpiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(15)) }
            catch { return }
            await self?.expireWarmProject()
        }
    }

    private func expireWarmProject() {
        if !Task.isCancelled { discardWarmProject() }
    }

    func discardWarmProject() {
        warmExpiry?.cancel()
        warmExpiry = nil
        warmProject = nil
    }

    func discardImport(_ project: MobileProject) {
        if warmProject?.project.id == project.id { discardWarmProject() }
        library.discardImport(project)
    }

    func remove(_ project: MobileProject) throws {
        if warmProject?.project.id == project.id { discardWarmProject() }
        try library.remove(project)
    }
}
