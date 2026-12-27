import Darwin
import Foundation
import Observation

/// Deletion marks live only for this run. Neither a low rating nor a technical
/// warning can create one. The only file targets are the recorded imports.
@MainActor
@Observable
final class LibraryDeletion {
    private enum Problem: Error {
        case unavailable, unsafe, portable, changed, shared, library
    }

    // Recheck the file identity and both timestamps at confirmation. A card
    // may have been replaced or the file edited while the user was browsing.
    struct File: Identifiable, Hashable, Sendable {
        let url: URL
        var id: String { url.path }
        var cacheVersion: String { "\(device):\(inode):\(size):\(modified):\(changed)" }
        private let device: dev_t
        private let inode: ino_t
        private let size: off_t
        private let modified: Int
        private let changed: Int

        init(_ path: String, checkParents: Bool = true) throws {
            guard path.hasPrefix("/"), !path.contains("\0"), !path.split(separator: "/").contains("..") else {
                throw Problem.unsafe
            }
            url = URL(fileURLWithPath: path, isDirectory: false)
            var info = stat()
            guard lstat(path, &info) == 0 else { throw Problem.unavailable }
            guard info.st_mode & S_IFMT == S_IFREG else { throw Problem.unsafe }
            // Indexing needs just one stat per file. Do the more expensive parent
            // checks before a mark and again before each confirmed file action.
            if checkParents {
                let resolved = url.resolvingSymlinksInPath()
                guard resolved.path == url.standardizedFileURL.path,
                      !resolved.pathComponents.contains(where: { $0.lowercased().hasSuffix(".photoproj") }) else {
                    throw Problem.unsafe
                }
            }
            device = info.st_dev
            inode = info.st_ino
            size = info.st_size
            modified = info.st_mtimespec.tv_sec &* 1_000_000_000 &+ info.st_mtimespec.tv_nsec
            changed = info.st_ctimespec.tv_sec &* 1_000_000_000 &+ info.st_ctimespec.tv_nsec
        }

        func verify() throws {
            guard try Self(id) == self else { throw Problem.changed }
        }
    }

    struct Mark: Identifiable, Sendable {
        let entry: FavoritePhotoEntry
        var id: String { entry.primaryPath }
        var files: [File]
        var failure: String?

        func matches(_ current: FavoritePhotoEntry) -> Bool {
            current.primaryPath == id && current.companionPath == entry.companionPath &&
                current.importBatchID == entry.importBatchID
        }
    }

