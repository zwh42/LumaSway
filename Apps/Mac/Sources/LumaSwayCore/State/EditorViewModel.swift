import AppKit
import Combine
import CoreGraphics
import Foundation
import Observation
import UniformTypeIdentifiers

/// The inspector and canvas observe the same rendered frame.
@MainActor
@Observable
public final class CanvasFrameStore {
    public var renderedImage: CGImage?
    /// Geometry must follow the pixels on screen, even during a coalesced edit.
    var renderedRecipe: EditRecipe = .neutral
    var originalFile: URL?
    public var previewStats: ImageStats?
    public var originalImage: CGImage?
    public var lastRenderMs: Double = 0
    public var isHiRes: Bool = true
}

/// Each gallery submits low-priority requests. A replacement gallery must be able to cancel
/// the old queue before it competes with the canvas for the session's preview renderer.
private actor PresetThumbnailRenderer {
    func render(_ plan: EditPlanPayload, with session: RustSession) -> CGImage? {
        guard !Task.isCancelled, let result = try? session.previewPlan(plan, strength: 1),
              !Task.isCancelled else { return nil }
        return try? session.renderPreview(recipe: result.recipe, maxEdge: 256)
    }
}

/// Latest-wins off-main-thread rendering coordinator.
private final class CoalescingRenderWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.lumasway.render.worker", qos: .userInteractive)
    private let lock = NSLock()
    private var pendingJob: (session: RustSession, recipe: EditRecipe, maxEdge: UInt32, includeStats: Bool, generation: UInt64)?
    private var isRunning = false
    private var latestGeneration: UInt64 = 0
    private let onFrame: @Sendable (Result<(image: CGImage, stats: ImageStats?), Error>, EditRecipe, Double, Bool, UInt64) -> Void

    init(onFrame: @escaping @Sendable (Result<(image: CGImage, stats: ImageStats?), Error>, EditRecipe, Double, Bool, UInt64) -> Void) {
        self.onFrame = onFrame
    }

    func enqueue(session: RustSession, recipe: EditRecipe, maxEdge: UInt32, includeStats: Bool) -> UInt64 {
        lock.lock()
        latestGeneration &+= 1
        let gen = latestGeneration
        pendingJob = (session, recipe, maxEdge, includeStats, gen)
        let shouldStart = !isRunning
        if shouldStart {
            isRunning = true
        }
        lock.unlock()

        if shouldStart {
            queue.async { [weak self] in
                self?.drainLoop()
            }
        }
        return gen
    }

    private func drainLoop() {
        while true {
            lock.lock()
            guard let job = pendingJob else {
                isRunning = false
                lock.unlock()
                return
            }
            pendingJob = nil
            lock.unlock()

            let t0 = CFAbsoluteTimeGetCurrent()
            let result = Result {
                try job.session.renderFrame(recipe: job.recipe, maxEdge: job.maxEdge, includeStats: job.includeStats)
            }
            onFrame(result, job.recipe, (CFAbsoluteTimeGetCurrent() - t0) * 1000, job.maxEdge > 768, job.generation)
        }
    }
}

@MainActor
@Observable
public final class EditorViewModel {
    private static var initialLanguage: AppLanguage {
        if let saved = AppLanguage(rawValue: UserDefaults.standard.string(forKey: "studioLanguage") ?? "") {
            return saved
        }
        #if LUMASWAY_LOCAL_ADVISOR_ONLY
        return Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true ? .zhCN : .en
        #else
        return .zhCN
        #endif
    }

