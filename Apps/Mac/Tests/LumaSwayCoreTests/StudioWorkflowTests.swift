import Foundation
@testable import LumaSwayCore
import Testing

#if SWIFT_PACKAGE && DEBUG
@Test func studioDemoCanResolveAllThreeBundledPhotosInDevelopment() throws {
    for name in ["rainy-street", "StreetOriginal", "StreetPlatinum"] {
        let url = try #require(StudioPhoto.url(name))
        #expect(FileManager.default.isReadableFile(atPath: url.path))
    }
}
#endif

@MainActor
private func awaitFrame(_ vm: EditorViewModel, matching predicate: () -> Bool) async throws {
    let clock = ContinuousClock()
    let limit = clock.now + .seconds(10)
    while !predicate() && clock.now < limit && vm.errorMessage == nil {
        try await Task.sleep(for: .milliseconds(15))
    }
    try #require(vm.errorMessage == nil)
    try #require(predicate())
}

#if LUMASWAY_LOCAL_ADVISOR_ONLY
@Test @MainActor func macStoreAdvisorRejectsProviderChangesAndPreviewsLocally() async throws {
    let vm = EditorViewModel()
    vm.chooseModelProvider("openrouter")
    vm.openConnectionChoices()
    try #require(vm.selectedProviderId == "mock" && !vm.aiSendPreview)
    #expect(vm.customBaseUrl.isEmpty && vm.customModelId.isEmpty)
    #expect(!vm.showSettingsSheet && !vm.showingConnectionChoices)
    #expect(vm.providers.map(\.id) == ["mock"])
    #expect(vm.providerAdvisories.isEmpty && vm.authStatuses.isEmpty)
    vm.loadBuiltInDemo()
    try await awaitFrame(vm) { !vm.isOpening && vm.canvas.renderedImage != nil }
    let project = try #require(vm.inspect)
    let demo = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(demo.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: demo) }

    vm.showAgentStudio = true
    vm.aiPrompt = "High contrast black and white"
    vm.requestAiProposal()
    try await awaitFrame(vm) { !vm.isGeneratingAI && vm.canvas.renderedRecipe == vm.draftRecipe }
    let turn = try #require(vm.activeTurn)
    #expect(!vm.showSettingsSheet && !vm.showingConnectionChoices)
    #expect(!turn.plan.operations.isEmpty && turn.usage == nil)
    #expect(turn.plan.assetId == project.assetId && turn.plan.baseRevision == project.currentRevision)
    let preview = vm.draftRecipe
    #expect(preview.colorSaturation == -100)
    #expect(preview != project.recipe && vm.inspect == project)
    vm.applyTurn(id: turn.id)
    #expect(vm.inspect?.recipe == preview)
    vm.undo()
    #expect(vm.draftRecipe == project.recipe)
    #expect(vm.errorMessage == nil)
}
#endif

