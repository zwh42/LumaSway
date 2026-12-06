import AppKit
import CoreGraphics
import Foundation
import Observation
import UniformTypeIdentifiers

public struct StagedProposal: Equatable, Sendable {
    public let title: String
    public let summary: String
    public let plan: EditPlanPayload
    public let providerLabel: String
    public var strength: Double
    public var changes: [RecipeChangePayload]
}

@MainActor
@Observable
public final class EditorViewModel {
    public var language: AppLanguage = .zhCN
    public var mode: EditorMode = .basic

    // Catalog & metadata loaded once from Rust core
    public var controls: [ControlSpec] = []
    public var presets: [SmartPreset] = []
    public var providers: [ProviderPreset] = []
    public var licenseNotices: String = ""

    // Active project state
    public var inspect: ProjectInspect?
    public var stats: ImageStats?
    public var history: [RevisionRecord] = []
    public var draftRecipe: EditRecipe = .neutral
    public var renderedImage: CGImage?
    public var originalImage: CGImage?
    public var lastRenderMs: Double = 0

    // Canvas interaction state
    public var showSplitCompare: Bool = false
    public var splitPosition: CGFloat = 0.5
    public var peekingOriginal: Bool = false
    public var zoomScale: CGFloat = 1.0

    // Staged AI or Preset proposal (uncommitted until user clicks Apply)
    public var stagedProposal: StagedProposal?

    // BYOK AI state
    public var selectedProviderId: String = "mock"
    public var customModelId: String = ""
    public var customBaseUrl: String = ""
    public var aiSendPreview: Bool = false
    public var aiPrompt: String = ""
    public var isGeneratingAI: Bool = false

    // Sheets & banners
    public var showSettingsSheet: Bool = false
    public var showExportSheet: Bool = false
    public var showLicensesSheet: Bool = false
    public var statusMessage: String?
    public var errorMessage: String?

    private var session: RustSession?
    private var renderTask: Task<Void, Never>?
    private var requestCounter: Int = 0

    public var strings: AppStrings { AppStrings(language) }
    public var hasProject: Bool { inspect != nil && session != nil }

    public init() {
        loadStaticMetadata()
    }

