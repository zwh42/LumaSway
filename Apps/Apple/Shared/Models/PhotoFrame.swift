import Foundation

struct PhotoFrame: Codable, Equatable {
    var style = 0
    var styleValue: Double {
        get { Double(style) }
        set { if (0...7).contains(newValue) { style = Int(newValue.rounded()) } }
    }
    var inset = 0.0
    var tone = 0.0

    // Mirrors frame_layout in lumasway-imaging for export dimensions and focus overlays.
    func layout(_ size: CGSize, maxEdge: UInt32 = 0) -> (canvas: CGSize, photo: CGRect) {
        let w = size.width, h = size.height
        let longest = max(w, h)
        let edge = maxEdge == 0 ? longest : min(CGFloat(maxEdge), longest)
        func px(_ n: CGFloat) -> CGFloat { max(1, n.rounded()) }
        let f = inset / 100
        let pad = min(w, h) * f / (1 - 2 * f)
        let ratio: CGFloat
        switch style {
        case 1 where inset > 0: ratio = (w + 2 * pad) / (h + 2 * pad)
        case 2: ratio = 1
        case 3: ratio = 4 / 5
        case 4: ratio = 5 / 4
        case 5: ratio = 9 / 16
        case 6: ratio = 2
        case 7: ratio = 16 / 9
        default:
            let scale = edge / longest
            let canvas = CGSize(width: px(w * scale), height: px(h * scale))
            return (canvas, CGRect(origin: .zero, size: canvas))
        }
        let cw = ratio >= 1 ? edge : px(edge * ratio)
        let ch = ratio >= 1 ? px(edge / ratio) : edge
        let margin = min((min(cw, ch) * f).rounded(), floor((min(cw, ch) - 1) / 2))
        let scale = min((cw - margin * 2) / w, (ch - margin * 2) / h)
        let pw = px(w * scale), ph = px(h * scale)
        return (CGSize(width: cw, height: ch),
                CGRect(x: floor((cw - pw) / 2), y: floor((ch - ph) / 2), width: pw, height: ph))
    }
}

extension EditRecipe {
    var framing: PhotoFrame {
        get { frame ?? PhotoFrame() }
        set { frame = newValue == PhotoFrame() ? nil : newValue }
    }
}

extension ProjectInspect {
    /// Match crop_buffer and the final resize in lumasway-imaging, including their separate rounding steps.
    func outputSize(maxEdge: UInt32) -> CGSize {
        outputSize(for: recipe, maxEdge: maxEdge)
    }

    func outputSize(for recipe: EditRecipe, maxEdge: UInt32) -> CGSize {
        let rotated = pixelSize(after: recipe.geometryRotate90)
        let rect = recipe.geometryCrop.frame(in: rotated)
        let width = max(1, min(rect.width.rounded(), rotated.width - floor(rect.minX)))
        let height = max(1, min(rect.height.rounded(), rotated.height - floor(rect.minY)))
        return recipe.framing.layout(CGSize(width: width, height: height), maxEdge: maxEdge).canvas
    }
}
