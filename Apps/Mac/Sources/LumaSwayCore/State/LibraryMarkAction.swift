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

extension LibraryBrowser {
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
        // Commit the deletion queue only after the picks file is safe on
        // disk. A failed save must never overlap picks and pending deletion.
        try await imports.updateReviewMarks(for: entries, picked: picked, ratings: ratings)
        if picked != nil {
            deletion.updateMarks(removing: Set(entries.map(\.primaryPath)), adding: additions)
        }
    }
}
