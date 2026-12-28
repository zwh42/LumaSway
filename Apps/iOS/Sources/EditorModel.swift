import CoreGraphics
import Foundation
import Observation

struct EditorFrame: Sendable {
    let image: CGImage
    let stats: ImageStats?
    let changes: [RecipeChangePayload]
    let recipe: EditRecipe
}

struct PreviewRequest: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case recipe(EditRecipe)
        case plan(EditPlanPayload, Double)
    }

    let source: Source
    let includeStats: Bool
    let interactive: Bool
}

actor EditorRenderer {
    private struct PreviewIdentity: Equatable {
        let recipe: EditRecipe
        let lutVersion: ProjectFileVersion?
        let maskVersion: ProjectFileVersion?
    }

    private struct CachedPreview {
        let identity: PreviewIdentity
        let image: CGImage
        let stats: ImageStats?
    }

    let session: RustSession
    private let assets: URL
    private var originalPreview: CachedPreview?
    private var recentPreviews: [CachedPreview] = []
    private var curveDistributions: [(identity: PreviewIdentity, stats: ImageStats)] = []
    private struct Thumbnail {
        let id: String
        let operations: [EditOperationPayload]
        let image: CGImage
    }
    private var thumbnailBase: PreviewIdentity?
    private var stripThumbnails: [Thumbnail] = []
    private var galleryThumbnails: [Thumbnail] = []

    init(project: OpenProject) {
        session = project.session
        assets = project.project.directory.appending(path: "assets", directoryHint: .isDirectory)
        let recipe = project.inspection.project.recipe
        if recipe.lookLut == nil, recipe.lookMask == nil {
            let identity = PreviewIdentity(recipe: recipe, lutVersion: nil, maskVersion: nil)
            let entry = CachedPreview(identity: identity, image: project.frame, stats: nil)
            if recipe == .neutral {
                originalPreview = entry
            } else {
                recentPreviews = [entry]
            }
        }
    }

    private func previewIdentity(for recipe: EditRecipe) -> PreviewIdentity? {
        var lutVersion: ProjectFileVersion?
        var maskVersion: ProjectFileVersion?
        if let digest = recipe.lookLut?.sha256 {
            guard PortableProject.isDigest(digest) else { return nil }
            // Disable reuse for missing or ambiguous files. Rust resolves the manifest path.
            let versions = LookFile.lut.extensions.compactMap {
                ProjectFileVersion(assets.appending(path: "luts/\(digest).\($0)"))
            }
            guard versions.count == 1 else { return nil }
            lutVersion = versions[0]
        }
        if let digest = recipe.lookMask?.sha256 {
            guard PortableProject.isDigest(digest),
                  let version = ProjectFileVersion(assets.appending(path: "masks/\(digest).png")) else { return nil }
            maskVersion = version
        }
        return PreviewIdentity(recipe: recipe, lutVersion: lutVersion, maskVersion: maskVersion)
    }

    func render(_ request: PreviewRequest) throws -> EditorFrame {
        try Task.checkCancellation()
        let recipe: EditRecipe
        let changes: [RecipeChangePayload]
        switch request.source {
        case .recipe(let value):
            recipe = value
            changes = []
        case .plan(let plan, let strength):
            let preview = try session.previewPlan(plan, strength: strength)
            recipe = preview.recipe
            changes = preview.changes
        }
        let identity = request.interactive ? nil : previewIdentity(for: recipe)
        if let identity {
            let entry: CachedPreview?
            if recipe == .neutral {
                entry = originalPreview
            } else if let index = recentPreviews.firstIndex(where: { $0.identity == identity }) {
                let recent = recentPreviews.remove(at: index)
                recentPreviews.append(recent)
                entry = recent
            } else {
                entry = nil
            }
            if let entry, !request.includeStats || entry.stats != nil {
                return EditorFrame(image: entry.image, stats: request.includeStats ? entry.stats : nil, changes: changes, recipe: recipe)
            }
        }

        let rendered = try session.renderFrame(
            recipe: recipe, maxEdge: request.interactive ? 768 : OpenProject.previewMaxEdge, includeStats: request.includeStats
        )
        if let identity, !Task.isCancelled, identity == previewIdentity(for: recipe) {
            let entry = CachedPreview(identity: identity, image: rendered.image, stats: rendered.stats)
            // A brief look at the original must keep both edited comparisons available.
            if recipe == .neutral {
                originalPreview = entry
            } else {
                recentPreviews.removeAll { $0.identity.recipe == recipe }
                if recentPreviews.count == 2 { recentPreviews.removeFirst() }
                recentPreviews.append(entry)
            }
        }
        return EditorFrame(image: rendered.image, stats: rendered.stats, changes: changes, recipe: recipe)
    }

    func lookThumbnail(_ plan: EditPlanPayload, presetID: String, baseRecipe: EditRecipe, gallery: Bool) throws -> CGImage {
        try Task.checkCancellation()
        let identity = previewIdentity(for: baseRecipe)
        if identity != thumbnailBase {
            stripThumbnails.removeAll()
            galleryThumbnails.removeAll()
            thumbnailBase = identity
        }
        // Keep the small strip independent of the high-resolution sheet. Its on-screen tiles should
        // not need to reload after a long scroll in the sheet. Each cache uses most-recently-used order.
        var cache = gallery ? galleryThumbnails : stripThumbnails
        if identity != nil, let index = cache.firstIndex(where: { $0.id == presetID && $0.operations == plan.operations }) {
            let entry = cache.remove(at: index)
            cache.append(entry)
            if gallery { galleryThumbnails = cache } else { stripThumbnails = cache }
            return entry.image
        }
        let preview = try session.previewPlan(plan, strength: 1)
        try Task.checkCancellation()
        let image = try session.renderFrame(recipe: preview.recipe, maxEdge: gallery ? 480 : 216).image
        if let identity, !Task.isCancelled, identity == previewIdentity(for: baseRecipe) {
            if cache.count == (gallery ? 16 : 108) { cache.removeFirst() }
            cache.append(Thumbnail(id: presetID, operations: plan.operations, image: image))
            if gallery { galleryThumbnails = cache } else { stripThumbnails = cache }
        }
        return image
    }

    func curveInputStats(_ recipe: EditRecipe) throws -> ImageStats? {
        try Task.checkCancellation()
        let identity = previewIdentity(for: recipe)
        if let identity, let index = curveDistributions.firstIndex(where: { $0.identity == identity }) {
            let entry = curveDistributions.remove(at: index)
            curveDistributions.append(entry)
            return entry.stats
        }
        let request = PreviewRequest(source: .recipe(recipe), includeStats: true, interactive: true)
        let stats = try render(request).stats
        try Task.checkCancellation()
        if let stats, let identity, identity == previewIdentity(for: recipe) {
            // Keep the master input and the shared RGB input without retaining their rendered images.
            curveDistributions.removeAll { $0.identity.recipe == recipe }
            if curveDistributions.count == 2 { curveDistributions.removeFirst() }
            curveDistributions.append((identity, stats))
        }
        return stats
    }

    func discardCachedPreviews() {
        originalPreview = nil
        recentPreviews.removeAll()
        curveDistributions.removeAll()
        thumbnailBase = nil
        stripThumbnails.removeAll()
        galleryThumbnails.removeAll()
    }

    func previewRecipe(_ plan: EditPlanPayload) throws -> EditRecipe {
        try Task.checkCancellation()
        return try session.previewPlan(plan, strength: 1).recipe
    }

    func planChanges(_ plan: EditPlanPayload, strength: Double) throws -> [RecipeChangePayload] {
        try Task.checkCancellation()
        return try session.previewPlan(plan, strength: strength).changes
    }
}

enum EditorMode: String, CaseIterable, Identifiable {
    case looks, adjust, chat
    var id: Self { self }

    func title(_ language: AppLanguage) -> String {
        switch self {
        case .looks: language.text("Looks", "风格")
        case .adjust: language.text("Tools", "工具")
        case .chat: "Agent"
        }
    }
}

enum Comparison: String, CaseIterable, Identifiable {
    case original, before, result
    var id: Self { self }
}

