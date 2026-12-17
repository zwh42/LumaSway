import SwiftUI

extension ImageStats {
    func curveHistogram(_ channel: CurveChannel) -> [Float] {
        switch channel {
        case .master: histogramLuma32
        case .red: histogramR32
        case .green: histogramG32
        case .blue: histogramB32
        }
    }
}

enum CurveHistogram {
    static func area(_ bins: [Float], in size: CGSize) -> Path? {
        guard let peak = bins.max(), peak > 0, bins.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            return nil
        }
        // Place measurements at bin centers. Horizontal tangents keep each
        // transition within its two observed heights, even at clipping spikes.
        let step = size.width / CGFloat(bins.count)
        let baseline = size.height
        var path = Path()
        path.move(to: CGPoint(x: 0, y: baseline))
        var previousY = baseline
        for (i, count) in bins.enumerated() {
            let edge = CGFloat(i) * step
            let y = baseline * (1 - 0.76 * CGFloat(count / peak))
            let center = CGPoint(x: edge + step / 2, y: y)
            if i == 0 {
                path.addLine(to: CGPoint(x: 0, y: y))
                path.addLine(to: center)
            } else {
                path.addCurve(to: center, control1: CGPoint(x: edge, y: previousY),
                              control2: CGPoint(x: edge, y: y))
            }
            previousY = y
        }
        path.addLine(to: CGPoint(x: size.width, y: previousY))
        path.addLine(to: CGPoint(x: size.width, y: baseline))
        path.closeSubpath()
        return path
    }
}

/// Preserve imported coordinates at full precision. The Rust contract accepts
/// 2…32 points with strictly increasing inputs and unrestricted output order.
enum ToneCurveEditing {
    /// Fritsch–Carlson monotone cubic interpolation for smooth visual curve rendering.
    static func sample(_ pts: [[Double]], inputs: [Double]) -> [CGPoint] {
        let n = pts.count
        guard n >= 2 else { return [] }

        var d = Array(repeating: 0.0, count: n - 1)
        var h = Array(repeating: 0.0, count: n - 1)
        for i in 0..<(n - 1) {
            h[i] = max(pts[i + 1][0] - pts[i][0], ToneCurveEditing.epsilon)
            d[i] = (pts[i + 1][1] - pts[i][1]) / h[i]
        }

        var m = Array(repeating: 0.0, count: n)
        m[0] = d[0]
        m[n - 1] = d[n - 2]
        for i in 1..<(n - 1) {
            if d[i - 1] * d[i] <= 0 {
                m[i] = 0
            } else {
                m[i] = (d[i - 1] + d[i]) * 0.5
            }
        }
        for i in 0..<(n - 1) {
            if d[i] == 0 {
                m[i] = 0
                m[i + 1] = 0
            } else {
                let a = m[i] / d[i]
                let b = m[i + 1] / d[i]
                let s = a * a + b * b
                if s > 9 {
                    let tau = 3.0 / sqrt(s)
                    m[i] = tau * a * d[i]
                    m[i + 1] = tau * b * d[i]
                }
            }
        }

        var out: [CGPoint] = []
        out.reserveCapacity(inputs.count)
        for x in inputs {
            var seg = n - 2
            for i in 0..<(n - 1) {
                if x <= pts[i + 1][0] {
                    seg = i
                    break
                }
            }
            let x0 = pts[seg][0]
            let y0 = pts[seg][1]
            let y1 = pts[seg + 1][1]
            let dx = h[seg]
            let t = min(max((x - x0) / dx, 0.0), 1.0)
            let t2 = t * t
            let t3 = t2 * t
            let h00 = 2 * t3 - 3 * t2 + 1
            let h10 = t3 - 2 * t2 + t
            let h01 = -2 * t3 + 3 * t2
            let h11 = t3 - t2
            let y = min(max(h00 * y0 + h10 * dx * m[seg] + h01 * y1 + h11 * dx * m[seg + 1], 0.0), 1.0)
            out.append(CGPoint(x: x, y: y))
        }
        return out
    }

    static let limit = 32
    static let epsilon = 1e-9

    static func hit(_ location: CGPoint, size: CGSize, points: [[Double]], radius: CGFloat = 10) -> Int? {
        func distance(_ index: Int) -> CGFloat {
            let point = points[index]
            return hypot(point[0] * size.width - location.x, (1 - point[1]) * size.height - location.y)
        }
        guard let nearest = points.indices.min(by: { distance($0) < distance($1) }),
              distance(nearest) <= radius else { return nil }
        return nearest
    }

    static func midpoint(after index: Int, in points: [[Double]]) -> Double? {
        guard points.count >= 2, points.count < limit else { return nil }
        let left = min(index, points.count - 2)
        let gaps = points.indices.dropLast()
        let widest = gaps.max { points[$0 + 1][0] - points[$0][0] < points[$1 + 1][0] - points[$1][0] }
        for i in [left, widest ?? left] where gaps.contains(i) {
            let x = (points[i][0] + points[i + 1][0]) / 2
            if x > points[i][0] + epsilon, x + epsilon < points[i + 1][0] { return x }
        }
        return nil
    }

    static func inserting(x: Double, y: Double, in points: [[Double]]) -> (index: Int, points: [[Double]])? {
        guard points.count < limit else { return nil }
        let index = points.firstIndex { $0[0] >= x } ?? points.count
        var result = points
        result.insert([x, y], at: index)
        guard let valid = replacing(index, x: x, y: y, in: result) else { return nil }
        return (index, valid)
    }

    static func replacing(_ index: Int, x: Double, y: Double, in points: [[Double]]) -> [[Double]]? {
        guard points.indices.contains(index), (0...1).contains(x), (0...1).contains(y),
              index == 0 || x > points[index - 1][0] + epsilon,
              index == points.count - 1 || x + epsilon < points[index + 1][0] else { return nil }
        var updated = points
        updated[index] = [x, y]
        return updated
    }

    static func dragging(_ index: Int, to location: CGPoint, in points: [[Double]]) -> [[Double]]? {
        guard points.indices.contains(index) else { return nil }
        let current = points[index][0]
        var x = current
        if index > 0 && index < points.count - 1 {
            let lower = min(current, points[index - 1][0] + 2 * epsilon)
            let upper = max(current, points[index + 1][0] - 2 * epsilon)
            x = min(max(location.x, lower), upper)
        }
        return replacing(index, x: x, y: location.y, in: points)
    }

    static func coordinate(_ text: String) -> Double? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), (0...1).contains(value) else { return nil }
        return value
    }
}
