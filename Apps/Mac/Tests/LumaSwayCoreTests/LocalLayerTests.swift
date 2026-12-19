import Foundation
import SwiftUI
import Testing
@testable import LumaSwayCore

@Test @MainActor func localLayerPathsPreserveLegacyAndInactiveRecipes() throws {
    var draft = EditRecipe.neutral
    let encoder = JSONEncoder()
    let original = try encoder.encode(draft)
    #expect(!String(decoding: original, as: UTF8.self).contains("localLayers"))
    #expect(try JSONDecoder().decode(EditRecipe.self, from: original)[local: 3].opacity == 1)
    #expect(LocalAdjustmentLayer.paths.count == 72)
    for (id, path) in LocalAdjustmentLayer.paths {
        #expect(ManualAdjustment.target(for: id) == .pro)
        let base = draft[keyPath: path]
        draft[keyPath: path] = base == 1 ? 0 : 1
        #expect(draft.localLayers?.count == 3)
        #expect(ManualAdjustment.isModified(id, in: draft))
        let payload = try encoder.encode(draft)
        #expect(try JSONDecoder().decode(EditRecipe.self, from: payload) == draft)
        draft[keyPath: path] = base
        #expect(draft == .neutral)
    }
}

@Test func maskPreviewIgnoresLocalCorrectionsButTracksSelectionAndInput() {
    var draft = EditRecipe.neutral
    draft[local: 1] = MaskStart.luminance.layer
    let initial = draft.maskPreviewRecipe(slot: 1)
    draft[local: 1].exposure = 0.6
    draft[local: 1].warmth = 10
    draft[local: 1].saturation = -20
    draft[local: 1].opacity = 0.4
    draft[local: 1].b.x = 0.75
    draft[local: 2] = MaskStart.rectangle.layer
    #expect(draft.maskPreviewRecipe(slot: 1) == initial)
    draft[local: 1].combine = 1
    let combined = draft.maskPreviewRecipe(slot: 1)
    #expect(combined != initial)
    draft[local: 1].b.x = 0.1
    #expect(draft.maskPreviewRecipe(slot: 1) != combined)
    draft.lightExposure = 1
    #expect(draft.maskPreviewRecipe(slot: 1).lightExposure == 1)
}

@Test func localLayerLocatorUsesOriginalAspectAndClampsToImage() {
    let size = CGSize(width: 200, height: 100)
    let mask = LocalAdjustmentLayer.Mask()
    #expect(mask.guide(in: size).boundingRect == CGRect(x: 40, y: 20, width: 120, height: 60))
    #expect(LocalAdjustmentLayer.Mask.position(CGPoint(x: 50, y: 75), in: size) == CGPoint(x: 0.25, y: 0.75))
    #expect(LocalAdjustmentLayer.Mask.position(CGPoint(x: -3, y: 120), in: size) == CGPoint(x: 0, y: 1))
}

@Test @MainActor func localLayerCompositeMaskCommitsAndResetsAtomically() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    let clock = ContinuousClock()
    let timeout = clock.now + .seconds(20)
    while vm.isOpening && clock.now < timeout { try await Task.sleep(for: .milliseconds(15)) }
    let project = try #require(vm.inspect)
    let root = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(root.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: root) }

    vm.commitScalarChange(id: "local.1.enabled", value: 1)
    vm.commitScalarChange(id: "local.1.exposure", value: 0.55)
    vm.commitScalarChange(id: "local.3.enabled", value: 1)
    vm.commitScalarChange(id: "local.3.combine", value: 2)
    vm.commitScalarChange(id: "local.3.b.kind", value: 0)
    vm.commitScalarChange(id: "local.3.warmth", value: 20)
    let base = try #require(vm.inspect)
    #expect(base.recipe[local: 3].combine == 2)
    #expect(base.recipe[local: 1].exposure == 0.55)
    let coverage = await vm.localMaskPreview(recipe: base.recipe, slot: 3)
    let image = try #require(coverage)
    #expect(max(image.width, image.height) <= 384)
    let raw = try #require(image.dataProvider?.data)
    let normalized = await vm.localMaskPreview(recipe: base.recipe.maskPreviewRecipe(slot: 3), slot: 3)
    let normalizedBytes = try #require(normalized?.dataProvider?.data)
    #expect(CFEqual(raw, normalizedBytes))
    let pixels = try #require(CFDataGetBytePtr(raw))
    let values = stride(from: 0, to: image.width * image.height * 4, by: 4)
    #expect(values.allSatisfy { pixels[$0] == pixels[$0 + 1] && pixels[$0] == pixels[$0 + 2] })
    #expect(values.contains { pixels[$0] > 245 })
    #expect(values.contains { pixels[$0] < 10 })
    let invalid = await vm.localMaskPreview(recipe: base.recipe, slot: 0)
    #expect(invalid == nil)
    vm.commitMaskCenter(slot: 3, second: true, x: 0.17, y: 0.93)
    let moved = try #require(vm.inspect)
    #expect(moved.currentRevision == base.currentRevision + 1)
    #expect(moved.recipe[local: 3].b.x == 0.17)
    #expect(moved.recipe[local: 3].b.y == 0.93)
    #expect(moved.recipe[local: 3].a.x == 0.5)
    vm.undo()
    #expect(vm.inspect?.recipe == base.recipe)
    vm.redo()
    #expect(vm.inspect?.recipe == moved.recipe)
    vm.resetControls(vm.controls.map(\.id).filter { $0.hasPrefix("local.3.") }, summary: "Reset layer 3")
    #expect(vm.draftRecipe[local: 3] == .init())
    #expect(vm.draftRecipe[local: 1] == moved.recipe[local: 1])
    vm.resetAllControls()
    #expect(vm.draftRecipe.localLayers == nil)
    #expect(vm.errorMessage == nil)
}

@Test @MainActor func sceneMaskStartsAndInvertedCopies() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    let deadline = ContinuousClock.now + .seconds(20)
    while vm.isOpening && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(15)) }
    let project = try #require(vm.inspect)
    let root = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(root.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: root) }
    for start in MaskStart.allCases {
        let layer = start.layer
        vm.commitLayer(layer, slot: 1, summary: start.label(false))
        #expect(vm.inspect?.recipe[local: 1] == layer)
        #expect(layer.invertedSelection.invertedSelection == layer)
        let preview = await vm.localMaskPreview(recipe: vm.draftRecipe, slot: 1)
        #expect(preview != nil)
    }
    let original = vm.draftRecipe
    let copy = original[local: 1].invertedSelection
    vm.commitLayer(copy, slot: 2, summary: "Duplicate and invert")
    #expect(vm.draftRecipe[local: 2] == copy)
    #expect(vm.draftRecipe[local: 1] == original[local: 1])
    vm.undo()
    #expect(vm.draftRecipe == original)
    #expect(vm.errorMessage == nil)
}
