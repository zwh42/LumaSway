import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

/// Complete observable state machine for zero-LLM SD card batch import, live chronological +
/// visual content grouping, keyboard-driven culling, and non-destructive batch copy.
@MainActor
@Observable
public final class BatchImportViewModel {
    // Source & scanning state
    public var sourceURL: URL?
    #if LUMASWAY_MAC_APP_STORE
    private var selectedFile: URL?
    #endif
    public var sourceDisplayName: String = ""
    /// Another card can reuse every path from a previous scan.
    private(set) var thumbnailVersion = UUID().uuidString
    public var isScanning: Bool = false
    private(set) var importProgress: PhotoImportProgress?
    public var scanError: String?
    public var catalog: IngestCatalog? {
        didSet { catalogRevision += 1 }
    }
    @ObservationIgnored private var catalogRevision = 0
    public var lastRegroupMs: Double = 0

    // Live non-LLM grouping controls
    public var groupingPreset: GroupingPreset = .balanced
    public var maxTimeGapSecs: Double = 120
    public var similarityThreshold: Float = 0.64
    public var adaptiveTimeGap: Bool = true
    public var detectBrackets: Bool = true
    public var pairRawJpeg: Bool = true
    public var preserveShootingOrder: Bool = true
    public var respectCameraBurstSequences: Bool = false
    public var autoDetectedCameraBursts: Bool = false
    private var userManuallySelectedPreset: Bool = false
    private var hasManualGroups = false

    // Non-blocking background visual fingerprinting + Apple Vision refinement state
    public var findDuplicates = false
    // Session opt-in shared by pre-import, the library index and loupe.
    public var enableVisionRefinement = false {
        didSet {
            guard oldValue != enableVisionRefinement else { return }
            backgroundPipelineTask?.cancel()
            if !enableVisionRefinement {
                if smartFilter == .people || smartFilter == .detectedEyes { smartFilter = .all }
                if triageFilter == .possibleClosedEyes { triageFilter = .all }
            }
            if !enableVisionRefinement, var current = catalog {
                for index in current.items.indices {
                    if let original = classicalTriage[current.items[index].id] {
                        current.items[index].triage = original
                    }
                }
                do {
                    catalog = try RustSession.ingestRegroup(catalog: current, grouping: current.grouping,
                                                           preserveGroups: true, modelFree: true)
                } catch {
                    scanError = error.localizedDescription
                    catalog = nil
                }
                classicalTriage.removeAll()
            }
            if catalog != nil { startBackgroundAnalysis() }
        }
    }
    @ObservationIgnored private var classicalTriage: [String: QualityTriage] = [:]
    public var isBackgroundAnalyzing: Bool = false
    public var isBackgroundPaused: Bool = false
    public var visualCompletedCount: Int = 0
    public var visualTotalCount: Int = 0
    public var isRefiningVision: Bool = false
    public var visionProgress: Double = 0
    public var visionCompletedCount: Int = 0
    public var visionTotalCount: Int = 0
    public var pendingVisualRegroupReady: Bool = false

    // Culling decisions (keyed by IngestPhotoItem.id)
    public var decisions: [String: CullDecision] = [:] {
        didSet { shortlistOptions = nil }
    }
    private var lastBulkRejectSnapshot: [String: CullDecision]?
    public var canUndoBulkReject: Bool { lastBulkRejectSnapshot != nil }

    // View, inspection & navigation state (default to single-photo Loupe browsing!)
    public var viewMode: CullViewMode = .loupe {
        didSet {
            guard oldValue != viewMode else { return }
            // A loupe or comparison always acts on just one photo.
            gridSelection.primary = selectedItem?.id
            if viewMode == .grid { reconcileGridSelection() }
        }
    }
    var shortlistIDs: Set<String>?
    var shortlistOptions: ShootReviewOptions?

    func showShortlist(_ ids: [String], options: ShootReviewOptions) {
        guard let first = ids.first, let item = itemIndex[first] else { return }
        resetAllFilters()
        shortlistOptions = options
        shortlistIDs = Set(ids)
        viewMode = .grid
        collapsedGroupIds.removeAll()
        selectItem(item)
        reconcileGridSelection()
    }

    public var activeFilter: CullFilter = .all
    public var groupKindFilter: GroupKindFilter = .all
    public var triageFilter: TriageFilter = .all
    public var smartFilter: SmartPhotoFilter = .all
    public var colorLabelFilter: ColorLabel? = nil
    public var sortOrder: CullSortOrder = .captureTime
    public var minStarFilter: Int = 0
    private(set) var gridSelection = GridSelection()
    public var selectedItemId: String? {
        get { gridSelection.primary }
        set { gridSelection.primary = newValue }
    }
    var showFilmstrip = false
    var showShortcuts = false
    public var activeGroupId: String?
    public var scrollRequestGroupId: String?
    public var collapsedGroupIds: Set<String> = []
    public var autoAdvanceOnMark: Bool = true
    public var showFocusOverlay: Bool = true
    public var showLoupeInspector: Bool = true
    public var showSourceSidebar: Bool = false
    public var loupeZoomed: Bool = false
    public var compareZoomed: Bool = false
    public var compareReferenceId: String?
    public var reachedEndPromptVisible: Bool = false
    public var statusToast: String?

    // Favorites library (path references) & Pause/Resume session persistence
    public var favoriteLibrary: FavoritePhotoLibrary
    private let sessionStore: CullSessionStore

    // Review Settlement Sheet (Finish / Pause -> Import Favorites, Ask Delete, Keep Pending Untouched)
    public var showSettlementSheet: Bool = false
    public var favoriteImportMode: FavoriteImportMode = .referencePathsOnly
    public var rejectedDeletionAction: RejectedDeletionAction = .keepUntouched
    public var isSettling: Bool = false
    public var lastSettlementReport: ReviewSettlementReport?

    // Optional file-copy destination settings (when user opts into copying files)
    public var showImportSheet: Bool = false
    public var destinationURL: URL
    public var importLayout: ImportLayout = .byDateAndGroup
    public var importScope: ImportScope = .pickedOnly
    public var skipExisting: Bool = true
    public var writeXmpSidecars: Bool = true
    public var writeCullManifest: Bool = true
    public var isCopying: Bool = false
    public var lastCopyReport: BatchCopyReport?

    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var regroupTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundPipelineTask: Task<Void, Never>?

    public init(
        favoriteLibrary: FavoritePhotoLibrary = FavoritePhotoLibrary(),
        sessionStore: CullSessionStore = CullSessionStore()
    ) {
        self.favoriteLibrary = favoriteLibrary
        self.sessionStore = sessionStore
        #if LUMASWAY_MAC_APP_STORE
        let pictures = URL.applicationSupportDirectory.appending(path: "LumaSway")
        #else
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures", isDirectory: true)
        #endif
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let folderName = "LumaSway-\(formatter.string(from: Date()))"
        self.destinationURL = pictures.appendingPathComponent("LumaSway Imports/\(folderName)", isDirectory: true)
    }

    // MARK: - Derived Lookups

