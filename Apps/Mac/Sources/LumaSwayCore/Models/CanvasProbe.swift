import Foundation

struct CanvasProbe: Encodable, Sendable {
    struct Options: Encodable, Sendable {
        var mode: String
        var regions: [CropRect]?
        var region: CropRect?
        var axis: String?
        var delta: Double?
        var x: Double?
        var y: Double?
    }
    var recipe: EditRecipe
    var probe: Options
    var weights: [Double]?

    struct Result: Decodable, Sendable {
        let samples: [Reading]?
        let weights: [Double]?
        let operations: [EditOperationPayload]?
    }

    struct Reading: Decodable, Sendable {
        let labD65, meanSrgb: [Double]
        let chroma: Double
        var rgb: String { meanSrgb.map { String(Int(($0 * 255).rounded())) }.joined(separator: " ") }
    }

    static func patch(_ p: CGPoint) -> CropRect {
        let side = 0.02
        return CropRect(x: min(1-side, max(0, p.x-side/2)), y: min(1-side, max(0, p.y-side/2)),
                        width: side, height: side)
    }
}

enum ProbeTool: String, CaseIterable {
    case off, pin, hue, sat, lum, whiteBalance, repair, mask
    var isDrag: Bool { self == .hue || self == .sat || self == .lum }
    func name(_ zh: Bool) -> String {
        switch self {
        case .off: zh ? "浏览" : "Navigate"
        case .pin: zh ? "固定取样点" : "Pin samples"
        case .hue: zh ? "拖动色相" : "Drag hue"
        case .sat: zh ? "拖动饱和度" : "Drag saturation"
        case .lum: zh ? "拖动明度" : "Drag luminance"
        case .repair: zh ? "污点修复" : "Spot repair"
        case .mask: zh ? "移动蒙版" : "Move mask"
        case .whiteBalance: zh ? "白平衡吸管" : "White balance picker"
        }
    }
    var symbol: String {
        switch self {
        case .off: "hand.draw"
        case .pin: "scope"
        case .repair: "bandage"
        case .mask: "move.3d"
        case .whiteBalance: "eyedropper"
        default: "arrow.up.and.down"
        }
    }
}

extension EditRecipe {
    /// Inverse of projectedFocusPoint. Store pins in the oriented source, never on the frame.
    func probeSource(at point: CGPoint, size: CGSize) -> CGPoint? {
        let rotated = geometryRotate90 % 180 != 0
        let w = rotated ? size.height : size.width, h = rotated ? size.width : size.height
        let crop = geometryCrop
        let left = min(w - 1, floor(crop.x * w)), top = min(h - 1, floor(crop.y * h))
        let cw = min(w - left, max(1, (crop.width * w).rounded()))
        let ch = min(h - top, max(1, (crop.height * h).rounded()))
        let layout = framing.layout(CGSize(width: cw, height: ch))
        let px = CGPoint(x: point.x * layout.canvas.width, y: point.y * layout.canvas.height)
        guard layout.photo.contains(px) else { return nil }
        var x = ((px.x - layout.photo.minX) * cw / layout.photo.width + left) / w
        var y = ((px.y - layout.photo.minY) * ch / layout.photo.height + top) / h
        if abs(geometryStraighten) > 1e-3 {
            let a = geometryStraighten * .pi / 180
            let z = max(1, abs(cos(a)) + abs(sin(a)) * max(h / w, w / h))
            let dx = (x - 0.5) * w / z, dy = (y - 0.5) * h / z
            x = 0.5 + (dx * cos(a) + dy * sin(a)) / w
            y = 0.5 + (-dx * sin(a) + dy * cos(a)) / h
        }
        if geometryFlipH { x = 1 - x }
        if geometryFlipV { y = 1 - y }
        switch geometryRotate90 % 360 {
        case 90: (x,y) = (y,1-x)
        case 180: (x,y) = (1-x,1-y)
        case 270: (x,y) = (1-y,x)
        default: break
        }
        if let lens {
            let u = (x-0.5)*size.width, v = (y-0.5)*size.height
            let cx = (size.width-1)/2, cy = (size.height-1)/2
            let ax = lens.horizontal*0.003, ay = lens.vertical*0.003, k = -lens.distortion*0.0025
            let zoom = 1 + abs(ax) + abs(ay) + ax*u/max(0.5,cx) + ay*v/max(0.5,cy)
            let scale = (1 + k*(u*u+v*v)/max(0.25,cx*cx+cy*cy)/(zoom*zoom)) / (1 + max(0,k)) / zoom
            x = 0.5 + (x-0.5)*scale
            y = 0.5 + (y-0.5)*scale
        }
        guard (0...1).contains(x), (0...1).contains(y) else { return nil }
        return CGPoint(x:x,y:y)
    }
}
