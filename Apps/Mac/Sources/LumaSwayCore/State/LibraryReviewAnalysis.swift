import Foundation
import Observation

private extension LibraryPhoto {
    func displays(_ item: IngestPhotoItem) -> Bool {
        item.primaryPath == primaryURL.path && (item.companionPath ?? item.primaryPath) == previewURL.path
    }
}

extension PhotoGroup {
    // The engine can infer a bracket from aligned previews alone. Only the camera can record AEB.
    func hasBracketRecord(in members: [IngestPhotoItem]) -> Bool {
        kind == .bracket && members.contains {
            $0.metadata.releaseMode == .exposureBracketing || $0.metadata.exposureMode == 2
        }
    }

    func reviewLabel(_ language: AppLanguage, members: [IngestPhotoItem]) -> String {
        guard kind == .bracket, !hasBracketRecord(in: members) else { return label(language) }
        return language == .zhCN ? "亮度差异 · \(itemIds.count) 张" : "Luma variation · \(itemIds.count)"
    }
}

/// Paths identify library photos. The Rust scan's item and group IDs are local to one folder.
struct LibraryReviewResult: Sendable {
    let item: IngestPhotoItem
    let groupPhotos: [LibraryPhoto]
    let groupKind: GroupKind
    let hasBracketRecord: Bool

    func groupTitle(_ language: AppLanguage) -> String {
        if groupKind == .bracket, !hasBracketRecord {
            return language == .zhCN ? "亮度差异" : "Luma variation"
        }
        return groupKind.shortBadge(language)
    }

    let recommendedID: String?
    let isRecommended: Bool
    private let hint: (zh: String, en: String)?

    var groupCount: Int { groupPhotos.count }

    func guidance(_ language: AppLanguage) -> String? {
        language == .zhCN ? hint?.zh : hint?.en
    }

    /// Add landmarks for the displayed frame only. Mixing its Vision score with
    /// the other frames' Rust scores would bias the recommendation as we browse.
    func displayingFocus(_ detection: QualityTriage?) -> Self {
        var display = item
        if let detection {
            display.triage.eyePointNorm = detection.eyePointNorm
            display.triage.eyeDetail = detection.eyeDetail
            display.triage.subjectBoxNorm = detection.subjectBoxNorm ?? item.triage.subjectBoxNorm
        }
        // A saliency region covering the whole image is not a useful outline.
        if let box = display.triage.subjectBoxNorm, box.count == 4, box[2] * box[3] >= 0.95 {
            display.triage.subjectBoxNorm = nil
        }
        return Self(item: display, groupPhotos: groupPhotos, groupKind: groupKind, hasBracketRecord: hasBracketRecord,
                    recommendedID: recommendedID, isRecommended: isRecommended, hint: hint)
    }

    /// Explain the engine's choice using measured differences, without computing a second ranking.
    private static func guidance(for winner: IngestPhotoItem, peers: [IngestPhotoItem]) -> (zh: String, en: String) {
        let focus = winner.triage.focusRoiSharpness
        if let next = peers.map(\.triage.focusRoiSharpness).max(), focus > next + 2 {
            return ("推荐帧局部锐度 \(Int(focus.rounded()))，其余最高 \(Int(next.rounded()))。放大核对主体细节。",
                    "Local sharpness is \(Int(focus.rounded())) vs. \(Int(next.rounded())) for the next best. Zoom in to check detail.")
        }
        if !winner.triage.hasIssue(.motionBlur), peers.contains(where: { $0.triage.hasIssue(.motionBlur) }) {
            return ("同组有疑似运动模糊的照片，推荐帧未见此提示。请放大复核。",
                    "Some frames show possible motion blur. The suggested frame has no blur warning. Zoom in to check.")
        }
        let clipping: (IngestPhotoItem) -> Float = { $0.fingerprint.highlightClipPct + $0.fingerprint.shadowClipPct }
        if let next = peers.map(clipping).min(), clipping(winner) + 1 < next {
            return ("推荐帧预览中近白和近黑的总占比最低。请对照直方图检查细节。",
                    "The suggested preview has the fewest near-white and near-black pixels by percentage. Check the histogram.")
        }
        if peers.allSatisfy({ abs($0.triage.focusRoiSharpness - focus) < 2 &&
            abs($0.fingerprint.exposureScore - winner.fingerprint.exposureScore) < 2 }) {
            return ("组内局部锐度与曝光读数接近，建议比较构图和瞬间。",
                    "Focus and exposure are close. Compare framing and timing.")
        }
        return ("综合焦区锐度、画面清晰度与曝光推荐。请放大比较主体细节。",
                "Suggested by focus, overall sharpness and exposure. Zoom in to compare subject detail.")
    }