    public var itemIndex: [String: IngestPhotoItem] {
        guard let catalog else { return [:] }
        return Dictionary(uniqueKeysWithValues: catalog.items.map { ($0.id, $0) })
    }

    public var allItems: [IngestPhotoItem] { catalog?.items ?? [] }
    public var allGroups: [PhotoGroup] { catalog?.groups ?? [] }

    public var pickedCount: Int {
        allItems.filter { flag(for: $0.id) == .picked }.count
    }

    public var rejectedCount: Int {
        allItems.filter { flag(for: $0.id) == .rejected }.count
    }

    public var unflaggedCount: Int {
        allItems.filter { flag(for: $0.id) == .unflagged }.count
    }

    public var ratedCount: Int {
        allItems.filter { rating(for: $0.id) > 0 }.count
    }

    public var flaggedIssueCount: Int {
        allItems.filter { $0.triage.hasIssues }.count
    }

    public var criticalIssueCount: Int {
        allItems.filter { $0.triage.isCritical }.count
    }

    public var bulkRejectIssueCount: Int {
        allItems.filter { $0.triage.hasBulkRejectIssue && flag(for: $0.id) != .picked }.count
    }

    public var outOfFocusCount: Int {
        allItems.filter { $0.triage.hasIssue(.outOfFocus) }.count
    }

    public var motionBlurCount: Int {
        allItems.filter { $0.triage.hasIssue(.motionBlur) }.count
    }

    public var unclearSubjectCount: Int {
        allItems.filter { $0.triage.hasIssue(.unclearSubject) }.count
    }

    public var passedTriageCount: Int {
        allItems.filter { $0.fingerprint.hasVisualFeatures && !$0.triage.hasIssues }.count
    }

    public var peopleCount: Int {
        allItems.filter { ($0.triage.faceCount ?? 0) > 0 }.count
    }

    public var largeFileCount: Int {
        allItems.filter { $0.totalBytes >= 20 * 1024 * 1024 }.count
    }

    public var rawItemCount: Int {
        allItems.filter(\.isRaw).count
    }

    public var duplicateSimilarItemIds: Set<String> {
        var ids = Set(catalog?.duplicateCheck?.sets.flatMap { $0.map(\.itemId) } ?? [])
        for g in allGroups where g.itemIds.count >= 2 && (g.kind == .burst || g.kind == .similar) {
            ids.formUnion(g.itemIds)
        }
        return ids
    }

    public var visualProgress: Double {
        guard visualTotalCount > 0 else { return 0 }
        return Double(visualCompletedCount) / Double(visualTotalCount)
    }

    public func flag(for itemId: String) -> CullFlag {
        decisions[itemId]?.flag ?? .unflagged
    }

    public func rating(for itemId: String) -> UInt8 {
        decisions[itemId]?.rating ?? 0
    }

    public func colorLabel(for itemId: String) -> ColorLabel {
        decisions[itemId]?.colorLabel ?? .none
    }

    public func setColorLabel(_ label: ColorLabel, for itemId: String) {
        changeDecision(for: itemId, advanceIfEnabled: false) {
            $0.colorLabel = $0.colorLabel == label ? .none : label
        }
    }

    public func matchesFilter(_ item: IngestPhotoItem) -> Bool {
        matchesFilter(item, similarIDs: nil)
    }

    private func matchesFilter(_ item: IngestPhotoItem, similarIDs: Set<String>?) -> Bool {
        if let shortlistIDs, !shortlistIDs.contains(item.id) { return false }
        let f = flag(for: item.id)
        let r = Int(rating(for: item.id))
        if r < minStarFilter { return false }
        if triageFilter == .passedOnly && !item.fingerprint.hasVisualFeatures { return false }
        if !triageFilter.matches(item.triage) { return false }
        if let colorFilter = colorLabelFilter, colorLabel(for: item.id) != colorFilter {
            return false
        }
        switch smartFilter {
        case .all: break
        case .people:
            if (item.triage.faceCount ?? 0) == 0 { return false }
        case .detectedEyes:
            if item.triage.eyePointNorm == nil && item.triage.eyeDetail == nil { return false }
        case .largeFiles:
            if item.totalBytes < 20 * 1024 * 1024 { return false }
        case .duplicatesAndSimilar:
            if !(similarIDs ?? duplicateSimilarItemIds).contains(item.id) { return false }
        case .rawOnly:
            if !item.isRaw { return false }
        }
        switch activeFilter {
        case .all: return true
        case .picked: return f == .picked
        case .unflagged: return f == .unflagged
        case .rejected: return f == .rejected
        case .rated: return r > 0
        }
    }

    public func resetAllFilters() {
        shortlistIDs = nil
        activeFilter = .all
        groupKindFilter = .all
        triageFilter = .all
        smartFilter = .all
        colorLabelFilter = nil
        minStarFilter = 0
        sortOrder = .captureTime
    }

    public var visibleItems: [IngestPhotoItem] {
        sortedForReview(visibleGroups.flatMap(\.items))
    }

    private func sortedForReview(_ items: [IngestPhotoItem]) -> [IngestPhotoItem] {
        switch sortOrder {
        case .captureTime: return items
        case .fileSizeDesc: return items.sorted { $0.totalBytes > $1.totalBytes }
        case .sharpnessDesc: return items.sorted { $0.effectiveSharpnessScore > $1.effectiveSharpnessScore }
        }
    }

    public var visibleGroups: [(group: PhotoGroup, items: [IngestPhotoItem])] {
        let map = itemIndex
        let similarIDs = smartFilter == .duplicatesAndSimilar ? duplicateSimilarItemIds : nil
        return allGroups.compactMap { group in
            guard groupKindFilter.matches(group.kind) else { return nil }
            let filtered = group.itemIds.compactMap { map[$0] }.filter { matchesFilter($0, similarIDs: similarIDs) }
            guard !filtered.isEmpty else { return nil }
            return (group, sortedForReview(filtered))
        }
    }

    public func group(containing itemId: String) -> PhotoGroup? {
        allGroups.first { $0.itemIds.contains(itemId) }
    }

    public func isFirstItemInGroup(_ itemId: String) -> PhotoGroup? {
        allGroups.first { $0.itemIds.first == itemId }
    }

    public var selectedItem: IngestPhotoItem? {
        if let selectedItemId, let item = itemIndex[selectedItemId], matchesFilter(item),
           groupKindFilter == .all || group(containing: item.id).map({ groupKindFilter.matches($0.kind) }) == true {
            return item
        }
        return visibleItems.first
    }

    public var selectedGroup: PhotoGroup? {
        selectedItem.flatMap { group(containing: $0.id) }
    }

    var activeCompareReference: IngestPhotoItem? {
        guard let id = compareReferenceId, selectedGroup?.itemIds.contains(id) == true else { return nil }
        return itemIndex[id]
    }

    private var comparisonCandidates: [IngestPhotoItem] {
        guard let group = selectedGroup else { return [] }
        let map = itemIndex
        return sortedForReview(group.itemIds.compactMap { map[$0] }.filter {
            $0.id != compareReferenceId && matchesFilter($0)
        })
    }

