import CoreGraphics
import Foundation
import Observation

struct EditorFrame: Sendable {
    let image: CGImage
    let stats: ImageStats?
    let changes: [RecipeChangePayload]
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
    let session: RustSession

    init(session: RustSession) { self.session = session }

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
        let rendered = try session.renderFrame(
            recipe: recipe, maxEdge: request.interactive ? 768 : 1400, includeStats: request.includeStats
        )
        return EditorFrame(image: rendered.image, stats: rendered.stats, changes: changes)
    }
}

enum EditorMode: String, CaseIterable, Identifiable {
    case looks, adjust, chat
    var id: Self { self }

    var icon: String {
        switch self {
        case .looks: "square.on.square"
        case .adjust: "slider.horizontal.3"
        case .chat: "bubble.left.and.text.bubble.right"
        }
    }

    func title(_ language: AppLanguage) -> String {
        switch self {
        case .looks: language.text("Looks", "风格")
        case .adjust: language.text("Adjust", "调整")
        case .chat: language.text("Chat", "对话")
        }
    }
}

enum Comparison: String, CaseIterable, Identifiable {
    case original, before, result
    var id: Self { self }
}

struct AgentCandidate: Identifiable, Sendable {
    enum State: Equatable, Sendable { case staged, applied(UInt64), discarded, stale, undone }
    var id: String { plan.requestId }
    let prompt: String
    let explanation: String
    let provider: String
    let generatedByAI: Bool
    let plan: EditPlanPayload
    var enabled: Set<String>
    var strength = 1.0
    var state: State = .staged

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
        case jpeg, png, webp, tiff16
        var id: Self { self }
        var suffix: String { self == .tiff16 ? "tiff" : self == .jpeg ? "jpg" : rawValue }
        var label: String { self == .tiff16 ? "TIFF 16-bit" : self == .webp ? "WebP" : rawValue.uppercased() }
    }
    var format = Format.jpeg
    var wideGamut = false
    var quality = 92.0
    var longestEdge: UInt32 = 0
}

struct AgentRequest: Equatable, Sendable {
    let id: UUID
    let configuration: ProviderConfiguration
    let assetID: String
    let revision: UInt64
    let input: String
    let content: String
    let attachPreview: Bool
}

@MainActor @Observable final class EditorModel {
    let project: MobileProject
    let schema: SchemaDocument
    private let library: ProjectLibrary
    private let session: RustSession
    private let renderer: EditorRenderer

    var inspection: SessionInspectEnvelope
    var mode = EditorMode.adjust {
        didSet { if mode != oldValue { comparison = .result; interactive = false } }
    }
    var comparison = Comparison.result {
        didSet { if comparison != oldValue { stopInteractivePreview() } }
    }
    var isHoldingOriginal = false {
        didSet { if isHoldingOriginal != oldValue { stopInteractivePreview() } }
    }
    var showsHistogram = false
    var selectedControl = "light.exposure"
    var showAdvanced = false
    var interactive = false {
        didSet { if !interactive && oldValue { stopInteractivePreview() } }
    }
    var manualDraft: EditPlanPayload?
    var presetDraft: EditPlanPayload?
    var presetStrength = 1.0
    var prompt = ""
    var turns: [AgentCandidate] = []
    var followUp = false
    var sendPhoto = false
    var pendingPrompt: String?
    var providerIssue: ProviderIssue?
    var errorMessage: String?
    var busy = false
    var displayFrame: EditorFrame
    var lastRenderedRequest: PreviewRequest?
    private var committedImage: CGImage
    private var generation: UUID?
    @ObservationIgnored private var pendingApproval: UUID?
    private(set) var connectingTasks = 0
    @ObservationIgnored private var pendingInteractivePreview: PreviewRequest?
    @ObservationIgnored private var interactiveWorker: Task<Void, Never>?

    init(_ project: OpenProject, schema: SchemaDocument, library: ProjectLibrary) {
        self.project = project.project
        self.session = project.session
        self.renderer = EditorRenderer(session: project.session)
        self.inspection = project.inspection
        self.schema = schema
        self.library = library
        self.committedImage = project.frame
        self.displayFrame = EditorFrame(image: project.frame, stats: nil, changes: [])
    }

