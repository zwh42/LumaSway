import CoreGraphics
import Foundation
import Testing
@testable import LumaSwayCore

@Test func pointColorCoordinatesRespectLetterboxAndZoom() throws {
    let rgba = Data([240, 2, 1, 255, 2, 235, 4, 255, 3, 1, 220, 255, 16, 18, 20, 255])
    let provider = try #require(CGDataProvider(data: rgba as CFData))
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let image = try #require(CGImage(width: 2, height: 2, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: 8, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    let layout = CanvasViewport(bounds: CGSize(width: 80, height: 40), image: CGSize(width: 2, height: 2), scale: 1)
    #expect(layout.pointColor(at: CGPoint(x: 1, y: 15), in: image) == nil)
    #expect(layout.pointColor(at: CGPoint(x: 25, y: 10), in: image) == PointColor(red: 240, green: 2, blue: 1))
    #expect(layout.pointColor(at: CGPoint(x: 55, y: 10), in: image) == PointColor(red: 2, green: 235, blue: 4))
    let lower = layout.zoomed(to: 2, at: CGPoint(x: 40, y: 40))
    #expect(lower.pointColor(at: CGPoint(x: 10, y: 5), in: image) == PointColor(red: 3, green: 1, blue: 220))
}

@Test func pointColorRecipeRoundtripAndSamplingStage() throws {
    var recipe = EditRecipe.neutral
    let baseline = try JSONEncoder().encode(recipe)
    #expect(!String(decoding: baseline, as: UTF8.self).contains("pointColors"))
    recipe[point: 2].red = 11
    recipe[point: 2].hue = -70
    recipe.effectsGrain = 50
    recipe.grading.shadows.sat = 20
    recipe.hsl.blue.hue = 45
    recipe.geometryRotate90 = 1
    let decoded = try JSONDecoder().decode(EditRecipe.self, from: JSONEncoder().encode(recipe))
    #expect(decoded == recipe)
    #expect(decoded.pointColors?.count == 3)
    let sample = decoded.pointSamplingRecipe
    #expect(sample.pointColors == nil)
    #expect(sample.effectsGrain == 0 && sample.grading.shadows.sat == 0)
    #expect(sample.hsl.blue.hue == 45 && sample.geometryRotate90 == 1)
    recipe[point: 2] = PointColor()
    #expect(recipe.pointColors == nil)
}

@Test @MainActor func pointColorSampleCommitsRGBTogetherAndKeepsOtherPoints() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    let clock = ContinuousClock()
    let timeout = clock.now + .seconds(20)
    while vm.isOpening && clock.now < timeout { try await Task.sleep(for: .milliseconds(15)) }
    let project = try #require(vm.inspect)
    let root = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(root.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: root) }
    vm.selectTool(.color)
    vm.pointColorSlot = 3
    let sample = PointColor(red: 12, green: 110, blue: 230)
    vm.acceptPointColor(sample, slot: 3)
    #expect(vm.pointColorSlot == nil)
    #expect(vm.inspect?.currentRevision == project.currentRevision + 1)
    #expect(vm.draftRecipe[point: 3] == sample)
    #expect(vm.draftRecipe[point: 1] == PointColor())
    vm.commitScalarChange(id: "point.3.hue", value: 20)
    #expect(vm.draftRecipe[point: 3].hue == 20)
    vm.commitScalarChange(id: "point.3.enabled", value: 0)
    #expect(vm.draftRecipe[point: 3].enabled == 0)
    #expect(ManualAdjustment.isModified("point.3.enabled", in: vm.draftRecipe))
    vm.undo()
    #expect(vm.draftRecipe[point: 3].enabled == 1)
    vm.undo()
    #expect(vm.draftRecipe[point: 3] == sample)
    vm.undo()
    #expect(vm.draftRecipe.pointColors == nil)
}
