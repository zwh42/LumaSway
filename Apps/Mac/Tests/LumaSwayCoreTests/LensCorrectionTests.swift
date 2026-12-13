import Foundation
import Testing
@testable import LumaSwayCore

@Test @MainActor func lensControlsRoundTripAndRestoreLegacyRecipe() throws {
    var recipe = EditRecipe.neutral
    let ids = ["lens.distortion", "lens.vertical", "lens.horizontal", "lens.vignette"]
    for id in ids {
        let path = try #require(ManualAdjustment.paths[id])
        recipe[keyPath: path] = 1
        #expect(ManualAdjustment.isModified(id, in: recipe))
        #expect(ManualAdjustment.target(for: id) == .geometry)
    }
    let data = try JSONEncoder().encode(recipe)
    #expect(try JSONDecoder().decode(EditRecipe.self, from: data) == recipe)
    for id in ids {
        let path = try #require(ManualAdjustment.paths[id])
        recipe[keyPath: path] = 0
    }
    #expect(recipe == .neutral)
    #expect(recipe.lens == nil)
}

@Test func lensFocusOverlayInvertsCombinedSourceMap() throws {
    var recipe = EditRecipe.neutral
    recipe.optics.distortion = 40
    recipe.optics.vertical = 50
    recipe.optics.horizontal = -20
    let size = CGSize(width: 101, height: 81)
    // Output offset (20, 10) maps to the sensor via the same normalized
    // projective denominator followed by the radial correction.
    let denominator = 1.21 - 0.06 * 20 / 50 + 0.15 * 10 / 40
    let scale = (1 - 0.1 * 500 / (4100 * denominator * denominator)) / denominator
    let input = CGPoint(x: 0.5 + 20 * scale / 101, y: 0.5 + 10 * scale / 81)
    let result = try #require(recipe.projectedFocusPoint(input, sourceSize: size))
    #expect(abs((result.x - 0.5) * 101 - 20) < 1e-6)
    #expect(abs((result.y - 0.5) * 81 - 10) < 1e-6)
    #expect(recipe.projectedFocusPoint(.zero, sourceSize: size) == nil)
}
