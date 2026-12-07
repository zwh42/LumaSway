import AppKit
import Combine
import CoreGraphics
import Foundation
import Observation
import UniformTypeIdentifiers

/// Isolated observable store for canvas pixels so 120 FPS frame swaps NEVER re-render
/// the Inspector sidebar or Agent Studio views.
@MainActor
@Observable
public final class CanvasFrameStore {
    public var renderedImage: CGImage?
    public var originalImage: CGImage?
    public var lastRenderMs: Double = 0
    public var isHiRes: Bool = true
}

/// Latest-wins off-main-thread rendering coordinator.
/// Eliminates 100% of main-thread jank and drops stale intermediate drag ticks cleanly.
private final class CoalescingRenderWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.lumasway.render.worker", qos: .userInteractive)
    private let lock = NSLock()
    private var pendingJob: (session: RustSession, recipe: EditRecipe, maxEdge: UInt32, generation: UInt64)?
    private var isRunning = false
    private var latestGeneration: UInt64 = 0
    private let onFrame: @Sendable (CGImage, Double, Bool, UInt64) -> Void

    init(onFrame: @escaping @Sendable (CGImage, Double, Bool, UInt64) -> Void) {
        self.onFrame = onFrame
    }

    func enqueue(session: RustSession, recipe: EditRecipe, maxEdge: UInt32) -> UInt64 {
        lock.lock()
        latestGeneration &+= 1
        let gen = latestGeneration
        pendingJob = (session, recipe, maxEdge, gen)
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
            if let img = try? job.session.renderPreview(recipe: job.recipe, maxEdge: job.maxEdge) {
                let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
                onFrame(img, ms, job.maxEdge > 768, job.generation)
            }
        }
    }
}

@MainActor
@Observable
public final class EditorViewModel {
    public var language: AppLanguage = .zhCN
    public var inspectorTab: InspectorTab = .basic
    public var showAgentStudio: Bool = true

    // Isolated canvas frame holder (prevents sidebar SwiftUI re-layout on every render frame!)
    public let canvas = CanvasFrameStore()

    // Catalog & metadata loaded once from Rust core
    public var controls: [ControlSpec] = []
    public var presets: [SmartPreset] = []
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
    public var showSplitCompare: Bool = false
    public var splitPosition: CGFloat = 0.5
    public var peekingOriginal: Bool = false
    public var zoomScale: CGFloat = 1.0

    let providerKeys = ProviderKeySession()
    @ObservationIgnored private var keySessionObservers = Set<AnyCancellable>()

    // Dedicated Agent Studio state
    public var agentTurns: [AgentTurn] = []
    public var activeTurnId: String?
    public var selectedProviderId: String = "mock" {
        didSet {
            guard oldValue != selectedProviderId else { return }
            customModelId = ""
            customBaseUrl = ""
            aiSendPreview = false
        }
    }
    public var customModelId: String = ""
    public var customBaseUrl: String = ""
    public var aiSendPreview: Bool = false
    public var aiPrompt: String = ""
    public var isGeneratingAI: Bool = false
    public var streamingOutputText: String = ""
    public var streamingChunkCount: Int = 0
    public var lastTokenUsage: TokenUsage? = nil
    public var sessionInputTokens: UInt64 = 0
    public var sessionOutputTokens: UInt64 = 0
    public var sessionTotalTokens: UInt64 = 0

    // Sheets & banners
    public var showSettingsSheet: Bool = false
    public var showExportSheet: Bool = false
    public var showLicensesSheet: Bool = false
    public var statusMessage: String?
    public var errorMessage: String?

    private var session: RustSession?
    private var settleTask: Task<Void, Never>?
    private var analysisTask: Task<Void, Never>?
    private var requestCounter: Int = 0
    private var lastAppliedGeneration: UInt64 = 0
    private var renderWorker: CoalescingRenderWorker?

    public var strings: AppStrings { AppStrings(language) }
    public var hasProject: Bool { inspect != nil && session != nil }