    var attachmentImage: CGImage { committedImage }
    var info: ProjectInspect { inspection.project }
    var isRaw: Bool { ["linearRaw", "mosaicRaw"].contains(info.classification) }
    var embeddedPreview: Bool { info.classification == "embeddedPreview" }
    var currentCandidate: AgentCandidate? { turns.last }
    var candidateIsStaged: Bool { currentCandidate?.state == .staged }
    var hasUnappliedEdits: Bool { candidateIsStaged || manualDraft != nil || presetDraft != nil }
    var activeControl: ControlSpec? { controls.first { $0.id == selectedControl } }
    var controls: [ControlSpec] {
        schema.controls.filter { control in
            (control.level == "basic" || showAdvanced) && isApplicable(control)
                && (control.kind == "number" || control.kind == "curvePoints")
        }
    }
    var canApplyPreview: Bool {
        !busy && !info.readOnly && lastRenderedRequest == previewRequest && !displayFrame.changes.isEmpty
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
            if mode == .chat, let candidate = currentCandidate, candidate.state == .staged {
                source = .plan(candidate.filteredPlan, candidate.strength)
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
            displayFrame = frame
            lastRenderedRequest = request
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
                displayFrame = frame
                lastRenderedRequest = request
            } catch is CancellationError {
                return
            } catch {
                reportRenderError(error, for: request)
            }
        }
    }

    func stopInteractivePreview() {
        interactiveWorker?.cancel()
        interactiveWorker = nil
        pendingInteractivePreview = nil
    }

    private func reportRenderError(_ error: Error, for request: PreviewRequest) {
        guard !Task.isCancelled, request == previewRequest else { return }
        displayFrame = EditorFrame(image: committedImage, stats: nil, changes: [])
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

    func setNumber(_ value: Double, for control: ControlSpec, language: AppLanguage) {
        stage(EditOperationPayload(op: "set", id: control.id, value: .number(value)),
              label: control.label.text(for: language))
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
        let neutral = EditRecipe.neutral
        var recipe = info.recipe
        // Component curves see the master curve's output. The master curve sees the display transform and grading.
        recipe.curveMaster = channel == .master ? neutral.curveMaster : curvePoints(.master)
        recipe.curveRed = neutral.curveRed
        recipe.curveGreen = neutral.curveGreen
        recipe.curveBlue = neutral.curveBlue
        recipe.lookLut = nil
        recipe.effectsVignette = 0
        recipe.effectsGrain = 0
        recipe.effectsFade = 0
        recipe.geometryRotate90 = 0
        recipe.geometryFlipH = false
        recipe.geometryFlipV = false
        recipe.geometryStraighten = 0
        recipe.geometryCrop = .identity
        return recipe
    }

    func curveInputStats(_ recipe: EditRecipe) async -> ImageStats? {
        try? await renderer.render(PreviewRequest(source: .recipe(recipe), includeStats: true, interactive: true)).stats
    }

    func selectControl(_ id: String) {
        if id != selectedControl { stopInteractivePreview() }
        if !isCurve(selectedControl) || !isCurve(id) { manualDraft = nil }
        selectedControl = id
        comparison = .result
    }

    func stage(_ operation: EditOperationPayload, label: String) {
        guard !info.readOnly, !busy else { return }
        let otherCurves = isCurve(operation.controlId)
            ? manualDraft?.operations.filter { $0.controlId != operation.controlId && isCurve($0.controlId) } ?? []
            : []
        manualDraft = makePlan(otherCurves + [operation], label: label)
        comparison = .result
    }

    private func isCurve(_ id: String) -> Bool {
        CurveChannel.allCases.contains { $0.controlId == id }
    }

    func selectPreset(_ preset: SmartPreset, name: String) {
        let applicable = Set(schema.controls.filter(isApplicable).map(\.id))
        presetDraft = makePlan(preset.operations.filter { applicable.contains($0.controlId) }, label: name)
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
        guard let index = turns.indices.last, turns[index].state == .staged else { return }
        if turns[index].enabled.remove(operation.controlId) == nil {
            turns[index].enabled.insert(operation.controlId)
        }
        comparison = .result
    }

    func updateStrength(_ strength: Double) {
        guard let index = turns.indices.last, turns[index].state == .staged else { return }
        turns[index].strength = strength
        comparison = .result
    }

    func discardCandidate() {
        guard let index = turns.indices.last else { return }
        turns[index].state = .discarded
        followUp = false
        comparison = .result
    }

    func openManual(_ controlID: String, label: String) {
        guard let control = schema.controls.first(where: { $0.id == controlID }),
              isApplicable(control), ["number", "curvePoints"].contains(control.kind) else { return }
        showAdvanced = control.level == "pro" || showAdvanced
        mode = .adjust
        selectControl(controlID)
        if let value = displayFrame.changes.first(where: { $0.id == controlID })?.after {
            stage(EditOperationPayload(op: "set", id: controlID, value: value), label: label)
        }
    }

    func commitPreview() async {
        guard canApplyPreview else { return }
        let currentMode = mode
        let plan: EditPlanPayload?
        let strength: Double
        switch currentMode {
        case .chat: plan = currentCandidate?.filteredPlan; strength = currentCandidate?.strength ?? 0
        case .adjust: plan = manualDraft; strength = 1
        case .looks: plan = presetDraft; strength = presetStrength
        }
        guard let plan, strength > 0 else { return }
        let id = plan.requestId
        await mutate({ session in
            _ = try session.applyPlan(plan, strength: strength)
        }) { revision in
            if currentMode == .chat, let index = turns.firstIndex(where: { $0.id == id }) {
                turns[index].state = .applied(revision)
            }
        }
    }

    func undo() async {
        guard info.canUndo else { return }
        let prior = info.currentRevision
        await mutate({ session in _ = try session.undo() }) { _ in
            if let index = turns.firstIndex(where: { $0.state == .applied(prior) }) {
                turns[index].state = .undone
            }
        }
    }

    func redo() async {
        guard info.canRedo else { return }
        await mutate({ session in _ = try session.redo() }) { _ in }
    }

    func importLUT(_ url: URL) async {
        await mutate({ session in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            _ = try session.importLut(cubeURL: url)
        }) { _ in }
    }

    private func mutate(
        _ change: @escaping @Sendable (RustSession) throws -> Void,
        onCommitted: (UInt64) -> Void
    ) async {
        guard !busy, !info.readOnly else { return }
        busy = true
        defer { busy = false }
        do {
            let session = self.session
            let state = try await Task.detached(priority: .userInitiated) {
                try change(session)
                return try session.inspect(includeStats: false)
            }.value
            onCommitted(state.project.currentRevision)
            if state.project.currentRevision != info.currentRevision { sendPhoto = false }
            inspection = state
            manualDraft = nil
            presetDraft = nil
            interactive = false
            comparison = .result
            if let index = turns.indices.last, turns[index].state == .staged,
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
        let renderer = self.renderer
        let library = self.library
        let project = self.project
        do {
            let frame = try await renderer.render(PreviewRequest(source: .recipe(recipe), includeStats: false, interactive: false))
            committedImage = frame.image
            let image = frame.image
            await Task.detached(priority: .utility) { try? library.updateThumbnail(for: project, with: image) }.value
        } catch { /* The committed recipe remains available even if a thumbnail cannot be cached. */ }
    }

    func chooseLUT(_ lut: LutRecord?, language: AppLanguage) {
        let operation = lut.map {
            EditOperationPayload(op: "set", id: "look.lut", value: .object(["sha256": .string($0.sha256), "strength": .number(1)]))
        } ?? EditOperationPayload(op: "reset", id: "look.lut")
        stage(operation, label: lut?.name ?? language.text("Remove LUT", "移除 LUT"))
    }

    func prepareAgentRequest(configuration: ProviderConfiguration, language: AppLanguage) throws -> AgentRequest? {
        pendingApproval = nil
        let request = try agentRequest(configuration: configuration, language: language, id: UUID())
        if !configuration.isLocalAdvisor { pendingApproval = request?.id }
        return request
    }

    func discardApproval(_ id: UUID) {
        if pendingApproval == id { pendingApproval = nil }
    }

    private func agentRequest(configuration: ProviderConfiguration, language: AppLanguage, id: UUID) throws -> AgentRequest? {
        let input = String(prompt.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        guard !input.isEmpty, generation == nil, !info.readOnly else { return nil }
        try configuration.validate()
        var content = input
        if followUp, let candidate = currentCandidate, candidate.state == .staged {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let operations = try encoder.encode(candidate.filteredPlan.operations)
            content += "\n\(language.text("Proposal context", "所附方案")): \(candidate.plan.summary ?? "")\n"
            content += "\(language.text("Strength", "强度")): \(candidate.strength)\n" + String(decoding: operations, as: UTF8.self)
        }
        if !configuration.isLocalAdvisor {
            content += language.text("\nRespond in English.", "\n请使用简体中文回复。")
        }
        return AgentRequest(id: id, configuration: configuration, assetID: info.assetId, revision: info.currentRevision,
                            input: input, content: content, attachPreview: sendPhoto && !configuration.isLocalAdvisor)
    }

    func send(configuration: ProviderConfiguration, language: AppLanguage, approved: AgentRequest? = nil) {
        guard connectingTasks < 2 else {
            providerIssue = ProviderIssue(message: language.text("A stopped request is still closing. Try again shortly.",
                                                                "先前停止的请求仍在结束，请稍后重试。"))
            return
        }
        do {
            guard let request = try agentRequest(configuration: configuration, language: language,
                                                 id: approved?.id ?? UUID()) else { return }
            if !configuration.isLocalAdvisor {
                let verified = request == approved && pendingApproval == request.id
                pendingApproval = nil
                guard verified else {
                    providerIssue = ProviderIssue(message: language.text("Review and approve this request before sending it.",
                                                                        "请先查看并同意本次数据发送。"))
                    return
                }
            }
            let key = configuration.isLocalAdvisor ? nil : try ProviderKeyStore().load(for: configuration)
            if !configuration.isLocalAdvisor, configuration.profile != "ollama", key?.isEmpty != false {
                providerIssue = ProviderIssue.from(ProviderConfigurationError.missingKey, language: language)
                return
            }
            beginRequest(request, key: key, language: language)
        } catch {
            providerIssue = ProviderIssue.from(error, language: language)
        }
    }

    private func beginRequest(_ approved: AgentRequest, key: String?, language: AppLanguage) {
        let request = UUID()
        let session = self.session
        let configuration = approved.configuration
        generation = request
        connectingTasks += 1
        pendingPrompt = approved.input
        prompt = ""
        providerIssue = nil
        sendPhoto = false
        followUp = false
        Task {
            defer { connectingTasks -= 1 }
            do {
                let response = try await Task.detached(priority: .userInitiated) {
                    try session.proposeAiPlan(
                        profile: configuration.profile, model: configuration.model, baseUrl: configuration.endpoint,
                        apiKey: key, sendPreview: approved.attachPreview, prompt: approved.content, requestId: request.uuidString,
                        expectedAssetId: approved.assetID, expectedRevision: approved.revision, classifyFailures: true
                    )
                }.value
                guard generation == request else { return }
                generation = nil
                pendingPrompt = nil
                let plan = response.plan
                if let index = turns.indices.last, turns[index].state == .staged { turns[index].state = .discarded }
                turns.append(AgentCandidate(
                    prompt: approved.input, explanation: response.intentUnderstanding, provider: response.provider,
                    generatedByAI: !configuration.isLocalAdvisor, plan: plan,
                    enabled: Set(plan.operations.map(\.controlId)),
                    state: plan.baseRevision == info.currentRevision && plan.assetId == info.assetId ? .staged : .stale
                ))
                comparison = .result
            } catch {
                guard generation == request else { return }
                cancelRequest()
                providerIssue = ProviderIssue.from(error, language: language, retryPrompt: approved.input)
            }
        }
    }

    func cancelRequest() {
        generation = nil
        pendingApproval = nil
        if prompt.isEmpty, let pendingPrompt { prompt = pendingPrompt }
        pendingPrompt = nil
    }

    func export(_ options: ExportOptions) async throws -> URL {
        let session = self.session
        let embedded = embeddedPreview
        return try await Task.detached(priority: .userInitiated) {
            let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let format = embedded ? ExportOptions.Format.jpeg : options.format
            let url = directory.appending(path: "LumaSway.\(format.suffix)")
            do {
                _ = try session.export(
                    to: url, format: format.rawValue, colorSpace: options.wideGamut && !embedded ? "display-p3" : "srgb",
                    quality: UInt8(options.quality.clamped(to: 1...100)), maxEdge: embedded ? 1600 : options.longestEdge
                )
                return url
            } catch {
                try? FileManager.default.removeItem(at: directory)
                throw error
            }
        }.value
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double { min(range.upperBound, max(range.lowerBound, self)) }
}
