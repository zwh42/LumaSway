import Foundation
import Testing
@testable import LumaSwayCore

@Test func frameLayoutAndFocus() throws {
    var recipe = EditRecipe.neutral
    recipe.framing = PhotoFrame(style: 2, inset: 10)
    let size = CGSize(width: 80, height: 100)
    let layout = recipe.framing.layout(size)
    #expect(layout.canvas == CGSize(width: 100, height: 100))
    #expect(layout.photo == CGRect(x: 18, y: 10, width: 64, height: 80))
    #expect(recipe.projectedFocusPoint(.zero, sourceSize: size) == CGPoint(x: 0.18, y: 0.1))
    recipe.framing = PhotoFrame(style: 1, inset: 10)
    #expect(recipe.framing.layout(CGSize(width: 400, height: 300)).canvas == CGSize(width: 400, height: 316))
    recipe.framing = PhotoFrame()
    #expect(recipe == .neutral)
}

@Test func customCropRatiosAndSwaps() {
    #expect(CropAspect.customRatio(width: "8,5", height: "11") == 8.5 / 11)
    for invalid in ["0", "-3", "nan", "inf", "", "21"] {
        #expect(CropAspect.customRatio(width: invalid, height: "1") == nil)
    }
    for choice in CropAspect.allCases {
        #expect(choice.swapped.swapped == choice)
    }
}