@Test @MainActor func previewStatisticsAndProposalShareTheRenderedRecipe() async throws {
    let vm = EditorViewModel()
    let recent = vm.recentProjects.items
    vm.loadBuiltInDemo()
    try await awaitFrame(vm) { !vm.isOpening && vm.canvas.renderedImage != nil }
    let first = try #require(vm.inspect)
    let demo = URL(fileURLWithPath: first.projectPath).deletingLastPathComponent()
    defer {
        if demo.lastPathComponent.hasPrefix("LumaSwayDemo-") {
            try? FileManager.default.removeItem(at: demo)
        }
    }
    #expect(vm.recentProjects.items == recent)
    let originalStats = vm.stats
    let originalImage = try #require(vm.canvas.renderedImage)
    let initialPreview = vm.canvas.previewStats
    vm.commitScalarChange(id: "light.exposure", value: 0.45)
    try await awaitFrame(vm) { vm.canvas.renderedImage !== originalImage && vm.canvas.isHiRes }
    #expect(vm.inspect?.currentRevision == 1)
    #expect(vm.stats == originalStats)
    if vm.histogramExpanded {
        let currentStats = try #require(vm.canvas.previewStats)
        #expect(currentStats.lumaP50 > (initialPreview?.lumaP50 ?? 0))
        #expect(Int(currentStats.width) == vm.canvas.renderedImage?.width)
    }

    let preset = try #require(vm.presets.first { $0.id == "fuji-classic-chrome" })
    let thumbnail = try #require(await vm.presetThumbnail(for: preset))
    #expect(max(thumbnail.width, thumbnail.height) <= 256)
    let saved = vm.draftRecipe
    vm.stagePresetIntoAgent(preset)
    let proposal = try #require(vm.activeTurn)
    #expect(proposal.plan.baseRevision == 1)
    #expect(proposal.plan.assetId == first.assetId)
    #expect(!vm.showAgentStudio)
    #expect(!vm.canAdjust)
    #expect(vm.draftRecipe != saved)
    let preview = vm.draftRecipe
    vm.showAgentStudio = true
    vm.selectTool(.curves)
    #expect(vm.activeTurnId == proposal.id)
    #expect(vm.draftRecipe == preview)
    #expect(!vm.canAdjust)
    vm.requestExport()
    #expect(vm.showExportDecision && vm.showExportSheet && !vm.canSaveExport)
    vm.undo()
    vm.commitScalarChange(id: "light.contrast", value: 40)
    #expect(vm.inspect?.currentRevision == 1)
    vm.resolveExport(apply: false)
    #expect(vm.showExportSheet && vm.canSaveExport && vm.exportsSavedWhilePreviewing)
    #expect(!vm.showExportDecision)
    #expect(vm.activeTurn == proposal)
    #expect(vm.draftRecipe == preview)
    #expect(vm.inspect?.recipe == saved)
    #expect(vm.inspect?.currentRevision == 1)
    vm.reconsiderExport()
    #expect(vm.showExportDecision && !vm.canSaveExport)
    vm.resolveExport(apply: false)
    vm.showExportSheet = false
    #expect(!vm.exportsSavedWhilePreviewing && !vm.canSaveExport)
    #expect(vm.activeTurn == proposal && vm.draftRecipe == preview)

    vm.requestExport()
    #expect(vm.showExportDecision)
    vm.resolveExport(apply: false)
    vm.updateTurnStrength(turnId: proposal.id, strength: 0.65)
    #expect(vm.showExportDecision && !vm.canSaveExport)
    let staged = vm.draftRecipe
    vm.resolveExport(apply: true)
    #expect(vm.showExportSheet && vm.canSaveExport && !vm.exportsSavedWhilePreviewing)
    #expect(vm.activeTurnId == nil)
    #expect(vm.inspect?.recipe == staged)
    #expect(vm.inspect?.currentRevision == 2)
    vm.showExportSheet = false
    vm.undo()
    #expect(vm.draftRecipe == saved)
    vm.redo()
    #expect(vm.draftRecipe == staged)
    vm.showBatchImport = true
    vm.requestExport()
    vm.undo()
    #expect(vm.inspect?.currentRevision == 4)
    #expect(!vm.showExportSheet)
    #expect(vm.errorMessage == nil)
}

@Test @MainActor func agentAndEditingToolsShareOneInspector() {
    let vm = EditorViewModel()
    vm.aiPrompt = "A draft"
    for tab in InspectorTab.allCases.reversed() {
        vm.selectTool(tab)
        #expect(vm.inspectorVisible)
        #expect(!vm.showAgentStudio)
        #expect(vm.inspectorTab == tab)
        #expect(vm.analysisVisible == (tab == .analysis))

        vm.showAgentStudio.toggle()
        #expect(vm.showAgentStudio)
        #expect(vm.inspectorVisible)
        #expect(!vm.analysisVisible)
        vm.showAgentStudio.toggle()
        #expect(vm.inspectorTab == tab)
        #expect(vm.analysisVisible == (tab == .analysis))

        vm.toggleInspector()
        #expect(!vm.inspectorVisible)
        vm.showAgentStudio.toggle()
        #expect(vm.inspectorVisible && vm.showAgentStudio)
        vm.toggleInspector()
        #expect(!vm.inspectorVisible && !vm.showAgentStudio)
        vm.toggleInspector()
        #expect(vm.inspectorVisible && vm.showAgentStudio)
    }
    #expect(vm.aiPrompt == "A draft")
}

