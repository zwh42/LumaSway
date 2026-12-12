import AppKit
import Observation
import UniformTypeIdentifiers

/// A direct library import records the chosen originals without starting or
/// replacing the current review session.
@MainActor
@Observable
final class LibraryImport {
    struct Result: Identifiable, Equatable, Sendable {
        let id = UUID()
        let added: Int
        let updated: Int
        let errors: [String]
    }

    private(set) var progress: PhotoImportProgress?
    private(set) var sourceName: String?
    var isRunning: Bool { progress != nil }
    var result: Result?

    func choosePhotos(library: FavoritePhotoLibrary, language: AppLanguage) {
        guard !isRunning else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image, .rawImage]
        panel.prompt = language == .zhCN ? "导入" : "Import"
        panel.message = language == .zhCN
            ? "选择照片或文件夹。原片留在原处，导入后可在图库选片。要复制原片，请用「存储卡与文件夹导入」。"
            : "Choose photos or folders. Originals stay in place. Pick photos in the library after import. To copy originals, use Card & Folder Import."
        if panel.runModal() == .OK { start(urls: panel.urls, library: library, language: language) }
    }

    func start(urls: [URL], library: FavoritePhotoLibrary, language: AppLanguage) {
        guard !isRunning else { return }
        result = nil
        progress = PhotoImportProgress(.reading)
        Task {
            defer {
                progress = nil
                sourceName = nil
            }
            let selection = await Task.detached(priority: .userInitiated) {
                Self.sources(for: urls)
            }.value
            var errors = selection.errors
            var photos: [IngestPhotoItem] = []
            for source in selection.sources {
                sourceName = source.directory.lastPathComponent
                let reading = PhotoImportProgress(.reading)
                progress = reading
                let onRead = reading.callback
                do {
                    let catalog = try await Task.detached(priority: .userInitiated) {
                        try RustSession.ingestScan(
                            sourceDir: source.directory,
                            options: ScanOptions(recursive: source.files == nil, metadataOnly: true),
                            selectedFiles: source.files, progress: onRead
                        )
                    }.value
                    photos.append(contentsOf: catalog.items)
                } catch {
                    errors.append("\(source.directory.lastPathComponent) · \(error.localizedDescription)")
                }
            }
            sourceName = nil
            var counts = (added: 0, updated: 0)
            if !photos.isEmpty {
                let saving = PhotoImportProgress(.saving, total: photos.count)
                progress = saving
                do {
                    #if LUMASWAY_MAC_APP_STORE
                    await StoreFileAccess.shared.remember(urls)
                    #endif
                    // Scan IDs are local to each folder. Save once, keyed by the
                    // actual paths, without applying any review decisions.
                    counts = try await library.importFavorites(
                        items: photos, decisions: [:], sourceDir: nil, groups: [], progress: saving.callback
                    )
                } catch {
                    errors.append(error.localizedDescription)
                }
            } else if errors.isEmpty {
                errors.append(language == .zhCN
                    ? "没有找到支持的照片。请选择 RAW、JPEG、HEIC 等照片或包含照片的文件夹。"
                    : "No supported photos found. Choose RAW, JPEG or HEIC photos, or a folder containing photos.")
            }
            result = Result(added: counts.added, updated: counts.updated, errors: errors)
        }
    }

    private struct Source: Sendable {
        let directory: URL
        var files: [URL]?
    }

    /// A folder selection takes precedence over individual files in it.
    /// For file selections, pass only those files to Rust before pairing.
    private nonisolated static func sources(for urls: [URL]) -> (sources: [Source], errors: [String]) {
        var sources: [String: Source] = [:]
        var errors: [String] = []
        for url in urls where url.isFileURL {
            let path = url.resolvingSymlinksInPath().standardizedFileURL
            do {
                let properties = try path.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
                if properties.isDirectory == true {
                    sources[path.path] = Source(directory: path, files: nil)
                } else if properties.isRegularFile == true {
                    let parent = path.deletingLastPathComponent()
                    sources[parent.path, default: Source(directory: parent, files: [])].files?.append(path)
                }
            } catch {
                errors.append("\(path.lastPathComponent) · \(error.localizedDescription)")
            }
        }
        return (sources.values.sorted { $0.directory.path < $1.directory.path }, errors)
    }
}