struct AgentCandidate: Identifiable, Sendable {
    enum State: Equatable, Sendable { case staged, applied, discarded, stale, undone, advice }
    var id: String { plan.requestId }
    let prompt: String
    let explanation: String
    let provider: String
    let generatedByAI: Bool
    let plan: EditPlanPayload
    var enabled: Set<String>
    var strength = 1.0
    var state: State = .staged
    var directions: [ReferenceDirection] = []
    var learningSource: LearningSource?
    var acceptedRecipe: EditRecipe?

    var filteredPlan: EditPlanPayload {
        EditPlanPayload(
            schemaVersion: plan.schemaVersion, assetId: plan.assetId, baseRevision: plan.baseRevision,
            requestId: plan.requestId, summary: plan.summary, intentUnderstanding: plan.intentUnderstanding,
            operations: plan.operations.filter { enabled.contains($0.controlId) }
        )
    }
}

struct ExportOptions: Equatable, Sendable {
    enum Format: String, CaseIterable, Identifiable {
        case jpeg, png, png16, webp, tiff16, tiff32
        case jpegHDR = "jpeg-hdr", heicHDR = "heic-hdr"
        var gainMap: Bool { self == .jpegHDR || self == .heicHDR }
        var id: Self { self }
        var suffix: String { switch self {
            case .tiff16, .tiff32: "tiff"
            case .png16: "png"
            case .jpeg, .jpegHDR: "jpg"
            case .heicHDR: "heic"
            default: rawValue
            } }
        var label: String { switch self {
            case .tiff16: "TIFF 16-bit"
            case .png16: "PNG 16-bit"
            case .tiff32: "TIFF 32-bit Float"
            case .webp: "WebP"
            default: rawValue.uppercased()
            } }
    }
    var format = Format.jpeg
    var verification = ExportVerification.standard
    var wideGamut = false
    var quality = 92.0
    var longestEdge: UInt32 = 0

    func render(session: RustSession, embedded: Bool, to file: URL) throws {
        let color = wideGamut && !embedded ? "display-p3" : "srgb"
        let q = UInt8(quality.rounded().clamped(to: 1...100))
        if format.gainMap && !embedded {
            _ = try session.exportGainMap(to: file, format: format.rawValue, colorSpace: color, quality: q, maxEdge: longestEdge)
        } else {
            _ = try session.export(to: file, format: embedded ? "jpeg" : format.rawValue, colorSpace: color,
                                   quality: q, maxEdge: embedded ? 1600 : longestEdge, verification: verification, checkingCancellation: true)
        }
    }
}

final class StagedPhotoExport: Sendable {
    static let directory: URL = {
        let directory = URL.temporaryDirectory.appending(path: "LumaSway Exports", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: directory)
        return directory
    }()

    let file: URL
    let project: ProjectInspect
    let settings: ExportOptions
    // URL.resourceValues can return a cached size after the OS purges a temporary file.
    var byteCount: Int? {
        guard let info = try? FileManager.default.attributesOfItem(atPath: file.path),
              info[.type] as? FileAttributeType == .typeRegular else { return nil }
        return (info[.size] as? NSNumber)?.intValue
    }

    // Construct before rendering so failure and cancellation clean up the same directory.
    init(file: URL, project: ProjectInspect, settings: ExportOptions) {
        self.file = file
        self.project = project
        self.settings = settings
    }

    deinit {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }
}

struct AgentRequest: Identifiable, Equatable, Sendable {
    struct Proposal: Equatable, Sendable {
        let id: String
        let summary: String?
        let strength: Double
        let operations: [EditOperationPayload]

        init(_ candidate: AgentCandidate, masks: [MaskRecord]) {
            id = candidate.id
            summary = candidate.plan.summary
            strength = candidate.strength
            // Follow-ups must not re-send locally resolved mask hashes or export tags.
            operations = candidate.filteredPlan.operations.compactMap { op in
                guard op.controlId != "metadata.exif" else { return nil }
                guard op.controlId == "look.mask", op.op == "set" else { return op }
                guard case .object(let fields) = op.value, case .string(let hash) = fields["sha256"],
                      let index = masks.firstIndex(where: { $0.sha256 == hash }) else { return nil }
                return EditOperationPayload(op: "set", id: "look.mask", value: .object([
                    "number": .number(Double(index + 1)), "inverted": fields["inverted"] ?? .bool(false)
                ]))
            }
        }
    }

    var id: UUID
    let configuration: ProviderConfiguration
    let assetID: String
    let revision: UInt64
    let input: String
    let content: String
    let attachPreview: Bool
    var photoCount: Int {
        guard attachPreview else { return 0 }
        guard let references else { return 1 }
        return references.before == nil ? 2 : 3
    }
    let references: AgentReferences?
    let proposal: Proposal?
    var extendedWait = false
}

private struct ProposalHistory {
    var revision: UInt64
    private var applied: [String] = []
    private var undone: [String?] = []

    mutating func advance(to revision: UInt64, through entries: [RevisionRecord]) -> Set<String> {
        for entry in entries {
            switch entry.kind {
            case "apply":
                applied.append(entry.requestId)
                undone.removeAll(keepingCapacity: true)
            case "undo":
                // Older edits still occupy their place in the redo stack after we cross the tracking start.
                undone.append(applied.popLast())
            case "redo":
                if let restored = undone.popLast(), let restored { applied.append(restored) }
            default:
                break
            }
        }
        self.revision = revision
        return Set(applied)
    }

    static func revisions(after previous: UInt64, in state: SessionInspectEnvelope,
                          from session: RustSession) throws -> [RevisionRecord] {
        let recent = state.history.filter { $0.revision > previous }
        guard let first = recent.first else { return [] }
        var pages = [recent]
        var newest = first.revision - 1
        while newest > previous {
            let limit = UInt32(min(newest - previous, 128))
            let page = try session.historyPage(through: newest, limit: limit).filter { $0.revision > previous }
            guard let oldest = page.first else { break }
            pages.append(page)
            newest = oldest.revision - 1
        }
        return pages.reversed().flatMap { $0 }
    }
}

@MainActor @Observable final class EditorModel {
    let project: MobileProject
    let schema: SchemaDocument
    private let library: ProjectLibrary
    let session: RustSession
    private let renderer: EditorRenderer
    private let originalVersion: ProjectFileVersion?
    private let verifiedOriginalDigest: String?

    var inspection: SessionInspectEnvelope
    // A key can change without changing the saved provider or endpoint.
    var settingsRevision: UInt = 0
    var mode = EditorMode.adjust {
        didSet {
            if mode != oldValue {
                pendingManualHandoff = nil
                comparison = .result
                interactive = false
            }
        }
    }
    var comparison = Comparison.result {
        didSet { if comparison != oldValue { stopInteractivePreview() } }
    }
    var isHoldingOriginal = false {
        didSet { if isHoldingOriginal != oldValue { stopInteractivePreview() } }
    }
    var showsAdjustmentControls = false
    var showsHistogram = false
    var selectedControl = "light.exposure"
    var specialty: ToolSpecialty?
    var showAdvanced = false
    var interactive = false {
        didSet {
            guard interactive != oldValue else { return }
            if interactive {
                if mode == .adjust { gestureStart = DraftStep(plan: manualDraft) }
            } else {
                if let start = gestureStart { recordChange(from: start) }
                gestureStart = nil
                stopInteractivePreview()
            }
        }
    }
    private(set) var manualDraft: EditPlanPayload?
    // Only plans are retained. A complete drag contributes a single undo step.
    private struct DraftStep {
        let plan: EditPlanPayload?
    }
    private var pastSteps: [DraftStep] = []
    private var futureSteps: [DraftStep] = []
    private var gestureStart: DraftStep?
    private var analysisBase: EditPlanPayload?
    var hasAnalysisPreview: Bool { specialty == .analysis && manualDraft != analysisBase }
    var presetDraft: EditPlanPayload? {
        didSet {
            if presetDraft == nil {
                selectedPresetID = nil
                importedPreset = nil
            }
        }
    }
    private(set) var selectedPresetID: String?
    private(set) var importedPreset: ImportedPreset?
    private var localPresets: LocalPresetLibrary
    var presetStrength = 1.0
    var prompt = ""
    private(set) var lastAgentSteps: AgentStepRecord?
    var turns: [AgentCandidate] = []
    let checks = ProposalChecks()
    var reviewInput: ReviewInput? {
        guard let candidate = currentCandidate, candidate.state == .staged else { return nil }
        return checks.input(candidate.filteredPlan, candidate.strength)
    }

