import Foundation
import SwiftUI
import Testing
@testable import LumaSwayCore

@Test @MainActor func manualAdjustmentRoutesEveryRecipeControlToItsLiveBinding() throws {
    let schema = try RustSession.loadSchema()
    let editor = EditorViewModel()
    let draft = Bindable(editor).draftRecipe
    let scalarIDs = Set(schema.controls.filter { $0.kind == "number" }.map(\.id))
    #expect(scalarIDs == Set(ManualAdjustment.paths.keys).union(["wb.kelvin", "wb.tint"]))
    for spec in schema.controls where spec.id != "metadata.exif" {
        #expect(ManualAdjustment.target(for: spec.id) != nil, "Unreachable control \(spec.id)")
        #expect(!ManualAdjustment.isModified(spec.id, in: .neutral), "Unexpected baseline for \(spec.id)")
        if spec.kind == "number" {
            let value = try #require(ManualAdjustment.binding(for: spec.id, recipe: draft))
            #expect(.number(value.wrappedValue) == spec.defaultValue)
            let maximum = try #require(spec.max)
            value.wrappedValue = try value.wrappedValue == maximum ? #require(spec.min) : maximum
            #expect(ManualAdjustment.isModified(spec.id, in: editor.draftRecipe))
            #expect(schema.controls.filter { ManualAdjustment.isModified($0.id, in: editor.draftRecipe) }.map(\.id) == [spec.id])
            editor.draftRecipe = .neutral
            #expect(.number(value.wrappedValue) == spec.defaultValue)
        }
    }
    for op in schema.presets.flatMap(\.operations) {
        #expect(ManualAdjustment.target(for: op.controlId) != nil, "No manual tool for \(op.controlId)")
    }
    editor.draftRecipe.wbKelvin = 5500
    editor.draftRecipe.wbTint = 0
    #expect(ManualAdjustment.isModified("wb.kelvin", in: editor.draftRecipe))
    #expect(ManualAdjustment.isModified("wb.tint", in: editor.draftRecipe))
    let strength = try #require(ManualAdjustment.binding(for: "look.lut", recipe: draft))
    editor.draftRecipe.lookLut = LutRef(sha256: "a", strength: 0.385)
    #expect(strength.wrappedValue == 0.385)
    editor.draftRecipe.lookLut = LutRef(sha256: "b", strength: 0.9)
    #expect(strength.wrappedValue == 0.9)
    strength.wrappedValue = 0.65
    #expect(editor.draftRecipe.lookLut == LutRef(sha256: "b", strength: 0.65))
}

@Test func manualAdjustmentDisplaysIntermediateProposalValuesWithoutRoundingToTicks() {
    let exposure = PrecisionScale(range: -5...5, step: 0.05, format: "%+.2f", unit: "EV")
    #expect(exposure.display(0.1625) == "+0.1625 EV")
    #expect(exposure.display(0.3500000000000001) == "+0.35 EV")
    let amount = PrecisionScale(range: -100...100, step: 1, format: "%+.0f", unit: "percent")
    #expect(amount.display(-11.25) == "-11.25%")
    #expect(amount.display(0.1) == "+0.1%")
}

@Test @MainActor func manualAdjustmentPreservesAppliedPresetAndOfflineAgentAcrossEdits() async throws {
    let vm = EditorViewModel()
    let draft = Bindable(vm).draftRecipe
    let exposure = try #require(ManualAdjustment.binding(for: "light.exposure", recipe: draft))
    let blueHue = try #require(ManualAdjustment.binding(for: "hsl.blue.hue", recipe: draft))
    let shadowHue = try #require(ManualAdjustment.binding(for: "grading.shadows.hue", recipe: draft))
    let amount = try #require(ManualAdjustment.binding(for: "grading.shadows.sat", recipe: draft))
    let detail = try #require(ManualAdjustment.binding(for: "detail.sharpness", recipe: draft))
    vm.loadBuiltInDemo()
    let clock = ContinuousClock()
    let timeout = clock.now + .seconds(20)
    while vm.isOpening && clock.now < timeout { try await Task.sleep(for: .milliseconds(15)) }
    let project = try #require(vm.inspect)
    let root = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(root.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: root) }
    let preset = try #require(vm.presets.first(where: { $0.id == "cinestill-800t" }))
    vm.selectTool(.presets)
    vm.stagePresetIntoAgent(preset)
    let turn = try #require(vm.activeTurnId)
    vm.updateTurnStrength(turnId: turn, strength: 0.65)
    let preview = vm.draftRecipe
    vm.applyTurn(id: turn)
    #expect(vm.canAdjust && vm.inspect?.recipe == preview)
    #expect(vm.inspectorTab == .pro && vm.manualControlID == "light.exposure")
    #expect(exposure.wrappedValue == preview.lightExposure)
    #expect(blueHue.wrappedValue == preview.hsl.blue.hue)
    #expect(shadowHue.wrappedValue == preview.grading.shadows.hue)
    #expect(amount.wrappedValue == preview.grading.shadows.sat)
    #expect(preview.curveBlue != project.recipe.curveBlue)

    var expected = preview
    vm.selectTool(.pro)
    exposure.wrappedValue = 0.45
    vm.commitScalarChange(id: "light.exposure", value: exposure.wrappedValue)
    expected.lightExposure = 0.45
    vm.selectTool(.color)
    blueHue.wrappedValue = -12
    vm.commitScalarChange(id: "hsl.blue.hue", value: blueHue.wrappedValue)
    expected.hsl.blue.hue = -12
    vm.commitColorGradingWheel(zone: .shadows, hue: 208, sat: 11)
    expected.grading.shadows.hue = 208
    expected.grading.shadows.sat = 11
    #expect(shadowHue.wrappedValue == 208 && amount.wrappedValue == 11)
    #expect(vm.draftRecipe == expected)
    vm.selectTool(.curves)
    expected.curveBlue = [[0, 0], [0.3, 0.4], [1, 1]]
    vm.commitCurve(channel: .blue, points: expected.curveBlue)
    #expect(vm.draftRecipe == expected)
    vm.undo()
    #expect(vm.draftRecipe.curveBlue == preview.curveBlue)
    vm.redo()
    #expect(vm.draftRecipe == expected)

    vm.showAgentStudio = true
    vm.aiPrompt = "Lift shadows slightly and brighten this photo"
    vm.requestAiProposal(forceOfflineMock: true)
    let deadline = clock.now + .seconds(20)
    while vm.isGeneratingAI && clock.now < deadline { try await Task.sleep(for: .milliseconds(15)) }
    let agent = try #require(vm.activeTurn)
    let first = try #require(agent.plan.operations.first { ManualAdjustment.target(for: $0.controlId) != nil })
    vm.applyTurn(id: agent.id)
    #expect(!vm.showAgentStudio && vm.manualControlID == first.controlId)
    #expect(vm.inspectorTab == ManualAdjustment.target(for: first.controlId))
    var adjusted = try #require(vm.inspect?.recipe)
    #expect(vm.canAdjust)
    vm.selectTool(.pro)
    #expect(detail.wrappedValue == adjusted.detailSharpness)
    detail.wrappedValue = 46
    vm.commitScalarChange(id: "detail.sharpness", value: detail.wrappedValue)
    adjusted.detailSharpness = 46
    #expect(vm.draftRecipe == adjusted)
    #expect(vm.inspect?.recipe == adjusted)
    #expect(vm.errorMessage == nil)
}