@Test @MainActor func convertedPresetsAreReusableAndPreviewedBeforeCommit() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    try await awaitFrame(vm) { !vm.isOpening && vm.canvas.renderedImage != nil }
    let project = try #require(vm.inspect)
    let demo = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(demo.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: demo) }
    let directory = demo.appending(path: "converted")
    vm.localPresets = LocalPresetLibrary(directory: directory)
    let file = demo.appending(path: "test.xmp")
    let xmp = """
        <rdf:Description xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
        xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
        crs:Exposure2012="+0.7" crs:Temperature="4700" crs:CameraProfile="private text" crs:RawFileName="private filename" />
        """
    try Data(xmp.utf8).write(to: file)
    await vm.importLook(.preset, at: file)
    let preset = try #require(vm.galleryPresets.first { $0.category == "imported" })
    #expect(preset.description.zhCn.contains("CameraProfile"))
    #expect(vm.draftRecipe.lightExposure == 0.7)
    #expect(vm.inspect?.currentRevision == 0)
    vm.discardTurn(id: try #require(vm.activeTurnId))
    #expect(vm.draftRecipe == project.recipe)
    try FileManager.default.removeItem(at: file)
    vm.localPresets = LocalPresetLibrary(directory: directory)
    #expect(vm.galleryPresets.contains(preset))
    let raw = try #require(vm.localPresets.items.first?.adjustments.alternate)
    #expect(raw.raw && raw.operations.contains { $0.controlId == "wb.kelvin" && $0.value == .number(4700) })
    #expect(!preset.operations.contains { $0.controlId == "wb.kelvin" })
    let json = try String(contentsOf: directory.appending(path: preset.id + ".json"), encoding: .utf8)
    #expect(!json.contains("private"))
    vm.stagePresetIntoAgent(preset)
    let id = try #require(vm.activeTurnId)
    vm.updateTurnStrength(turnId: id, strength: 0.5)
    vm.applyTurn(id: id)
    #expect(vm.inspect?.recipe.lightExposure == 0.35)
    vm.removeImportedPreset(preset)
    #expect(LocalPresetLibrary(directory: directory).items.isEmpty)
    #expect(vm.inspect?.currentRevision == 1)
    vm.undo()
    #expect(vm.draftRecipe == project.recipe)
    #expect(vm.errorMessage == nil)
}

@Test @MainActor func referenceMatchPreviewsBeforeApplyAndUndo() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    try await awaitFrame(vm) { !vm.isOpening && vm.canvas.renderedImage != nil }
    let project = try #require(vm.inspect)
    let demo = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(demo.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: demo) }
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { root.deleteLastPathComponent() }
    // The bundled demo now opens the color photograph in both SwiftPM and the app.
    // Use its monochrome print as a genuinely different reference.
    let reference = root.appending(path: "Apps/Apple/Resources/StreetPlatinum.jpg")
    vm.localPresets = LocalPresetLibrary(directory: demo.appending(path: "presets"))
    try await vm.learnPreset(.match(reference: reference, mode: .full, protectSkin: true))
    let turn = try #require(vm.activeTurn)
    #expect(vm.referencePhotoURL == reference)
    #expect(turn.id.hasPrefix("match-"))
    #expect(vm.showAgentStudio && !vm.canAdjust)
    #expect(vm.inspect?.currentRevision == 0)
    let full = vm.draftRecipe
    vm.updateTurnStrength(turnId: turn.id, strength: 0.5)
    let half = vm.draftRecipe
    #expect(half != full && half != project.recipe)
    try vm.savePreset(turnID: turn.id, name: "Street")
    #expect(vm.localPresets.items.first?.adjustments.format == "match")
    vm.applyTurn(id: turn.id)
    #expect(vm.inspect?.currentRevision == 1 && vm.inspect?.recipe == half)
    vm.undo()
    #expect(vm.draftRecipe == project.recipe)
}