    private(set) var generation: UInt64 = 0
    private var marks: [String: Mark] = [:] {
        didSet {
            markedPaths = Set(marks.keys)
            generation &+= 1
        }
    }
    private(set) var markedPaths = Set<String>()
    private(set) var isRunning = false
    var pending: [Mark] { marks.values.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending } }

    func toggle(_ photo: LibraryPhoto) throws {
        guard !isRunning else { throw CocoaError(.fileLocking) }
        guard let entry = photo.imported else { throw Problem.unsafe }
        if marks[entry.primaryPath] != nil {
            unmark(entry.primaryPath)
            return
        }
        marks[entry.primaryPath] = try Self.verifiedMark(for: photo)
    }

    nonisolated static func verifiedMark(for photo: LibraryPhoto) throws -> Mark {
        guard let entry = photo.imported else { throw Problem.unsafe }
        guard !photo.isPortableCopy, photo.primaryURL.path == photo.id else { throw Problem.portable }
        guard photo.id == entry.primaryURL.standardizedFileURL.path else { throw Problem.unsafe }
        // A path may now refer to different bytes than the photo the user reviewed.
        // Do not acquire a fresh identity here. Use the one from the library snapshot.
        let files = photo.sourceFiles
        guard photo.isAvailable, files.map(\.id) == [entry.primaryPath, entry.companionPath].compactMap({ $0 }) else {
            throw Problem.unavailable
        }
        if let companion = entry.companionPath {
            let url = URL(fileURLWithPath: companion, isDirectory: false)
            guard entry.isRawJpegPair, entry.isRaw,
                  url.deletingLastPathComponent() == entry.primaryURL.deletingLastPathComponent(),
                  ["jpg", "jpeg", "heic", "heif", "hif"].contains(url.pathExtension.lowercased()) else {
                throw Problem.unsafe
            }
        }
        for file in files { try file.verify() }
        return Mark(entry: entry, files: files)
    }

    /// Rebuild the observed set of paths just once after a selection change.
    func updateMarks(removing paths: Set<String>, adding additions: [Mark]) {
        guard !isRunning, !markedPaths.isDisjoint(with: paths) || !additions.isEmpty else { return }
        var next = marks
        for path in paths { next.removeValue(forKey: path) }
        for mark in additions { next[mark.id] = mark }
        marks = next
    }

    func marks(for paths: Set<String>) -> [Mark] {
        paths.compactMap { marks[$0] }
    }

    /// Hold the queue while the paired picks file is restored. Re-adding a pending mark requires
    /// the original file identity. Undo never grants permission for any file operation.
    func restoreMarks(_ previous: [Mark], for paths: Set<String>, after version: UInt64,
                      restoringPicks: () async throws -> Void) async throws {
        guard !isRunning, version == generation else { throw CocoaError(.fileLocking) }
        isRunning = true
        defer { isRunning = false }
        if !previous.isEmpty {
            try await Task.detached(priority: .userInitiated) {
                for mark in previous { for file in mark.files { try file.verify() } }
            }.value
        }
        try await restoringPicks()
        guard !paths.isEmpty else { return }
        var next = marks
        for path in paths { next.removeValue(forKey: path) }
        for mark in previous { next[mark.id] = mark }
        marks = next
    }

    func unmark(_ path: String) {
        if !isRunning { marks.removeValue(forKey: path) }
    }

    func clear() {
        if !isRunning { marks.removeAll() }
    }

    func reconcile(_ entries: [FavoritePhotoEntry]) {
        guard !isRunning, !marks.isEmpty else { return }
        let valid = Set(entries.lazy.filter { self.marks[$0.primaryPath]?.matches($0) == true }.map(\.primaryPath))
        if valid != markedPaths { marks = marks.filter { valid.contains($0.key) } }
    }

    nonisolated static func message(for error: Error, language: AppLanguage) -> String {
        let zh = language == .zhCN
        switch error as? Problem {
        case .unavailable: return zh ? "原片或配对文件不可用。请检查设备连接。" : "An original or companion is unavailable. Check the drive."
        case .unsafe: return zh ? "只能删除已导入的原片，不能删除链接或项目内文件。" : "Only imported originals can be removed. Links and project files are protected."
        case .portable: return zh ? "当前显示的是便携项目副本，不能据此删除磁盘原片。" : "You’re viewing a portable project copy. The original cannot be marked from this view."
        case .changed: return zh ? "文件或导入记录已变化。请刷新图库，重新核对并标记。" : "The file or import changed. Refresh the library, review the photo and mark it again."
        case .shared: return zh ? "另一条导入记录也在使用此文件，已跳过。" : "Skipped because another import uses this file."
        case .library: return zh ? "文件已处理，移除导入记录失败。请重试。" : "File actions finished. Retry removing the import record."
        case nil: return error.localizedDescription
        }
    }

    /// Preflight the whole pair, then process its companion first. On a partial
    /// failure the primary stays available and only unfinished files can be retried.
    func apply(_ action: RejectedDeletionAction, to library: FavoritePhotoLibrary, language: AppLanguage) async -> Bool {
        guard !isRunning else { return false }
        if action == .keepUntouched { clear(); return true }
        guard !marks.isEmpty else { return true }
        isRunning = true
        defer { isRunning = false }
        let entries = library.entries
        let picks = library.pickedPaths
        let result = await Task.detached(priority: .userInitiated) { [marks] in
            let current = Dictionary(grouping: entries, by: \.primaryPath)
            var references = [String: Int]()
            for entry in entries {
                references[entry.primaryPath, default: 0] += 1
                if let companion = entry.companionPath { references[companion, default: 0] += 1 }
            }
            var result = marks
            for (path, var mark) in marks {
                do {
                    guard let entry = current[path]?.first, mark.matches(entry), !picks.contains(path) else {
                        throw Problem.changed
                    }
                    for file in mark.files {
                        guard references[file.id] == 1 else { throw Problem.shared }
                        try file.verify()
                    }
                    while let file = mark.files.last {
                        try file.verify()
                        switch action {
                        case .moveToTrash:
                            try FileManager.default.trashItem(at: file.url, resultingItemURL: nil)
                        case .permanentlyDelete:
                            // Never recurse if a directory replaces the reviewed file.
                            guard unlink(file.id) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                        case .keepUntouched: break
                        }
                        mark.files.removeLast()
                    }
                    mark.failure = nil
                } catch {
                    mark.failure = Self.message(for: error, language: language)
                }
                result[path] = mark
            }
            return result
        }.value

        let completed = Set(result.values.lazy.filter { $0.failure == nil }.map(\.id))
        library.removeMatching(paths: completed)
        let stale = completed.intersection(library.entries.lazy.map(\.primaryPath))
        var remaining = result.filter { $0.value.failure != nil }
        for path in stale {
            remaining[path] = result[path]
            remaining[path]?.failure = Self.message(for: Problem.library, language: language)
        }
        marks = remaining
        return marks.isEmpty
    }
}
