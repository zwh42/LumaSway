import Foundation

/// Explicit imports retain their source identity. A project-only portable
/// photo becomes a reference to the reviewed package copy on first mark.
struct LibraryPhoto: Identifiable, Equatable, Sendable {
    var id: String
    let primaryURL: URL
    let previewURL: URL
    let displayName: String
    let isRaw: Bool
    let isRawJpegPair: Bool
    var imported: FavoritePhotoEntry?
    let projectURL: URL?
    let isEdited: Bool
    let isAvailable: Bool
    let folderURL: URL
    /// File identities at the time of indexing, in primary / companion order.
    /// A missing stamp must never authorize a later file at the same path.
    var sourceFiles: [LibraryDeletion.File] = []
    /// A package copy has its own preview cache key, never deletion authority.
    var portableFile: LibraryDeletion.File?
    var isPortableCopy: Bool { portableFile != nil || imported?.portableProjectPath != nil }
    var previewFiles: [LibraryDeletion.File] { portableFile.map { [$0] } ?? sourceFiles }

    /// Existing picks and ratings remain editable while an imported volume is offline.
    var canReview: Bool { imported != nil || (isAvailable && projectURL != nil) }

    var canMarkForDeletion: Bool {
        isAvailable && !isPortableCopy && primaryURL.path == id &&
            sourceFiles.count == (imported?.companionPath == nil ? 1 : 2) &&
            sourceFiles.first?.id == (imported?.primaryPath ?? id) &&
            !primaryURL.pathComponents.contains { $0.lowercased().hasSuffix(".photoproj") }
    }

    var typeName: String {
        if isRaw { return "RAW" }
        switch primaryURL.pathExtension.uppercased() {
        case "JPG", "JPEG", "JPE": return "JPEG"
        case "HEIC", "HEIF", "HIF": return "HEIF"
        case "TIF", "TIFF": return "TIFF"
        case "": return "—"
        case let ext: return ext
        }
    }
}

/// A read-only snapshot. Only the application's own Projects directory is listed.
/// External projects and source photos are looked up individually by known path.
enum PhotoLibraryIndex {
    private struct Manifest: Decodable {
        let originalPath: String
        let portable: Bool
        let currentRevision: UInt64
        let classification: String?
    }

    private struct Project {
        let url: URL
        let source: URL
        let portableCopy: URL?
        let modified: Date
        let edited: Bool
        let raw: Bool
    }

    static func load(
        imports: [FavoritePhotoEntry], recent: [RecentProject], originals: [URL: URL] = [:],
        projectsRoot: URL? = nil
    ) async -> [LibraryPhoto] {
        let task = Task.detached(priority: .userInitiated) {
            let manager = FileManager.default
            let root = projectsRoot ?? manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
                .first?.appendingPathComponent("LumaSway/Projects", isDirectory: true)
            var urls = recent.map(\.url)
            // Keep referenced portable projects available after they age out
            // of Recents. Their saved copy, never a card path, owns the marks.
            let portableProjects = Set(imports.compactMap(\.portableProjectPath))
            urls.append(contentsOf: portableProjects.sorted().map { URL(fileURLWithPath: $0, isDirectory: true) })
            #if LUMASWAY_MAC_APP_STORE
            await StoreFileAccess.shared.restore(urls.map(\.path))
            #endif
            if let root, root.isFileURL, isDirectory(root),
               let local = try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
                urls.append(contentsOf: local.filter { $0.pathExtension.lowercased() == "photoproj" })
            }
            var sources: [String: URL] = [:]
            for (project, original) in originals where project.isFileURL && original.isFileURL {
                sources[project.standardizedFileURL.path] = original.standardizedFileURL
            }

            let preferred = Set(recent.map { $0.url.standardizedFileURL.path })
            var seenProjects = Set<String>()
            var bySource: [String: Project] = [:]
            for candidate in urls {
                if Task.isCancelled { return [LibraryPhoto]() }
                guard candidate.isFileURL else { continue }
                let url = candidate.standardizedFileURL
                let original = portableProjects.contains(url.path) ? nil : sources[url.path]
                guard seenProjects.insert(url.path).inserted,
                      let project = readProject(url, original: original) else { continue }
                let key = project.source.path
                // Recents are ordered most-recent-first. Other versions compete by save date.
                if let previous = bySource[key],
                   preferred.contains(previous.url.path) || !newer(project, previous) { continue }
                bySource[key] = project
            }

            #if LUMASWAY_MAC_APP_STORE
            await StoreFileAccess.shared.restore(Array(bySource.keys) + imports.map(\.primaryPath) + imports.compactMap(\.companionPath))
            #endif
            var photos: [LibraryPhoto] = []
            var seenImports = Set<String>()
            for entry in imports {
                if Task.isCancelled { return [] }
                guard entry.primaryPath.hasPrefix("/"), !entry.primaryPath.contains("\0") else { continue }
                let url = entry.primaryURL.standardizedFileURL
                guard seenImports.insert(url.path).inserted else { continue }
                photos.append(photo(url, entry, bySource.removeValue(forKey: url.path)))
            }
            for project in bySource.values.sorted(by: newer) {
                if Task.isCancelled { return [] }
                photos.append(photo(project.source, nil, project))
            }
            return photos
        }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    private static func newer(_ lhs: Project, _ rhs: Project) -> Bool {
        lhs.modified == rhs.modified ? lhs.url.path < rhs.url.path : lhs.modified > rhs.modified
    }