    public func loadStaticMetadata() {
        do {
            let schema = try RustSession.loadSchema()
            self.controls = schema.controls
            self.presets = schema.presets
            self.providers = try RustSession.loadProviders()
            self.licenseNotices = try RustSession.loadLicenses().notices
        } catch {
            self.errorMessage = error.localizedDescription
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
        do {
            let baseDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("LumaSwayDemo-\(UUID().uuidString.prefix(8))", isDirectory: true)
            try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
            let photoURL = baseDir.appendingPathComponent("sunset-demo.png")
            let projectDir = baseDir.appendingPathComponent("sunset-demo.photoproj", isDirectory: true)
            try RustSession.createDemoPhoto(at: photoURL)
            let sess = try RustSession.create(inputURL: photoURL, projectDir: projectDir, portable: false)
            attachSession(sess)
            showToast(language == .zhCN ? "已载入内置日落示例图" : "Loaded built-in demo photo")
        } catch {
            errorMessage = error.localizedDescription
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
        do {
            let projectsRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                .appendingPathComponent("LumaSway/Projects", isDirectory: true)
            try FileManager.default.createDirectory(at: projectsRoot, withIntermediateDirectories: true)
            let stem = inputURL.deletingPathExtension().lastPathComponent
            let projDir = projectsRoot.appendingPathComponent("\(stem)-\(UUID().uuidString.prefix(6)).photoproj", isDirectory: true)
            let sess = try RustSession.create(inputURL: inputURL, projectDir: projDir, portable: false)
            attachSession(sess)
            showToast(language == .zhCN ? "已打开 \(inputURL.lastPathComponent)" : "Opened \(inputURL.lastPathComponent)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func openExistingProject(at projectDir: URL) {
        do {
            let sess = try RustSession.open(projectDir: projectDir)
            attachSession(sess)
            showToast(language == .zhCN ? "已恢复项目 \(projectDir.lastPathComponent)" : "Opened \(projectDir.lastPathComponent)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func attachSession(_ newSession: RustSession) {
        self.session = newSession
        self.stagedProposal = nil
        self.zoomScale = 1.0
        self.showSplitCompare = false
        self.peekingOriginal = false
        do {
            let env = try newSession.inspect(includeStats: true)
            self.inspect = env.project
            self.stats = env.stats
            self.history = env.history
            self.draftRecipe = env.project.recipe
            self.originalImage = try newSession.renderOriginal(maxEdge: 1440)
            renderDraftNow()
        } catch {
            self.errorMessage = error.localizedDescription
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
            renderDraftNow()
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    // MARK: - Live Preview Rendering

    public func renderDraftNow() {
        guard let session else { return }
        let recipe = self.draftRecipe
        let start = CFAbsoluteTimeGetCurrent()
        do {
            let img = try session.renderPreview(recipe: recipe, maxEdge: 1440)
            self.renderedImage = img
            self.lastRenderMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    public func scheduleLiveRender() {
        renderTask?.cancel()
        renderTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled else { return }
            self.renderDraftNow()
        }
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
            operations: [EditOperationPayload(op: "reset", id: id)]
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    public func resetAllControls() {
        guard let session, let project = inspect else { return }
        let ops = controls
            .filter { spec in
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
            operations: ops
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    public func commitCurve(_ points: [[Double]]) {
        guard let session, let project = inspect else { return }
        let jsonPts = JSONValue.array(points.map { pair in
            .array([.number(pair[0]), .number(pair[1])])
        })
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "curve"),
            summary: language == .zhCN ? "调整主色调曲线" : "Adjust tone curve",
            operations: [EditOperationPayload(op: "set", id: "curve.master", value: jsonPts)]
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    public func rotate(deltaClockwise: Int) {
        guard let session, let project = inspect else { return }
        let next = (Int(draftRecipe.geometryRotate90) + deltaClockwise + 360) % 360
        draftRecipe.geometryRotate90 = UInt16(next)
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "rotate"),
            summary: "Rotate \(next)°",
            operations: [EditOperationPayload(op: "set", id: "geometry.rotate90", value: .number(Double(next)))]
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    public func applyCropAspectRatio(_ ratio: Double?) {
        guard let session, let project = inspect else { return }
        let rect: CropRect
        if let ratio {
            let rotated = draftRecipe.geometryRotate90 == 90 || draftRecipe.geometryRotate90 == 270
            let w = Double(rotated ? project.height : project.width)
            let h = Double(rotated ? project.width : project.height)
            let currentRatio = w / max(h, 1.0)
            if currentRatio > ratio {
                let normW = ratio / currentRatio
                rect = CropRect(x: (1.0 - normW) / 2.0, y: 0.0, width: normW, height: 1.0)
            } else {
                let normH = currentRatio / ratio
                rect = CropRect(x: 0.0, y: (1.0 - normH) / 2.0, width: 1.0, height: normH)
            }
        } else {
            rect = .identity
        }
        let val = JSONValue.object([
            "x": .number(rect.x),
            "y": .number(rect.y),
            "width": .number(rect.width),
            "height": .number(rect.height)
        ])
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "crop"),
            summary: ratio == nil ? "Reset crop" : "Crop",
            operations: [EditOperationPayload(op: "set", id: "geometry.crop", value: val)]
        )
        commitPlan(plan, strength: 1.0, session: session)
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
            operations: [op]
        )
        commitPlan(plan, strength: 1.0, session: session)
    }

    // MARK: - Presets & Staged AI Proposals

    public func stagePreset(_ preset: SmartPreset) {
        guard let session, let project = inspect else { return }
        let plan = EditPlanPayload(
            schemaVersion: 1,
            assetId: project.assetId,
            baseRevision: project.currentRevision,
            requestId: nextRequestId(prefix: "preset-\(preset.id)"),
            summary: preset.name.text(for: language),
            operations: preset.operations
        )
        stagePlan(
            title: preset.name.text(for: language),
            summary: preset.description.text(for: language),
            providerLabel: language == .zhCN ? "内置风格预设" : "Built-in Preset",
            plan: plan,
            session: session
        )
    }

    public func runOneClickAutoEnhance() {
        let prompt = language == .zhCN
            ? "自动平衡曝光、压住过曝高光并提亮暗部，保持自然通透"
            : "Auto balance exposure, recover highlights, lift shadows naturally"
        aiPrompt = prompt
        requestAiProposal(forceOfflineMock: true)
    }

    public func requestAiProposal(forceOfflineMock: Bool = false) {
        guard let session else { return }
        let prompt = aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }

        let providerId = forceOfflineMock ? "mock" : selectedProviderId
        let apiKey = providerId == "mock" ? nil : KeychainVault.loadKey(forProvider: providerId)
        let model = customModelId.isEmpty ? nil : customModelId
        let baseUrl = customBaseUrl.isEmpty ? nil : customBaseUrl
        let sendPreview = providerId == "mock" ? false : aiSendPreview
        let reqId = nextRequestId(prefix: "ai")

        isGeneratingAI = true
        errorMessage = nil

        Task {
            do {
                let response = try await Task.detached(priority: .userInitiated) {
                    try session.proposeAiPlan(
                        profile: providerId,
                        model: model,
                        baseUrl: baseUrl,
                        apiKey: apiKey,
                        sendPreview: sendPreview,
                        prompt: prompt,
                        requestId: reqId
                    )
                }.value

                await MainActor.run {
                    self.isGeneratingAI = false
                    let providerName = self.providers.first(where: { $0.id == response.provider })?.displayName.text(for: self.language) ?? response.provider
                    self.stagePlan(
                        title: self.strings.aiStagedTitle,
                        summary: response.plan.summary ?? prompt,
                        providerLabel: "\(providerName) · \(response.model)",
                        plan: response.plan,
                        session: session
                    )
                }
            } catch {
                await MainActor.run {
                    self.isGeneratingAI = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func stagePlan(
        title: String,
        summary: String,
        providerLabel: String,
        plan: EditPlanPayload,
        session: RustSession
    ) {
        do {
            let preview = try session.previewPlan(plan, strength: 1.0)
            self.stagedProposal = StagedProposal(
                title: title,
                summary: summary,
                plan: plan,
                providerLabel: providerLabel,
                strength: 1.0,
                changes: preview.changes
            )
            self.draftRecipe = preview.recipe
            renderDraftNow()
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    public func updateStagedStrength(_ strength: Double) {
        guard let session, var proposal = stagedProposal else { return }
        proposal.strength = strength
        do {
            let preview = try session.previewPlan(proposal.plan, strength: strength)
            proposal.changes = preview.changes
            self.stagedProposal = proposal
            self.draftRecipe = preview.recipe
            scheduleLiveRender()
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    public func applyStagedProposal() {
        guard let session, let proposal = stagedProposal else { return }
        commitPlan(proposal.plan, strength: proposal.strength, session: session)
        self.stagedProposal = nil
        showToast(language == .zhCN ? "已应用修图配方" : "Applied edit recipe")
    }

    public func discardStagedProposal() {
        self.stagedProposal = nil
        if let project = inspect {
            self.draftRecipe = project.recipe
            renderDraftNow()
        }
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
        stagedProposal = nil
        do {
            _ = try session.undo()
            refreshInspection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func redo() {
        guard let session else { return }
        stagedProposal = nil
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
            do {
                let report = try session.export(
                    to: url,
                    format: format,
                    colorSpace: colorSpace,
                    quality: quality,
                    maxEdge: maxEdge
                )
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