    static func results(_ catalog: IngestCatalog, photos: [String: LibraryPhoto], measured: Bool)
        -> [String: LibraryReviewResult] {
        let index = Dictionary(uniqueKeysWithValues: catalog.items.map { ($0.id, $0) })
        var results = [String: LibraryReviewResult]()
        for group in catalog.groups {
            if Task.isCancelled { break }
            let members = group.itemIds.compactMap { index[$0] }
            let groupPhotos = members.compactMap { photos[$0.primaryPath] }
            // A metadata-only cover is a placeholder. At least two actual previews must
            // be comparable before displaying a recommendation, including in a burst.
            let comparable = members.filter { $0.fingerprint.hasVisualFeatures && photos[$0.primaryPath] != nil }
            // A bracket's middle frame can make a useful stack cover, but is not necessarily the best shot.
            let recorded = group.hasBracketRecord(in: members)
            let winner = measured && comparable.count > 1 && group.kind != .bracket
                ? comparable.first { $0.id == group.recommendedCoverId } : nil
            let hint: (zh: String, en: String)?
            if group.kind == .bracket, measured, comparable.count > 1 {
                let zh = recorded ? "相机记录了包围曝光。请对比高光与暗部细节。" : "未读到相机的包围曝光标记，请逐张比较明暗细节。"
                let en = recorded ? "The camera recorded exposure bracketing. Compare highlight and shadow detail." :
                    "No camera bracketing tag. Compare the highlights and shadows in each frame."
                hint = (group.reasonZh + "。\n" + zh, group.reasonEn + ".\n" + en)
            } else {
                hint = winner.map { best in guidance(for: best, peers: comparable.filter { $0.id != best.id }) }
            }
            let recommendedID = winner.flatMap { photos[$0.primaryPath]?.id }
            for item in members {
                guard let photo = photos[item.primaryPath] else { continue }
                results[photo.id] = LibraryReviewResult(
                    item: item, groupPhotos: groupPhotos, groupKind: group.kind, hasBracketRecord: recorded,
                    recommendedID: recommendedID, isRecommended: recommendedID == photo.id, hint: hint
                )
            }
        }
        return results
    }

    fileprivate func updating(_ item: IngestPhotoItem) -> LibraryReviewResult {
        LibraryReviewResult(item: item, groupPhotos: groupPhotos, groupKind: groupKind, hasBracketRecord: hasBracketRecord,
                            recommendedID: nil, isRecommended: false, hint: nil)
    }
}

/// Review only the current collection without creating a card-import session or changing any marks.
@MainActor @Observable
final class LibraryReviewAnalysis {
    private(set) var running = false
    private var results = [String: LibraryReviewResult]()
    private var completed: [IngestCatalog] = []
    var hasCompletedReview: Bool { !completed.isEmpty }

    // Each folder reuses photo-00001. Namespace the review snapshot by library
    // identity so geometry can span folders without combining capture groups.
    func shortlistCatalog(for photos: [LibraryPhoto]) -> IngestCatalog? {
        guard !running, var merged = completed.first else { return nil }
        let visible = Dictionary(photos.filter(\.isAvailable).map { ($0.primaryURL.path, $0) },
                                 uniquingKeysWith: { a, _ in a })
        merged.items = []
        merged.groups = []
        merged.duplicateCheck = nil
        var seen = Set<String>()
        for part in completed.sorted(by: { $0.sourceDir < $1.sourceDir }) {
            var mapping = [String: String]()
            for var item in part.items {
                guard let photo = visible[item.primaryPath], photo.displays(item), seen.insert(photo.id).inserted else { continue }
                mapping[item.id] = photo.id
                item.id = photo.id
                merged.items.append(item)
            }
            for var group in part.groups {
                group.itemIds = group.itemIds.compactMap { mapping[$0] }
                guard let first = group.itemIds.first else { continue }
                group.id = first
                group.recommendedCoverId = mapping[group.recommendedCoverId] ?? first
                merged.groups.append(group)
            }
        }
        return merged.items.isEmpty ? nil : merged
    }
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    // Filters change the grouping and scan-local IDs, but measurements of a
    // particular imported file remain usable until the next library snapshot.
    @ObservationIgnored private var measurements = [String: IngestPhotoItem]()

    func result(for photo: LibraryPhoto) -> LibraryReviewResult? {
        guard photo.isAvailable, let result = results[photo.id], photo.displays(result.item) else { return nil }
        return result
    }

    func reset() {
        measurements.removeAll()
        cancelAnalysis()
    }

    private func cancelAnalysis() {
        generation += 1
        worker?.cancel()
        worker = nil
        results.removeAll()
        completed.removeAll()
        running = false
    }

    func analyze(_ photos: [LibraryPhoto], startingAt selection: String?) async {
        guard !Task.isCancelled else { return }
        cancelAnalysis()
        let token = generation
        running = true
        let task = Task.detached(priority: .utility) { [measurements] in
            // Match the actual preview source, including portable project copies.
            let available = photos.filter(\.isAvailable)
            let byFolder = Dictionary(grouping: available) { $0.primaryURL.deletingLastPathComponent() }
            var folders = byFolder.keys.sorted { $0.path < $1.path }
            if let start = available.first(where: { $0.id == selection }),
               let i = folders.firstIndex(of: start.primaryURL.deletingLastPathComponent()) {
                folders.swapAt(0, i)
            }
            for folder in folders {
                guard !Task.isCancelled, let members = byFolder[folder] else { return }
                await self.review(members, in: folder, startingAt: selection, token: token, cached: measurements)
            }
        }
        worker = task
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if token == generation {
            worker = nil
            running = false
        }
    }