    func revisit(_ candidate: AgentCandidate) {
        guard !busy, pendingRequest == nil, candidate.state == .discarded,
              candidate.plan.assetId == info.assetId, candidate.plan.baseRevision == info.currentRevision,
              let index = turns.firstIndex(where: { $0.id == candidate.id }) else { return }
        if candidateIsStaged { discardCandidate() }
        var restored = turns.remove(at: index)
        restored.state = .staged
        turns.append(restored)
        comparison = .result
    }
    func draftReview(_ candidate: AgentCandidate, language: AppLanguage, focus: String? = nil) {
        guard let text = checks.refinement(reviewInput, zh: language == .zhCN, intent: candidate.prompt, focus: focus) else { return }
        followUp = false
        sendPhoto = false
        prompt = text
    }

    private func recordSteps(_ changes: [RecipeChangePayload], applied: Bool) {
        let record = AgentStepRecord(changes: changes, applied: applied)
        guard !record.steps.isEmpty, record != lastAgentSteps else { return }
        lastAgentSteps = record
        AgentStepRecord.write(record, for: info)
    }

    func revisitControl(_ id: String) {
        guard !busy, !info.readOnly, let control = schema.controls.first(where: { $0.id == id }),
              isApplicable(control), ["number", "curvePoints"].contains(control.kind) else { return }
        showAdvanced = control.level == "pro"
        mode = .adjust
        showsAdjustmentControls = true
        selectControl(id)
    }

    var followUp = false
    var references: AgentReferences?
    var sendPhoto = false {
        didSet { if !sendPhoto { references = nil } }
    }
    var pendingPrompt: String? { pendingRequest?.input }
    var providerIssue: ProviderIssue?
    var errorMessage: String?
    var busy = false
    var displayFrame: EditorFrame
    var lastRenderedRequest: PreviewRequest?
    private var committedImage: CGImage
    private var committedRecipe: EditRecipe
    private var committedImageRevision: UInt64
    private var pendingRequest: AgentRequest?
    private(set) var liveOutput: AgentOutputTail?
    private(set) var timedOutRequest: AgentRequest?
    var waitingLonger: Bool { pendingRequest?.extendedWait == true }
    @ObservationIgnored private var pendingApproval: AgentRequest?
    @ObservationIgnored private var pendingManualHandoff: UUID?
    private var proposalDetails: (source: PreviewRequest.Source, changes: [RecipeChangePayload])?
    @ObservationIgnored private var proposalHistory: ProposalHistory?
    private(set) var connectingTasks = 0
    @ObservationIgnored private var pendingInteractivePreview: PreviewRequest?
    @ObservationIgnored private var interactiveWorker: Task<Void, Never>?
    @ObservationIgnored private var pendingThumbnail: (frame: CGImage, revision: UInt64)?
    @ObservationIgnored private var thumbnailUpdate: Task<Void, Never>?

    init(_ project: OpenProject, schema: SchemaDocument, library: ProjectLibrary) {
        self.project = project.project
        self.session = project.session
        self.renderer = EditorRenderer(project: project)
        self.originalVersion = project.originalVersion
        self.verifiedOriginalDigest = project.verifiedOriginalDigest
        self.inspection = project.inspection
        self.lastAgentSteps = AgentStepRecord.read(project.inspection.project)
        self.schema = schema
        self.library = library
        self.localPresets = LocalPresetLibrary(directory: library.root.appending(path: "Presets"))
        self.committedImage = project.frame
        self.committedRecipe = project.inspection.project.recipe
        self.committedImageRevision = project.inspection.project.currentRevision
        self.displayFrame = EditorFrame(image: project.frame, stats: nil, changes: [], recipe: project.inspection.project.recipe)
    }

    func resumeSnapshot() -> OpenProject? {
        guard !busy, committedImageRevision == info.currentRevision else { return nil }
        return OpenProject(project: project, session: session, inspection: inspection, frame: committedImage,
                           originalVersion: originalVersion, verifiedOriginalDigest: verifiedOriginalDigest)
    }

    func prepareEditHistory() async {
        guard !info.readOnly, info.currentRevision >= 512, !Task.isCancelled else { return }
        let session = self.session
        await Task.detached(priority: .utility) { session.prepareEditHistory() }.value
    }

    var attachmentImage: CGImage { committedImage }
    // A staged look, a split reference and a failed thumbnail refresh must never stand in for the saved revision.
    var exportPreview: CGImage? {
        guard committedImageRevision == info.currentRevision, committedRecipe == info.recipe else { return nil }
        return committedImage
    }
    var info: ProjectInspect { inspection.project }
    var isRaw: Bool { ["linearRaw", "mosaicRaw"].contains(info.classification) }
    var embeddedPreview: Bool { info.classification == "embeddedPreview" }
    // Informational replies must not displace an already-staged edit.
    private var candidateIndex: Int? { turns.lastIndex { $0.state != .advice } }
    var currentCandidate: AgentCandidate? { candidateIndex.map { turns[$0] } }
    var candidateIsStaged: Bool { currentCandidate?.state == .staged }
    private var currentProposalSource: PreviewRequest.Source? {
        guard let candidate = currentCandidate, candidate.state == .staged,
              candidate.plan.baseRevision == info.currentRevision else { return nil }
        return .plan(candidate.filteredPlan, candidate.strength)
    }

    var proposalChanges: [RecipeChangePayload] {
        guard let source = currentProposalSource, let details = proposalDetails,
              details.source == source else { return [] }
        return details.changes
    }

    var proposalDetailsRequest: PreviewRequest.Source? {
        guard mode == .chat, displayedComparison != .result else { return nil }
        return currentProposalSource
    }

    /// A manual handoff can have a proposal behind it. Resolve the visible edit first.
    var draftMode: EditorMode? {
        if manualDraft != nil { return .adjust }
        if presetDraft != nil { return .looks }
        return candidateIsStaged ? .chat : nil
    }
    var hasUnappliedEdits: Bool { draftMode != nil }

    var currentDraftFrame: EditorFrame? {
        guard mode == draftMode, displayedComparison == .result, !interactive,
              lastRenderedRequest?.source == previewRequest.source,
              lastRenderedRequest?.interactive == false else { return nil }
        return displayFrame
    }

    func discardUnappliedEdits(returningTo target: EditorMode?) {
        guard !busy else { return }
        discardManualDraft()
        showsAdjustmentControls = false
        presetDraft = nil
        if candidateIsStaged && target != .chat { discardCandidate() }
        comparison = .result
    }
    var activeControl: ControlSpec? { controls.first { $0.id == selectedControl } }
    var controls: [ControlSpec] {
        schema.controls.filter { control in
            (control.level == "basic" || showAdvanced) && isApplicable(control)
                && (control.kind == "number" || control.kind == "curvePoints")
        }
    }
    var canvasControls: [ControlSpec] {
        guard mode == .adjust, specialty == nil, let active = activeControl, active.kind == "number" else { return [] }
        return controls.filter { $0.kind == "number" && (!showAdvanced || $0.group == active.group) }
    }

    func selectCanvasControl(_ id: String) {
        guard !busy, !info.readOnly, canvasControls.contains(where: { $0.id == id }) else { return }
        interactive = false
        selectedControl = id
        comparison = .result
    }

    var canApplyPreview: Bool {
        guard !busy, !info.readOnly, displayedComparison == .result, mode == draftMode else { return false }
        if mode == .adjust { return manualDraft != nil }
        // Require a preview of this exact selection, but not a new frame for every
        // strength tick, histogram toggle or change in rendering resolution.
        guard case let .plan(plan, strength) = previewRequest.source,
              plan.baseRevision == info.currentRevision, plan.assetId == info.assetId,
              !plan.operations.isEmpty, strength > 0, strength <= 1,
              case let .plan(rendered, _) = lastRenderedRequest?.source,
              rendered == plan else { return false }
        return !displayFrame.changes.isEmpty
    }