    public init() {
        let canvasStore = self.canvas
        self.renderWorker = CoalescingRenderWorker { [weak self] img, ms, isHiRes, gen in
            Task { @MainActor [weak self] in
                guard let self, gen >= self.lastAppliedGeneration else { return }
                self.lastAppliedGeneration = gen
                canvasStore.renderedImage = img
                canvasStore.lastRenderMs = ms
                canvasStore.isHiRes = isHiRes
            }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        let lockEvents = [
            workspace.publisher(for: NSWorkspace.willSleepNotification),
            workspace.publisher(for: NSWorkspace.sessionDidResignActiveNotification),
            DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.screenIsLocked"))
        ]
        Publishers.MergeMany(lockEvents)
            .sink { [providerKeys] _ in Task { await providerKeys.clear() } }
            .store(in: &keySessionObservers)
        loadStaticMetadata()
    }

    public func loadStaticMetadata() {
        do {
            let schema = try RustSession.loadSchema()
            self.controls = schema.controls
            self.presets = schema.presets
            let catalog = try RustSession.loadProviderCatalog()
            self.providers = catalog.providers
            self.providerAdvisories = catalog.advisories ?? []
            self.licenseNotices = try RustSession.loadLicenses().notices
            refreshAuthStatuses()
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    public func refreshAuthStatuses() {
        if let env = try? RustSession.loadAuthStatuses() {
            self.authStatuses = Dictionary(uniqueKeysWithValues: env.statuses.map { ($0.provider, $0) })
        }
    }

    public func controlSpec(for id: String) -> ControlSpec? {
        controls.first { $0.id == id }
    }

    public func nextRequestId(prefix: String) -> String {
        requestCounter += 1
        return "\(prefix)-\(Int(Date().timeIntervalSince1970))-\(requestCounter)"
    }

    // MARK: - Opening / Creating Projects

    public func openPhotoPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.jpeg, .png, .tiff, .webP, .bmp]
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
        Task {
            do {
                let (sess, env, origImg) = try await Task.detached(priority: .userInitiated) {
                    let baseDir = FileManager.default.temporaryDirectory
                        .appendingPathComponent("LumaSwayDemo-\(UUID().uuidString.prefix(8))", isDirectory: true)
                    try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
                    let sample = Bundle.main.url(forResource: "rainy-street", withExtension: "jpg")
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

                attachSession(sess, env: env, original: origImg)
                showToast(language == .zhCN ? "已打开示例照片" : "Loaded built-in demo photo")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    public func handleDroppedURL(_ url: URL) {
        if url.pathExtension.lowercased() == "photoproj" {
            openExistingProject(at: url)
        } else {
            openPhoto(at: url)
        }
    }

    public func openPhoto(at inputURL: URL) {
        Task {
            do {
                let (sess, env, origImg) = try await Task.detached(priority: .userInitiated) {
                    let projectsRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                        .appendingPathComponent("LumaSway/Projects", isDirectory: true)
                    try FileManager.default.createDirectory(at: projectsRoot, withIntermediateDirectories: true)
                    let stem = inputURL.deletingPathExtension().lastPathComponent
                    let projDir = projectsRoot.appendingPathComponent("\(stem)-\(UUID().uuidString.prefix(6)).photoproj", isDirectory: true)
                    let sess = try RustSession.create(inputURL: inputURL, projectDir: projDir, portable: false)
                    let env = try sess.inspect(includeStats: true)
                    let orig = try sess.renderOriginal(maxEdge: 1600)
                    return (sess, env, orig)
                }.value

                attachSession(sess, env: env, original: origImg)
                showToast(language == .zhCN ? "已打开 \(inputURL.lastPathComponent)" : "Opened \(inputURL.lastPathComponent)")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    public func openExistingProject(at projectDir: URL) {
        Task {
            do {
                let (sess, env, origImg) = try await Task.detached(priority: .userInitiated) {
                    let sess = try RustSession.open(projectDir: projectDir)
                    let env = try sess.inspect(includeStats: true)
                    let orig = try sess.renderOriginal(maxEdge: 1600)
                    return (sess, env, orig)
                }.value

                attachSession(sess, env: env, original: origImg)
                showToast(language == .zhCN ? "已恢复项目 \(projectDir.lastPathComponent)" : "Opened \(projectDir.lastPathComponent)")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func attachSession(_ newSession: RustSession, env: SessionInspectEnvelope, original: CGImage) {
        self.showExifEditor = false
        self.cropEditor = nil
        self.session = newSession
        self.inspect = env.project
        self.stats = env.stats
        self.history = env.history
        self.draftRecipe = env.project.recipe
        self.agentTurns = []
        self.activeTurnId = nil
        self.zoomScale = 1.0
        self.showSplitCompare = false
        self.peekingOriginal = false
        self.canvas.originalImage = original
        self.analysisEnvelope = nil
        self.referenceCompare = nil
        self.referencePhotoURL = nil
        self.analysisMode = .current
        requestHiResRender()
        if inspectorTab == .analysis {
            refreshAnalysis()
        }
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
            if inspectorTab == .analysis {
                refreshAnalysis()
            }
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    // MARK: - Photographic Analysis, Scopes & Reference Comparison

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
        panel.allowedContentTypes = [.jpeg, .png, .tiff, .webP, .bmp]
        if panel.runModal() == .OK, let url = panel.url {
            self.referencePhotoURL = url
            self.analysisMode = .compare
            refreshAnalysis(includeScopes: true)
        }
    }

    public func clearReferencePhoto() {
        referencePhotoURL = nil
        referenceCompare = nil
        analysisMode = .current
        refreshAnalysis(includeScopes: true)
    }

    public func applyDetectedHorizonStraighten() {
        guard let angle = analysisEnvelope?.analysis.composition.horizonAngleDegrees else { return }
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
        requestAiProposal()
    }

    // MARK: - 120 FPS Off-Main-Thread Rendering Pipeline

    /// Fast scrub render (768px cached pyramid, ~1.5-3ms off main thread) + automatic 1600px hi-res settle.
    public func requestInteractiveRender() {
        guard let session, let renderWorker else { return }
        _ = renderWorker.enqueue(session: session, recipe: draftRecipe, maxEdge: 768)

        settleTask?.cancel()
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(110))
            guard !Task.isCancelled, let self else { return }
            self.requestHiResRender()
        }
    }

    public func requestHiResRender() {
        guard let session, let renderWorker else { return }
        settleTask?.cancel()
        _ = renderWorker.enqueue(session: session, recipe: draftRecipe, maxEdge: 1600)
    }

    // MARK: - Direct Parameter Edits & Commits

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

    public func resetControl(id: String) {
        guard let session, let project = inspect else { return }
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "reset"),
            summary: "Reset \(id)",
            intentUnderstanding: nil,
            operations: [EditOperationPayload(op: "reset", id: id)]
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

    func comparisonPreview(geometry: EditRecipe) async -> CGImage? {
        guard let session else { return nil }
        return await Task.detached(priority: .userInitiated) {
            try? session.renderPreview(recipe: geometry)
        }.value
    }

    public func startCropping() {
        guard let project = inspect, !project.readOnly, let session else { return }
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
        guard editor.session === session, project.currentRevision == inspect?.currentRevision else {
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
        guard let session, inspect?.projectPath == project.projectPath, inspect?.currentRevision == project.currentRevision else {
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

    // MARK: - LUT Management

    public func importLutPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "cube") ?? .data]
        if panel.runModal() == .OK, let url = panel.url, let session {
            do {
                let record = try session.importLut(cubeURL: url, name: nil)
                refreshInspection()
                selectLut(sha256: record.sha256, strength: 0.85)
                showToast(language == .zhCN ? "已导入 LUT：\(record.name)" : "Imported LUT: \(record.name)")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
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

    public func stagePresetIntoAgent(_ preset: SmartPreset) {
        guard let project = inspect else { return }
        showAgentStudio = true
        let reqId = nextRequestId(prefix: "preset-\(preset.id)")
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: reqId,
            summary: preset.name.text(for: language),
            intentUnderstanding: preset.description.text(for: language),
            operations: preset.operations
        )
        let citation = KnowledgeCitation(
            styleId: preset.id,
            styleName: preset.name,
            sources: preset.sources
        )
        let turn = AgentTurn(
            id: reqId,
            userPrompt: language == .zhCN ? "预览风格：\(preset.name.zhCn)" : "Preview style: \(preset.name.en)",
            providerLabel: language == .zhCN ? "摄影调色知识库" : "Grading Knowledge Base",
            intentUnderstanding: preset.description.text(for: language),
            summary: "\(preset.name.text(for: language)) · \(preset.operations.count) \(language == .zhCN ? "项调色动作" : "actions")",
            citations: [citation],
            plan: plan,
            enabledOperationIds: Set(preset.operations.map(\.controlId)),
            strength: 1.0,
            status: .staged
        )
        appendAndPreviewTurn(turn)
    }

    public func askAgentToAdaptPreset(_ preset: SmartPreset) {
        showAgentStudio = true
        aiPrompt = language == .zhCN
            ? "参考「\(preset.name.zhCn)」风格，结合这张照片的光影和直方图帮我针对性调色"
            : "Adapt the '\(preset.name.en)' look to this photo's lighting and histogram"
        requestAiProposal()
    }

    public func runOneClickAutoEnhance() {
        showAgentStudio = true
        aiPrompt = language == .zhCN
            ? "自动诊断并平衡这张照片的曝光、高光、阴影与通透感"
            : "Auto-diagnose and balance exposure, highlights, shadows, and clarity"
        requestAiProposal(forceOfflineMock: true)
    }

    public func requestAiProposal(forceOfflineMock: Bool = false) {
        guard !isGeneratingAI, let session else { return }
        let prompt = aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }

        let providerId = forceOfflineMock ? "mock" : selectedProviderId
        let provider = providers.first { $0.id == providerId }
        let model = customModelId.isEmpty ? nil : customModelId
        let baseUrl = provider?.baseUrl.isEmpty == true && !customBaseUrl.isEmpty ? customBaseUrl : nil
        let credentialEndpoint = provider?.baseUrl.isEmpty == true ? customBaseUrl : provider?.baseUrl ?? ""
        let acceptsApiKey = provider?.acceptsApiKey == true
        let sendPreview = (providerId == "mock" || provider?.supportsVision == false) ? false : aiSendPreview
        aiSendPreview = false
        let reqId = nextRequestId(prefix: "ai")

        isGeneratingAI = true
        streamingOutputText = ""
        streamingChunkCount = 0
        errorMessage = nil

        Task { [self] in
            do {
                let apiKey = acceptsApiKey
                    ? try await providerKeys.key(for: providerId, endpoint: credentialEndpoint) : nil
                let response = try await Task.detached(priority: .userInitiated) { [weak self] in
                    return try session.proposeAiPlan(
                        profile: providerId,
                        model: model,
                        baseUrl: baseUrl,
                        apiKey: apiKey,
                        sendPreview: sendPreview,
                        prompt: prompt,
                        requestId: reqId,
                        onToken: { chunk in
                            DispatchQueue.main.async {
                                MainActor.assumeIsolated {
                                    guard let self else { return }
                                    self.streamingOutputText.append(chunk)
                                    self.streamingChunkCount += 1
                                }
                            }
                        }
                    )
                }.value

                await MainActor.run {
                    self.isGeneratingAI = false
                    self.recordTokenUsage(response.usage)
                    let providerName = self.providers.first(where: { $0.id == response.provider })?.displayName.text(for: self.language) ?? response.provider
                    let usageSuffix = response.usage.map { " · \($0.totalTokens) tok" } ?? ""
                    let turn = AgentTurn(
                        id: reqId,
                        userPrompt: prompt,
                        providerLabel: "\(providerName) · \(response.model)\(usageSuffix)",
                        intentUnderstanding: response.intentUnderstanding,
                        summary: response.plan.summary ?? prompt,
                        citations: response.knowledgeReferences,
                        plan: response.plan,
                        enabledOperationIds: Set(response.plan.operations.map(\.controlId)),
                        strength: 1.0,
                        status: .staged,
                        usage: response.usage,
                        streamedOutput: self.streamingOutputText
                    )
                    self.aiPrompt = ""
                    self.appendAndPreviewTurn(turn)
                }
            } catch {
                await MainActor.run {
                    self.isGeneratingAI = false
                    self.errorMessage = self.providerErrorMessage(error)
                }
            }
        }
    }

    func providerErrorMessage(_ error: Error) -> String {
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
        agentTurns[idx].strength = strength
        previewTurn(id: turnId, interactive: true)
    }

    private func filteredPlan(for turn: AgentTurn) -> EditPlanPayload {
        let filteredOps = turn.plan.operations.filter { turn.enabledOperationIds.contains($0.controlId) }
        return EditPlanPayload(
            schemaVersion: turn.plan.schemaVersion,
            assetId: inspect?.assetId ?? turn.plan.assetId,
            baseRevision: inspect?.currentRevision ?? turn.plan.baseRevision,
            requestId: turn.plan.requestId,
            summary: turn.plan.summary,
            intentUnderstanding: turn.plan.intentUnderstanding,
            operations: filteredOps
        )
    }

    private func previewTurn(id: String, interactive: Bool) {
        guard let session, let turn = agentTurns.first(where: { $0.id == id }) else { return }
        let plan = filteredPlan(for: turn)
        do {
            let preview = try session.previewPlan(plan, strength: turn.strength)
            self.draftRecipe = preview.recipe
            if interactive {
                requestInteractiveRender()
            } else {
                requestHiResRender()
            }
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    public func applyTurn(id: String) {
        guard let session,
              let idx = agentTurns.firstIndex(where: { $0.id == id }),
              agentTurns[idx].status == .staged else { return }
        let plan = filteredPlan(for: agentTurns[idx])
        guard !plan.operations.isEmpty else {
            discardTurn(id: id)
            return
        }
        do {
            let result = try session.applyPlan(plan, strength: agentTurns[idx].strength, dryRun: false)
            agentTurns[idx].status = .applied(revision: result.committedRevision)
            activeTurnId = nil
            refreshInspection()
            showToast(language == .zhCN ? "已应用 \(plan.operations.count) 项动作（Rev \(result.committedRevision)）" : "Applied \(plan.operations.count) actions (Rev \(result.committedRevision))")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func discardTurn(id: String) {
        guard let idx = agentTurns.firstIndex(where: { $0.id == id }) else { return }
        agentTurns[idx].status = .discarded
        if activeTurnId == id {
            activeTurnId = nil
        }
        if let project = inspect {
            draftRecipe = project.recipe
            requestHiResRender()
        }
    }

    public func clearAgentThread() {
        if let active = activeTurnId {
            discardTurn(id: active)
        }
        agentTurns.removeAll()
        clearStreamingOutput()
    }

    private func commitPlan(_ plan: EditPlanPayload, strength: Double, session: RustSession) {
        do {
            _ = try session.applyPlan(plan, strength: strength, dryRun: false)
            refreshInspection()
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    // MARK: - Undo / Redo / Export

    public func undo() {
        guard let session else { return }
        if let active = activeTurnId { discardTurn(id: active) }
        do {
            _ = try session.undo()
            refreshInspection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func redo() {
        guard let session else { return }
        if let active = activeTurnId { discardTurn(id: active) }
        do {
            _ = try session.redo()
            refreshInspection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func exportPhoto(
        format: String,
        colorSpace: String,
        quality: UInt8,
        maxEdge: UInt32
    ) {
        guard let session else { return }
        let panel = NSSavePanel()
        let ext = format == "tiff16" ? "tif" : (format == "jpeg" ? "jpg" : format)
        panel.nameFieldStringValue = "lumasway-export.\(ext)"
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do {
                    let report = try await Task.detached(priority: .userInitiated) {
                        try session.export(
                            to: url,
                            format: format,
                            colorSpace: colorSpace,
                            quality: quality,
                            maxEdge: maxEdge
                        )
                    }.value
                    showExportSheet = false
                    let kb = max(1, report.bytesWritten / 1024)
                    showToast(
                        language == .zhCN
                            ? "已导出 \(report.width)×\(report.height)（\(kb) KB）"
                            : "Exported \(report.width)×\(report.height) (\(kb) KB)"
                    )
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    public func showToast(_ message: String) {
        statusMessage = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3.5))
            if self.statusMessage == message {
                self.statusMessage = nil
            }
        }
    }
}