    var comparisonCandidate: IngestPhotoItem? {
        let candidates = comparisonCandidates
        return candidates.first { $0.id == selectedItem?.id } ?? candidates.first
    }

    public var compareItems: [IngestPhotoItem] {
        if let reference = activeCompareReference {
            return [reference] + [comparisonCandidate].compactMap { $0 }
        }
        guard let candidate = comparisonCandidate else { return [] }
        if let next = comparisonNeighbor(1) { return [candidate, next] }
        if let previous = comparisonNeighbor(-1) { return [previous, candidate] }
        return [candidate]
    }

    func comparisonNeighbor(_ offset: Int) -> IngestPhotoItem? {
        let candidates = comparisonCandidates
        guard let current = candidates.firstIndex(where: { $0.id == selectedItem?.id }) ?? candidates.indices.first,
              candidates.indices.contains(current + offset) else { return nil }
        return candidates[current + offset]
    }

    public func toggleCompareReference(_ itemId: String) {
        if compareReferenceId == itemId {
            compareReferenceId = nil
        } else if compareItems.count == 2, compareItems.contains(where: { $0.id == itemId }) {
            let other = compareItems.first { $0.id != itemId }
            compareReferenceId = itemId
            if let other { selectItem(other) }
        }
    }

    public var currentGroupingOptions: GroupingOptions {
        let burstGap: Double = switch groupingPreset {
        case .burstSessions: 1.2
        case .tight: 2.0
        case .broad: 5.0
        case .balanced, .custom: 3.0
        }
        return GroupingOptions(
            preset: groupingPreset,
            maxTimeGapSecs: maxTimeGapSecs,
            burstTimeGapSecs: burstGap,
            similarityThreshold: similarityThreshold,
            adaptiveTimeGap: adaptiveTimeGap,
            detectBrackets: detectBrackets,
            preserveShootingOrder: preserveShootingOrder,
            respectCameraBurstSequences: respectCameraBurstSequences
        )
    }

    public func itemsMatchingImportScope(_ scope: ImportScope) -> [IngestPhotoItem] {
        allItems.filter { item in
            let f = flag(for: item.id)
            switch scope {
            case .all: return true
            case .pickedOnly: return f == .picked
            case .unrejected: return f != .rejected
            }
        }
    }

    // MARK: - Scanning & Instant Regrouping