    /// Resolve a lagging frame only when an action needs its recipe or change list.
    /// A different edit, comparison or project revision supersedes the tap.
    func prepareCurrentPreview() async -> Bool {
        guard !busy, !info.readOnly, displayedComparison == .result else { return false }
        interactive = false
        let request = previewRequest
        let originalMode = mode
        let revision = info.currentRevision
        if lastRenderedRequest?.source != request.source {
            await render(request)
        }
        return !Task.isCancelled && !busy && !info.readOnly && mode == originalMode
            && info.currentRevision == revision && displayedComparison == .result
            && previewRequest.source == request.source && lastRenderedRequest?.source == request.source
    }

    var displayedComparison: Comparison { isHoldingOriginal ? .original : comparison }

    var previewRequest: PreviewRequest {
        let source: PreviewRequest.Source
        switch displayedComparison {
        case .original: source = .recipe(.neutral)
        case .before:
            if (mode == .chat && candidateIsStaged) || (mode == .looks && presetDraft != nil) || (mode == .adjust && manualDraft != nil) {
                source = .recipe(info.recipe)
            } else {
                source = .recipe(inspection.history.dropLast().last?.recipe ?? info.recipe)
            }
        case .result:
            if mode == .chat, let proposal = currentProposalSource {
                source = proposal
            } else if mode == .adjust, let manualDraft {
                source = .plan(manualDraft, 1)
            } else if mode == .looks, let presetDraft {
                source = .plan(presetDraft, presetStrength)
            } else {
                source = .recipe(info.recipe)
            }
        }
        return PreviewRequest(source: source, includeStats: showsHistogram, interactive: interactive && !isHoldingOriginal)
    }

    func render(_ request: PreviewRequest) async {
        guard !Task.isCancelled, request == previewRequest else { return }
        if request.interactive {
            pendingInteractivePreview = request
            if interactiveWorker == nil {
                interactiveWorker = Task { [weak self] in await self?.renderInteractiveFrames() }
            }
            return
        }
        stopInteractivePreview()
        do {
            let frame = try await renderer.render(request)
            guard !Task.isCancelled, request == previewRequest else { return }
            present(frame, for: request)
        } catch is CancellationError {
        } catch {
            reportRenderError(error, for: request)
        }
    }

    private func renderInteractiveFrames() async {
        defer { if !Task.isCancelled { interactiveWorker = nil } }
        // One render can be in flight. New drag values replace the waiting request.
        while !Task.isCancelled, let request = pendingInteractivePreview {
            pendingInteractivePreview = nil
            let revision = info.currentRevision
            let proposal = mode == .chat ? currentCandidate?.id : nil
            do {
                let frame = try await renderer.render(request)
                guard !Task.isCancelled, interactive, revision == info.currentRevision,
                      request.includeStats == showsHistogram,
                      proposal == (mode == .chat ? currentCandidate?.id : nil) else { continue }
                present(frame, for: request)
            } catch is CancellationError {
                return
            } catch {
                reportRenderError(error, for: request)
            }
        }
    }

    private func present(_ frame: EditorFrame, for request: PreviewRequest) {
        displayFrame = frame
        lastRenderedRequest = request
        if mode == .chat, case .plan = request.source {
            proposalDetails = (request.source, frame.changes)
            if !request.interactive && request.source == currentProposalSource {
                recordSteps(frame.changes, applied: false)
            }
        }
    }

    func stopInteractivePreview() {
        interactiveWorker?.cancel()
        interactiveWorker = nil
        pendingInteractivePreview = nil
    }

    func discardCachedPreviews() async {
        await renderer.discardCachedPreviews()
    }

    private func reportRenderError(_ error: Error, for request: PreviewRequest) {
        guard !Task.isCancelled, request == previewRequest else { return }
        displayFrame = EditorFrame(image: committedImage, stats: nil, changes: [], recipe: committedRecipe)
        lastRenderedRequest = nil
        errorMessage = error.localizedDescription
    }

    func isApplicable(_ control: ControlSpec) -> Bool {
        switch control.applicability {
        case "rawOnly": isRaw
        case "rasterOnly": !isRaw
        default: true
        }
    }

    func currentValue(_ control: ControlSpec) -> JSONValue? {
        if let operation = manualDraft?.operations.first(where: { $0.controlId == control.id }) {
            return operation.op == "reset" ? control.defaultValue : operation.value
        }
        return inspection.controlValues?[control.id] ?? control.defaultValue
    }

    func number(_ control: ControlSpec) -> Double {
        if case .number(let number) = currentValue(control) { return number }
        return control.min ?? 0
    }

    /// A nil value resets just this parameter in the current tuning draft.
    func setNumber(_ value: Double?, for control: ControlSpec, language: AppLanguage) {
        guard mode == .adjust, specialty == nil, selectedControl == control.id, !busy, !info.readOnly else { return }
        let operation = EditOperationPayload(op: value == nil ? "reset" : "set", id: control.id, value: value.map(JSONValue.number))
        let others = manualDraft?.operations.filter { $0.controlId != control.id } ?? []
        let operations = others + [operation]
        let summary = others.isEmpty ? control.label.text(for: language)
            : language.text("Tune photo (\(operations.count) adjustments)", "调整照片（\(operations.count) 项）")
        replaceDraft(makePlan(operations, label: summary))
        comparison = .result
    }

    func curvePoints(_ channel: CurveChannel) -> [[Double]] {
        guard let control = controls.first(where: { $0.id == channel.controlId }),
              case .array(let values) = currentValue(control) else { return info.recipe[channel] }
        let points = values.compactMap { value -> [Double]? in
            guard case .array(let pair) = value, pair.count == 2,
                  case .number(let input) = pair[0], case .number(let output) = pair[1] else { return nil }
            return [input, output]
        }
        return points.count >= 2 ? points : EditRecipe.neutral[channel]
    }

    func curveInputRecipe(_ channel: CurveChannel) -> EditRecipe {
        curveInputRecipe(channel, base: info.recipe)
    }

    private func curveInputRecipe(_ channel: CurveChannel, base: EditRecipe) -> EditRecipe {
        let neutral = EditRecipe.neutral
        var recipe = base
        // Component curves see the master curve's output. The master curve sees the display transform and grading.
        recipe.curveMaster = channel == .master ? neutral.curveMaster : curvePoints(.master)
        recipe.curveRed = neutral.curveRed
        recipe.curveGreen = neutral.curveGreen
        recipe.curveBlue = neutral.curveBlue
        recipe.lookLut = nil
        recipe.lookMask = nil
        recipe.effectsVignette = 0
        recipe.effectsGrain = 0
        recipe.effectsFade = 0
        recipe.filmSettings.mono = 0
        recipe.geometryRotate90 = 0
        recipe.geometryFlipH = false
        recipe.geometryFlipV = false
        recipe.geometryStraighten = 0
        recipe.geometryCrop = .identity
        return recipe
    }

    // Resolve upstream edits once on opening a channel, never for every drag frame.
    func curveInputStats(for channel: CurveChannel) async -> ImageStats? {
        let upstream = manualDraft?.operations.filter { !$0.controlId.hasPrefix("curve.") } ?? []
        var base = info.recipe
        if !upstream.isEmpty {
            let plan = makePlan(upstream, label: "Curve input")
            guard let input = try? await renderer.previewRecipe(plan), !Task.isCancelled else { return nil }
            base = input
        }
        return await curveInputStats(curveInputRecipe(channel, base: base))
    }

    func curveInputStats(_ recipe: EditRecipe) async -> ImageStats? {
        try? await renderer.curveInputStats(recipe)
    }

    var activeToolID: String {
        specialty?.rawValue ?? (activeControl?.kind == "curvePoints" ? CurveChannel.master.controlId : selectedControl)
    }

    func selectTool(_ tool: StudioTool) {
        interactive = false
        showsAdjustmentControls = true
        showAdvanced = !tool.basic
        if let specialty = tool.specialty {
            stopInteractivePreview()
            analysisBase = specialty == .analysis ? manualDraft : nil
            self.specialty = specialty
            comparison = .result
        } else {
            selectControl(tool.id)
        }
    }

    func selectControl(_ id: String) {
        interactive = false
        if specialty != nil || id != selectedControl { stopInteractivePreview() }
        specialty = nil
        analysisBase = nil
        selectedControl = id
        comparison = .result
    }

    func stage(_ operation: EditOperationPayload, label: String) {
        merge([operation], into: manualDraft, label: label)
    }