    private static func isDirectory(_ url: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.type] as? FileAttributeType == .typeDirectory
    }

    private static func readProject(_ url: URL, original: URL?) -> Project? {
        let file = url.appendingPathComponent("manifest.json", isDirectory: false)
        guard isDirectory(url),
              let info = try? FileManager.default.attributesOfItem(atPath: file.path),
              info[.type] as? FileAttributeType == .typeRegular,
              let data = try? Data(contentsOf: file),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { return nil }

        let source: URL
        let portableCopy: URL?
        if manifest.portable {
            guard let copy = try? MacAppleImageDecoder.portableOriginal(in: url, path: manifest.originalPath) else {
                return nil
            }
            // A later shoot can reuse a card path. Keep a visibly changed
            // source separate from the saved version, even with the same name.
            if let original, let originalSize = try? original.resourceValues(forKeys: [.fileSizeKey]).fileSize,
               let copySize = try? copy.resourceValues(forKeys: [.fileSizeKey]).fileSize, originalSize != copySize {
                source = copy
            } else {
                source = original ?? copy
            }
            portableCopy = copy
        } else {
            let path = manifest.originalPath
            guard path.hasPrefix("/"), !path.contains("\0"), !path.split(separator: "/").contains("..") else { return nil }
            source = URL(fileURLWithPath: path, isDirectory: false).standardizedFileURL
            portableCopy = nil
        }
        return Project(
            url: url, source: source, portableCopy: portableCopy,
            modified: info[.modificationDate] as? Date ?? .distantPast, edited: manifest.currentRevision > 0,
            raw: manifest.classification == "mosaicRaw" || manifest.classification == "linearRaw"
        )
    }

    private static func photo(_ source: URL, _ entry: FavoritePhotoEntry?, _ project: Project?) -> LibraryPhoto {
        let copy = project?.portableCopy
        let available = (try? source.resourceValues(forKeys: [.isRegularFileKey, .isReadableKey]))
            .map { $0.isRegularFile == true && $0.isReadable == true } ?? false
        // A portable project always edits its own original. Preview those
        // same bytes even when a card is connected at the old path.
        let primary = copy ?? source
        var sourceFiles: [LibraryDeletion.File] = []
        // Record the identity before the first review action, even for a linked
        // project that has not been added to Imports yet.
        if copy == nil, entry?.portableProjectPath == nil,
           let original = try? LibraryDeletion.File(entry?.primaryPath ?? source.path, checkParents: false) {
            sourceFiles.append(original)
            if let companion = entry?.companionPath, let stamp = try? LibraryDeletion.File(companion, checkParents: false) {
                sourceFiles.append(stamp)
            }
        }
        let folder: URL
        if let entry, entry.portableProjectPath != nil {
            folder = URL(fileURLWithPath: entry.sourceFolder, isDirectory: true)
        } else if let project, copy == source {
            folder = project.url.deletingLastPathComponent()
        } else {
            folder = source.deletingLastPathComponent()
        }
        return LibraryPhoto(
            id: source.path, primaryURL: primary, previewURL: copy ?? entry?.previewURL ?? source,
            displayName: entry?.displayName ?? source.lastPathComponent,
            isRaw: entry?.isRaw == true || project?.raw == true || MacAppleImageDecoder.isRaw(primary),
            isRawJpegPair: entry?.isRawJpegPair ?? false, imported: entry, projectURL: project?.url,
            isEdited: project?.edited ?? false, isAvailable: available || copy != nil, folderURL: folder,
            sourceFiles: sourceFiles, portableFile: copy.flatMap { try? LibraryDeletion.File($0.path, checkParents: false) }
        )
    }
}
