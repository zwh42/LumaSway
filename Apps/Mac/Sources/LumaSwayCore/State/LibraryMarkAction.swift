import Foundation

enum LibraryMarkAction: Equatable, Sendable {
    case pick, deletion, clearFlags
    case rating(UInt8), adjustRating(Int)

    func newRating(from current: UInt8) -> UInt8? {
        switch self {
        case .rating(let stars): return stars <= 5 ? stars : nil
        case .adjustRating(let step): return UInt8(clamping: min(5, Int(current) + max(-5, min(5, step))))
        default: return nil
        }
    }
}

/// One session-only undo point. Imports created by the first mark remain in the library.
struct BulkMarkUndo {
    let action: LibraryMarkAction
    let changedCount: Int
    let picked: Bool?
    let flagged: Bool
    fileprivate let original: FavoritePhotoLibrary.Marks
    fileprivate let queue: [LibraryDeletion.Mark]
    fileprivate let paths: Set<String>
    fileprivate let marksVersion: UInt64
    fileprivate let queueVersion: UInt64

    func message(_ language: AppLanguage) -> String {
        let zh = language == .zhCN
        let n = changedCount
        switch action {
        case .pick:
            if picked == true { return zh ? "已给 \(n) 张加爱心" : "Picked \(n) photos" }
            return zh ? "已从 \(n) 张移除爱心" : "Unpicked \(n) photos"
        case .deletion:
            if flagged { return zh ? "已标记 \(n) 张待删除，原片保留" : "Marked \(n) for deletion. Originals kept." }
            return zh ? "已取消 \(n) 张待删除标记" : "Unmarked \(n) photos"
        case .clearFlags: return zh ? "已清除 \(n) 张的标记" : "Cleared flags on \(n) photos"
        case .rating(let stars):
            if stars == 0 { return zh ? "已清除 \(n) 张的星级" : "Cleared ratings on \(n) photos" }
            return zh ? "已将 \(n) 张设为 \(stars) 星" : "Rated \(n) photos \(stars)★"
        case .adjustRating: return zh ? "已调整 \(n) 张的星级" : "Adjusted \(n) ratings"
        }
    }
}

extension LibraryBrowser {
    var bulkMarkUndo: BulkMarkUndo? {
        guard let undo = lastBulkMark, undo.marksVersion == imports.reviewGeneration,
              undo.queueVersion == deletion.generation else { return nil }
        return undo
    }

    func undoBulkMark() async throws {
        guard let undo = bulkMarkUndo else { return }
        try await deletion.restoreMarks(undo.queue, for: undo.paths, after: undo.queueVersion) {
            try await imports.restoreReviewMarks(undo.original, after: undo.marksVersion)
        }
        lastBulkMark = nil
        refreshAfterBulkMark([:])
    }

    /// Capture the target rows before changing any memberships. A mixed
    /// selection turns the requested flag on, a unanimous one turns it off.
    func applyMark(_ action: LibraryMarkAction, to photos: [LibraryPhoto]) async throws {
        guard !deletion.isRunning else { throw CocoaError(.fileLocking) }
        var seen = Set<String>()
        var targets = photos.filter { $0.canReview && seen.insert($0.id).inserted }
        var picked: Bool?
        var markForDeletion = false
        switch action {
        case .pick:
            let select = targets.contains { !isPicked($0) }
            targets.removeAll { isPicked($0) == select }
            picked = select
        case .deletion:
            markForDeletion = targets.contains { $0.canMarkForDeletion && !isMarked($0) }
            targets.removeAll { markForDeletion ? !$0.canMarkForDeletion || isMarked($0) : !isMarked($0) }
            picked = false
        case .clearFlags:
            targets.removeAll { !isPicked($0) && !isMarked($0) }
            picked = false
        case .rating, .adjustRating:
            targets.removeAll {
                let current = rating(for: $0)
                return action.newRating(from: current).map { $0 == current } ?? true
            }
        }
        guard !targets.isEmpty else { return }

        let references = try await imports.referenceProjectPhotos(targets.filter { $0.imported == nil })
        // References are already saved even if a device disconnects during
        // verification or the separate picks file cannot be written.
        defer { refreshAfterBulkMark(references) }
        for index in targets.indices {
            guard let entry = references[targets[index].id] else { continue }
            targets[index].imported = entry
            targets[index].id = entry.primaryPath
        }
        var additions: [LibraryDeletion.Mark] = []
        if markForDeletion {
            additions = try await Task.detached(priority: .userInitiated) { [targets] in
                try targets.map { try LibraryDeletion.verifiedMark(for: $0) }
            }.value
        }
        let entries = targets.compactMap(\.imported)
        var ratings = [String: UInt8]()
        if picked == nil {
            for entry in entries { ratings[entry.primaryPath] = action.newRating(from: imports.rating(for: entry)) }
        }
        let previous = imports.marks
        let paths = picked == nil ? Set<String>() : Set(entries.map(\.primaryPath))
        let pending = deletion.marks(for: paths)
        // Commit the deletion queue only after the picks file is safe on
        // disk. A failed save must never overlap picks and pending deletion.
        try await imports.updateReviewMarks(for: entries, picked: picked, ratings: ratings)
        if picked != nil {
            deletion.updateMarks(removing: paths, adding: additions)
        }
        if photos.count > 1 {
            lastBulkMark = BulkMarkUndo(action: action, changedCount: entries.count, picked: picked, flagged: markForDeletion,
                                        original: previous, queue: pending, paths: paths,
                                        marksVersion: imports.reviewGeneration, queueVersion: deletion.generation)
        }
    }
}