    private func merge(_ edits: [EditOperationPayload], into base: EditPlanPayload?, label: String) {
        let edited = Set(edits.map(\.controlId))
        let retained = base?.operations.filter { !edited.contains($0.controlId) } ?? []
        stageGroup(retained + edits, label: label)
    }

    /// Replaces the complete draft. Callers supply all retained operations.
    func stageGroup(_ operations: [EditOperationPayload], label: String) {
        guard !info.readOnly, !busy, mode == .adjust else { return }
        replaceDraft(operations.isEmpty ? nil : makePlan(operations, label: label))
        comparison = .result
    }

    func stageAnalysis(_ operations: [EditOperationPayload], label: String) {
        guard specialty == .analysis, !busy, !info.readOnly else { return }
        if operations.isEmpty {
            replaceDraft(analysisBase)
            comparison = .result
        } else {
            merge(operations, into: analysisBase, label: label)
        }
    }

    func stageGrade(_ adjustments: [EditOperationPayload], language: AppLanguage) {
        guard specialty == .grading else { return }
        merge(adjustments, into: manualDraft, label: language.text("Color wheels", "分区色轮"))
    }

    private var previewedRotation: Double {
        let rotation = manualDraft?.operations.first { $0.controlId == "geometry.rotate90" }
        if rotation?.op == "reset" { return 0 }
        if case .number(let angle)? = rotation?.value { return angle }
        return Double(info.recipe.geometryRotate90)
    }

    func rotateClockwise(label: String) {
        let angle = (previewedRotation + 90).truncatingRemainder(dividingBy: 360)
        stage(EditOperationPayload(op: "set", id: "geometry.rotate90", value: .number(angle)), label: label)
    }

    func cropToAspectRatio(_ ratio: Double, label: String) {
        let quarterTurn = previewedRotation.truncatingRemainder(dividingBy: 180) == 90
        let orientedWidth = Double(quarterTurn ? info.height : info.width)
        let orientedHeight = Double(quarterTurn ? info.width : info.height)
        guard orientedWidth > 0, orientedHeight > 0, ratio > 0 else { return }
        let sourceRatio = orientedWidth / orientedHeight
        let width = min(1, ratio / sourceRatio)
        let height = min(1, sourceRatio / ratio)
        let value: JSONValue = .object([
            "x": .number((1 - width) / 2), "y": .number((1 - height) / 2),
            "width": .number(width), "height": .number(height)
        ])
        stage(EditOperationPayload(op: "set", id: "geometry.crop", value: value), label: label)
    }

    private func presetPlan(_ preset: SmartPreset, name: String) -> EditPlanPayload {
        let applicable = Set(schema.controls.filter(isApplicable).map(\.id))
        return makePlan(preset.operations.filter { applicable.contains($0.controlId) }, label: name)
    }

    func lookChanges(_ plan: EditPlanPayload, strength: Double) async throws -> [RecipeChangePayload] {
        if lastRenderedRequest?.source == .plan(plan, strength) { return displayFrame.changes }
        return try await renderer.planChanges(plan, strength: strength)
    }

    func lookThumbnail(_ preset: SmartPreset, gallery: Bool = false) async throws -> CGImage {
        try await renderer.lookThumbnail(presetPlan(preset, name: preset.name.en), presetID: preset.id,
                                         baseRecipe: info.recipe, gallery: gallery)
    }

    var galleryPresets: [SmartPreset] {
        localPresets.items.compactMap { $0.preset(for: info, controls: schema.controls) } + schema.presets
    }

    func removeImportedPreset(_ preset: SmartPreset) {
        do {
            try localPresets.remove(id: preset.id)
            if selectedPresetID == preset.id { presetDraft = nil }
        } catch { errorMessage = error.localizedDescription }
    }

    var renderedLook: ComparisonPin.Look? {
        guard mode == .looks, let id = selectedPresetID, let plan = presetDraft,
              displayedComparison == .result, lastRenderedRequest?.source == .plan(plan, presetStrength),
              let preset = galleryPresets.first(where: { $0.id == id }) else { return nil }
        return ComparisonPin.Look(id: id, name: plan.summary ?? id,
                                  code: FilmstripLook.codes(in: schema.presets)[preset.id],
                                  plan: plan, strength: presetStrength, enabled: Set(plan.operations.map(\.controlId)))
    }

    func pinnedLook(_ pin: ComparisonPin) -> SmartPreset? {
        guard mode == .looks, draftMode == nil || draftMode == .looks,
              let look = pin.restorableLook(in: info, recipe: displayFrame.recipe),
              let preset = galleryPresets.first(where: { $0.id == look.id }) else { return nil }
        let applicable = Set(schema.controls.filter(isApplicable).map(\.id))
        guard look.plan.operations == preset.operations.filter({ applicable.contains($0.controlId) }) else { return nil }
        return preset
    }

    /// Restore the selection, including import warnings, without writing a project version.
    func restorePinnedLook(_ pin: ComparisonPin, language: AppLanguage) -> Bool {
        guard !busy, !interactive, displayedComparison == .result,
              let preset = pinnedLook(pin), let look = pin.look else { return false }
        selectPreset(preset, name: preset.name.text(for: language))
        presetStrength = look.strength
        return true
    }

    func selectPreset(_ preset: SmartPreset, name: String) {
        let conversion = localPresets.items.first(where: { $0.id == preset.id })?.adjustments
        if let conversion, let other = conversion.alternate, other.raw == info.isRaw {
            importedPreset = ImportedPreset(alternate: nil, format: conversion.format, operations: other.operations,
                                            skipped: other.skipped, warnings: other.warnings)
        } else {
            importedPreset = conversion
        }
        selectedPresetID = preset.id
        presetDraft = presetPlan(preset, name: name)
        presetStrength = 1
        comparison = .result
    }

    private func makePlan(_ operations: [EditOperationPayload], label: String) -> EditPlanPayload {
        EditPlanPayload(
            schemaVersion: schema.schemaVersion, assetId: info.assetId, baseRevision: info.currentRevision,
            requestId: UUID().uuidString, summary: label, intentUnderstanding: nil, operations: operations
        )
    }

    func toggleOperation(_ operation: EditOperationPayload) {
        guard let index = candidateIndex, turns[index].state == .staged else { return }
        if turns[index].enabled.remove(operation.controlId) == nil {
            turns[index].enabled.insert(operation.controlId)
        }
        comparison = .result
    }

    func updateStrength(_ strength: Double) {
        guard let index = candidateIndex, turns[index].state == .staged else { return }
        turns[index].strength = strength
        comparison = .result
    }

    func discardCandidate() {
        guard let index = candidateIndex else { return }
        if turns[index].state == .staged {
            lastAgentSteps = nil
            AgentStepRecord.write(nil, for: info)
        }
        turns[index].state = .discarded
        followUp = false
        comparison = .result
    }

    func prepareProposalDetails() async {
        guard let source = proposalDetailsRequest else { return }
        _ = try? await resolvedProposalChanges(for: source)
    }

    private func resolvedProposalChanges(for source: PreviewRequest.Source) async throws -> [RecipeChangePayload] {
        if let details = proposalDetails, details.source == source { return details.changes }
        guard case let .plan(plan, strength) = source, strength > 0, !plan.operations.isEmpty else { return [] }
        let changes = try await renderer.planChanges(plan, strength: strength)
        try Task.checkCancellation()
        if currentProposalSource == source {
            proposalDetails = (source, changes)
            recordSteps(changes, applied: false)
        }
        return changes
    }

    func openManual(_ controlID: String, from proposalID: String, label: String) async {
        guard mode == .chat, !busy, !info.readOnly,
              currentCandidate?.id == proposalID, let source = currentProposalSource,
              let control = schema.controls.first(where: { $0.id == controlID }),
              isApplicable(control), ["number", "curvePoints"].contains(control.kind) else { return }
        let handoff = UUID()
        pendingManualHandoff = handoff
        defer { if pendingManualHandoff == handoff { pendingManualHandoff = nil } }
        do {
            let changes = try await resolvedProposalChanges(for: source)
            guard !Task.isCancelled, pendingManualHandoff == handoff, !busy,
                  mode == .chat, currentProposalSource == source else { return }
            showAdvanced = control.level == "pro"
            mode = .adjust
            showsAdjustmentControls = true
            selectControl(controlID)
            if let value = changes.first(where: { $0.id == controlID })?.after {
                stage(EditOperationPayload(op: "set", id: controlID, value: value), label: label)
            } else if let draft = manualDraft {
                // A disabled proposal operation must not reuse its previous handoff value.
                stageGroup(draft.operations.filter { $0.controlId != controlID }, label: label)
            }
        } catch {
            if !Task.isCancelled, pendingManualHandoff == handoff, currentProposalSource == source {
                errorMessage = error.localizedDescription
            }
        }
    }