    public func chooseReviewSourcePanel(lang: AppLanguage) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .rawImage]
        panel.prompt = lang == .zhCN ? "预览导入" : "Preview Import"
        if panel.runModal() == .OK, let url = panel.url {
            openReviewSource(at: url)
        }
    }

    public func openReviewSource(at url: URL) {
        let source = url.resolvingSymlinksInPath().standardizedFileURL
        if (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            scan(url: source)
        } else {
            scan(url: source.deletingLastPathComponent(), startingAt: source)
        }
    }

    public func chooseDestinationFolderPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = destinationURL.deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url {
            destinationURL = url
        }
    }

    public func scan(volume: RemovableMediaVolume) {
        #if LUMASWAY_MAC_APP_STORE
        // A mount notification does not grant permission to read the card.
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = volume.scanURL
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openReviewSource(at: url)
        #else
        scan(url: volume.volumeURL, displayName: volume.name)
        #endif
    }

    public func scan(url: URL, displayName: String? = nil, startingAt photo: URL? = nil) {
        guard !isSettling, !isCopying else { return }
        scanTask?.cancel()
        regroupTask?.cancel()
        backgroundPipelineTask?.cancel()
        sourceURL = url
        #if LUMASWAY_MAC_APP_STORE
        selectedFile = photo
        let selection = photo.map { [$0] }
        #else
        let selection: [URL]? = nil
        #endif
        sourceDisplayName = displayName ?? url.lastPathComponent
        thumbnailVersion = UUID().uuidString
        isScanning = true
        let reading = PhotoImportProgress(.reading)
        importProgress = reading
        let progress = reading.callback
        statusToast = nil
        catalog = nil
        shortlistOptions = nil
        shortlistIDs = nil
        classicalTriage.removeAll()
        decisions = [:]
        selectedItemId = nil
        activeGroupId = nil
        isBackgroundAnalyzing = false
        isBackgroundPaused = false
        visualCompletedCount = 0
        visualTotalCount = 0
        isRefiningVision = false
        visionProgress = 0
        visionCompletedCount = 0
        visionTotalCount = 0
        pendingVisualRegroupReady = false
        autoDetectedCameraBursts = false
        hasManualGroups = false
        lastBulkRejectSnapshot = nil
        scanError = nil
        lastCopyReport = nil
        lastSettlementReport = nil
        collapsedGroupIds.removeAll()
        viewMode = .loupe
        loupeZoomed = false
        compareZoomed = false
        compareReferenceId = nil

        // Phase 1: Instant metadata-only scan (EXIF + Sony MakerNote bursts, ZERO pixel decoding!)
        // Opens hundreds of photos in ~100-300ms so browsing & culling start immediately.
        let fastOptions = ScanOptions(
            recursive: true,
            pairRawJpeg: pairRawJpeg,
            metadataOnly: true,
            findDuplicates: findDuplicates,
            grouping: currentGroupingOptions
        )

        scanTask = Task {
            do {
                var scanned = try await Task.detached(priority: .userInitiated) {
                    try RustSession.ingestScan(sourceDir: url, options: fastOptions, selectedFiles: selection, progress: progress)
                }.value
                guard !Task.isCancelled else { return }

                // If hardware camera burst sequences (e.g., Sony A7C II 0xB04A) are present and the
                // user hasn't manually pinned another preset, auto-switch to Burst Sessions right in
                // Phase 1 — zero visual decoding needed for exact shutter-press burst grouping!
                if scanned.summary.cameraBurstItems >= 2
                    && !self.userManuallySelectedPreset
                    && self.groupingPreset != .burstSessions
                {
                    let burstOpts = GroupingPreset.burstSessions.defaultOptions()
                    let baseCatalog = scanned
                    if let regrouped = try? await Task.detached(priority: .high, operation: {
                        try RustSession.ingestRegroup(catalog: baseCatalog, grouping: burstOpts)
                    }).value {
                        guard !Task.isCancelled else { return }
                        scanned = regrouped
                        self.groupingPreset = .burstSessions
                        self.maxTimeGapSecs = burstOpts.maxTimeGapSecs
                        self.similarityThreshold = burstOpts.similarityThreshold
                        self.adaptiveTimeGap = burstOpts.adaptiveTimeGap
                        self.detectBrackets = burstOpts.detectBrackets
                        self.preserveShootingOrder = burstOpts.preserveShootingOrder
                        self.respectCameraBurstSequences = burstOpts.respectCameraBurstSequences
                        self.autoDetectedCameraBursts = true
                    }
                }

                guard !Task.isCancelled else { return }
                self.catalog = scanned
                self.isScanning = false
                self.importProgress = nil
                self.reachedEndPromptVisible = false
                self.lastRegroupMs = Double(scanned.elapsedMs)

                // Restore paused session marks for this folder if any exist!
                var restoredCount = 0
                if let saved = self.sessionStore.loadSession(for: url.path) {
                    var restored: [String: CullDecision] = [:]
                    let itemByPath = Dictionary(uniqueKeysWithValues: scanned.items.map { ($0.primaryPath, $0) })
                    for (path, var dec) in saved.decisionsByPrimaryPath {
                        if let item = itemByPath[path] {
                            dec.itemId = item.id
                            restored[item.id] = dec
                            restoredCount += 1
                        }
                    }
                    self.decisions = restored
                    if let lastPath = saved.lastSelectedPrimaryPath, let lastItem = itemByPath[lastPath] {
                        self.selectedItemId = lastItem.id
                        self.activeGroupId = scanned.groups.first(where: { $0.itemIds.contains(lastItem.id) })?.id
                    } else {
                        self.selectedItemId = scanned.items.first?.id
                        self.activeGroupId = scanned.groups.first?.id
                    }
                } else {
                    self.decisions = [:]
                    self.selectedItemId = scanned.items.first?.id
                    self.activeGroupId = scanned.groups.first?.id
                }

                if let photo, let item = scanned.items.first(where: {
                    $0.primaryPath == photo.path || $0.companionPath == photo.path
                }) {
                    if !self.visibleItems.contains(where: { $0.id == item.id }) {
                        let order = self.sortOrder
                        self.resetAllFilters()
                        self.sortOrder = order
                    }
                    self.selectItem(item)
                }

                if restoredCount > 0 {
                    self.showTransientStatus(
                        "已恢复上次暂停的进度（\(restoredCount) 条标记）· 可接着浏览待定照片"
                    )
                } else if self.autoDetectedCameraBursts {
                    self.showTransientStatus(
                        "已秒速打开 \(scanned.summary.totalItems) 张 · 识别 \(scanned.summary.burstGroupCount) 组连拍（后台质检中）"
                    )
                }
                if scanned.items.isEmpty {
                    self.scanError = nil
                } else {
                    self.startBackgroundAnalysis()
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.isScanning = false
                self.importProgress = nil
                self.scanError = error.localizedDescription
            }
        }
    }

    public func rescanIfLoaded() {
        if let url = sourceURL {
            #if LUMASWAY_MAC_APP_STORE
            scan(url: url, displayName: sourceDisplayName, startingAt: selectedFile)
            #else
            scan(url: url, displayName: sourceDisplayName)
            #endif
        }
    }

    public func toggleBackgroundPause() {
        isBackgroundPaused.toggle()
    }

    /// Apply full visual-fingerprint regrouping when user clicks the non-intrusive ready banner.
    public func applyPendingVisualRegroup(lang: AppLanguage) {
        pendingVisualRegroupReady = false
        triggerInstantRegroup()
        showTransientStatus(lang == .zhCN ? "已应用精细视觉相似度分组" : "Applied visual-similarity grouping")
    }

    /// Phase 2: Non-blocking background pipeline that computes Rust visual fingerprints & quality
    /// triage in small chunks (10 items/chunk) followed by Apple Silicon Vision eye/subject/face
    /// refinement — never blocking foreground browsing, zooming, or culling!
    public func startBackgroundAnalysis() {
        backgroundPipelineTask?.cancel()
        guard let initialCatalog = catalog, !initialCatalog.items.isEmpty else { return }

        let allWork = initialCatalog.items
        isBackgroundAnalyzing = true
        visualTotalCount = allWork.count
        visualCompletedCount = allWork.filter(\.fingerprint.hasVisualFeatures).count
        isRefiningVision = false
        visionCompletedCount = 0
        visionTotalCount = allWork.count
        visionProgress = 0
        pendingVisualRegroupReady = false

        backgroundPipelineTask = Task {
            let chunkSize = 10
            let pendingItems = allWork.filter { !$0.fingerprint.hasVisualFeatures }

            // Stage 2A: Chunked Rust visual fingerprinting + local sharpness/blur/saliency triage
            var offset = 0
            while offset < pendingItems.count {
                if Task.isCancelled { return }
                while self.isBackgroundPaused {
                    if Task.isCancelled { return }
                    try? await Task.sleep(for: .milliseconds(150))
                }

                let end = min(offset + chunkSize, pendingItems.count)
                let slice = Array(pendingItems[offset..<end])
                offset = end

                if let analyzed = try? await Task.detached(priority: .utility, operation: {
                    try RustSession.ingestAnalyzeItems(items: slice)
                }).value {
                    let byID = Dictionary(uniqueKeysWithValues: analyzed.map { ($0.id, $0) })
                    await self.applyReviewBatch { item in
                        guard let updated = byID[item.id] else { return }
                        item.fingerprint = updated.fingerprint
                        item.triage = updated.triage
                        item.metadata = updated.metadata
                    }
                    self.visualCompletedCount = self.catalog?.summary.visualFingerprintedItems ?? 0
                }
                // Brief yield so foreground scrolling, thumbnail decoding, and Loupe keystrokes win priority.
                try? await Task.sleep(for: .milliseconds(25))
            }

            guard !Task.isCancelled else { return }

            // If user hasn't started flagging yet and isn't already locked to Sony hardware bursts,
            // smoothly refine visual groups now; otherwise offer a 1-click non-intrusive pill!
            if self.decisions.isEmpty && !self.autoDetectedCameraBursts && !self.hasManualGroups {
                self.triggerInstantRegroup()
            } else if !self.autoDetectedCameraBursts {
                self.pendingVisualRegroupReady = true
            }

            // Stage 2B: Offline Apple Silicon Vision refinement (faces/people, eye focus, foreground mask)
            if self.enableVisionRefinement, let currentCat = self.catalog {
                while self.isBackgroundPaused {
                    if Task.isCancelled { return }
                    try? await Task.sleep(for: .milliseconds(150))
                }
                guard !Task.isCancelled, self.enableVisionRefinement else { return }
                self.isRefiningVision = true
                let priorityIDs = Set([self.selectedItemId].compactMap { $0 } + self.compareItems.map(\.id))
                let itemsForVision = currentCat.items.filter { priorityIDs.contains($0.id) }
                    + currentCat.items.filter { !priorityIDs.contains($0.id) }
                self.visionTotalCount = itemsForVision.count
                self.visionCompletedCount = 0
                self.visionProgress = 0

                await MacVisionCullingAnalyzer.refineBatch(items: itemsForVision, maxConcurrency: 3) { updates, done, total in
                    let byID = Dictionary(uniqueKeysWithValues: updates.map { ($0.itemId, $0.triage) })
                    await self.applyReviewBatch { item in
                        if let triage = byID[item.id] {
                            if item.triage.analysisSource == "rust-core" {
                                self.classicalTriage[item.id] = item.triage
                            }
                            item.triage = triage
                        }
                    }
                    guard !Task.isCancelled else { return }
                    self.visionCompletedCount = done
                    self.visionTotalCount = total
                    self.visionProgress = Double(done) / Double(max(1, total))
                }

                guard !Task.isCancelled else { return }
                self.isRefiningVision = false
            }

            self.isBackgroundAnalyzing = false
        }
    }

    /// Merge a batch into the latest catalog. A manual or automatic regroup may finish while
    /// Rust is scoring, so retry against that catalog before publishing.
    private func applyReviewBatch(_ update: (inout IngestPhotoItem) -> Void) async {
        while !Task.isCancelled, var snapshot = catalog {
            let revision = catalogRevision
            for i in snapshot.items.indices {
                update(&snapshot.items[i])
            }
            let input = snapshot
            guard let reviewed = try? await Task.detached(priority: .utility, operation: {
                try RustSession.ingestRegroup(catalog: input, grouping: input.grouping, preserveGroups: true)
            }).value, !Task.isCancelled else { return }
            if revision == catalogRevision {
                catalog = reviewed
                return
            }
        }
    }

    public func applyPreset(_ preset: GroupingPreset) {
        userManuallySelectedPreset = true
        let opts = preset.defaultOptions()
        groupingPreset = preset
        maxTimeGapSecs = opts.maxTimeGapSecs
        similarityThreshold = opts.similarityThreshold
        adaptiveTimeGap = opts.adaptiveTimeGap
        detectBrackets = opts.detectBrackets
        preserveShootingOrder = opts.preserveShootingOrder
        respectCameraBurstSequences = opts.respectCameraBurstSequences
        triggerInstantRegroup()
    }

    public func onGroupingParameterChanged() {
        userManuallySelectedPreset = true
        groupingPreset = .custom
        triggerInstantRegroup()
    }

    /// Re-clusters cached Rust fingerprints in <2ms without re-reading disk or re-decoding images.
    public func triggerInstantRegroup(clockAnchors: [String]? = nil) {
        guard catalog != nil else { return }
        regroupTask?.cancel()
        let opts = currentGroupingOptions
        regroupTask = Task {
            let t0 = CFAbsoluteTimeGetCurrent()
            do {
                while !Task.isCancelled, let existing = self.catalog {
                    let revision = self.catalogRevision
                    let updated = try await Task.detached(priority: .high) {
                        try RustSession.ingestRegroup(catalog: existing, grouping: opts, clockAnchors: clockAnchors)
                    }.value
                    guard !Task.isCancelled else { return }
                    guard revision == self.catalogRevision else { continue }
                    self.catalog = updated
                    self.lastRegroupMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
                    self.activeGroupId = self.selectedItemId.flatMap { selected in
                        updated.groups.first { $0.itemIds.contains(selected) }?.id
                    } ?? updated.groups.first?.id
                    return
                }
            } catch {
                self.scanError = error.localizedDescription
            }
        }
    }

    // MARK: - Culling & Navigation Actions

    // The grid sorts each group independently. Global loupe order would select
    // unrelated photos between the ends of a range, including hidden stacks.
    private var expandedGridItems: [IngestPhotoItem] {
        visibleGroups.filter { !collapsedGroupIds.contains($0.group.id) }.flatMap(\.items)
    }

    var gridOrder: [String] { expandedGridItems.map(\.id) }

    func reconcileGridSelection() {
        guard viewMode == .grid else { return }
        let order = gridOrder
        let oldPrimary = selectedItemId
        gridSelection.reconcile(in: order, fallback: oldPrimary == nil ? nil : order.first)
        if selectedItemId != oldPrimary { updateGridCursor() }
    }

    private func updateGridCursor(scroll: Bool = false) {
        reachedEndPromptVisible = false
        activeGroupId = selectedItemId.flatMap { group(containing: $0)?.id }
        if scroll { scrollRequestGroupId = activeGroupId }
    }

    func selectGridItem(_ id: String, extending: Bool, toggling: Bool) {
        guard viewMode == .grid else { return }
        let order = gridOrder
        guard order.contains(id) else { return }
        gridSelection.select(id, in: order, extending: extending, toggling: toggling)
        updateGridCursor()
    }

    func selectAllGridItems() {
        guard viewMode == .grid else { return }
        gridSelection.selectAll(in: gridOrder)
        updateGridCursor()
    }

    func deselectAllGridItems() {
        guard viewMode == .grid else { return }
        selectedItemId = nil
        updateGridCursor()
    }

    func invertGridSelection() {
        guard viewMode == .grid else { return }
        gridSelection.invert(in: gridOrder)
        updateGridCursor()
    }

    func moveInGrid(by offset: Int, extending: Bool) {
        guard viewMode == .grid else { return }
        gridSelection.move(by: offset, in: gridOrder, extending: extending)
        updateGridCursor(scroll: true)
    }

    func navigateReviewPhoto(_ offset: Int) {
        switch viewMode {
        case .grid: moveInGrid(by: offset, extending: false)
        case .compare: if let neighbor = comparisonNeighbor(offset) { selectItem(neighbor) }
        case .loupe: offset < 0 ? selectPreviousPhoto() : selectNextPhoto()
        }
    }

    func returnToGroups() {
        viewMode = .grid
        showSourceSidebar = true
        loupeZoomed = false
        compareZoomed = false
    }

    func toggleReviewZoom() {
        switch viewMode {
        case .loupe: loupeZoomed.toggle()
        case .compare: compareZoomed.toggle()
        case .grid: break
        }
    }

    func applyReviewFlag(_ mark: CullFlag, at item: IngestPhotoItem? = nil) {
        changeReviewDecisions(at: item, advance: mark != .unflagged) { $0.flag = mark }
    }

    func applyReviewRating(_ rating: UInt8, at item: IngestPhotoItem? = nil) {
        changeReviewDecisions(at: item) { $0.rating = min(5, rating) }
    }

    func applyReviewLabel(_ label: ColorLabel, at item: IngestPhotoItem? = nil) {
        // A second key press clears a uniform label. A menu explicitly sets it.
        let clear = item == nil && reviewTargets(at: nil).allSatisfy { colorLabel(for: $0) == label }
        changeReviewDecisions(at: item) { $0.colorLabel = clear ? .none : label }
    }

    private func reviewTargets(at item: IngestPhotoItem?) -> [String] {
        if viewMode == .grid {
            let order = gridOrder
            if let item, !gridSelection.ids.contains(item.id) {
                return order.contains(item.id) ? [item.id] : []
            }
            return order.filter { gridSelection.ids.contains($0) }
        }
        guard let target = item ?? (viewMode == .compare ? comparisonCandidate : selectedItem) else { return [] }
        return [target.id]
    }

    private func changeReviewDecisions(
        at item: IngestPhotoItem?, advance: Bool = false, change: (inout CullDecision) -> Void
    ) {
        guard !isScanning, !isCopying, !isSettling, !showImportSheet, !showSettlementSheet else { return }
        let targets = reviewTargets(at: item)
        guard let first = targets.first else { return }
        if targets.count == 1 {
            changeDecision(for: first, advanceIfEnabled: advance && item == nil && viewMode != .compare, change: change)
            return
        }
        // Snapshot IDs before a flag or rating can change the current filter.
        // Never advance through the next group or serialize once per item.
        for id in targets {
            var decision = decisions[id] ?? CullDecision(itemId: id)
            change(&decision)
            decisions[id] = decision
        }
        reconcileGridSelection()
        saveSessionProgress()
    }

    public func selectItem(_ item: IngestPhotoItem) {
        reachedEndPromptVisible = false
        selectedItemId = item.id
        if let g = allGroups.first(where: { $0.itemIds.contains(item.id) }) {
            activeGroupId = g.id
        }
    }

    public func selectGroup(_ group: PhotoGroup) {
        activeGroupId = group.id
        let map = itemIndex
        if let cover = map[group.recommendedCoverId], matchesFilter(cover) {
            selectedItemId = cover.id
        } else if let first = group.itemIds.compactMap({ map[$0] }).first(where: matchesFilter) {
            selectedItemId = first.id
        }
        collapsedGroupIds.remove(group.id)
    }

    public func toggleGroupCollapsed(_ groupId: String) {
        if collapsedGroupIds.contains(groupId) {
            collapsedGroupIds.remove(groupId)
        } else {
            collapsedGroupIds.insert(groupId)
        }
    }

    public func expandAllGroups() { collapsedGroupIds.removeAll() }

    public func collapseAllGroups() {
        collapsedGroupIds = Set(allGroups.map(\.id))
    }

    public func setFlag(_ newFlag: CullFlag, for itemId: String, advanceIfEnabled: Bool = true) {
        changeDecision(for: itemId, advanceIfEnabled: advanceIfEnabled) { $0.flag = newFlag }
    }

    public func setRating(_ newRating: UInt8, for itemId: String) {
        changeDecision(for: itemId, advanceIfEnabled: false) { $0.rating = min(5, newRating) }
    }

    private func changeDecision(
        for itemId: String, advanceIfEnabled: Bool, change: (inout CullDecision) -> Void
    ) {
        // Capture the visible order before a mark can remove the current photo from the filter.
        let order = selectedItemId == itemId || (viewMode != .grid && selectedItem?.id == itemId)
            ? (viewMode == .grid ? expandedGridItems : visibleItems) : []
        let position = order.firstIndex { $0.id == itemId }
        var decision = decisions[itemId] ?? CullDecision(itemId: itemId)
        change(&decision)
        decisions[itemId] = decision
        if let position {
            let advance = advanceIfEnabled && autoAdvanceOnMark
            let remainsVisible = matchesFilter(order[position])
            if advance || !remainsVisible {
                let next = order.dropFirst(position + 1).first(where: matchesFilter)
                if let next {
                    selectItem(next)
                } else if !remainsVisible {
                    if let previous = order[..<position].last(where: matchesFilter) {
                        selectItem(previous)
                    } else {
                        selectedItemId = nil
                        activeGroupId = nil
                    }
                }
                reachedEndPromptVisible = advance && next == nil
            }
        }
        saveSessionProgress()
    }

    public func saveSessionProgress() {
        guard let sourceURL, let catalog else { return }
        sessionStore.saveSession(
            sourcePath: sourceURL.path,
            items: catalog.items,
            decisions: decisions,
            selectedItemId: selectedItem?.id
        )
    }

    // MARK: - Review Settlement (Finish / Pause -> Import Favorites, Ask Delete, Leave Pending Untouched)

    public var pickedItems: [IngestPhotoItem] {
        allItems.filter { flag(for: $0.id) == .picked }
    }

    public var rejectedItems: [IngestPhotoItem] {
        allItems.filter { flag(for: $0.id) == .rejected }
    }

    public var currentPositionIndex: Int? {
        guard let selectedItemId else { return nil }
        return visibleItems.firstIndex(where: { $0.id == selectedItemId })
    }

    public func openSettlementSheet() {
        saveSessionProgress()
        lastSettlementReport = nil
        lastCopyReport = nil
        rejectedDeletionAction = .keepUntouched
        reachedEndPromptVisible = false
        showSettlementSheet = true
    }

    /// A reference import and a disk import share one library. A successful copy
    /// must be opened from the destination even after the source card is ejected.
    private func importPhotos(
        _ items: [IngestPhotoItem], from catalog: IngestCatalog, copyScope: ImportScope?
    ) async -> (added: Int, updated: Int, copy: BatchCopyReport?, errors: [String]) {
        guard !items.isEmpty else { return (0, 0, nil, []) }
        let marks = decisions
        var copy: BatchCopyReport?
        do {
            if let scope = copyScope {
                let request = BatchCopyRequest(
                    destinationDir: destinationURL.path, layout: importLayout, scope: scope,
                    skipExisting: skipExisting, writeXmpSidecars: writeXmpSidecars,
                    writeCullManifest: writeCullManifest, catalog: catalog, decisions: Array(marks.values)
                )
                let copying = PhotoImportProgress(.copying, total: items.count)
                importProgress = copying
                let progress = copying.callback
                copy = try await Task.detached(priority: .userInitiated) {
                    try RustSession.ingestCopy(request: request, progress: progress)
                }.value
            }

            let saving = PhotoImportProgress(.saving, total: items.count)
            importProgress = saving
            #if LUMASWAY_MAC_APP_STORE
            if copyScope != nil {
                await StoreFileAccess.shared.remember([destinationURL])
            } else if let grant = selectedFile ?? sourceURL {
                await StoreFileAccess.shared.remember([grant])
            }
            #endif
            let result = try await favoriteLibrary.importFavorites(
                items: items, decisions: marks, sourceDir: catalog.sourceDir,
                groups: catalog.groups, copies: copy?.records, progress: saving.callback
            )
            return (result.added, result.updated, copy, copy?.errors ?? [])
        } catch {
            return (0, 0, copy, (copy?.errors ?? []) + [error.localizedDescription])
        }
    }

    public func settleReview(lang: AppLanguage) async {
        guard let catalog, !isSettling, !isCopying else { return }
        isSettling = true
        lastSettlementReport = nil
        defer {
            importProgress = nil
            isSettling = false
        }

        let toDelete = rejectedItems
        let deletion = rejectedDeletionAction
        let pendingCount = unflaggedCount
        let result = await importPhotos(
            pickedItems, from: catalog, copyScope: favoriteImportMode == .copyFilesToFolder ? .pickedOnly : nil
        )
        var errors = result.errors

        var removedItemIds = Set<String>()
        var removedPaths = Set<String>()
        if !toDelete.isEmpty && deletion != .keepUntouched {
            let removing = PhotoImportProgress(
                deletion == .moveToTrash ? .trashing : .deleting, total: toDelete.count
            )
            importProgress = removing
            let progress = removing.callback
            let removed = await Task.detached(priority: .userInitiated) {
                let fm = FileManager.default
                var failures = [String]()
                var ids = Set<String>()
                var paths = Set<String>()
                for (index, item) in toDelete.enumerated() {
                    let urls = [item.primaryURL] + (item.companionURL.map { [$0] } ?? [])
                    let previousCount = failures.count
                    for url in urls where fm.fileExists(atPath: url.path) {
                        do {
                            switch deletion {
                            case .keepUntouched: break
                            case .moveToTrash: try fm.trashItem(at: url, resultingItemURL: nil)
                            case .permanentlyDelete: try fm.removeItem(at: url)
                            }
                        } catch {
                            failures.append("\(url.lastPathComponent) · \(error.localizedDescription)")
                        }
                    }
                    if failures.count == previousCount {
                        ids.insert(item.id)
                        paths.insert(item.primaryPath)
                    }
                    progress(index + 1, toDelete.count)
                }
                return (ids, paths, failures)
            }.value
            removedItemIds = removed.0
            removedPaths = removed.1
            errors.append(contentsOf: removed.2)
        }

        // Cleanly remove deleted/trashed photos from the in-memory session without rescanning disk!
        if !removedItemIds.isEmpty {
            favoriteLibrary.removeMatching(paths: removedPaths)
            for id in removedItemIds {
                decisions.removeValue(forKey: id)
            }
            let latest = self.catalog ?? catalog
            let remainingItems = latest.items.filter { !removedItemIds.contains($0.id) }
            let remainingGroups: [PhotoGroup] = latest.groups.compactMap { g in
                let keptIds = g.itemIds.filter { !removedItemIds.contains($0) }
                guard !keptIds.isEmpty else { return nil }
                let newCover = keptIds.contains(g.recommendedCoverId)
                    ? g.recommendedCoverId
                    : keptIds[0]
                return PhotoGroup(
                    id: g.id,
                    index: g.index,
                    kind: keptIds.count == 1 ? .single : g.kind,
                    labelZh: g.labelZh,
                    labelEn: g.labelEn,
                    reasonZh: g.reasonZh,
                    reasonEn: g.reasonEn,
                    itemIds: keptIds,
                    recommendedCoverId: newCover,
                    startTimeIso: g.startTimeIso,
                    endTimeIso: g.endTimeIso,
                    durationSecs: g.durationSecs,
                    avgSimilarity: g.avgSimilarity,
                    cameraSummary: g.cameraSummary,
                    burstSource: g.burstSource,
                    approxFps: g.approxFps
                )
            }
            var remaining = latest
            shortlistOptions = nil
            shortlistIDs = nil
            remaining.duplicateCheck?.remove(Set(removedItemIds))
            remaining.items = remainingItems
            remaining.groups = remainingGroups
            self.catalog = reviewedCatalog(remaining)
            if let sel = selectedItemId, removedItemIds.contains(sel) {
                selectedItemId = visibleItems.first?.id ?? remainingItems.first?.id
            }
            if let act = activeGroupId, !remainingGroups.contains(where: { $0.id == act }) {
                activeGroupId = remainingGroups.first?.id
            }
        }

        // 3. Pending items remain 100% untouched; persist session progress for seamless resume!
        saveSessionProgress()

        lastCopyReport = result.copy
        lastSettlementReport = ReviewSettlementReport(
            favoritesAdded: result.added,
            favoritesUpdated: result.updated,
            copiedFiles: result.copy?.copiedFiles ?? 0,
            trashedItems: deletion == .moveToTrash ? removedItemIds.count : 0,
            permanentlyDeletedItems: deletion == .permanentlyDelete ? removedItemIds.count : 0,
            pendingUntouchedCount: pendingCount,
            errors: errors
        )
    }

    public func selectNextPhoto() {
        let list = visibleItems
        guard !list.isEmpty else { return }
        guard let current = selectedItem?.id,
              let idx = list.firstIndex(where: { $0.id == current }) else {
            selectItem(list[0])
            return
        }
        let nextIdx = min(idx + 1, list.count - 1)
        selectItem(list[nextIdx])
    }

    public func selectPreviousPhoto() {
        let list = visibleItems
        guard !list.isEmpty else { return }
        guard let current = selectedItem?.id,
              let idx = list.firstIndex(where: { $0.id == current }) else {
            selectItem(list[0])
            return
        }
        let prevIdx = max(idx - 1, 0)
        selectItem(list[prevIdx])
    }

    public func selectNextGroup() {
        let groups = visibleGroups.map(\.group)
        guard !groups.isEmpty else { return }
        let target: PhotoGroup
        if let current = activeGroupId,
           let idx = groups.firstIndex(where: { $0.id == current }) {
            target = groups[min(idx + 1, groups.count - 1)]
        } else {
            target = groups[0]
        }
        selectGroup(target)
        scrollRequestGroupId = target.id
    }

    public func selectPreviousGroup() {
        let groups = visibleGroups.map(\.group)
        guard !groups.isEmpty else { return }
        let target: PhotoGroup
        if let current = activeGroupId,
           let idx = groups.firstIndex(where: { $0.id == current }) {
            target = groups[max(idx - 1, 0)]
        } else {
            target = groups[0]
        }
        selectGroup(target)
        scrollRequestGroupId = target.id
    }

    // MARK: - Manual Group Merge & Split (Human Override)

    public func canMergeWithPrevious(_ groupId: String) -> Bool {
        guard let idx = allGroups.firstIndex(where: { $0.id == groupId }) else { return false }
        return idx > 0
    }

    public func canMergeWithNext(_ groupId: String) -> Bool {
        guard let idx = allGroups.firstIndex(where: { $0.id == groupId }) else { return false }
        return idx + 1 < allGroups.count
    }

    public func canSplitGroup(atItemId itemId: String) -> Bool {
        guard let group = group(containing: itemId),
              let pos = group.itemIds.firstIndex(of: itemId) else { return false }
        return pos > 0 && group.itemIds.count >= 2
    }

    public func mergeGroupWithPrevious(_ groupId: String, lang: AppLanguage) {
        guard let catalog,
              let idx = catalog.groups.firstIndex(where: { $0.id == groupId }),
              idx > 0 else { return }
        var buckets = catalog.groups.map(\.itemIds)
        let moved = buckets.remove(at: idx)
        buckets[idx - 1].append(contentsOf: moved)
        rebuildCatalogGroups(from: buckets, existing: catalog)
        activeGroupId = self.catalog?.groups[idx - 1].id
        showTransientStatus(lang == .zhCN ? "已与上一组合并" : "Merged with previous group")
    }

    public func mergeGroupWithNext(_ groupId: String, lang: AppLanguage) {
        guard let catalog,
              let idx = catalog.groups.firstIndex(where: { $0.id == groupId }),
              idx + 1 < catalog.groups.count else { return }
        var buckets = catalog.groups.map(\.itemIds)
        let nextBucket = buckets.remove(at: idx + 1)
        buckets[idx].append(contentsOf: nextBucket)
        rebuildCatalogGroups(from: buckets, existing: catalog)
        activeGroupId = self.catalog?.groups[idx].id
        showTransientStatus(lang == .zhCN ? "已与下一组合并" : "Merged with next group")
    }

    public func splitGroup(atItemId itemId: String, lang: AppLanguage) {
        guard let catalog,
              let gIdx = catalog.groups.firstIndex(where: { $0.itemIds.contains(itemId) }),
              let splitPos = catalog.groups[gIdx].itemIds.firstIndex(of: itemId),
              splitPos > 0 else { return }
        var buckets = catalog.groups.map(\.itemIds)
        let full = buckets[gIdx]
        let left = Array(full[..<splitPos])
        let right = Array(full[splitPos...])
        buckets[gIdx] = left
        buckets.insert(right, at: gIdx + 1)
        rebuildCatalogGroups(from: buckets, existing: catalog)
        activeGroupId = self.catalog?.groups[gIdx + 1].id
        showTransientStatus(lang == .zhCN ? "已从此照片拆分出新分组" : "Split into a new group here")
    }

    private func rebuildCatalogGroups(from buckets: [[String]], existing: IngestCatalog) {
        regroupTask?.cancel()
        hasManualGroups = true
        let map = Dictionary(uniqueKeysWithValues: existing.items.map { ($0.id, $0) })
        let newGroups: [PhotoGroup] = buckets.enumerated().compactMap { offset, ids in
            let items = ids.compactMap { map[$0] }
            guard let first = items.first, let last = items.last else { return nil }
            let groupNum = offset + 1
            let duration: Double = {
                if let t0 = first.metadata.captureEpochMs, let t1 = last.metadata.captureEpochMs, t1 >= t0 {
                    return Double(t1 - t0) / 1000.0
                }
                return 0
            }()
            let kind: GroupKind = items.count == 1 ? .single : .similar
            let count = items.count
            return PhotoGroup(
                id: String(format: "group-%03d", groupNum),
                index: groupNum,
                kind: kind,
                labelZh: kind == .single ? "独立画面" : "手动分组 · \(count) 张",
                labelEn: kind == .single ? "Single Shot" : "Custom Group · \(count)",
                reasonZh: "已按拍摄顺序手动整理",
                reasonEn: "Manually organized in shooting order",
                itemIds: ids,
                recommendedCoverId: first.id,
                startTimeIso: first.metadata.captureTimeIso,
                endTimeIso: last.metadata.captureTimeIso,
                durationSecs: duration,
                avgSimilarity: 1.0,
                cameraSummary: first.metadata.cameraModel ?? first.metadata.cameraMake,
                burstSource: nil,
                approxFps: nil
            )
        }
        var updated = existing
        updated.groups = newGroups
        self.catalog = reviewedCatalog(updated)
        self.collapsedGroupIds.removeAll()
    }

    private func reviewedCatalog(_ catalog: IngestCatalog) -> IngestCatalog {
        do {
            return try RustSession.ingestRegroup(catalog: catalog, grouping: catalog.grouping, preserveGroups: true)
        } catch {
            scanError = error.localizedDescription
            return catalog
        }
    }

    /// One-click assist: mark photos flagged by triage as Rejected (`X`), keeping already-Picked
    /// photos untouched and saving an undo snapshot. Never deletes files on disk.
    public func rejectFlaggedIssues(criticalOnly: Bool, lang: AppLanguage) {
        let targets = allItems.filter { item in
            guard flag(for: item.id) != .picked else { return false }
            return criticalOnly ? item.triage.isCritical : item.triage.hasBulkRejectIssue
        }
        guard !targets.isEmpty else {
            showTransientStatus(
                lang == .zhCN
                    ? (criticalOnly ? "没有待标记的严重问题照片" : "没有待标记的异常照片")
                    : (criticalOnly ? "No critical-issue photos to mark as skipped" : "No flagged photos to mark as skipped")
            )
            return
        }
        lastBulkRejectSnapshot = decisions
        for item in targets {
            var dec = decisions[item.id] ?? CullDecision(itemId: item.id)
            dec.flag = .rejected
            decisions[item.id] = dec
        }
        showTransientStatus(
            lang == .zhCN
                ? "已将 \(targets.count) 张异常照片标为跳过，可撤销"
                : "Marked \(targets.count) flagged photos as skipped. You can undo this."
        )
    }

    public func undoLastBulkReject(lang: AppLanguage) {
        guard let snap = lastBulkRejectSnapshot else { return }
        decisions = snap
        lastBulkRejectSnapshot = nil
        showTransientStatus(lang == .zhCN ? "已撤销批量跳过标记" : "Undid bulk skip")
    }

    /// Deterministically pick the single sharpest/best-exposed recommended cover in a group.
    public func pickRecommendedBest(in group: PhotoGroup) {
        setFlag(.picked, for: group.recommendedCoverId, advanceIfEnabled: false)
    }

    /// One-click initial pass: pick the highest-technical-score frame in every group.
    public func pickAllRecommendedCovers(lang: AppLanguage) {
        for group in allGroups {
            var dec = decisions[group.recommendedCoverId] ?? CullDecision(itemId: group.recommendedCoverId)
            dec.flag = .picked
            decisions[group.recommendedCoverId] = dec
        }
        showTransientStatus(
            lang == .zhCN
                ? "已为 \(allGroups.count) 个分组各选中 1 张推荐最清晰画面"
                : "Picked the sharpest recommended frame in all \(allGroups.count) groups"
        )
    }

    public func pickAll(in group: PhotoGroup) {
        for id in group.itemIds {
            setFlag(.picked, for: id, advanceIfEnabled: false)
        }
    }

    public func rejectUnpicked(in group: PhotoGroup) {
        for id in group.itemIds where flag(for: id) == .unflagged {
            setFlag(.rejected, for: id, advanceIfEnabled: false)
        }
    }

    public func clearAllMarks() {
        decisions.removeAll()
    }

    // MARK: - Batch Copy Execution

    public func prepareImportSheet() {
        // Smart default: if user already picked photos, default to PickedOnly; otherwise Unrejected.
        if pickedCount > 0 {
            importScope = .pickedOnly
        } else {
            importScope = .unrejected
        }
        lastCopyReport = nil
        lastSettlementReport = nil
        showImportSheet = true
    }

    public func runBatchImport(lang: AppLanguage) {
        guard let catalog, !isCopying, !isSettling else { return }
        let scope = importScope
        let matched = itemsMatchingImportScope(scope)
        guard !matched.isEmpty else { return }
        isCopying = true
        lastCopyReport = nil
        lastSettlementReport = nil
        Task {
            defer {
                importProgress = nil
                isCopying = false
            }
            let result = await importPhotos(matched, from: catalog, copyScope: scope)
            lastCopyReport = result.copy
            lastSettlementReport = ReviewSettlementReport(
                favoritesAdded: result.added, favoritesUpdated: result.updated,
                copiedFiles: result.copy?.copiedFiles ?? 0, trashedItems: 0,
                permanentlyDeletedItems: 0, pendingUntouchedCount: 0, errors: result.errors
            )
        }
    }

    private func showTransientStatus(_ text: String) {
        statusToast = text
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if self.statusToast == text {
                self.statusToast = nil
            }
        }
    }
}
