import Foundation
@testable import LumaSwayCore
import Testing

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
    #expect(vm.showExportDecision && !vm.showExportSheet)
    vm.showExportDecision = false
    vm.undo()
    vm.commitScalarChange(id: "light.contrast", value: 40)
    #expect(vm.inspect?.currentRevision == 1)
    vm.resolveExport(apply: false)
    #expect(vm.showExportSheet)
    #expect(vm.draftRecipe == saved)
    #expect(vm.inspect?.currentRevision == 1)
    vm.showExportSheet = false

    vm.stagePresetIntoAgent(preset)
    let id = try #require(vm.activeTurnId)
    vm.updateTurnStrength(turnId: id, strength: 0.65)
    let staged = vm.draftRecipe
    vm.resolveExport(apply: true)
    #expect(vm.showExportSheet)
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
    let reference = root.appending(path: "docs/planning/ios-prototype/rainy-street.jpg")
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