@Test @MainActor func tutorialPreviewSaveApplyRefineAndUndoUseIdenticalValues() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    try await awaitFrame(vm) { !vm.isOpening && vm.canvas.renderedImage != nil }
    let project = try #require(vm.inspect)
    let demo = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(demo.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: demo) }
    let directory = demo.appending(path: "my-presets")
    vm.localPresets = LocalPresetLibrary(directory: directory)
    try await vm.learnPreset(.tutorial("曝光 +0.35，高光 -30，提亮阴影，整体偏暖，橙色饱和度 -10，清晰度 +8，private tutorial text"))
    let turn = try #require(vm.activeTurn)
    #expect(vm.showAgentStudio && !vm.canAdjust)
    #expect(turn.plan.operations.count == 6)
    vm.toggleOperation(turnId: turn.id, controlId: "light.highlights")
    vm.updateTurnStrength(turnId: turn.id, strength: 0.5)
    let half = vm.draftRecipe
    #expect(half.lightExposure == 0.175)
    #expect(half.lightHighlights == 0)
    #expect(half.hsl.orange.sat == -5)
    #expect(vm.inspect?.currentRevision == 0)
    #if !LUMASWAY_LOCAL_ADVISOR_ONLY
    vm.aiSendPreview = true
    #endif
    vm.prepareAIRefinement(try #require(vm.activeTurn))
    #expect(!vm.isGeneratingAI && !vm.aiSendPreview)
    #if LUMASWAY_LOCAL_ADVISOR_ONLY
    #expect(vm.aiPrompt.isEmpty && !vm.showingConnectionChoices)
    #else
    #expect(vm.aiPrompt.contains("0.175") && !vm.aiPrompt.contains("private tutorial"))
    #endif
    try vm.savePreset(turnID: turn.id, name: "Warm Portrait")
    #expect(vm.activeTurnId == turn.id)
    vm.applyTurn(id: turn.id)
    #expect(vm.canAdjust && vm.inspectorTab == .pro && vm.manualControlID == "light.exposure")
    #expect(vm.inspect?.recipe == half)
    vm.openManualControl("hsl.orange.sat")
    #expect(vm.inspectorTab == .color)
    vm.commitScalarChange(id: "hsl.orange.sat", value: -7)
    #expect(vm.draftRecipe.hsl.orange.sat == -7)
    #expect(vm.draftRecipe.lightExposure == half.lightExposure)
    try vm.savePreset(turnID: turn.id, name: "As applied")
    vm.undo()
    #expect(vm.draftRecipe == half)
    vm.undo()
    #expect(vm.draftRecipe == project.recipe)
    vm.localPresets = LocalPresetLibrary(directory: directory)
    #expect(vm.localPresets.items.count == 2)
    for preset in vm.galleryPresets where preset.category == "imported" {
        vm.stagePresetIntoAgent(preset)
        #expect(vm.draftRecipe == half)
        vm.discardTurn(id: try #require(vm.activeTurnId))
    }
}

@Test @MainActor func compositionPreviewCanBeDiscardedWithoutRevision() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    try await awaitFrame(vm) { !vm.isOpening && vm.canvas.renderedImage != nil }
    let first = try #require(vm.inspect)
    let demo = URL(fileURLWithPath: first.projectPath).deletingLastPathComponent()
    defer { if demo.lastPathComponent.hasPrefix("LumaSwayDemo-") { try? FileManager.default.removeItem(at: demo) } }
    vm.selectTool(.analysis)
    vm.refreshAnalysis(includeScopes: false)
    try await awaitFrame(vm) { vm.analysisEnvelope != nil && !vm.isAnalyzing }
    vm.previewComposition(intent: "minimal")
    let turn = try #require(vm.activeTurn)
    #expect(vm.inspect == first && vm.draftRecipe != first.recipe)
    vm.discardTurn(id: turn.id)
    #expect(vm.inspect == first && vm.draftRecipe == first.recipe)
}

