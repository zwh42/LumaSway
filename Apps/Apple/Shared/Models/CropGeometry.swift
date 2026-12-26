import CoreGraphics
import Foundation

enum CropAspect: String, CaseIterable {
    case free, original
    case fourThree = "4:3", landscape = "3:2", square = "1:1", wide = "16:9", vertical = "9:16"
    case fourFive = "4:5", threeFour = "3:4", portrait = "2:3", fiveFour = "5:4", panorama = "2:1", tall = "1:2"

    case printWide = "7:5", printTall = "5:7"
    case paperWide = "1.414:1", paperTall = "1:1.414"
    case letterWide = "11:8.5", letterTall = "8.5:11"
    case xpan = "65:24", xpanTall = "24:65"
    case cinema = "2.35:1", cinemaTall = "1:2.35"
    case digital = "17:9", digitalTall = "9:17"
    static let primary: [Self] = [.free, .original, .fourThree, .landscape, .square, .wide, .vertical]

    static func customRatio(width: String, height: String) -> Double? {
        guard let w = Double(width.replacingOccurrences(of: ",", with: ".")),
              let h = Double(height.replacingOccurrences(of: ",", with: ".")),
              w > 0, h > 0, (0.05...20).contains(w / h) else { return nil }
        return w / h
    }

    var swapped: Self {
        switch self {
        case .fourThree: .threeFour
        case .threeFour: .fourThree
        case .landscape: .portrait
        case .portrait: .landscape
        case .wide: .vertical
        case .vertical: .wide
        case .fourFive: .fiveFour
        case .fiveFour: .fourFive
        case .printWide: .printTall
        case .printTall: .printWide
        case .paperWide: .paperTall
        case .paperTall: .paperWide
        case .letterWide: .letterTall
        case .letterTall: .letterWide
        case .xpan: .xpanTall
        case .xpanTall: .xpan
        case .cinema: .cinemaTall
        case .cinemaTall: .cinema
        case .digital: .digitalTall
        case .digitalTall: .digital
        case .panorama: .tall
        case .tall: .panorama
        default: self
        }
    }

    func ratio(in source: CGSize) -> Double? {
        if self == .free { return nil }
        if self == .original { return source.width / source.height }
        let parts = rawValue.split(separator: ":")
        return Double(parts[0])! / Double(parts[1])!
    }

    func label(_ language: AppLanguage) -> String {
        switch self {
        case .free: language == .zhCN ? "自由" : "Free"
        case .original: language == .zhCN ? "原比例" : "Original"
        default: rawValue
        }
    }
}

enum CropCorner: CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight

    var isLeft: Bool { self == .topLeft || self == .bottomLeft }
    var isTop: Bool { self == .topLeft || self == .topRight }

    func point(in rect: CGRect) -> CGPoint {
        CGPoint(x: isLeft ? rect.minX : rect.maxX, y: isTop ? rect.minY : rect.maxY)
    }
}

extension CropRect {
    func frame(in size: CGSize) -> CGRect {
        CGRect(x: x * size.width, y: y * size.height, width: width * size.width, height: height * size.height)
    }

    func moved(dx: Double, dy: Double) -> CropRect {
        CropRect(x: min(max(0, x + dx), 1 - width), y: min(max(0, y + dy), 1 - height),
                 width: width, height: height)
    }

    func fitted(to ratio: Double, in source: CGSize) -> CropRect {
        let unitRatio = ratio * source.height / source.width
        let extent = max(width, height)
        let w = min(1, unitRatio) * extent
        let h = min(1, 1 / unitRatio) * extent
        return CropRect(x: x + (width - w) / 2, y: y + (height - h) / 2, width: w, height: h)
            .moved(dx: 0, dy: 0)
    }

    /// A trackpad pinch magnifies about the fingers' starting position within the crop.
    func magnified(by factor: CGFloat, around anchor: CGPoint, in source: CGSize) -> CropRect {
        let minScale = max(1 / (width * source.width), 1 / (height * source.height))
        let scale = min(1 / max(width, height), max(minScale, 1 / max(factor, 0.001)))
        return CropRect(x: anchor.x + (x - anchor.x) * scale, y: anchor.y + (y - anchor.y) * scale,
                        width: min(1, width * scale), height: min(1, height * scale))
            .moved(dx: 0, dy: 0)
    }