    func commitPreview(approved: ReviewInput? = nil) async {
        guard canApplyPreview else { return }
        if mode != .adjust {
            guard await prepareCurrentPreview(), canApplyPreview else { return }
        }
        let currentMode = mode
        let renderedRecipe = displayFrame.recipe
        let appliedChanges = displayFrame.changes
        let plan: EditPlanPayload?
        let strength: Double
        switch currentMode {
        case .chat: plan = currentCandidate?.filteredPlan; strength = currentCandidate?.strength ?? 0
        case .adjust: plan = manualDraft; strength = 1
        case .looks: plan = presetDraft; strength = presetStrength
        }
        guard let plan, strength > 0 else { return }
        if let approved {
            guard currentMode == .chat, approved == reviewInput else { return }
        } else if currentMode == .chat, let input = reviewInput {
            do {
                if try checks.needsConfirmation(input, session: session) { return }
            } catch { errorMessage = error.localizedDescription; return }
        }
        let id = plan.requestId
        if currentMode == .adjust { interactive = false }
        await mutate({ session in
            if currentMode == .adjust, try session.previewPlan(plan, strength: 1).changes.isEmpty {
                return
            }
            _ = try session.applyPlan(plan, strength: strength)
        }, trackingFrom: currentMode == .chat ? plan.baseRevision : nil) {
            if currentMode == .adjust { showsAdjustmentControls = false }
            if currentMode == .chat, let index = turns.firstIndex(where: { $0.id == id }) {
                turns[index].state = .applied
                turns[index].acceptedRecipe = renderedRecipe
                recordSteps(appliedChanges, applied: true)
            }
        }
    }

    private func replaceDraft(_ next: EditPlanPayload?) {
        let previous = DraftStep(plan: manualDraft)
        manualDraft = next
        if gestureStart == nil { recordChange(from: previous) }
    }

    private func recordChange(from previous: DraftStep) {
        guard previous.plan?.operations.sorted(by: { $0.controlId < $1.controlId }) !=
                manualDraft?.operations.sorted(by: { $0.controlId < $1.controlId }) else {
            manualDraft = previous.plan
            return
        }
        pastSteps.append(previous)
        futureSteps.removeAll()
    }

    func discardManualDraft() {
        gestureStart = nil
        interactive = false
        manualDraft = nil
        analysisBase = nil
        pastSteps.removeAll()
        futureSteps.removeAll()
    }

    var hasDraftHistory: Bool { !pastSteps.isEmpty || !futureSteps.isEmpty }
    private var canStep: Bool { !busy && !interactive && !info.readOnly && !isHoldingOriginal }
    var canUndoStep: Bool {
        canStep && (hasDraftHistory ? mode == .adjust && !pastSteps.isEmpty : !hasUnappliedEdits && info.canUndo)
    }
    var canRedoStep: Bool {
        canStep && (hasDraftHistory ? mode == .adjust && !futureSteps.isEmpty : !hasUnappliedEdits && info.canRedo)
    }

    func stepBack() async {
        guard canUndoStep else { return }
        guard let step = pastSteps.popLast() else { await undo(); return }
        futureSteps.append(DraftStep(plan: manualDraft))
        restore(step)
    }

    func stepForward() async {
        guard canRedoStep else { return }
        guard let step = futureSteps.popLast() else { await redo(); return }
        pastSteps.append(DraftStep(plan: manualDraft))
        restore(step)
    }

    private func restore(_ step: DraftStep) {
        stopInteractivePreview()
        manualDraft = step.plan
        comparison = .result
    }

    // Keep the same geometry for pixel-aligned comparison. Original still shows the full source.
    var splitReference: EditRecipe { displayFrame.recipe.comparisonGeometry }

    func comparisonImage(for reference: EditRecipe) async throws -> CGImage {
        try await renderer.render(PreviewRequest(source: .recipe(reference), includeStats: false, interactive: false)).image
    }

    func undo() async {
        guard info.canUndo, !hasUnappliedEdits else { return }
        await mutate({ session in _ = try session.undo() })
    }

    func redo() async {
        guard info.canRedo, !hasUnappliedEdits else { return }
        await mutate({ session in _ = try session.redo() })
    }

    func readHistoryPage(through revision: UInt64, limit: UInt32) async throws -> [RevisionRecord] {
        let session = self.session
        return try await Task.detached(priority: .userInitiated) {
            try session.historyPage(through: revision, limit: limit)
        }.value
    }

    private func updateProposalHistory(from previous: UInt64, to revision: UInt64, entries: [RevisionRecord]) {
        if proposalHistory == nil { proposalHistory = ProposalHistory(revision: previous) }
        guard let active = proposalHistory?.advance(to: revision, through: entries) else { return }
        for index in turns.indices where turns[index].state == .applied || turns[index].state == .undone {
            let state: AgentCandidate.State = active.contains(turns[index].id) ? .applied : .undone
            if turns[index].state != state { turns[index].state = state }
        }
    }