#if !LUMASWAY_LOCAL_ADVISOR_ONLY
// Optional integration run against scripts/test_ios_provider_stub.py and the bundled CLI.
@Test(.enabled(if: ProcessInfo.processInfo.environment["LUMASWAY_REFERENCE_STUB"] != nil))
@MainActor func visionReferencesMatchCLIWithoutApplying() async throws {
    let endpoint = try #require(ProcessInfo.processInfo.environment["LUMASWAY_REFERENCE_STUB"])
    try #require(URL(string: endpoint)?.host == "127.0.0.1")
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    try await awaitFrame(vm) { !vm.isOpening && vm.canvas.renderedImage != nil }
    let project = try #require(vm.inspect)
    let folder = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(folder.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: folder) }
    let before = folder.appending(path: "before.png")
    let after = folder.appending(path: "finished.png")
    let cli = root.appending(path: "target/release/lumasway")
    func run(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = cli
        process.arguments = arguments + ["--project", project.projectPath, "--json"]
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }
    let recipe = folder.appending(path: "plus.json")
    try run(["preview", "--out", before.path, "--max-edge", "400"])
    try run(["ai", "plan", "--profile", "mock", "--prompt", "only increase exposure by 0.6 EV", "--out", recipe.path])
    try run(["preview", "--plan", recipe.path, "--out", after.path, "--max-edge", "400"])
    vm.selectedProviderId = "mock"
    vm.requestReferenceProposal(after: after, before: nil, prompt: "QA reference 2")
    #expect(!vm.isGeneratingAI)
    // Route the test UI to this process's ephemeral loopback port.
    let local = try #require(vm.providers.first { $0.id == "ollama" })
    var testPreset = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(local)) as? [String: Any])
    testPreset["baseUrl"] = ""
    vm.providers = [try JSONDecoder().decode(ProviderPreset.self, from: JSONSerialization.data(withJSONObject: testPreset))]
    vm.selectedProviderId = local.id
    vm.customModelId = "ios-qa"
    vm.customBaseUrl = endpoint
    vm.imageInputModels = [.init(declaredImageInput: true, id: "ios-qa", supportsVision: true)]
    vm.verifiedConnection = vm.currentConnection
    try #require(vm.canAdjust)
    try #require(vm.canSendPhoto)
    for count in [2, 3] {
        let prompt = "QA reference \(count)"
        let out = folder.appending(path: "proposal-\(count).json")
        try run(["ai", "plan", "--profile", "ollama", "--model", "ios-qa", "--base-url", endpoint,
                 "--prompt", prompt, "--input-mode", "preview", "--allow-media-to", "ollama",
                 "--out", out.path, "--reference", after.path] + (count == 3 ? ["--reference-before", before.path] : []))
        let plan = try JSONDecoder().decode(EditPlanPayload.self, from: Data(contentsOf: out))
        vm.requestReferenceProposal(after: after, before: count == 3 ? before : nil, prompt: prompt)
        try #require(vm.isGeneratingAI)
        try await awaitFrame(vm) { !vm.isGeneratingAI && vm.activeTurn != nil && vm.canvas.renderedRecipe == vm.draftRecipe }
        let turn = try #require(vm.activeTurn)
        #expect(turn.plan.operations == plan.operations)
        #expect(turn.plan.baseRevision == plan.baseRevision && turn.plan.assetId == plan.assetId)
        #expect(turn.citations.isEmpty && vm.draftRecipe.lightExposure == 0.25)
        #expect(turn.directions.first?.direction == .increase && turn.directions.first?.previewed == true)
        #expect(vm.inspect == project && !vm.aiSendPreview)
        vm.discardTurn(id: turn.id)
    }
    vm.requestReferenceProposal(after: after, before: nil, prompt: "生成一张猫的照片")
    #expect(vm.errorMessage == vm.strings.photoEditsOnly)
    #expect(!vm.isGeneratingAI && vm.activeTurn == nil && vm.inspect == project)
    vm.requestReferenceProposal(after: after, before: nil, prompt: "QA reference 2 advice only")
    try await awaitFrame(vm) { !vm.isGeneratingAI }
    let advice = try #require(vm.agentTurns.last)
    #expect(advice.status == .advice && advice.plan.operations.isEmpty)
    #expect(advice.directions.first?.title("高光", language: .zhCN) == "↓ 调低高光")
    #expect(advice.directions.first?.previewed == false)
    #expect(vm.canAdjust && vm.activeTurn == nil && vm.inspect == project)
}
#endif