    public var language = EditorViewModel.initialLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "studioLanguage") }
    }
    public var inspectorTab: InspectorTab = .basic
    // Agent shares the inspector, and closing it returns to the previous tool.
    private var agentSelected = false
    public private(set) var inspectorVisible = true
    var manualControlID: String?
    public var showAgentStudio: Bool {
        get { inspectorVisible && agentSelected }
        set {
            agentSelected = newValue
            if newValue { inspectorVisible = true }
        }
    }
    public var histogramExpanded = UserDefaults.standard.object(forKey: "studioHistogram") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(histogramExpanded, forKey: "studioHistogram")
            if histogramExpanded { requestHiResRender() }
        }
    }
    public var showHome = false
    // "Use saved" belongs to one decision in this sheet. Closing it or changing
    // the reviewed version/preview must always ask again.
    private struct SavedOnly: Equatable {
        let project: ProjectInspect
        let draft: ReviewInput
    }
    private var savedOnly: SavedOnly?
    public var showExportSheet = false {
        didSet { if !showExportSheet { savedOnly = nil } }
    }
    var exportsSavedWhilePreviewing: Bool {
        guard let savedOnly else { return false }
        return inspect == savedOnly.project && reviewInput == savedOnly.draft
    }
    public var showExportDecision: Bool {
        showExportSheet && activeTurnId != nil && !exportsSavedWhilePreviewing
    }
    private var exportAvailable: Bool {
        isEditing && !windowAgent.locked && !isExporting && !isGeneratingAI && checks.pending == nil
    }
    public var canRequestExport: Bool { exportAvailable && !showExportSheet }
    var canSaveExport: Bool {
        showExportSheet && !showExportDecision && exportAvailable && inspect != nil
    }
    var canApplyForExport: Bool {
        showExportDecision && exportAvailable && inspect?.readOnly == false &&
            activeTurn?.enabledOperationIds.isEmpty == false
    }
    public var isExporting = false
    public var exportError: String?
    public private(set) var isOpening = false
    public let recentProjects = RecentProjectStore()
    public var isEditing: Bool { hasProject && !showHome && !showBatchImport && !isOpening }
    public var canAdjust: Bool {
        isEditing && !windowAgent.locked && activeTurnId == nil && inspect?.readOnly == false &&
            !showExportSheet && !isExporting
    }
    var analysisVisible: Bool { inspectorVisible && !agentSelected && inspectorTab == .analysis }
    public var activeTurn: AgentTurn? {
        guard let activeTurnId else { return nil }
        return agentTurns.last { $0.id == activeTurnId && $0.status == .staged }
    }

    public func selectTool(_ tab: InspectorTab) {
        agentSelected = false
        inspectorVisible = true
        inspectorTab = tab
    }

    public func toggleInspector() {
        inspectorVisible.toggle()
    }

    public func requestExport() {
        guard canRequestExport else { return }
        exportError = nil
        savedOnly = nil
        showExportSheet = true
    }

    public func resolveExport(apply: Bool) {
        guard showExportDecision, exportAvailable, let turn = activeTurn else { return }
        exportError = nil
        if apply {
            guard canApplyForExport else { return }
            applyTurn(id: turn.id)
        } else if let project = inspect, let input = reviewInput {
            savedOnly = SavedOnly(project: project, draft: input)
        }
    }

    func reconsiderExport() {
        guard !isExporting, exportsSavedWhilePreviewing else { return }
        exportError = nil
        savedOnly = nil
    }

    // Keep preview data separate from the original image analysis.
    public let canvas = CanvasFrameStore()

    // Catalog & metadata loaded once from Rust core
    public var controls: [ControlSpec] = []
    public var presets: [SmartPreset] = []
    var photoSkills: [PhotoSkill] = []
    var isMatchDraft: Bool {
        photoSkills.contains { $0.id == "match" && $0.remainder(in: aiPrompt) != nil }
    }
    public var providers: [ProviderPreset] = []
    public var providerAdvisories: [ProviderAdvisory] = []
    public var authStatuses: [String: ProviderAuthStatus] = [:]
    public var licenseNotices: String = ""

    // Active project state
    public var inspect: ProjectInspect?
    public var stats: ImageStats?
    public var history: [RevisionRecord] = []
    public var draftRecipe: EditRecipe = .neutral

    // Read-only photographic analysis, broadcast scopes & reference comparison state
    public var analysisEnvelope: SessionAnalyzeEnvelope?
    public var referenceCompare: ReferenceCompareEnvelope?
    public var referencePhotoURL: URL?
    public var analysisMode: AnalysisDisplayMode = .current
    public var selectedScopeKind: BroadcastScopeKind = .waveform
    public var isAnalyzing: Bool = false

    // Canvas interaction state
    public var showExifEditor = false
    var cropEditor: CropEditSession?
    var snapshotNames: [String:String] = [:]
    var studioReference: StudioReference?
    func snapshot(_ action: String, revision: UInt64? = nil, name: String? = nil) {
        guard let project = inspect, action == "list" || canAdjust else { return }
        do {
            let request = SnapshotRequest(project: project.projectPath, action: action, revision: revision, name: name,
                                          baseRevision: project.currentRevision, requestId: UUID().uuidString)
            snapshotNames = try RustSession.snapshot(request).names
            if action == "restore" { refreshInspection() }
        } catch { errorMessage = error.localizedDescription }
    }

    var repairSlot = 1
    var maskPositionSlot = 1
    var maskPositionSecond = false
    var probeTool = ProbeTool.off
    var probePins: [CGPoint] = []
    var probeBaseline: EditRecipe?
    var probeHint: String?
    var probeSession: RustSession? { session }

    func commitProbe(_ operations: [EditOperationPayload], title: String) {
        guard let project = inspect, let session, canAdjust, !operations.isEmpty else { return }
        let plan = EditPlanPayload(schemaVersion: 1, assetId: project.assetId,
                                   baseRevision: project.currentRevision, requestId: nextRequestId(prefix: "probe"),
                                   summary: title, intentUnderstanding: nil, operations: operations)
        commitPlan(plan, strength: 1, session: session)
    }

    var pointColorSlot: Int?
    public var showSplitCompare: Bool = false
    private(set) var comparisonPin: ComparisonPin?

    var proofSettings = SoftProofSettings()

    var activeLookID: String? {
        guard let turn = activeTurn, turn.id.hasPrefix("preset-") else { return nil }
        return turn.citations.first?.styleId
    }

    var renderedLookCode: String? {
        guard let id = activeLookID, canvas.renderedRecipe == draftRecipe else { return nil }
        return FilmstripLook.codes(in: presets)[id]
    }

    var renderedLook: ComparisonPin.Look? {
        guard let id = activeLookID, let turn = activeTurn, canvas.renderedRecipe == draftRecipe else { return nil }
        return ComparisonPin.Look(id: id, name: turn.plan.summary ?? id, code: renderedLookCode,
                                  plan: turn.plan, strength: turn.strength, enabled: turn.enabledOperationIds)
    }

    private var restorableLook: ComparisonPin.Look? {
        guard let project = inspect, let pin = comparisonPin,
              let look = pin.restorableLook(in: project, recipe: draftRecipe),
              agentTurns.contains(where: { $0.plan == look.plan && $0.id == look.plan.requestId }) else { return nil }
        return look
    }

    var canRestorePinnedLook: Bool {
        !isExporting && !isGeneratingAI && !windowAgent.locked && isEditing && !peekingOriginal
            && pointColorSlot == nil && restorableLook != nil
    }

    /// Restore only a local look. Never replay a provider request, skip review or duplicate a turn ID.
    func restorePinnedLook() {
        guard canRestorePinnedLook, let look = restorableLook,
              let index = agentTurns.firstIndex(where: { $0.id == look.plan.requestId }) else { return }
        for i in agentTurns.indices where agentTurns[i].status == .staged {
            agentTurns[i].status = .discarded
        }
        agentTurns[index].enabledOperationIds = look.enabled
        agentTurns[index].strength = look.strength
        agentTurns[index].status = .staged
        activeTurnId = look.plan.requestId
        toggleComparisonPin()
        previewTurn(id: look.plan.requestId, interactive: false)
    }

    var canPinPreview: Bool {
        isEditing && !peekingOriginal && pointColorSlot == nil && !windowAgent.locked &&
        (!proofSettings.enabled || showSplitCompare) &&
        canvas.renderedImage != nil && canvas.isHiRes && canvas.renderedRecipe == draftRecipe
    }

    var pinTitle: String {
        if comparisonPin != nil { return language == .zhCN ? "取消固定 A" : "Unpin A" }
        if proofSettings.enabled && !showSplitCompare {
            return language == .zhCN ? "关闭软打样后可固定 A" : "Turn off soft proofing to pin A"
        }
        return language == .zhCN ? "固定当前预览为 A" : "Pin this preview as A"
    }

    public func toggleComparisonPin() {
        if comparisonPin != nil {
            comparisonPin = nil
            showSplitCompare = false
        } else if canPinPreview, let project = inspect, let image = canvas.renderedImage {
            comparisonPin = ComparisonPin(image: image, projectPath: project.projectPath,
                                          recipe: canvas.renderedRecipe, look: renderedLook)
            splitPosition = 0.5
            showSplitCompare = true
        }
    }

    public var splitPosition: CGFloat = 0.5
    public var peekingOriginal: Bool = false
    public var zoomScale: CGFloat = 1.0

    #if !LUMASWAY_LOCAL_ADVISOR_ONLY
    let providerKeys = ProviderKeySession()
    @ObservationIgnored private var keySessionObservers = Set<AnyCancellable>()
    #endif

    // Dedicated Agent Studio state
    let windowAgent = WindowAgent()
    func stageWindowPlan(_ plan: EditPlanPayload, strength: Double) {
        let title = language == .zhCN ? "外部 Agent 方案" : "External agent proposal"
        showAgentStudio = true
        appendAndPreviewTurn(AgentTurn(id: plan.requestId, userPrompt: title, providerLabel: title,
            intentUnderstanding: plan.summary ?? title, summary: title, citations: [], plan: plan,
            enabledOperationIds: Set(plan.operations.map(\.controlId)), strength: strength, status: .staged))
    }

    let checks = ProposalChecks()
    var reviewInput: ReviewInput? {
        guard let turn = activeTurn else { return nil }
        return checks.input(filteredPlan(for: turn), turn.strength)
    }

    func restoreProposal(_ turn: AgentTurn) {
        guard !isGeneratingAI, turn.status == .discarded,
              turn.plan.assetId == inspect?.assetId, turn.plan.baseRevision == inspect?.currentRevision,
              let index = agentTurns.firstIndex(where: { $0.id == turn.id }) else { return }
        if let active = activeTurnId { discardTurn(id: active) }
        agentTurns[index].status = .staged
        activeTurnId = turn.id
        previewTurn(id: turn.id, interactive: false)
    }

    func draftReview(_ turn: AgentTurn, focus: String? = nil) {
        guard let text = checks.refinement(reviewInput, zh: language == .zhCN, intent: turn.userPrompt, focus: focus) else { return }
        #if !LUMASWAY_LOCAL_ADVISOR_ONLY
        aiSendPreview = false
        #endif
        aiPrompt = text
        editingAgentPrompt = true
    }

    public var agentTurns: [AgentTurn] = []
    var editingAgentPrompt = false
    private(set) var lastAgentSteps: AgentStepRecord?

    private func recordAgentSteps(_ changes: [RecipeChangePayload], applied: Bool) {
        guard let project = inspect else { return }
        let record = AgentStepRecord(changes: changes, applied: applied)
        let next = record.steps.isEmpty ? nil : record
        guard next != lastAgentSteps else { return }
        lastAgentSteps = next
        AgentStepRecord.write(next, for: project)
    }
    public var activeTurnId: String?
    #if LUMASWAY_LOCAL_ADVISOR_ONLY
    public let selectedProviderId = "mock"
    public let customModelId = ""
    public let customBaseUrl = ""
    public let aiSendPreview = false
    #else
    public var selectedProviderId: String = "mock" {
        didSet {
            guard oldValue != selectedProviderId else { return }
            customModelId = ""
            customBaseUrl = ""
            imageInputModels = []
            aiSendPreview = false
        }
    }
    public var customModelId: String = "" {
        didSet { if oldValue != customModelId { aiSendPreview = false } }
    }
    public var customBaseUrl: String = "" {
        didSet { if oldValue != customBaseUrl { aiSendPreview = false; imageInputModels = [] } }
    }
    var imageInputModels: [DiscoveredModel] = [] {
        didSet { if !canSendPhoto { aiSendPreview = false } }
    }
    public var aiSendPreview: Bool = false
    #endif
    public var aiPrompt: String = "" {
        didSet { if aiPrompt.isEmpty { needsModelForDraft = false } }
    }
    public var isGeneratingAI: Bool = false
    public var streamingOutputText: String = ""
    public var streamingChunkCount: Int = 0
    public var lastTokenUsage: TokenUsage? = nil
    public var sessionInputTokens: UInt64 = 0
    public var sessionOutputTokens: UInt64 = 0
    public var sessionTotalTokens: UInt64 = 0

    // Sheets & banners
    let library = LibraryBrowser()
    public var favoriteLibrary: FavoritePhotoLibrary { library.imports }
    var deletion: LibraryDeletion { library.deletion }
    var showDeletionSheet = false
    public var showBatchImport: Bool = false
    public let batchImport = BatchImportViewModel()
    public let sdMonitor = SDCardVolumeMonitor()
    public var showSettingsSheet: Bool = false
    var showingConnectionChoices = false
    var verifiedConnection: ModelConnection?
    var needsModelForDraft = false
    public var showLicensesSheet: Bool = false
    public var statusMessage: String? {
        didSet { if statusMessage == nil { exportedFile = nil } }
    }
    private(set) var exportedFile: URL?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    public var errorMessage: String?

    private var session: RustSession?
    private var settleTask: Task<Void, Never>?
    private var analysisTask: Task<Void, Never>?
    private var requestCounter: Int = 0
    // Block earlier projects and edits, but allow intermediate frames within a drag.
    @ObservationIgnored private var earliestFrame: UInt64 = 0
    private var proposalRequest: String?
    private var renderWorker: CoalescingRenderWorker?
    private let presetRenderer = PresetThumbnailRenderer()

    public var strings: AppStrings { AppStrings(language) }
    public var hasProject: Bool { inspect != nil && session != nil }

    public init() {
        self.batchImport.favoriteLibrary = self.favoriteLibrary
        let canvasStore = self.canvas
        self.renderWorker = CoalescingRenderWorker { [weak self] result, recipe, ms, isHiRes, gen in
            Task { @MainActor [weak self] in
                guard let self, gen >= self.earliestFrame else { return }
                self.earliestFrame = gen
                switch result {
                case .success(let frame):
                    if let pin = self.comparisonPin, pin.geometry != recipe.comparisonGeometry {
                        self.toggleComparisonPin()
                        self.showToast(self.language == .zhCN ? "构图已变，已取消固定 A" : "Framing changed. A was unpinned.")
                    }
                    canvasStore.renderedImage = frame.image
                    canvasStore.renderedRecipe = recipe
                    canvasStore.previewStats = frame.stats
                    canvasStore.lastRenderMs = ms
                    canvasStore.isHiRes = isHiRes
                case .failure(let error):
                    self.errorMessage = error.localizedDescription
                }
            }
        }
        #if !LUMASWAY_LOCAL_ADVISOR_ONLY
        let workspace = NSWorkspace.shared.notificationCenter
        let lockEvents = [
            workspace.publisher(for: NSWorkspace.willSleepNotification),
            workspace.publisher(for: NSWorkspace.sessionDidResignActiveNotification),
            DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.screenIsLocked"))
        ]
        Publishers.MergeMany(lockEvents)
            .sink { [providerKeys] _ in Task { await providerKeys.clear() } }
            .store(in: &keySessionObservers)
        #endif
        loadStaticMetadata()
        #if !LUMASWAY_LOCAL_ADVISOR_ONLY
        restoreConnection()
        #endif
    }

    public func loadStaticMetadata() {
        do {
            let schema = try RustSession.loadSchema()
            self.controls = schema.controls
            self.presets = schema.presets
            self.photoSkills = schema.photoSkills
            let catalog = try RustSession.loadProviderCatalog()
            #if LUMASWAY_LOCAL_ADVISOR_ONLY
            self.providers = catalog.providers.filter { $0.id == selectedProviderId && $0.offline }
            #else
            self.providers = catalog.providers
            self.providerAdvisories = catalog.advisories ?? []
            #endif
            self.licenseNotices = try RustSession.loadLicenses().notices
            refreshAuthStatuses()
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    public func refreshAuthStatuses() {
        #if !LUMASWAY_LOCAL_ADVISOR_ONLY
        if let env = try? RustSession.loadAuthStatuses() {
            self.authStatuses = Dictionary(uniqueKeysWithValues: env.statuses.map { ($0.provider, $0) })
        }
        #endif
    }

    public func controlSpec(for id: String) -> ControlSpec? {
        controls.first { $0.id == id }
    }

    public func nextRequestId(prefix: String) -> String {
        requestCounter += 1
        return "\(prefix)-\(Int(Date().timeIntervalSince1970))-\(requestCounter)"
    }

    // MARK: - Opening / Creating Projects

    private var updatingLibraryMarks = false
    public var isImporting: Bool {
        updatingLibraryMarks || library.importer.isRunning || batchImport.isSettling || batchImport.isCopying || deletion.isRunning
    }

    public var canReviewPhotos: Bool {
        !isOpening && !isImporting && !library.loading && !library.visible.isEmpty
    }

    public var canZoom: Bool {
        isEditing || (!showBatchImport && !isOpening && !isImporting && !showDeletionSheet &&
                      !library.visible.isEmpty && (!hasProject || showHome))
    }

    public func zoom(by direction: Int) {
        guard canZoom else { return }
        if isEditing {
            zoomScale = direction == 0 ? 1 : min(6, max(1, zoomScale + CGFloat(direction) * 0.25))
        } else {
            library.zoom(by: direction)
        }
    }

    public func showLibrary(imported: Bool = false) {
        guard !isOpening, !isImporting else { return }
        statusMessage = nil
        if comparisonPin != nil { toggleComparisonPin() }
        showBatchImport = false
        showHome = true
        if imported {
            library.sidebarVisible = true
            library.choose(.imported)
            library.selection = favoriteLibrary.entries.first?.primaryURL.standardizedFileURL.path
        }
    }

    public func reviewPhotos() {
        guard canReviewPhotos else { return }
        showLibrary()
        library.startReview()
    }

    public func showPicks() {
        guard !isOpening, !isImporting else { return }
        showLibrary()
        library.importer.result = nil
        library.sidebarVisible = true
        library.choose(.picked)
    }

    /// Imported photos stay on the immediate keyboard path. Project-only
    /// photos need a persistent reference before the first mark can be saved.
    private func withReviewPhoto(_ photo: LibraryPhoto, action: @escaping (LibraryPhoto) -> Void) {
        guard !isOpening, !isImporting, photo.canReview else { return }
        if photo.imported != nil {
            action(photo)
            return
        }
        updatingLibraryMarks = true
        Task {
            defer { updatingLibraryMarks = false }
            do { action(try await library.referenceProjectPhoto(photo)) }
            catch {
                errorMessage = (language == .zhCN ? "无法将照片加入图库。" : "Couldn’t add the photo to the library. ") +
                    LibraryDeletion.message(for: error, language: language)
            }
        }
    }

    func undoLibraryMark() {
        guard !isOpening, !isImporting, !showDeletionSheet, library.bulkMarkUndo != nil else { return }
        updatingLibraryMarks = true
        Task {
            defer { updatingLibraryMarks = false }
            do { try await library.undoBulkMark() }
            catch { errorMessage = LibraryDeletion.message(for: error, language: language) }
        }
    }

    func applyLibraryMark(_ action: LibraryMarkAction, to photos: [LibraryPhoto]) {
        guard !isOpening, !isImporting, !showDeletionSheet, let first = photos.first else { return }
        if photos.count == 1 {
            switch action {
            case .pick: togglePick(first)
            case .deletion: toggleDeletion(first)
            case .clearFlags:
                if library.isPicked(first) { togglePick(first) }
                else if library.isMarked(first) { toggleDeletion(first) }
            case .rating, .adjustRating:
                if let stars = action.newRating(from: library.rating(for: first)) { setRating(stars, for: first) }
            }
            return
        }
        updatingLibraryMarks = true
        Task {
            defer { updatingLibraryMarks = false }
            do { try await library.applyMark(action, to: photos) }
            catch { errorMessage = LibraryDeletion.message(for: error, language: language) }
        }
    }

    func togglePick(_ photo: LibraryPhoto) {
        withReviewPhoto(photo) { [self] photo in
            do { try library.togglePick(photo) }
            catch {
                errorMessage = (language == .zhCN ? "无法保存选片。" : "Couldn’t save picks. ") + error.localizedDescription
            }
        }
    }

    func setRating(_ stars: UInt8, for photo: LibraryPhoto) {
        guard stars <= 5, stars != library.rating(for: photo) else { return }
        withReviewPhoto(photo) { [self] photo in
            do { try library.setRating(stars, for: photo) }
            catch { errorMessage = (language == .zhCN ? "无法保存星级。" : "Couldn’t save rating. ") + error.localizedDescription }
        }
    }

    func toggleDeletion(_ photo: LibraryPhoto) {
        guard photo.canMarkForDeletion || library.isMarked(photo) else { return }
        withReviewPhoto(photo) { [self] photo in
            do { try library.toggleDeletion(photo) }
            catch { errorMessage = LibraryDeletion.message(for: error, language: language) }
        }
    }

    func finishReview() {
        guard !isOpening, !isImporting, !showDeletionSheet else { return }
        if deletion.markedPaths.isEmpty { library.finishReview() }
        else { showDeletionSheet = true }
    }

    public func importPhotos() {
        guard !isOpening, !isImporting else { return }
        library.importer.choosePhotos(library: favoriteLibrary, language: language)
        if library.importer.isRunning {
            library.sidebarVisible = true
            showHome = true
            showBatchImport = false
        }
    }

    func addToLibrary(_ photo: LibraryPhoto) {
        withReviewPhoto(photo) { _ in }
    }

    func editPhoto(_ photo: LibraryPhoto) {
        guard !isOpening, !isImporting, !isExporting, !isGeneratingAI else { return }
        if library.visible.contains(where: { $0.id == photo.id }) { library.selection = photo.id }
        guard photo.isAvailable else {
            #if LUMASWAY_MAC_APP_STORE
            errorMessage = language == .zhCN
                ? "请连接原片所在的设备，或再次从「导入照片」选择原片或文件夹以恢复访问。"
                : "Reconnect the drive or select the original or its folder again in Import Photos to restore access."
            #else
            errorMessage = language == .zhCN ? "请连接原片所在的设备，再打开照片。" : "Reconnect the drive containing this photo."
            #endif
            return
        }
        let project = library.project(for: photo)
        if let inspect, hasProject, library.editingID == photo.id,
           project?.standardizedFileURL.path == URL(fileURLWithPath: inspect.projectPath).standardizedFileURL.path {
            library.showGrid()
            showHome = false
            showBatchImport = false
            return
        }
        if let project {
            openExistingProject(at: project)
        } else {
            createProject(for: photo.primaryURL)
        }
    }

    public func openPhotoPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.jpeg, .png, .tiff, .webP, .bmp, .heic, .rawImage]
        panel.message = language == .zhCN
            ? "直接进入暗房。要将照片加入图库，请选择「导入照片」。"
            : "Open directly in the darkroom. Choose Import Photos to add photos to the library."
        if panel.runModal() == .OK, let url = panel.url {
            openPhoto(at: url)
        }
    }

    public func openProjectPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            openExistingProject(at: url)
        }
    }

    public func loadBuiltInDemo() {
        guard !isOpening else { return }
        isOpening = true
        errorMessage = nil
        Task {
            defer { isOpening = false }
            do {
                let (sess, env, origImg) = try await Task.detached(priority: .userInitiated) {
                    let baseDir = FileManager.default.temporaryDirectory
                        .appendingPathComponent("LumaSwayDemo-\(UUID().uuidString.prefix(8))", isDirectory: true)
                    try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
                    let sample = StudioPhoto.url("rainy-street")
                    let photoURL = baseDir.appendingPathComponent(sample?.lastPathComponent ?? "sunset-demo.png")
                    let projectDir = photoURL.deletingPathExtension().appendingPathExtension("photoproj")
                    if let sample {
                        try FileManager.default.copyItem(at: sample, to: photoURL)
                    } else {
                        try RustSession.createDemoPhoto(at: photoURL)
                    }
                    let sess = try RustSession.create(inputURL: photoURL, projectDir: projectDir, portable: false)
                    let env = try sess.inspect(includeStats: true)
                    let orig = try sess.renderOriginal(maxEdge: 1600)
                    return (sess, env, orig)
                }.value

                attachSession(sess, env: env, original: origImg, remember: false)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func handleDroppedURLs(_ urls: [URL]) -> Bool {
        guard !isOpening, !isImporting, let url = urls.first, urls.allSatisfy(\.isFileURL) else { return false }
        if !showBatchImport, !hasProject || showHome,
           !urls.contains(where: { $0.pathExtension.lowercased() == "photoproj" }) {
            library.sidebarVisible = true
            library.importer.start(urls: urls, library: favoriteLibrary, language: language)
            return true
        }
        guard urls.count == 1 else { return false }
        if url.pathExtension.lowercased() == "photoproj" {
            showBatchImport = false
            openExistingProject(at: url)
        } else if showBatchImport || (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            showBatchImport = true
            batchImport.openReviewSource(at: url)
        } else {
            showBatchImport = false
            openPhoto(at: url)
        }
        return true
    }

    public func handleDroppedURL(_ url: URL) {
        _ = handleDroppedURLs([url])
    }

    public func openBatchImport(volume: RemovableMediaVolume? = nil) {
        guard !isImporting else { return }
        library.importer.result = nil
        showBatchImport = true
        if let volume {
            batchImport.scan(volume: volume)
        }
    }

    public func openPhoto(at inputURL: URL) {
        #if LUMASWAY_MAC_APP_STORE
        Task { await StoreFileAccess.shared.remember([inputURL]) }
        #endif
        let source = inputURL.resolvingSymlinksInPath().standardizedFileURL
        if let photo = library.photos.first(where: { $0.id == source.path }) {
            editPhoto(photo)
        } else if let project = library.openedProject(for: source) {
            openExistingProject(at: project)
        } else {
            createProject(for: source)
        }
    }

    private func createProject(for inputURL: URL) {
        guard !isOpening else { return }
        isOpening = true
        errorMessage = nil
        Task {
            defer { isOpening = false }
            do {
                let (sess, env, origImg) = try await Task.detached(priority: .userInitiated) {
                    let projectsRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                        .appendingPathComponent("LumaSway/Projects", isDirectory: true)
                    try FileManager.default.createDirectory(at: projectsRoot, withIntermediateDirectories: true)
                    let stem = inputURL.deletingPathExtension().lastPathComponent
                    let projDir = projectsRoot.appendingPathComponent("\(stem)-\(UUID().uuidString.prefix(6)).photoproj", isDirectory: true)
                    let sess: RustSession
                    if let appleSession = try MacAppleImageDecoder.createSessionIfNeeded(inputURL: inputURL, projectDir: projDir) {
                        sess = appleSession
                    } else {
                        sess = try RustSession.create(inputURL: inputURL, projectDir: projDir, portable: false)
                    }
                    let env = try sess.inspect(includeStats: true)
                    let orig = try sess.renderOriginal(maxEdge: 1600)
                    return (sess, env, orig)
                }.value

                attachSession(sess, env: env, original: origImg, source: inputURL)
                showToast(language == .zhCN ? "已打开 \(inputURL.lastPathComponent)" : "Opened \(inputURL.lastPathComponent)")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    public func openExistingProject(at projectDir: URL) {
        guard !isOpening else { return }
        isOpening = true
        errorMessage = nil
        Task {
            defer { isOpening = false }
            do {
                #if LUMASWAY_MAC_APP_STORE
                await StoreFileAccess.shared.restore([projectDir.path])
                try await restoreOriginalAccess(in: projectDir)
                #endif
                let (sess, env, origImg) = try await Task.detached(priority: .userInitiated) {
                    let sess = try MacAppleImageDecoder.openSession(projectDir: projectDir)
                    let env = try sess.inspect(includeStats: true)
                    let orig = try sess.renderOriginal(maxEdge: 1600)
                    return (sess, env, orig)
                }.value

                #if LUMASWAY_MAC_APP_STORE
                await StoreFileAccess.shared.remember([projectDir])
                #endif
                attachSession(sess, env: env, original: origImg)
                showToast(language == .zhCN ? "已恢复项目 \(projectDir.lastPathComponent)" : "Opened \(projectDir.lastPathComponent)")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    #if LUMASWAY_MAC_APP_STORE
    /// A project from another Mac can reference a file outside the project
    /// directory. Never widen the grant to the whole containing folder.
    private func restoreOriginalAccess(in directory: URL) async throws {
        struct Source: Decodable { let portable: Bool; let originalPath: String }
        let manifest = directory.appendingPathComponent("manifest.json")
        guard (try? manifest.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              let source = try? JSONDecoder().decode(Source.self, from: Data(contentsOf: manifest)),
              !source.portable, source.originalPath.hasPrefix("/"), !source.originalPath.contains("\0") else { return }
        await StoreFileAccess.shared.restore([source.originalPath])
        guard !FileManager.default.isReadableFile(atPath: source.originalPath) else { return }
        let original = URL(fileURLWithPath: source.originalPath, isDirectory: false).standardizedFileURL
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .rawImage]
        panel.message = language == .zhCN
            ? "请选择项目引用的原片「\(original.lastPathComponent)」。"
            : "Select the original file referenced by the project, \(original.lastPathComponent)."
        guard panel.runModal() == .OK, let selected = panel.url,
              selected.standardizedFileURL.path == original.path else { throw CocoaError(.fileReadNoPermission) }
        await StoreFileAccess.shared.remember([selected])
    }
    #endif

    private func attachSession(_ newSession: RustSession, env: SessionInspectEnvelope, original: CGImage, remember: Bool = true, source: URL? = nil) {
        analysisTask?.cancel()
        isAnalyzing = false
        isGeneratingAI = false
        proposalRequest = nil
        aiPrompt = ""
        clearStreamingOutput()
        comparisonPin = nil
        proofSettings.enabled = false
        lookFilter = PresetGalleryFilter()
        canvas.renderedImage = nil
        canvas.renderedRecipe = .neutral
        canvas.previewStats = nil
        splitPosition = 0.5
        showHome = false
        showBatchImport = false
        showExportSheet = false
        library.track(remember ? env.project : nil, source: source)
        library.importer.result = nil
        if remember {
            recentProjects.record(url: URL(fileURLWithPath: env.project.projectPath),
                                  photoName: URL(fileURLWithPath: env.project.originalPath).lastPathComponent)
        }
        self.showExifEditor = false
        self.cropEditor = nil
        snapshotNames = [:]
        studioReference = nil
        repairSlot = 1
        probeTool = .off
        probePins = []
        probeBaseline = nil
        probeHint = nil
        windowAgent.stop(self)
        checks.reset()
        self.session = newSession
        self.inspect = env.project
        self.stats = env.stats
        self.history = env.history
        self.draftRecipe = env.project.recipe
        self.agentTurns = []
        self.editingAgentPrompt = false
        self.lastAgentSteps = AgentStepRecord.read(env.project)
        self.activeTurnId = nil
        self.zoomScale = 1.0
        self.pointColorSlot = nil
        self.showSplitCompare = false
        self.peekingOriginal = false
        self.canvas.originalImage = original
        self.canvas.originalFile = env.project.portable
            ? try? MacAppleImageDecoder.portableOriginal(in: URL(fileURLWithPath: env.project.projectPath),
                                                       path: env.project.originalPath)
            : URL(fileURLWithPath: env.project.originalPath)
        self.analysisEnvelope = nil
        self.referenceCompare = nil
        self.referencePhotoURL = nil
        self.analysisMode = .current
        requestHiResRender()
        if analysisVisible { refreshAnalysis() }
    }

    public func refreshInspection() {
        guard let session else { return }
        do {
            let env = try session.inspect(includeStats: true)
            self.inspect = env.project
            self.stats = env.stats
            self.history = env.history
            self.draftRecipe = env.project.recipe
            requestHiResRender()
            invalidateAnalysis()
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    // MARK: - Photographic Analysis, Scopes & Reference Comparison

    private func invalidateAnalysis(deferRefresh: Bool = false) {
        analysisTask?.cancel()
        isAnalyzing = false
        analysisEnvelope = nil
        referenceCompare = nil
        if !deferRefresh && analysisVisible { refreshAnalysis() }
    }

    public func refreshAnalysis(includeScopes: Bool = true) {
        guard let session else { return }
        let recipe = draftRecipe
        let refURL = referencePhotoURL
        analysisTask?.cancel()
        isAnalyzing = true
        analysisTask = Task {
            do {
                if let refURL {
                    let cmp = try await Task.detached(priority: .userInitiated) {
                        try session.compareReference(recipe: recipe, referenceURL: refURL, includeScopes: includeScopes)
                    }.value
                    guard !Task.isCancelled else { return }
                    self.referenceCompare = cmp
                    self.analysisEnvelope = SessionAnalyzeEnvelope(analysis: cmp.current, scopes: cmp.currentScopes)
                } else {
                    let env = try await Task.detached(priority: .userInitiated) {
                        try session.analyze(recipe: recipe, includeScopes: includeScopes)
                    }.value
                    guard !Task.isCancelled else { return }
                    self.analysisEnvelope = env
                    self.referenceCompare = nil
                }
                self.isAnalyzing = false
            } catch {
                guard !Task.isCancelled else { return }
                self.isAnalyzing = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    public func pickReferencePhotoPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.jpeg, .png, .tiff, .webP, .bmp, .heic, .rawImage]
        if panel.runModal() == .OK, let url = panel.url {
            self.referenceCompare = nil
            self.referencePhotoURL = url
            self.analysisMode = .compare
            refreshAnalysis(includeScopes: true)
        }
    }

    public func clearReferencePhoto() {
        if case .file = studioReference { studioReference = nil }
        referencePhotoURL = nil
        referenceCompare = nil
        analysisMode = .current
        refreshAnalysis(includeScopes: true)
    }

    func previewComposition(intent: String) {
        guard canAdjust, !isGeneratingAI, !isAnalyzing, analysisMode != .reference,
              let project = inspect, draftRecipe == project.recipe,
              let advice = analysisEnvelope?.analysis.composition.colorLayout?.advice.first(where: { $0.intent == intent }),
              let operation = advice.operation else { return }
        let label = language == .zhCN ? "构图评片" : "Composition review"
        let summary = advice.edit.text(for: language)
        let plan = EditPlanPayload(schemaVersion: 1, assetId: project.assetId,
                                   baseRevision: project.currentRevision, requestId: UUID().uuidString,
                                   summary: summary, intentUnderstanding: advice.evidence, operations: [operation])
        appendAndPreviewTurn(AgentTurn(
            id: plan.requestId, userPrompt: label, providerLabel: language == .zhCN ? "本地测量" : "Local measurements",
            intentUnderstanding: summary, summary: summary, citations: [], plan: plan,
            enabledOperationIds: [operation.controlId], strength: 1, status: .staged
        ))
    }

    public func applyDetectedHorizonStraighten() {
        guard canAdjust, let angle = analysisEnvelope?.analysis.composition.horizonAngleDegrees else { return }
        let correction = max(-45.0, min(45.0, Double(-angle)))
        draftRecipe.geometryStraighten = correction
        commitScalarChange(
            id: "geometry.straighten",
            value: correction,
            summary: language == .zhCN ? "按地平线检测拉直" : "Auto-straighten horizon"
        )
        showToast(
            language == .zhCN
                ? String(format: "已按地平线检测拉直 %+.1f°", correction)
                : String(format: "Straightened horizon by %+.1f°", correction)
        )
    }

    public func askAiToMatchReference() {
        guard let cmp = referenceCompare else { return }
        let highlightsText = cmp.diff.highlights
            .map { $0.text(for: language) }
            .joined(separator: " ")
        let prompt = language == .zhCN
            ? "请参考选定参考图的定量分析结果调色，使当前图贴近参考图的影调（\(cmp.reference.tonal.label.zhCn)）、配色（\(cmp.reference.harmony.label.zhCn)）与分区色彩倾向。定量差异：\(highlightsText)"
            : "Grade the current photo to move closer to the reference photo's tonal class (\(cmp.reference.tonal.label.en)), color harmony (\(cmp.reference.harmony.label.en)), and zone color balance. Measured deltas: \(highlightsText)"
        showAgentStudio = true
        aiPrompt = prompt
        if !usingInteractivePlan { requestAiProposal() }
    }

    // MARK: - Preview rendering

    /// Fast scrub render (768px cached pyramid, ~1.5-3ms off main thread) + automatic 1600px hi-res settle.
    public func requestInteractiveRender() {
        guard let session, let renderWorker else { return }
        _ = renderWorker.enqueue(session: session, recipe: draftRecipe, maxEdge: 768, includeStats: histogramExpanded)

        settleTask?.cancel()
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(110))
            guard !Task.isCancelled, let self else { return }
            self.requestHiResRender()
            if self.analysisVisible { self.refreshAnalysis() }
        }
    }

    public func requestHiResRender() {
        guard let session, let renderWorker else { return }
        settleTask?.cancel()
        earliestFrame = renderWorker.enqueue(session: session, recipe: draftRecipe, maxEdge: 1600, includeStats: histogramExpanded)
    }

    // MARK: - Direct Parameter Edits & Commits

    func commitLayer(_ layer: LocalAdjustmentLayer, slot: Int, summary: String) {
        guard let session, let project = inspect, canAdjust, LocalAdjustmentLayer.slots.contains(slot) else { return }
        var target = project.recipe
        target[local: slot] = layer
        let operations = LocalAdjustmentLayer.paths.keys.sorted().compactMap { id -> EditOperationPayload? in
            guard id.hasPrefix("local.\(slot)."), let path = LocalAdjustmentLayer.paths[id],
                  project.recipe[keyPath: path] != target[keyPath: path] else { return nil }
            return EditOperationPayload(op: "set", id: id, value: .number(target[keyPath: path]))
        }
        guard !operations.isEmpty else { return }
        let plan = EditPlanPayload(schemaVersion: 1, assetId: project.assetId,
            baseRevision: project.currentRevision, requestId: nextRequestId(prefix: "mask"),
            summary: summary, intentUnderstanding: nil, operations: operations)
        commitPlan(plan, strength: 1, session: session)
    }

    func chooseFrame(_ index: Int, label: String) {
        guard let session, let project = inspect, canAdjust else { return }
        var ops = [EditOperationPayload(op: "set", id: "frame.style", value: .number(Double(index)))]
        if index != 0 && draftRecipe.frame == nil {
            ops.append(EditOperationPayload(op: "set", id: "frame.inset", value: .number(5)))
        }
        let plan = EditPlanPayload(schemaVersion: 1, assetId: project.assetId,
            baseRevision: project.currentRevision, requestId: nextRequestId(prefix: "frame"),
            summary: (language == .zhCN ? "相框 " : "Frame ") + label,
            intentUnderstanding: nil, operations: ops)
        commitPlan(plan, strength: 1, session: session)
    }

    public func commitScalarChange(id: String, value: Double, summary: String? = nil) {
        guard let session, let project = inspect else { return }
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "ui"),
            summary: summary ?? id,
            intentUnderstanding: nil,
            operations: [EditOperationPayload(op: "set", id: id, value: .number(value))]
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    /// A drag on the uncropped source updates both mask coordinates in one revision.
    func commitMaskCenter(slot: Int, second: Bool, x: Double, y: Double) {
        guard let session, let project = inspect, canAdjust, LocalAdjustmentLayer.slots.contains(slot) else { return }
        let prefix = "local.\(slot).\(second ? "b" : "a")."
        let plan = EditPlanPayload(
            schemaVersion: 1, assetId: project.assetId, baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "mask-position"),
            summary: language == .zhCN ? "移动局部蒙版" : "Move local mask",
            intentUnderstanding: nil,
            operations: [
                EditOperationPayload(op: "set", id: prefix + "x", value: .number(x)),
                EditOperationPayload(op: "set", id: prefix + "y", value: .number(y))
            ]
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    /// The three channels of an eyedropper sample form one undoable edit.
    func acceptPointColor(_ sample: PointColor, slot: Int) {
        guard let session, let project = inspect, canAdjust, PointColor.slots.contains(slot) else { return }
        pointColorSlot = nil
        let current = draftRecipe[point: slot]
        guard sample.red != current.red || sample.green != current.green || sample.blue != current.blue else { return }
        let prefix = "point.\(slot)."
        let plan = EditPlanPayload(
            schemaVersion: 1, assetId: project.assetId, baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "point"),
            summary: language == .zhCN ? "取样点颜色 \(slot)" : "Sample point color \(slot)",
            intentUnderstanding: nil,
            operations: [
                .init(op: "set", id: prefix + "red", value: .number(sample.red)),
                .init(op: "set", id: prefix + "green", value: .number(sample.green)),
                .init(op: "set", id: prefix + "blue", value: .number(sample.blue))
            ]
        )
        commitPlan(plan, strength: 1, session: session)
    }

    /// Commits both hue and saturation of a 3-way color grading wheel in a single atomic revision.
    public func commitColorGradingWheel(zone: GradingZone, hue: Double, sat: Double) {
        guard let session, let project = inspect else { return }
        let prefix = "grading.\(zone.rawValue)"
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "wheel"),
            summary: language == .zhCN
                ? "调整\(zone.label(for: .zhCN))色轮"
                : "Adjust \(zone.label(for: .en)) color wheel",
            intentUnderstanding: nil,
            operations: [
                EditOperationPayload(op: "set", id: "\(prefix).hue", value: .number(hue)),
                EditOperationPayload(op: "set", id: "\(prefix).sat", value: .number(sat))
            ]
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    public func resetColorGradingZone(_ zone: GradingZone) {
        guard let session, let project = inspect else { return }
        let prefix = "grading.\(zone.rawValue)"
        draftRecipe.grading[zone].hue = 0
        draftRecipe.grading[zone].sat = 0
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "wheel-reset"),
            summary: language == .zhCN
                ? "重置\(zone.label(for: .zhCN))色轮"
                : "Reset \(zone.label(for: .en)) color wheel",
            intentUnderstanding: nil,
            operations: [
                EditOperationPayload(op: "reset", id: "\(prefix).hue"),
                EditOperationPayload(op: "reset", id: "\(prefix).sat")
            ]
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    public func resetControl(id: String) {
        resetControls([id], summary: "Reset \(id)")
    }

    func resetControls(_ ids: [String], summary: String) {
        guard let session, let project = inspect else { return }
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "reset"),
            summary: summary,
            intentUnderstanding: nil,
            operations: ids.map { EditOperationPayload(op: "reset", id: $0) }
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    public func resetAllControls() {
        guard let session, let project = inspect else { return }
        let ops = controls
            .filter { spec in
                if spec.id == "metadata.exif" { return false }
                if spec.applicability == "rawOnly" { return project.isRaw }
                if spec.applicability == "rasterOnly" { return !project.isRaw }
                return true
            }
            .map { EditOperationPayload(op: "reset", id: $0.id) }
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "reset-all"),
            summary: language == .zhCN ? "重置全部调整" : "Reset all adjustments",
            intentUnderstanding: nil,
            operations: ops
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    public func commitCurve(channel: CurveChannel, points: [[Double]]) {
        guard let session, let project = inspect else { return }
        let jsonPts = JSONValue.array(points.map { pair in
            .array([.number(pair[0]), .number(pair[1])])
        })
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "curve"),
            summary: language == .zhCN ? "调整 \(channel.label) 曲线" : "Adjust \(channel.label) curve",
            intentUnderstanding: nil,
            operations: [EditOperationPayload(op: "set", id: channel.controlId, value: jsonPts)]
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    public func rotate(deltaClockwise: Int) {
        guard let project = inspect, let session else { return }
        var recipe = project.recipe
        let turns = ((deltaClockwise / 90) % 4 + 4) % 4
        for _ in 0..<turns { recipe.rotateCrop(clockwise: true) }
        do {
            try commitCrop(recipe, editor: CropEditSession(project: project, session: session))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func toggleFlip(horizontal: Bool) {
        if horizontal {
            draftRecipe.geometryFlipH.toggle()
            commitScalarChange(id: "geometry.flipH", value: draftRecipe.geometryFlipH ? 1.0 : 0.0, summary: "Flip H")
        } else {
            draftRecipe.geometryFlipV.toggle()
            commitScalarChange(id: "geometry.flipV", value: draftRecipe.geometryFlipV ? 1.0 : 0.0, summary: "Flip V")
        }
    }

    func localMaskPreview(recipe: EditRecipe, slot: Int) async -> CGImage? {
        guard let session else { return nil }
        let image = await Task.detached(priority: .utility) {
            try? session.localMaskCoverage(recipe: recipe, slot: slot)
        }.value
        return self.session === session && !Task.isCancelled ? image : nil
    }

    func comparisonPreview(geometry: EditRecipe) async -> CGImage? {
        guard let session else { return nil }
        return await Task.detached(priority: .userInitiated) {
            try? session.renderPreview(recipe: geometry)
        }.value
    }

    public func startCropping() {
        guard canAdjust, let project = inspect, !project.readOnly, let session else { return }
        cropEditor = CropEditSession(project: project, session: session)
    }

    public func applyCropAspectRatio(_ ratio: Double?) {
        guard let project = inspect, let session else { return }
        let editor = CropEditSession(project: project, session: session)
        var recipe = project.recipe
        let size = editor.sourceSize(for: recipe.geometryRotate90)
        recipe.geometryCrop = ratio.map { CropRect.identity.fitted(to: $0, in: size) } ?? .identity
        do {
            try commitCrop(recipe, editor: editor)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func commitCrop(_ recipe: EditRecipe, editor: CropEditSession) throws {
        let project = editor.project
        guard canAdjust, editor.session === session, project.currentRevision == inspect?.currentRevision else {
            throw BridgeError.rustError(language == .zhCN ? "项目已更改，请重新打开裁剪。" : "The project changed. Reopen Crop.")
        }
        let operations = recipe.cropOperations(from: project.recipe)
        guard !operations.isEmpty else { return }
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "crop"),
            summary: recipe.geometryRotate90 == project.recipe.geometryRotate90 ? strings.cropPhoto : strings.sectionGeometry,
            intentUnderstanding: nil,
            operations: operations
        )
        _ = try editor.session.applyPlan(plan, strength: 1.0, dryRun: false)
        refreshInspection()
    }

    func saveExif(_ fields: [String: String], for project: ProjectInspect) throws {
        guard canAdjust, let session, inspect?.projectPath == project.projectPath, inspect?.currentRevision == project.currentRevision else {
            throw BridgeError.rustError(language == .zhCN ? "项目已更改，请重新打开照片信息。" : "The project changed. Reopen Photo Info.")
        }
        guard fields != (project.recipe.metadataExif ?? [:]) else { return }
        let plan = EditPlanPayload(schemaVersion: 1, assetId: project.assetId, baseRevision: project.currentRevision,
                                   requestId: nextRequestId(prefix: "exif"), summary: strings.photoInfo,
                                   intentUnderstanding: nil, operations: [
                                    EditOperationPayload(op: "set", id: "metadata.exif", value: .object(fields.mapValues(JSONValue.string)))
                                   ])
        _ = try session.applyPlan(plan)
        refreshInspection()
    }

    // MARK: - Local presets, display LUTs and adjustment masks

    var localPresets = LocalPresetLibrary()
    private(set) var readingLook = false
    var lookFilter = PresetGalleryFilter()

    var galleryPresets: [SmartPreset] {
        guard let project = inspect else { return presets }
        return localPresets.items.compactMap { $0.preset(for: project, controls: controls) } + presets
    }

    func removeImportedPreset(_ preset: SmartPreset) {
        do { try localPresets.remove(id: preset.id) }
        catch { errorMessage = error.localizedDescription }
    }

    public func importLutPanel() { chooseLook(.lut) }

    func chooseLook(_ kind: LookFile) {
        guard canAdjust, !readingLook, !isGeneratingAI else { return }
        let panel = NSOpenPanel()
        let zh = language == .zhCN
        panel.title = (zh ? "导入" : "Import ") + kind.title(zh)
        panel.message = kind.help(zh)
        panel.canChooseDirectories = false
        panel.allowedContentTypes = kind.extensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = kind == .preset
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let urls = panel.urls
        if kind == .preset, urls.count > 1 {
            Task { await importPresets(urls) }
        } else {
            Task { await importLook(kind, at: url) }
        }
    }

    func importPresets(_ urls: [URL]) async {
        guard let session, canAdjust, !readingLook, !isGeneratingAI else { return }
        readingLook = true
        defer { readingLook = false }
        let batch = await PresetBatch.read(urls, session: session)
        guard self.session === session else { return }
        showToast(batch.save(to: &localPresets, language: language))
    }

    func previewFilm(_ film: FilmLook) async {
        guard let session, let project = inspect, canAdjust, !readingLook, !isGeneratingAI else { return }
        readingLook = true
        defer { readingLook = false }
        do {
            let record = try await Task.detached(priority: .userInitiated) { try session.importFilm(film) }.value
            guard self.session === session else { return }
            inspect = try session.inspect(includeStats: false).project
            guard canAdjust, !isGeneratingAI, inspect?.currentRevision == project.currentRevision else { return }
            selectLut(sha256: record.sha256, strength: 0.85)
        } catch {
            if self.session === session { errorMessage = error.localizedDescription }
        }
    }

    func importLook(_ kind: LookFile, at url: URL) async {
        guard let session, let project = inspect, canAdjust, !readingLook, !isGeneratingAI else { return }
        readingLook = true
        defer { readingLook = false }
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try ImportedLook.read(kind, at: url, session: session)
            }.value
            guard self.session === session else { return }
            // Keep a newer edit or a newly staged proposal intact if the user moved on.
            let apply = canAdjust && !isGeneratingAI && inspect?.currentRevision == project.currentRevision
            switch result {
            case .preset(let imported):
                let item = try LocalPreset(name: url.deletingPathExtension().lastPathComponent, adjustments: imported)
                try localPresets.save(item)
                if apply, let preset = item.preset(for: project, controls: controls) {
                    stagePresetIntoAgent(preset)
                }
            case .lut(let record):
                inspect = try session.inspect(includeStats: false).project
                if apply { selectLut(sha256: record.sha256, strength: 0.85) }
            case .mask(let record):
                inspect = try session.inspect(includeStats: false).project
                if apply { selectMask(sha256: record.sha256) }
            }
            if !apply {
                showToast(language == .zhCN ? "已导入。照片已更改，请手动选择。" : "Imported. The edit changed, so select the file to apply it.")
            }
        } catch {
            guard self.session === session else { return }
            errorMessage = kind.help(language == .zhCN) + "\n\n" + error.localizedDescription
        }
    }

    func selectMask(sha256: String?, inverted: Bool = false) {
        guard let session, let project = inspect, canAdjust else { return }
        let action = sha256.map {
            EditOperationPayload(op: "set", id: "look.mask", value: .object([
                "sha256": .string($0), "inverted": .bool(inverted)
            ]))
        } ?? EditOperationPayload(op: "reset", id: "look.mask")
        let label = sha256 == nil
            ? (language == .zhCN ? "移除调色蒙版" : "Remove adjustment mask")
            : (language == .zhCN ? "设置调色蒙版" : "Set adjustment mask")
        let plan = EditPlanPayload(schemaVersion: 1, assetId: project.assetId, baseRevision: project.currentRevision,
                                   requestId: nextRequestId(prefix: "mask"), summary: label,
                                   intentUnderstanding: nil, operations: [action])
        commitPlan(plan, strength: 1, session: session)
    }

    public func selectLut(sha256: String?, strength: Double) {
        guard let session, let project = inspect else { return }
        let op: EditOperationPayload
        if let sha256 {
            op = EditOperationPayload(
                op: "set",
                id: "look.lut",
                value: .object(["sha256": .string(sha256), "strength": .number(strength)])
            )
        } else {
            op = EditOperationPayload(op: "reset", id: "look.lut")
        }
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "lut"),
            summary: sha256 == nil ? "Clear LUT" : "Apply LUT",
            intentUnderstanding: nil,
            operations: [op]
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    // MARK: - Dedicated Agent Studio & Preset Staging

    private func presetPlan(_ preset: SmartPreset, project: ProjectInspect) -> EditPlanPayload {
        let operations = preset.operations.filter { operation in
            guard let spec = controlSpec(for: operation.controlId) else { return false }
            return !(spec.applicability == "rawOnly" && !project.isRaw
                     || spec.applicability == "rasterOnly" && project.isRaw)
        }
        return EditPlanPayload(
            schemaVersion: 1, assetId: project.assetId, baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "preset-\(preset.id)"),
            summary: preset.name.text(for: language),
            intentUnderstanding: preset.description.text(for: language),
            operations: operations
        )
    }

    func presetThumbnail(for preset: SmartPreset) async -> CGImage? {
        guard let session, let project = inspect, !Task.isCancelled else { return nil }
        let plan = presetPlan(preset, project: project)
        guard !plan.operations.isEmpty else { return nil }
        let image = await presetRenderer.render(plan, with: session)
        guard !Task.isCancelled, session === self.session, project.currentRevision == inspect?.currentRevision else { return nil }
        return image
    }

    public func stagePresetIntoAgent(_ preset: SmartPreset) {
        stageComparedPreset(preset, strength: 1)
    }

    func stageComparedPreset(_ preset: SmartPreset, strength: Double) {
        guard let project = inspect, !isGeneratingAI, !project.readOnly else { return }
        let plan = presetPlan(preset, project: project)
        guard !plan.operations.isEmpty else { return }
        let reqId = plan.requestId
        let citation = KnowledgeCitation(
            styleId: preset.id,
            styleName: preset.name,
            sources: preset.sources
        )
        let turn = AgentTurn(
            id: reqId,
            userPrompt: language == .zhCN ? "预览风格：\(preset.name.zhCn)" : "Preview style: \(preset.name.en)",
            providerLabel: preset.category == "imported" ? strings.categoryLabel("imported") : (language == .zhCN ? "摄影调色知识库" : "Grading Knowledge Base"),
            intentUnderstanding: preset.description.text(for: language),
            summary: "\(preset.name.text(for: language)) · \(plan.operations.count) \(language == .zhCN ? "项调色动作" : "actions")",
            citations: [citation],
            plan: plan,
            enabledOperationIds: Set(plan.operations.map(\.controlId)),
            strength: strength,
            status: .staged
        )
        appendAndPreviewTurn(turn)
    }

    public func askAgentToAdaptPreset(_ preset: SmartPreset) {
        showAgentStudio = true
        aiPrompt = language == .zhCN
            ? "参考「\(preset.name.zhCn)」风格，结合这张照片的光影和直方图帮我针对性调色"
            : "Adapt the '\(preset.name.en)' look to this photo's lighting and histogram"
        if !usingInteractivePlan { requestAiProposal() }
    }

    var usingInteractivePlan: Bool {
        providers.contains { $0.id == selectedProviderId && $0.interactivePlan }
    }

    public func runOneClickAutoEnhance() {
        showAgentStudio = true
        aiPrompt = language == .zhCN
            ? "自动诊断并平衡这张照片的曝光、高光、阴影与通透感"
            : "Auto-diagnose and balance exposure, highlights, shadows, and clarity"
        requestAiProposal(forceOfflineMock: true)
    }

    public func requestAiProposal(forceOfflineMock: Bool = false) {
        requestProposal(prompt: aiPrompt, forceOfflineMock: forceOfflineMock)
    }

    #if !LUMASWAY_LOCAL_ADVISOR_ONLY
    func requestReferenceProposal(after: URL, before: URL?, prompt: String) {
        guard canAdjust, canSendPhoto else { return }
        requestProposal(prompt: prompt, forceOfflineMock: false, after: after, before: before)
    }
    #endif

    private func requestProposal(prompt input: String, forceOfflineMock: Bool, after: URL? = nil, before: URL? = nil) {
        guard !windowAgent.locked, !isGeneratingAI, inspect?.readOnly == false, let session else { return }
        let prompt = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }

        guard !AgentInput.looksSensitive(prompt) else {
            errorMessage = AgentInput.warning(language == .zhCN)
            return
        }
        let requestedModel = forceOfflineMock || selectedProviderId == "mock" ? "" : currentConnection.model
        guard PhotoEditsOnly.allows(prompt, model: requestedModel) else {
            errorMessage = strings.photoEditsOnly
            return
        }
        #if LUMASWAY_LOCAL_ADVISOR_ONLY
        let providerId = selectedProviderId
        let model: String? = nil
        let baseUrl: String? = nil
        let sendPreview = false
        #else
        let providerId = forceOfflineMock ? "mock" : selectedProviderId
        if !forceOfflineMock && ((providerId == "mock" && needsModelForDraft) ||
            (providerId != "mock" && connectionHint == .missing)) {
            openConnectionChoices()
            return
        }
        let destination = currentConnection
        let provider = providers.first { $0.id == providerId }
        let model = providerId == "mock" || destination.model.isEmpty ? nil : destination.model
        let baseUrl = provider?.baseUrl.isEmpty == true && !customBaseUrl.isEmpty ? customBaseUrl : nil
        let credentialEndpoint = provider?.baseUrl.isEmpty == true ? customBaseUrl : provider?.baseUrl ?? ""
        let acceptsApiKey = provider?.acceptsApiKey == true
        let sendPreview = !forceOfflineMock && canSendPhoto && (aiSendPreview || after != nil)
        aiSendPreview = false
        #endif
        let reqId = nextRequestId(prefix: "ai")

        let requestedRevision = inspect?.currentRevision
        let requestedAsset = inspect?.assetId
        let requestedPreview = reviewInput
        proposalRequest = reqId
        isGeneratingAI = true
        streamingOutputText = ""
        streamingChunkCount = 0
        errorMessage = nil

        Task { [self] in
            do {
                #if LUMASWAY_LOCAL_ADVISOR_ONLY
                let apiKey: String? = nil
                #else
                let apiKey = acceptsApiKey
                    ? try await providerKeys.key(for: providerId, endpoint: credentialEndpoint) : nil
                #endif
                guard proposalRequest == reqId, session === self.session else { return }
                let response = try await Task.detached(priority: .userInitiated) { [weak self] in
                    return try session.proposeAiPlan(
                        profile: providerId,
                        model: model,
                        baseUrl: baseUrl,
                        apiKey: apiKey,
                        sendPreview: sendPreview,
                        referenceAfter: after,
                        referenceBefore: before,
                        prompt: prompt,
                        requestId: reqId,
                        expectedAssetId: requestedAsset,
                        expectedRevision: requestedRevision,
                        onToken: { chunk in
                            DispatchQueue.main.async {
                                MainActor.assumeIsolated {
                                    guard let self, self.proposalRequest == reqId else { return }
                                    self.streamingOutputText.append(chunk)
                                    self.streamingChunkCount += 1
                                }
                            }
                        }
                    )
                }.value

                await MainActor.run {
                    guard self.proposalRequest == reqId, session === self.session else { return }
                    self.proposalRequest = nil
                    self.isGeneratingAI = false
                    guard requestedPreview == self.reviewInput else {
                        self.errorMessage = self.language == .zhCN ? "预览已更改，已保留当前调整。" : "Preview changed. Your current edits were kept."
                        return
                    }
                    guard requestedRevision == self.inspect?.currentRevision,
                          response.plan.baseRevision == requestedRevision,
                          response.plan.assetId == self.inspect?.assetId else {
                        self.errorMessage = self.language == .zhCN ? "照片已更新，请重新生成方案。" : "The photo changed. Request a new proposal."
                        return
                    }
                    self.recordTokenUsage(response.usage)
                    #if LUMASWAY_LOCAL_ADVISOR_ONLY
                    let providerLabel = self.strings.agentStudioTitle
                    #else
                    let providerName = self.providers.first(where: { $0.id == response.provider })?.displayName.text(for: self.language) ?? response.provider
                    let usageSuffix = response.usage.map { " · \($0.totalTokens) tok" } ?? ""
                    let providerLabel = "\(providerName) · \(response.model)\(usageSuffix)"
                    #endif
                    let turn = AgentTurn(
                        id: reqId,
                        userPrompt: prompt,
                        providerLabel: providerLabel,
                        intentUnderstanding: response.intentUnderstanding,
                        summary: response.plan.summary ?? prompt,
                        citations: response.knowledgeReferences,
                        plan: response.plan,
                        enabledOperationIds: Set(response.plan.operations.map(\.controlId)),
                        strength: 1.0,
                        status: after != nil && response.plan.operations.isEmpty ? .advice : .staged,
                        usage: response.usage,
                        directions: response.directions ?? [],
                        streamedOutput: self.streamingOutputText
                    )
                    if after == nil && self.aiPrompt == input { self.aiPrompt = "" }
                    #if !LUMASWAY_LOCAL_ADVISOR_ONLY
                    if providerId != "mock" { self.verifiedConnection = destination }
                    #endif
                    if turn.status == .advice { self.agentTurns.append(turn) }
                    else { self.appendAndPreviewTurn(turn) }
                }
            } catch {
                await MainActor.run {
                    guard self.proposalRequest == reqId, session === self.session else { return }
                    self.proposalRequest = nil
                    self.isGeneratingAI = false
                    self.errorMessage = self.providerErrorMessage(error)
                }
            }
        }
    }

    func providerErrorMessage(_ error: Error) -> String {
        if error is PhotoEditsOnly { return strings.photoEditsOnly }
        if let failure = error as? HFLogin.Failure { return failure.message(language) }
        if let keychainError = error as? KeychainReadError { return keychainError.message(for: language) }
        let raw = error.localizedDescription
        if raw.contains("missing API key") || raw.contains("missing credentials") {
            return strings.missingApiKeyPrompt
        }
        return raw
    }

    public func recordTokenUsage(_ usage: TokenUsage?) {
        lastTokenUsage = usage
        guard let usage else { return }
        sessionInputTokens &+= usage.inputTokens
        sessionOutputTokens &+= usage.outputTokens
        sessionTotalTokens &+= usage.totalTokens
    }

    public func resetTokenUsageStats() {
        lastTokenUsage = nil
        sessionInputTokens = 0
        sessionOutputTokens = 0
        sessionTotalTokens = 0
    }

    public func clearStreamingOutput() {
        streamingOutputText = ""
        streamingChunkCount = 0
    }

    private func appendAndPreviewTurn(_ turn: AgentTurn) {
        // Mark any previous staged turn as discarded so only one live preview is active.
        for idx in agentTurns.indices where agentTurns[idx].status == .staged {
            agentTurns[idx].status = .discarded
        }
        agentTurns.append(turn)
        peekingOriginal = false
        activeTurnId = turn.id
        previewTurn(id: turn.id, interactive: false)
    }

    public func toggleOperation(turnId: String, controlId: String) {
        guard let idx = agentTurns.firstIndex(where: { $0.id == turnId }),
              agentTurns[idx].status == .staged else { return }
        if agentTurns[idx].enabledOperationIds.contains(controlId) {
            agentTurns[idx].enabledOperationIds.remove(controlId)
        } else {
            agentTurns[idx].enabledOperationIds.insert(controlId)
        }
        previewTurn(id: turnId, interactive: false)
    }

    public func updateTurnStrength(turnId: String, strength: Double) {
        guard let idx = agentTurns.firstIndex(where: { $0.id == turnId }),
              agentTurns[idx].status == .staged else { return }
        agentTurns[idx].strength = min(1, max(0, strength))
        previewTurn(id: turnId, interactive: true)
    }

    private func filteredPlan(for turn: AgentTurn) -> EditPlanPayload {
        let filteredOps = turn.plan.operations.filter { turn.enabledOperationIds.contains($0.controlId) }
        return EditPlanPayload(
            schemaVersion: turn.plan.schemaVersion,
            assetId: turn.plan.assetId,
            baseRevision: turn.plan.baseRevision,
            requestId: turn.plan.requestId,
            summary: turn.plan.summary,
            intentUnderstanding: turn.plan.intentUnderstanding,
            operations: filteredOps
        )
    }

    private func previewTurn(id: String, interactive: Bool) {
        guard let session, let turn = activeTurn, turn.id == id else { return }
        let plan = filteredPlan(for: turn)
        do {
            if plan.operations.isEmpty, let project = inspect {
                draftRecipe = project.recipe
                recordAgentSteps([], applied: false)
            } else {
                let preview = try session.previewPlan(plan, strength: turn.strength)
                draftRecipe = preview.recipe
                recordAgentSteps(preview.changes, applied: false)
            }
            invalidateAnalysis(deferRefresh: interactive)
            if interactive {
                requestInteractiveRender()
            } else {
                requestHiResRender()
            }
        } catch {
            discardTurn(id: id)
            self.errorMessage = error.localizedDescription
        }
    }

    public func applyTurn(id: String) { applyReviewedTurn(id: id, approved: nil) }

    func applyReviewedTurn(id: String, approved: ReviewInput?) {
        guard let session, activeTurnId == id, inspect?.readOnly == false,
              let idx = agentTurns.firstIndex(where: { $0.id == id }),
              agentTurns[idx].status == .staged else { return }
        let plan = filteredPlan(for: agentTurns[idx])
        guard !plan.operations.isEmpty else {
            discardTurn(id: id)
            return
        }
        do {
            guard let input = reviewInput else { return }
            if let approved {
                guard approved == input else { return }
            } else if try checks.needsConfirmation(input, session: session) { return }
            let result = try session.applyPlan(plan, strength: agentTurns[idx].strength, dryRun: false)
            agentTurns[idx].status = .applied(revision: result.committedRevision)
            agentTurns[idx].appliedRecipe = result.recipe
            recordAgentSteps(result.changes, applied: true)
            activeTurnId = nil
            refreshInspection()
            if showAgentStudio || inspectorTab == .presets,
               let first = plan.operations.first(where: { ManualAdjustment.target(for: $0.controlId) != nil }) {
                openManualControl(first.controlId)
            }
            showToast(language == .zhCN ? "已应用 \(plan.operations.count) 项动作（Rev \(result.committedRevision)）" : "Applied \(plan.operations.count) actions (Rev \(result.committedRevision))")
        } catch {
            if showExportSheet { exportError = error.localizedDescription }
            else { errorMessage = error.localizedDescription }
        }
    }

    public func discardTurn(id: String) {
        guard activeTurnId == id, let idx = agentTurns.firstIndex(where: { $0.id == id }) else { return }
        agentTurns[idx].status = .discarded
        recordAgentSteps([], applied: false)
        activeTurnId = nil
        if let project = inspect {
            draftRecipe = project.recipe
            invalidateAnalysis()
            requestHiResRender()
        }
    }

    public func clearAgentThread() {
        if let active = activeTurnId {
            discardTurn(id: active)
        }
        checks.reset()
        agentTurns.removeAll()
        recordAgentSteps([], applied: false)
        clearStreamingOutput()
    }

    private func commitPlan(_ plan: EditPlanPayload, strength: Double, session: RustSession) {
        guard canAdjust else { return }
        peekingOriginal = false
        do {
            _ = try session.applyPlan(plan, strength: strength, dryRun: false)
            refreshInspection()
        } catch {
            refreshInspection()
            self.errorMessage = error.localizedDescription
        }
    }

    // MARK: - Undo / Redo / Export

    public func undo() {
        guard canAdjust, let session else { return }
        peekingOriginal = false
        do {
            _ = try session.undo()
            refreshInspection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func redo() {
        guard canAdjust, let session else { return }
        peekingOriginal = false
        do {
            _ = try session.redo()
            refreshInspection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func edrPreview(revision: UInt64) async throws -> EDRFrame {
        guard let session, activeTurnId == nil, !isExporting, inspect?.currentRevision == revision
        else { throw HDRGainMap.Failure.changedRevision }
        let frame = try await EDRInspection.shared.render(session: session, revision: revision)
        guard session === self.session, inspect?.currentRevision == revision
        else { throw HDRGainMap.Failure.changedRevision }
        return frame
    }

    var lookToolsSession: RustSession? { session }

    public func exportPhoto(
        format: String,
        colorSpace: String,
        quality: UInt8,
        maxEdge: UInt32, verification: ExportVerification = .standard
    ) {
        guard canSaveExport, let session, let project = inspect else { return }
        let decision = savedOnly
        exportError = nil
        let panel = NSSavePanel()
        let ext = switch format {
        case "tiff16", "tiff32": "tif"
        case "png16": "png"
        case "jpeg", "jpeg-hdr": "jpg"
        case "heic-hdr": "heic"
        default: format
        }
        let source = URL(fileURLWithPath: project.originalPath)
        panel.nameFieldStringValue = source.deletingPathExtension().lastPathComponent + "-LumaSway.\(ext)"
        if panel.runModal() == .OK, let url = panel.url {
            guard canSaveExport, self.session === session, inspect == project, savedOnly == decision else {
                #if LUMASWAY_MAC_APP_STORE
                url.stopAccessingSecurityScopedResource()
                #endif
                exportError = language == .zhCN ? "导出版本已变更，请重新核对。" : "The export version changed. Review it again."
                return
            }
            saveReviewedExport(to: url, format: format, colorSpace: colorSpace, quality: quality,
                               maxEdge: maxEdge, verification: verification)
        }
    }

    /// Enter only with the destination chosen in the save panel. Keep the original and the entire
    /// project out of reach, then confirm the displayed revision on both sides of the render.
    func saveReviewedExport(to url: URL, format: String, colorSpace: String, quality: UInt8,
                            maxEdge: UInt32, verification: ExportVerification = .standard) {
        guard canSaveExport, let session, let project = inspect else {
            #if LUMASWAY_MAC_APP_STORE
            url.stopAccessingSecurityScopedResource()
            #endif
            return
        }
        let gainMap = format == "jpeg-hdr" || format == "heic-hdr"
        exportError = nil
        let originals = [canvas.originalFile, library.editingID.map { URL(fileURLWithPath: $0) },
                         project.portable ? nil : URL(fileURLWithPath: project.originalPath)].compactMap { $0 }
        guard StoreExport.allows(url, project: URL(fileURLWithPath: project.projectPath), originals: originals) else {
            #if LUMASWAY_MAC_APP_STORE
            url.stopAccessingSecurityScopedResource()
            #endif
            exportError = language == .zhCN ? "请选择其他文件名以保留原片。" : "Choose another name to preserve the original."
            return
        }
        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                let report = try await Task.detached(priority: .userInitiated) {
                    func render(_ destination: URL) throws -> ExportReport {
                        if gainMap {
                            return try session.exportGainMap(to: destination, format: format, colorSpace: colorSpace,
                                                             quality: quality, maxEdge: maxEdge)
                        }
                        return try session.export(to: destination, format: format, colorSpace: colorSpace,
                                           quality: quality, maxEdge: maxEdge, verification: verification)
                    }
                    #if LUMASWAY_MAC_APP_STORE
                    defer { url.stopAccessingSecurityScopedResource() }
                    #endif
                    return try StoreExport.write(to: url) { staged in
                        try StoreExport.renderReviewed(project, session: session) { try render(staged) }
                    }
                }.value
                showExportSheet = false
                let size = ByteCountFormatter.string(fromByteCount: Int64(clamping: report.bytesWritten), countStyle: .file)
                let version = language == .zhCN
                    ? "已导出版本 \(project.currentRevision)" : "Exported revision \(project.currentRevision)"
                showToast("\(version) · \(report.width) × \(report.height) · \(size)", reveal: url)
            } catch StoreExport.Conflict.changedRevision, HDRGainMap.Failure.changedRevision {
                exportError = language == .zhCN
                    ? "项目版本已变更，未写入文件。请重新打开项目并核对版本。"
                    : "The project changed. No file was written. Reopen the project and review the version."
            } catch HDRGainMap.Failure.noHeadroom {
                exportError = language == .zhCN
                    ? "当前版本没有超出白点的高光。请使用普通 JPEG，或检查曝光。"
                    : "This revision has no highlights above white. Use standard JPEG or check exposure."
            } catch is HDRGainMap.Failure {
                exportError = language == .zhCN
                    ? "无法生成并验证 HDR 增益图，未写入文件。请检查当前版本或改用 TIFF 32。"
                    : "Could not verify an HDR gain map. No file was written. Check the revision or choose TIFF 32."
            } catch {
                exportError = error.localizedDescription
            }
        }
    }

    public func showToast(_ message: String, reveal file: URL? = nil) {
        toastTask?.cancel()
        statusMessage = message
        exportedFile = file
        toastTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(file == nil ? 3.5 : 8)) }
            catch { return }
            if self?.statusMessage == message { self?.statusMessage = nil }
        }
    }
}

extension EditorViewModel {
    enum Lesson: Sendable {
        case camera(protectSkin: Bool)
        case pair(before: URL, after: URL)
        case match(reference: URL, mode: RustSession.MatchMode, protectSkin: Bool)
        case tutorial(String)
        case external(String)
    }

    func learnPreset(_ lesson: Lesson) async throws {
        let lang = language
        let zh = lang == .zhCN
        let unavailable = BridgeError.rustError(zh ? "请先打开照片并完成当前预览。" : "Open a photo and finish the active preview first.")
        guard let session, let project = inspect, canAdjust, !readingLook, !isGeneratingAI else { throw unavailable }
        readingLook = true
        defer { readingLook = false }
        let catalog = controls
        let result = try await Task.detached(priority: .userInitiated) {
            switch lesson {
            case let .camera(protectSkin):
                try session.matchCamera(protectSkin: protectSkin, language: lang)
            case let .external(json):
                try ExternalAgentBridge.readProposal(json, controls: catalog, language: lang)
            case let .pair(before, after):
                try session.learnLook(before: before, after: after, language: lang)
            case let .match(reference, mode, protectSkin):
                try session.matchLook(reference: reference, mode: mode, protectSkin: protectSkin, language: lang)
            case let .tutorial(text):
                try session.parseTutorial(text, language: lang)
            }
        }.value
        try Task.checkCancellation()
        guard self.session === session, inspect?.currentRevision == project.currentRevision,
              canAdjust, !isGeneratingAI else { throw unavailable }
        if case .match = lesson, result.operations.isEmpty {
            throw BridgeError.rustError(zh
                ? "未找到更接近参考图的调整。可更换匹配模式或参考图。"
                : "No adjustment improved the match. Try another mode or reference photo.")
        }
        if case .camera = lesson, result.operations.isEmpty {
            throw BridgeError.rustError(zh ? "当前版本已接近机内直出。" : "Already close to the camera rendering.")
        }
        let (kind, title) = switch lesson {
        case .camera: ("camera", zh ? "匹配机内直出" : "Match camera JPEG")
        case .pair: ("pair", zh ? "修前修后" : "Before & After")
        case .match: ("match", zh ? "参考图对色" : "Match reference")
        case .tutorial: ("tutorial", zh ? "文字教程" : "Tutorial")
        case .external: ("external", zh ? "外部 Agent 方案" : "External proposal")
        }
        let explanation = ([result.summary] + result.warnings).joined(separator: "\n")
        let id = nextRequestId(prefix: kind)
        let plan = EditPlanPayload(
            schemaVersion: 1, assetId: project.assetId, baseRevision: project.currentRevision,
            requestId: id, summary: title, intentUnderstanding: explanation, operations: result.operations
        )
        // Validate before replacing any UI state or dismissing the sheet.
        _ = try session.previewPlan(plan, strength: 1)
        if case let .match(reference, _, _) = lesson {
            referencePhotoURL = reference
            analysisMode = .compare
        }
        showAgentStudio = true
        appendAndPreviewTurn(AgentTurn(
            id: id, userPrompt: title, providerLabel: zh ? "本机拆解" : "On device",
            intentUnderstanding: explanation, summary: result.summary, citations: [], plan: plan,
            enabledOperationIds: Set(result.operations.map(\.controlId)), strength: 1, status: .staged
        ))
    }

    func openManualControl(_ id: String) {
        guard canAdjust, let tab = ManualAdjustment.target(for: id) else { return }
        selectTool(tab)
        manualControlID = id
    }

    private func snapshot(for turn: AgentTurn, name: String) throws -> LocalPreset {
        let format = ["pair", "tutorial", "match"].first { turn.id.hasPrefix($0 + "-") } ?? "agent"
        guard let recipe = turn.id == activeTurnId ? draftRecipe : turn.appliedRecipe else {
            throw BridgeError.rustError(language == .zhCN ? "预览已结束" : "Preview ended")
        }
        return try LocalPreset(name: name, format: format, recipe: recipe, operations: filteredPlan(for: turn).operations)
    }

    func savePreset(turnID: String, name: String) throws {
        guard let turn = agentTurns.first(where: { $0.id == turnID }) else { throw BridgeError.rustError(strings.discardedBadge) }
        let item = try snapshot(for: turn, name: name)
        try localPresets.save(item)
        showToast(language == .zhCN ? "已存到「我的预设」" : "Saved to My Presets")
    }

    /// Prepare text for review. The user chooses a provider and explicitly sends it.
    func prepareAIRefinement(_ turn: AgentTurn) {
        do {
            let item = try snapshot(for: turn, name: "look")
            let edits = String(decoding: try JSONEncoder().encode(item.adjustments.operations), as: UTF8.self)
            let instruction = language == .zhCN
                ? "请解释这些参考调色参数的作用，结合当前照片的曝光和色彩调整目标值，保留主要风格。"
                : "Explain these reference settings and adapt their target values to this photo’s light and color while preserving the look."
            prepareAIDraft(instruction + "\n" + turn.summary + "\n" + edits)
        } catch { errorMessage = error.localizedDescription }
    }

    func prepareAIDraft(_ prompt: String) {
        #if !LUMASWAY_LOCAL_ADVISOR_ONLY
        guard !AgentInput.looksSensitive(prompt) else {
            errorMessage = AgentInput.warning(language == .zhCN)
            return
        }
        aiSendPreview = false
        aiPrompt = [aiPrompt, prompt].filter { !$0.isEmpty }.joined(separator: "\n")
        needsModelForDraft = true
        showAgentStudio = true
        showToast(language == .zhCN ? "已放入输入框，核对后发送" : "Review the draft before sending")
        #endif
    }
}