    // Registering a file changes the asset inventory only. Keep the current
    // revision and unrelated drafts intact until the user applies the preview.
    private func readImport<T: Sendable>(_ url: URL, updatesInventory: Bool,
                                         load: @Sendable @escaping (RustSession, URL) throws -> T) async -> T? {
        guard !busy, !info.readOnly else { return nil }
        busy = true
        defer { busy = false }
        do {
            let session = self.session
            let (result, refreshed) = try await Task.detached(priority: .userInitiated) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let result = try load(session, url)
                return (result, updatesInventory ? try session.inspectRecent(includeStats: false) : nil)
            }.value
            if let refreshed {
                guard refreshed.project.currentRevision == info.currentRevision else {
                    throw BridgeError.rustError("The project changed. Reopen it before continuing.")
                }
                inspection = refreshed
            }
            return result
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func importPresets(_ urls: [URL], language: AppLanguage) async -> String? {
        guard !busy, !info.readOnly else { return nil }
        busy = true
        defer { busy = false }
        let batch = await PresetBatch.read(urls, session: session)
        return batch.save(to: &localPresets, language: language)
    }

    func importPreset(_ url: URL) async {
        guard let preset = await readImport(url, updatesInventory: false, load: { try $0.importPreset(at: $1) }) else { return }
        do {
            let item = try LocalPreset(name: url.deletingPathExtension().lastPathComponent, adjustments: preset)
            try localPresets.save(item)
            if let available = item.preset(for: info, controls: schema.controls) {
                selectPreset(available, name: item.name)
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func previewFilm(_ film: FilmLook, language: AppLanguage) async {
        guard !busy, !info.readOnly, pendingRequest == nil else { return }
        busy = true
        do {
            let session = self.session
            let (record, refreshed) = try await Task.detached(priority: .userInitiated) {
                let record = try session.importFilm(film)
                return (record, try session.inspectRecent(includeStats: false))
            }.value
            busy = false
            guard !Task.isCancelled, refreshed.project.currentRevision == info.currentRevision else { return }
            inspection = refreshed
            chooseLUT(record, language: language)
        } catch {
            busy = false
            errorMessage = error.localizedDescription
        }
    }

    func importLUT(_ url: URL, language: AppLanguage = .en) async {
        guard let lut = await readImport(url, updatesInventory: true, load: { try $0.importLut(cubeURL: $1) }) else { return }
        chooseLUT(lut, language: language)
    }

    func importMask(_ url: URL, language: AppLanguage) async {
        guard let mask = await readImport(url, updatesInventory: true, load: { try $0.importMask(at: $1) }) else { return }
        chooseMask(mask, language: language)
    }

    private func mutate(
        _ change: @escaping @Sendable (RustSession) throws -> Void,
        trackingFrom firstProposalBase: UInt64? = nil,
        onCommitted: () -> Void = {}
    ) async {
        guard !busy, !info.readOnly else { return }
        busy = true
        defer { busy = false }
        do {
            let session = self.session
            let trackingRevision = proposalHistory?.revision ?? firstProposalBase
            let (state, entries) = try await Task.detached(priority: .userInitiated) {
                try change(session)
                let state = try session.inspectRecent(includeStats: false)
                let entries = try trackingRevision.map { try ProposalHistory.revisions(after: $0, in: state, from: session) }
                return (state, entries)
            }.value
            onCommitted()
            if state.project.currentRevision == info.currentRevision {
                // A reset to the original value is a no-op. Leave any other staged work intact.
                if mode == .adjust { discardManualDraft() }
                comparison = .result
                return
            }
            sendPhoto = false
            if let trackingRevision, let entries, !entries.isEmpty {
                updateProposalHistory(from: trackingRevision, to: state.project.currentRevision, entries: entries)
            }
            inspection = state
            discardManualDraft()
            presetDraft = nil
            comparison = .result
            if let index = candidateIndex, turns[index].state == .staged,
               turns[index].plan.baseRevision != info.currentRevision {
                turns[index].state = .stale
                followUp = false
            }
            await cacheCommittedImage(state.project.recipe)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cacheCommittedImage(_ recipe: EditRecipe) async {
        do {
            let frame = try await renderer.render(PreviewRequest(source: .recipe(recipe), includeStats: false, interactive: false))
            committedImage = frame.image
            committedRecipe = frame.recipe
            committedImageRevision = info.currentRevision
            scheduleThumbnail(frame.image)
        } catch { /* The committed recipe remains available even if a thumbnail cannot be cached. */ }
    }

    private func scheduleThumbnail(_ frame: CGImage) {
        pendingThumbnail = (frame, committedImageRevision)
        guard thumbnailUpdate == nil else { return }
        thumbnailUpdate = Task(priority: .utility) { [weak self] in
            await self?.writePendingThumbnails()
        }
    }

    private func writePendingThumbnails() async {
        let library = self.library
        let project = self.project
        while let thumbnail = pendingThumbnail {
            pendingThumbnail = nil
            await Task.detached(priority: .utility) {
                try? library.updateThumbnail(for: project, with: thumbnail.frame, revision: thumbnail.revision)
            }.value
        }
        thumbnailUpdate = nil
    }

    func finishThumbnailUpdate() async {
        await thumbnailUpdate?.value
    }

    var previewLUT: LutRef? {
        guard let operation = manualDraft?.operations.first(where: { $0.controlId == "look.lut" }) else { return info.recipe.lookLut }
        guard case .object(let fields) = operation.value, case .string(let digest) = fields["sha256"],
              case .number(let strength) = fields["strength"] else { return nil }
        return LutRef(sha256: digest, strength: strength)
    }

    func chooseLUT(_ lut: LutRecord?, strength: Double = 0.85, language: AppLanguage) {
        let operation = lut.map {
            EditOperationPayload(op: "set", id: "look.lut", value: .object(["sha256": .string($0.sha256), "strength": .number(strength)]))
        } ?? EditOperationPayload(op: "reset", id: "look.lut")
        stage(operation, label: lut?.name ?? language.text("Remove LUT", "移除 LUT"))
    }

    var previewMask: MaskRef? {
        guard let operation = manualDraft?.operations.first(where: { $0.controlId == "look.mask" }) else { return info.recipe.lookMask }
        guard case .object(let fields) = operation.value, case .string(let digest) = fields["sha256"],
              case .bool(let inverted) = fields["inverted"] else { return nil }
        return MaskRef(sha256: digest, inverted: inverted)
    }

    func chooseMask(_ mask: MaskRecord?, inverted: Bool = false, language: AppLanguage) {
        let operation = mask.map {
            EditOperationPayload(op: "set", id: "look.mask", value: .object(["sha256": .string($0.sha256), "inverted": .bool(inverted)]))
        } ?? EditOperationPayload(op: "reset", id: "look.mask")
        stage(operation, label: mask?.name ?? language.text("Remove mask", "移除蒙版"))
    }

    func matchCamera(language: AppLanguage) async throws {
        try await learn(.reference, language: language) { session in
            try session.matchCamera(language: language)
        }
    }

    func matchReference(_ input: LearnLookInput, language: AppLanguage) async throws {
        let references = AgentReferences(before: nil, after: input)
        try await learn(.reference, language: language) { session in
            try await references.withFiles { finished, _ in
                try session.matchLook(reference: finished, mode: .full, protectSkin: true, language: language)
            }
        }
    }

    func learnPair(before: URL, after: URL, language: AppLanguage) async throws {
        try await learn(.pair, language: language) { session in
            try session.learnLook(before: before, after: after, language: language)
        }
    }

    func learnTutorial(_ text: String, language: AppLanguage) async throws {
        let controls = schema.controls
        try await learn(.tutorial, language: language) { session in
            if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
                return try ExternalAgentBridge.readProposal(text, controls: controls, language: language)
            }
            return try session.parseTutorial(text, language: language)
        }
    }

    private func learn(_ source: LearningSource, language: AppLanguage,
                       read: @escaping @Sendable (RustSession) async throws -> LearnedLook) async throws {
        guard !busy, pendingRequest == nil, !info.readOnly else {
            throw BridgeError.rustError(language.text("Wait until the current edit finishes.", "请等待当前编辑完成。"))
        }
        let revision = info.currentRevision
        let session = self.session
        busy = true
        defer { busy = false }
        let result = try await Task.detached(priority: .userInitiated) { try await read(session) }.value
        try Task.checkCancellation()
        guard revision == info.currentRevision, !result.operations.isEmpty else {
            throw BridgeError.rustError(language.text("No applicable edits for this revision.", "当前版本没有可用的调整。"))
        }
        let plan = makePlan(result.operations, label: result.summary)
        let prompt = switch source {
        case .reference: language.text("Match a finished photo", "参考成片调色")
        case .pair: language.text("Learn from before and after", "从修前修后学习")
        case .tutorial: language.text("Learn from a tutorial", "从文字教程学习")
        }
        let changes = try await renderer.planChanges(plan, strength: 1)
        try Task.checkCancellation()
        guard revision == info.currentRevision else { throw BridgeError.rustError(language.text("The photo changed.", "照片已有新的编辑。")) }
        let directions: [ReferenceDirection] = source == .tutorial ? [] : changes.compactMap { change in
            guard case .number(let before) = change.before, case .number(let after) = change.after,
                  before != after, schema.controls.contains(where: { $0.id == change.id && $0.kind == "number" })
            else { return nil }
            return ReferenceDirection(id: change.id, direction: after > before ? .increase : .decrease,
                                      reason: change.reason ?? "", previewed: true)
        }
        if let index = candidateIndex, turns[index].state == .staged { turns[index].state = .discarded }
        let explanation = ([result.summary] + result.warnings).joined(separator: "\n")
        turns.append(AgentCandidate(prompt: prompt, explanation: explanation, provider: "local",
                                    generatedByAI: false, plan: plan, enabled: Set(plan.operations.map(\.controlId)),
                                    directions: directions, learningSource: source))
        followUp = false
        sendPhoto = false
        providerIssue = nil
        mode = .chat
        comparison = .result
    }

    var canSaveProposal: Bool {
        guard mode == .chat, let candidate = currentCandidate, !busy, pendingRequest == nil else { return false }
        if candidate.state == .applied { return candidate.acceptedRecipe != nil }
        return candidate.state == .staged && canApplyPreview
    }

    @discardableResult
    func saveProposal(named name: String, language: AppLanguage) async -> Bool {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, canSaveProposal, let candidate = currentCandidate else { return false }
        let recipe: EditRecipe
        if candidate.state == .applied, let accepted = candidate.acceptedRecipe {
            // Later manual edits must not change an already accepted look.
            recipe = accepted
        } else {
            guard await prepareCurrentPreview(), canSaveProposal else { return false }
            recipe = displayFrame.recipe
        }
        do {
            let item = try LocalPreset(name: title, format: candidate.learningSource?.rawValue ?? "agent",
                                       recipe: recipe, operations: candidate.filteredPlan.operations)
            try localPresets.save(item)
            return true
        } catch {
            errorMessage = language.text("Couldn’t save this look.", "无法保存此风格。") + "\n" + error.localizedDescription
            return false
        }
    }

    func prepareAgentRequest(configuration: ProviderConfiguration, language: AppLanguage) throws -> AgentRequest? {
        timedOutRequest = nil
        pendingApproval = nil
        let request = try agentRequest(configuration: configuration, language: language, id: UUID())
        pendingApproval = request
        return request
    }

    func discardApproval(_ id: UUID) {
        if pendingApproval?.id == id { pendingApproval = nil }
    }

    func declineTimeoutRetry() {
        timedOutRequest = nil
    }

    // A timeout keeps the exact media selection in memory only until the user decides.
    // Never restore it into the ordinary composer or carry over a one-time credential.
    func prepareExtendedRetry(configuration: ProviderConfiguration, language: AppLanguage) throws -> AgentRequest? {
        guard let previous = timedOutRequest else { return nil }
        timedOutRequest = nil
        pendingApproval = nil
        guard var fresh = try agentRequest(configuration: configuration, language: language,
                                           id: UUID(), retryMedia: previous) else { return nil }
        var expected = previous
        expected.id = fresh.id
        guard fresh == expected else { return nil }
        fresh.extendedWait = true
        pendingApproval = fresh
        return fresh
    }

    private func agentRequest(configuration: ProviderConfiguration, language: AppLanguage, id: UUID,
                              retryMedia: AgentRequest? = nil) throws -> AgentRequest? {
        guard !AgentAccess.looksLikeSecret(prompt) else { throw AgentSecurityError.secret }
        let input = String(prompt.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        guard !input.isEmpty, pendingRequest == nil, !info.readOnly else { return nil }
        guard PhotoEditsOnly.allows(input, model: configuration.selectedModel) else { throw PhotoEditsOnly() }
        try configuration.validate()
        if retryMedia != nil && (sendPhoto || references != nil) { return nil }
        let attach = retryMedia?.attachPreview ?? sendPhoto
        let selectedReferences = retryMedia?.references ?? references
        guard (!attach || configuration.canAttachPhoto) && (selectedReferences == nil || attach) else { throw AgentSecurityError.photo }
        var content = input
        var proposal: AgentRequest.Proposal?
        if followUp, let candidate = currentCandidate, candidate.state == .staged,
           candidate.plan.assetId == info.assetId, candidate.plan.baseRevision == info.currentRevision {
            let attachment = AgentRequest.Proposal(candidate, masks: info.masks)
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let operations = try encoder.encode(attachment.operations)
            content += "\n\(language.text("Proposal context", "所附方案")): \(attachment.summary ?? "")\n"
            content += "\(language.text("Strength", "强度")): \(attachment.strength)\n" + String(decoding: operations, as: UTF8.self)
            proposal = attachment
        }
        content += language.text("\nRespond in English.", "\n请使用简体中文回复。")
        return AgentRequest(id: id, configuration: configuration, assetID: info.assetId, revision: info.currentRevision,
                            input: input, content: content, attachPreview: attach,
                            references: selectedReferences, proposal: proposal)
    }

    func send(configuration: ProviderConfiguration, language: AppLanguage, approved: AgentRequest? = nil,
              connection: AgentConnection = AgentConnection()) {
        guard connectingTasks < 2 else {
            providerIssue = ProviderIssue(message: language.text("A stopped request is still closing. Try again shortly.",
                                                                "先前停止的请求仍在结束，请稍后重试。"))
            return
        }
        do {
            let approval = pendingApproval
            pendingApproval = nil
            let retry = approval?.extendedWait == true ? approval : nil
            guard var request = try agentRequest(configuration: configuration, language: language,
                                                 id: approved?.id ?? UUID(), retryMedia: retry) else { return }
            request.extendedWait = retry != nil
            guard request == approved && approval == request else {
                providerIssue = ProviderIssue(message: language.text("Review and approve this request before sending it.",
                                                                    "请先查看并同意本次数据发送。"))
                return
            }
            beginRequest(request, language: language, connection: connection)
        } catch {
            providerIssue = ProviderIssue.from(error, language: language)
        }
    }

    private func beginRequest(_ approved: AgentRequest, language: AppLanguage, connection: AgentConnection) {
        let session = self.session
        let grant = AgentAccess.generation
        let output = AgentOutputTail()
        let requestedPreview = reviewInput
        liveOutput = output
        pendingRequest = approved
        connectingTasks += 1
        prompt = ""
        providerIssue = nil
        sendPhoto = false
        followUp = false
        Task {
            defer { connectingTasks -= 1 }
            do {
                let response = try await Task.detached(priority: .userInitiated) {
                    try await connection.propose(approved, session: session, language: language, grant: grant, output: output)
                }.value
                guard pendingRequest?.id == approved.id else { return }
                liveOutput = nil
                AgentSendPermission.remember(approved.configuration)
                pendingRequest = nil
                followUp = false
                guard requestedPreview == reviewInput else {
                    if prompt.isEmpty { prompt = approved.input }
                    errorMessage = language.text("Preview changed. Your current edits were kept.", "预览已更改，已保留当前调整。")
                    return
                }
                let plan = response.plan
                let adviceOnly = approved.references != nil && plan.operations.isEmpty
                if !adviceOnly, let index = candidateIndex, turns[index].state == .staged { turns[index].state = .discarded }
                turns.append(AgentCandidate(
                    prompt: approved.input, explanation: response.intentUnderstanding, provider: response.provider,
                    generatedByAI: true, plan: plan,
                    enabled: Set(plan.operations.map(\.controlId)),
                    state: adviceOnly ? .advice : (plan.baseRevision == info.currentRevision && plan.assetId == info.assetId ? .staged : .stale),
                    directions: response.directions ?? []
                ))
                if !adviceOnly { comparison = .result }
            } catch {
                guard pendingRequest?.id == approved.id else { return }
                finishAgentFailure(error, request: approved, language: language)
            }
        }
    }

    private func finishAgentFailure(_ error: Error, request: AgentRequest, language: AppLanguage) {
        cancelRequest()
        providerIssue = ProviderIssue.from(error, language: language, retryPrompt: request.input,
                                           extendedWait: request.extendedWait)
        if let failure = error as? AgentPlanFailure, failure.isTimeout, !request.extendedWait,
           prompt == request.input, !sendPhoto, references == nil,
           request.assetID == info.assetId, request.revision == info.currentRevision {
            timedOutRequest = request
        }
    }

    func cancelRequest() {
        liveOutput = nil
        timedOutRequest = nil
        let cancelled = pendingRequest
        if cancelled != nil { AgentAccess.lock() }
        pendingRequest = nil
        pendingApproval = nil
        guard prompt.isEmpty, let cancelled else { return }
        prompt = cancelled.input
        followUp = false
        if let proposal = cancelled.proposal, let candidate = currentCandidate, candidate.state == .staged,
           candidate.id == proposal.id, cancelled.assetID == info.assetId, cancelled.revision == info.currentRevision {
            followUp = true
        }
    }

    func export(_ options: ExportOptions, reusing prepared: StagedPhotoExport? = nil) async throws -> StagedPhotoExport {
        try Task.checkCancellation()
        let session = self.session
        let expected = info
        let embedded = embeddedPreview
        let render = Task.detached(priority: .userInitiated) {
            // Checking the size and delivering the file must use the very same bytes.
            // Even a cached file must pass the revision check again before handoff.
            try StoreExport.renderReviewed(expected, session: session) {
                if let prepared, prepared.project == expected, prepared.settings == options,
                   let bytes = prepared.byteCount, bytes > 0 {
                    return prepared
                }
                let directory = StagedPhotoExport.directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
                let format = embedded ? ExportOptions.Format.jpeg : options.format
                let output = StagedPhotoExport(file: directory.appending(path: "LumaSway.\(format.suffix)"),
                                               project: expected, settings: options)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try options.render(session: session, embedded: embedded, to: output.file)
                return output
            }
        }
        return try await withTaskCancellationHandler {
            let output = try await render.value
            try Task.checkCancellation()
            return output
        } onCancel: {
            render.cancel()
        }
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double { min(range.upperBound, max(range.lowerBound, self)) }
}