    /// Keep the opposite corner fixed and project the drag onto the aspect-locked diagonal in pixels.
    func resized(_ corner: CropCorner, delta: CGSize, in source: CGSize, ratio: Double?) -> CropRect {
        let rect = frame(in: source)
        let anchorX = corner.isLeft ? rect.maxX : rect.minX
        let anchorY = corner.isTop ? rect.maxY : rect.minY
        let limitW = corner.isLeft ? anchorX : source.width - anchorX
        let limitH = corner.isTop ? anchorY : source.height - anchorY
        let requestedW = rect.width + (corner.isLeft ? -delta.width : delta.width)
        let requestedH = rect.height + (corner.isTop ? -delta.height : delta.height)
        var w = min(limitW, max(1, requestedW))
        var h = min(limitH, max(1, requestedH))
        if let ratio {
            let projectedH = (ratio * requestedW + requestedH) / (ratio * ratio + 1)
            h = min(limitH, limitW / ratio, max(1, 1 / ratio, projectedH))
            w = h * ratio
        }
        return CropRect(x: max(0, corner.isLeft ? anchorX - w : anchorX) / source.width,
                        y: max(0, corner.isTop ? anchorY - h : anchorY) / source.height,
                        width: min(1, w / source.width), height: min(1, h / source.height))
    }
}

enum CompositionGuide: CaseIterable {
    case automatic, center, thirds, golden, triangle, reversedTriangle, hidden

    func label(_ language: AppLanguage) -> String {
        let zh = language == .zhCN
        switch self {
        case .automatic: return zh ? "随画幅推荐" : "Suggested"
        case .center: return zh ? "中心十字" : "Center"
        case .thirds: return zh ? "三分法" : "Thirds"
        case .golden: return zh ? "黄金分割" : "Golden ratio"
        case .triangle: return zh ? "黄金三角 ↘" : "Golden triangle ↘"
        case .reversedTriangle: return zh ? "黄金三角 ↙" : "Golden triangle ↙"
        case .hidden: return zh ? "隐藏" : "None"
        }
    }

    func resolved(for aspect: CGFloat) -> Self {
        self == .automatic ? (abs(aspect - 1) < 0.01 ? .center : .thirds) : self
    }

    /// Coordinates run from zero to one within the final crop, starting at the top left.
    func geometry(for aspect: CGFloat) -> (lines: [(CGPoint, CGPoint)], points: [CGPoint]) {
        var lines: [(CGPoint, CGPoint)] = []
        var points: [CGPoint] = []
        let stops: [CGFloat]
        switch resolved(for: aspect) {
        case .center: stops = [0.5]
        case .thirds: stops = [CGFloat(1) / 3, CGFloat(2) / 3]
        case .golden:
            let upper = (sqrt(CGFloat(5)) - 1) / 2
            stops = [1 - upper, upper]
        case .triangle, .reversedTriangle:
            // Orthogonal projections from the two unused corners onto the physical diagonal.
            let t = 1 / (1 + aspect * aspect)
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: self == .reversedTriangle ? 1 - x : x, y: y)
            }
            let a = point(t, t)
            let b = point(1 - t, 1 - t)
            return ([(point(0, 0), point(1, 1)), (point(0, 1), a), (point(1, 0), b)], a == b ? [a] : [a, b])
        case .automatic, .hidden: return ([], [])
        }
        for p in stops {
            lines.append((CGPoint(x: p, y: 0), CGPoint(x: p, y: 1)))
            lines.append((CGPoint(x: 0, y: p), CGPoint(x: 1, y: p)))
            for q in stops { points.append(CGPoint(x: p, y: q)) }
        }
        return (lines, points)
    }

    func tip(aspect: CGFloat, language: AppLanguage) -> String {
        let zh = language == .zhCN
        switch resolved(for: aspect) {
        case .center: return zh ? "把主体放在中心点，或用中线对齐建筑、倒影的对称轴。" : "Center the subject, or align a building or reflection with its axis of symmetry."
        case .golden: return zh ? "把视觉重心放在 38.2% 或 61.8% 的交点，比三分点更靠近中心。" : "Try a focal point at a 38.2% or 61.8% intersection for a more central placement."
        case .triangle, .reversedTriangle: return zh ? "沿斜线安排道路或视线，把主体移到斜线与短线的交点。" : "Follow a road or sightline along the diagonal and place the subject where two lines meet."
        case .thirds where aspect < 1: return zh ? "竖幅人像可将眼睛放在上三分线上，朝视线方向留白。" : "For a vertical portrait, try the eyes on the upper third and leave room in the direction of the gaze."
        case .thirds where aspect >= 1.7: return zh ? "宽幅风景可让地平线靠上或靠下三分线，给天空或前景更多空间。" : "Try the horizon on the upper or lower third to give the foreground or sky more space."
        case .thirds: return zh ? "试将主体靠近三分交点，在视线或运动方向留出空间。" : "Place the subject near a thirds intersection and leave room in the direction of gaze or travel."
        case .automatic, .hidden: return ""
        }
    }
}