@Test @MainActor func frozenLookIsTransientAndTracksProjection() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    try await awaitFrame(vm) { !vm.isOpening && vm.canPinPreview }
    let project = try #require(vm.inspect)
    let demo = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(demo.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: demo) }

    vm.proofSettings.enabled = true
    vm.toggleComparisonPin()
    #expect(vm.comparisonPin == nil && !vm.showSplitCompare)
    vm.proofSettings.enabled = false
    let oat = try #require(vm.presets.first { $0.id == "ins-oat" })
    let umbrella = try #require(vm.presets.first { $0.id == "leiter-umbrella" })
    vm.stagePresetIntoAgent(oat)
    try await awaitFrame(vm) { vm.canPinPreview && vm.renderedLookCode == "A01" }
    vm.toggleComparisonPin()
    let frozen = try #require(vm.comparisonPin)
    #expect(vm.showSplitCompare && vm.splitPosition == 0.5 && frozen.code == "A01")
    #expect(frozen.image === vm.canvas.renderedImage)

    vm.stagePresetIntoAgent(umbrella)
    try await awaitFrame(vm) { vm.canPinPreview && vm.renderedLookCode == "B01" }
    #expect(vm.comparisonPin?.image === frozen.image && vm.canvas.renderedImage !== frozen.image)
    let turn = try #require(vm.activeTurn)
    vm.discardTurn(id: turn.id)
    try await awaitFrame(vm) { vm.canPinPreview }
    #expect(vm.inspect == project)
    #expect(vm.comparisonPin?.image === frozen.image)
    vm.rotate(deltaClockwise: 90)
    try await awaitFrame(vm) { vm.canvas.isHiRes && vm.draftRecipe == vm.canvas.renderedRecipe && vm.comparisonPin == nil }
    #expect(!vm.showSplitCompare)
    vm.toggleComparisonPin()
    #expect(vm.comparisonPin != nil)
    vm.showLibrary()
    #expect(vm.comparisonPin == nil && !vm.showSplitCompare)
}

@Test @MainActor func cancellingGalleryRequestsKeepsThePinnedLookAndLastStrength() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    try await awaitFrame(vm) { !vm.isOpening && vm.canPinPreview }
    let project = try #require(vm.inspect)
    let demo = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(demo.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: demo) }

    vm.stagePresetIntoAgent(try #require(vm.presets.first { $0.id == "ins-oat" }))
    try await awaitFrame(vm) { vm.canPinPreview && vm.renderedLookCode == "A01" }
    vm.toggleComparisonPin()
    let fixed = try #require(vm.comparisonPin)
    let printLook = try #require(vm.presets.first { $0.id == "platinum-print" })
    vm.stagePresetIntoAgent(printLook)
    let id = try #require(vm.activeTurnId)
    try await awaitFrame(vm) { vm.canPinPreview && vm.renderedLookCode == "L03" }

    let pending = vm.presets.prefix(8).map { preset in
        Task(priority: .utility) { await vm.presetThumbnail(for: preset) }
    }
    await Task.yield()
    pending.forEach { $0.cancel() }
    for strength in [0.18, 0.43, 0.87, 0.55, 0.37] {
        vm.updateTurnStrength(turnId: id, strength: strength)
    }
    for request in pending { _ = await request.value }
    try await awaitFrame(vm) { vm.canPinPreview && vm.renderedLook?.strength == 0.37 }
    #expect(vm.comparisonPin?.image === fixed.image)
    #expect(vm.renderedLookCode == "L03")
    let fresh = await vm.presetThumbnail(for: printLook)
    #expect(fresh != nil && vm.inspect == project)
}

@Test @MainActor func restoringPinnedLookRestoresStrengthAndEditsOnlyOnOriginalRevision() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    try await awaitFrame(vm) { !vm.isOpening && vm.canPinPreview }
    let project = try #require(vm.inspect)
    let demo = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(demo.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: demo) }

    let oat = try #require(vm.presets.first { $0.id == "ins-oat" })
    let umbrella = try #require(vm.presets.first { $0.id == "leiter-umbrella" })
    vm.stageComparedPreset(oat, strength: 0.37)
    let id = try #require(vm.activeTurnId)
    let control = try #require(vm.activeTurn?.plan.operations.first?.controlId)
    vm.toggleOperation(turnId: id, controlId: control)
    try await awaitFrame(vm) { vm.canPinPreview && vm.renderedLookCode == "A01" }
    let recipe = vm.draftRecipe
    vm.toggleComparisonPin()
    #expect(vm.comparisonPin?.look?.badge == "A01  37%")
    vm.updateTurnStrength(turnId: id, strength: 0.85)
    vm.toggleOperation(turnId: id, controlId: control)
    try await awaitFrame(vm) { vm.canPinPreview && vm.renderedLook?.amount == "85%" }
    #expect(vm.canRestorePinnedLook && vm.draftRecipe != recipe)
    vm.restorePinnedLook()
    try await awaitFrame(vm) { vm.canPinPreview && vm.draftRecipe == recipe }
    #expect(vm.activeTurn?.strength == 0.37 && vm.activeTurn?.enabledOperationIds.contains(control) == false)
    #expect(vm.comparisonPin == nil && !vm.showSplitCompare)
    vm.toggleComparisonPin()
    vm.stagePresetIntoAgent(umbrella)
    try await awaitFrame(vm) { vm.canPinPreview && vm.renderedLookCode == "B01" }
    vm.restorePinnedLook()
    try await awaitFrame(vm) { vm.canPinPreview && vm.draftRecipe == recipe }
    #expect(vm.inspect == project && vm.activeTurnId == id)
    #expect(vm.agentTurns.filter { $0.status == .staged }.count == 1)
    #expect(vm.agentTurns.filter { $0.id == id }.count == 1)
    vm.toggleComparisonPin()
    vm.applyTurn(id: id)
    if let input = vm.checks.pending { vm.applyReviewedTurn(id: id, approved: input) }
    #expect(vm.inspect?.currentRevision != project.currentRevision)
    #expect(!vm.canRestorePinnedLook)
    vm.restorePinnedLook()
    #expect(vm.activeTurn == nil)
}

