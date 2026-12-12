import CoreGraphics
import Testing
@testable import LumaSwayCore

@Test func canvasFitAndPanClampEachAxisIndependently() {
    let bounds = CGSize(width: 900, height: 600)
    let portrait = CanvasViewport(bounds: bounds, image: CGSize(width: 600, height: 1200), scale: 0.5)
    #expect(portrait.frame == CGRect(x: 300, y: 0, width: 300, height: 600))
    #expect(portrait.scale == 1)
    let panned = portrait.zoomed(to: 2, at: CGPoint(x: 450, y: 300))
        .panned(by: CGSize(width: -2000, height: 2000))
    #expect(panned.pan == CGSize(width: 0, height: 300))
    #expect(panned.visible == CGRect(x: 150, y: 0, width: 600, height: 600))

    let wide = CanvasViewport(bounds: bounds, image: CGSize(width: 2400, height: 600), scale: 2)
        .panned(by: CGSize(width: -2000, height: -2000))
    #expect(wide.pan == CGSize(width: -450, height: 0))
    #expect(wide.frame.maxX == bounds.width)
    #expect(wide.visible == CGRect(x: 0, y: 75, width: 900, height: 450))
}

@Test func canvasMagnificationKeepsTheAnchorAndReturnsToFit() {
    let bounds = CGSize(width: 800, height: 600)
    let anchor = CGPoint(x: 625, y: 200)
    let fit = CanvasViewport(bounds: bounds, image: CGSize(width: 1600, height: 1200), scale: 1)
    let magnified = fit.zoomed(to: 2, at: anchor).zoomed(to: 12, at: anchor)
    #expect(magnified.scale == 6)
    #expect((anchor.x - magnified.frame.minX) / magnified.scale == anchor.x)
    #expect((anchor.y - magnified.frame.minY) / magnified.scale == anchor.y)
    let restored = magnified.zoomed(to: 1, at: CGPoint(x: 20, y: 30))
    #expect(restored.pan == .zero)
    #expect(restored.frame == fit.frame)
}

@Test func comparisonDividerTracksVisiblePhotoDuringPanAndResize() {
    let image = CGSize(width: 1120, height: 1400)
    for bounds in [CGSize(width: 296, height: 400), CGSize(width: 1200, height: 550)] {
        for scale: CGFloat in [1, 2, 6] {
            let view = CanvasViewport(bounds: bounds, image: image, scale: scale,
                                      pan: CGSize(width: -1200, height: 1500))
            #expect(view.fraction(at: -100) == 0.05)
            #expect(view.fraction(at: bounds.width + 200) == 0.95)
            for value: CGFloat in [0.05, 0.32, 0.5, 0.95] {
                let x = view.divider(at: value)
                #expect(view.visible.minX < x && x < view.visible.maxX)
                #expect(abs(view.fraction(at: x) - value) < 0.000001)
            }
        }
    }
}