    private func publish(_ batch: [String: LibraryReviewResult], token: Int, final: IngestCatalog? = nil) {
        guard token == generation, !Task.isCancelled else { return }
        if let final { completed.append(final) }
        for result in batch.values where result.item.fingerprint.hasVisualFeatures {
            measurements[result.item.primaryPath] = result.item
        }
        results.merge(batch) { _, new in new }
    }

    private nonisolated func review(_ photos: [LibraryPhoto], in folder: URL, startingAt selection: String?,
                                    token: Int, cached: [String: IngestPhotoItem], retryConflicts: Bool = true) async {
        var files = [URL]()
        var byPath = [String: LibraryPhoto]()
        for photo in photos {
            guard !Task.isCancelled else { return }
            files.append(photo.primaryURL)
            byPath[photo.primaryURL.path] = photo
            if photo.isRawJpegPair, let companion = photo.imported?.companionURL?.standardizedFileURL,
               companion.path == photo.previewURL.standardizedFileURL.path,
               companion.deletingLastPathComponent().path == folder.path {
                files.append(companion)
            }
        }
        // Only allow the scan to pair files when the selection includes a companion.
        let options = ScanOptions(recursive: false, pairRawJpeg: files.count > byPath.count, metadataOnly: true)
        guard var catalog = try? RustSession.ingestScan(sourceDir: folder, options: options, selectedFiles: files),
              !Task.isCancelled, !catalog.items.isEmpty else { return }

        // Pairing applies to the entire Rust scan. One explicit RAW + JPEG can
        // inadvertently combine two other, independently imported namesakes.
        let scanned = catalog.items.count
        catalog.items.removeAll { byPath[$0.primaryPath]?.displays($0) != true }
        if retryConflicts, options.pairRawJpeg, catalog.items.count < byPath.count {
            let matched = Set(catalog.items.map(\.primaryPath))
            let missing = photos.filter { !matched.contains($0.primaryURL.path) }
            // Keep standalone photos together with pairing off. Retry each
            // unmatched explicit pair in isolation, without scanning its folder.
            let scopes = Dictionary(grouping: missing) { $0.primaryURL == $0.previewURL ? nil : $0.id }
            for scope in scopes.values {
                guard !Task.isCancelled else { return }
                await review(scope, in: folder, startingAt: selection, token: token, cached: cached, retryConflicts: false)
            }
        }
        guard !Task.isCancelled, !catalog.items.isEmpty else { return }
        if catalog.items.count != scanned {
            // Discard group members and cover hints from the mismatched scan.
            guard let filtered = try? RustSession.ingestRegroup(catalog: catalog, grouping: catalog.grouping) else { return }
            catalog = filtered
        }

        for index in catalog.items.indices {
            let item = catalog.items[index]
            guard let saved = cached[item.primaryPath], saved.companionPath == item.companionPath,
                  saved.totalBytes == item.totalBytes else { continue }
            catalog.items[index].metadata = saved.metadata
            catalog.items[index].fingerprint = saved.fingerprint
            catalog.items[index].triage = saved.triage
        }
        let metadata = LibraryReviewResult.results(catalog, photos: byPath, measured: false)
        await publish(metadata, token: token)
        // Prioritize the visible frame and its neighbors. Preserve shooting order in
        // the catalog so the final grouping matches a single full Rust scan.
        let start = catalog.items.firstIndex { byPath[$0.primaryPath]?.id == selection } ?? 0
        let pending = catalog.items.indices.filter { !catalog.items[$0].fingerprint.hasVisualFeatures }
        let order = pending.sorted { abs($0 - start) < abs($1 - start) }
        let chunkSize = 12
        for offset in stride(from: 0, to: order.count, by: chunkSize) {
            guard !Task.isCancelled else { return }
            let chunk = order[offset..<min(order.count, offset + chunkSize)]
            guard let analyzed = try? RustSession.ingestAnalyzeItems(items: chunk.map { catalog.items[$0] }) else { continue }
            var updates = [String: LibraryReviewResult]()
            for (i, item) in zip(chunk, analyzed) {
                catalog.items[i] = item
                if let id = byPath[item.primaryPath]?.id {
                    updates[id] = metadata[id]?.updating(item)
                }
            }
            await publish(updates, token: token)
        }
        guard !Task.isCancelled,
              let reviewed = try? RustSession.ingestRegroup(catalog: catalog, grouping: catalog.grouping) else { return }
        await publish(LibraryReviewResult.results(reviewed, photos: byPath, measured: true), token: token, final: reviewed)
    }
}