@Test @MainActor func exportChoiceWaitsForMeasuredApprovalWithoutLosingTheDraft() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    try await awaitFrame(vm) { vm.isEditing && vm.canvas.renderedImage != nil }
    let project = try #require(vm.inspect)
    let folder = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(folder.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: folder) }
    let plan = EditPlanPayload(schemaVersion: 1, assetId: project.assetId, baseRevision: project.currentRevision,
                               requestId: "export-review", summary: nil, intentUnderstanding: nil,
                               operations: [.init(op: "set", id: "light.exposure", value: .number(3))])
    vm.stageWindowPlan(plan, strength: 1)
    let turn = try #require(vm.activeTurn)
    let draft = vm.draftRecipe
    vm.requestExport()
    vm.resolveExport(apply: true)
    let first = try #require(vm.checks.pending)
    #expect(vm.showExportDecision && !vm.canSaveExport && !vm.canApplyForExport)
    #expect(vm.inspect?.recipe == project.recipe && vm.activeTurn == turn)
    vm.checks.pending = nil
    vm.resolveExport(apply: false)
    #expect(vm.canSaveExport && vm.draftRecipe == draft)
    vm.reconsiderExport()
    vm.resolveExport(apply: true)
    let second = try #require(vm.checks.pending)
    #expect(first == second)
    vm.checks.pending = nil
    vm.applyReviewedTurn(id: turn.id, approved: second)
    #expect(vm.canSaveExport && !vm.showExportDecision)
    #expect(!vm.canAdjust && !vm.canRequestExport)
    vm.undo()
    #expect(vm.activeTurn == nil && vm.inspect?.recipe == draft)
    #expect(vm.inspect?.currentRevision == project.currentRevision + 1)
}

@Test @MainActor func exportPublishesOnlyTheReviewedRevisionAndKeepsPreviousFileOnConflict() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    try await awaitFrame(vm) { vm.isEditing && vm.canvas.renderedImage != nil }
    let saved = try #require(vm.inspect)
    let folder = URL(fileURLWithPath: saved.projectPath).deletingLastPathComponent()
    try #require(folder.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: folder) }
    let session = try #require(vm.lookToolsSession)
    let other = try RustSession.open(projectDir: URL(fileURLWithPath: saved.projectPath))
    let output = folder.appendingPathComponent("delivery.jpg")
    let reference = folder.appendingPathComponent("reference.jpg")
    func render(_ session: RustSession, _ url: URL) throws -> ExportReport {
        try session.export(to: url, format: "jpeg", colorSpace: "srgb", quality: 92, maxEdge: 640)
    }
    _ = try render(other, reference)
    let preset = try #require(vm.presets.first { $0.id == "fuji-classic-chrome" })
    vm.stagePresetIntoAgent(preset)
    let draft = vm.draftRecipe
    vm.requestExport()
    vm.resolveExport(apply: false)
    try #require(vm.canSaveExport && draft != saved.recipe)
    #expect(!vm.canRequestExport)
    let reserved = URL(fileURLWithPath: saved.projectPath).appendingPathComponent("forbidden.jpg")
    vm.saveReviewedExport(to: reserved, format: "jpeg", colorSpace: "srgb", quality: 92, maxEdge: 640)
    #expect(vm.exportError != nil && !vm.isExporting && !FileManager.default.fileExists(atPath: reserved.path))
    vm.saveReviewedExport(to: output, format: "jpeg", colorSpace: "srgb", quality: 92, maxEdge: 640)
    try #require(vm.isExporting && !vm.canSaveExport && !vm.canRequestExport)
    try await awaitFrame(vm) { !vm.isExporting }
    #expect(vm.exportError == nil && !vm.showExportSheet)
    #expect(vm.exportedFile == output && vm.canRequestExport)
    #expect(vm.statusMessage?.contains("512 × 640") == true)
    let referenceData = try Data(contentsOf: reference)
    let size = ByteCountFormatter.string(fromByteCount: Int64(referenceData.count), countStyle: .file)
    #expect(vm.statusMessage?.contains(size) == true)
    vm.statusMessage = nil
    #expect(vm.exportedFile == nil)
    #expect(try Data(contentsOf: output) == referenceData)
    #expect(vm.activeTurn != nil && vm.draftRecipe == draft)

    let plan = EditPlanPayload(schemaVersion: 1, assetId: saved.assetId, baseRevision: saved.currentRevision,
                               requestId: "other-session", summary: nil, intentUnderstanding: nil,
                               operations: [.init(op: "set", id: "light.exposure", value: .number(0.3))])
    let previous = Data("previous delivery".utf8)
    try previous.write(to: output)
    do {
        _ = try StoreExport.write(to: output) { temp in
            try StoreExport.renderReviewed(saved, session: session) {
                let report = try render(session, temp)
                _ = try other.applyPlan(plan)
                return report
            }
        }
        Issue.record("A changed revision must not replace the previous delivery")
    } catch StoreExport.Conflict.changedRevision {}
    #expect(try Data(contentsOf: output) == previous)
    do {
        _ = try StoreExport.renderReviewed(saved, session: session) { Issue.record("Stale export should not run") }
        Issue.record("Stale revision was accepted")
    } catch StoreExport.Conflict.changedRevision {}
    vm.requestExport()
    vm.resolveExport(apply: false)
    vm.saveReviewedExport(to: output, format: "jpeg", colorSpace: "srgb", quality: 92, maxEdge: 640)
    try await awaitFrame(vm) { !vm.isExporting }
    #expect(vm.showExportSheet && vm.exportError != nil && vm.exportedFile == nil)
    #expect(try Data(contentsOf: output) == previous)
    #expect(vm.activeTurn != nil && vm.draftRecipe == draft)
}

@Test func exportLoupeLinksEqualGeometryAndConstrainsEachSeparateFraming() {
    let fit = ExportLoupe.Fit(image: CGSize(width: 1120, height: 1400), bounds: CGSize(width: 262, height: 204))
    var loupe = ExportLoupe()
    let tap = fit.center(on: CGPoint(x: 142, y: 66), proposed: true)
    #expect(loupe.panned(tap, linked: true).offset(proposed: true) == .zero)
    loupe.toggle()
    loupe = loupe.panned(tap, linked: true)
    #expect(loupe.offset(proposed: false) == CGSize(width: -33, height: 108))
    #expect(loupe.offset(proposed: true) == loupe.offset(proposed: false))
    loupe = loupe.panned(.init(proposed: false, fit: fit, by: CGSize(width: 1200, height: 360)), linked: true)
    #expect(loupe.offset(proposed: true) == fit.limit)
    loupe.toggle()
    #expect(loupe.offset(proposed: true) == .zero && loupe.offset(proposed: false) == .zero)
    loupe.toggle()
    let wide = ExportLoupe.Fit(image: CGSize(width: 3060, height: 320), bounds: fit.bounds)
    loupe = loupe.panned(wide.center(on: CGPoint(x: 30, y: 90), proposed: false), linked: false)
    let widePan = loupe.offset(proposed: false)
    #expect(abs(widePan.width - 262) < 0.001 && widePan.height == 0)
    #expect(loupe.offset(proposed: true) == .zero)
    loupe = loupe.panned(tap, linked: false)
    #expect(loupe.offset(proposed: false) == widePan)
    #expect(loupe.offset(proposed: true) == CGSize(width: -33, height: 108))
}
