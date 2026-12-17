import CoreGraphics
import Foundation

enum ScopeImages {
    static func makeWaveformImage(
        b64: String,
        cols: Int,
        bins: Int,
        tint: (UInt8, UInt8, UInt8)
    ) -> CGImage? {
        guard let raw = Data(base64Encoded: b64), cols > 0, bins > 0, raw.count >= cols * bins else {
            return nil
        }
        var rgba = [UInt8](repeating: 0, count: cols * bins * 4)
        for row in 0..<bins {
            let srcBin = bins - 1 - row
            for col in 0..<cols {
                let v = raw[srcBin * cols + col]
                let dst = (row * cols + col) * 4
                if v > 0 {
                    rgba[dst] = tint.0
                    rgba[dst + 1] = tint.1
                    rgba[dst + 2] = tint.2
                    rgba[dst + 3] = v
                }
            }
        }
        return makeRgbaCGImage(bytes: rgba, width: cols, height: bins)
    }

    static func makeParadeImage(scopes: BroadcastScopesData) -> CGImage? {
        let cols = Int(scopes.paradeCols)
        let bins = Int(scopes.paradeBins)
        guard cols > 0, bins > 0,
              let rData = Data(base64Encoded: scopes.paradeRB64),
              let gData = Data(base64Encoded: scopes.paradeGB64),
              let bData = Data(base64Encoded: scopes.paradeBB64),
              rData.count >= cols * bins,
              gData.count >= cols * bins,
              bData.count >= cols * bins else {
            return nil
        }
        let totalW = cols * 3
        var rgba = [UInt8](repeating: 0, count: totalW * bins * 4)
        let planes: [(Data, (UInt8, UInt8, UInt8))] = [
            (rData, (235, 88, 80)),
            (gData, (118, 206, 98)),
            (bData, (82, 154, 240))
        ]
        for (k, (plane, tint)) in planes.enumerated() {
            for row in 0..<bins {
                let srcBin = bins - 1 - row
                for col in 0..<cols {
                    let v = plane[srcBin * cols + col]
                    if v == 0 { continue }
                    let dst = (row * totalW + k * cols + col) * 4
                    rgba[dst] = tint.0
                    rgba[dst + 1] = tint.1
                    rgba[dst + 2] = tint.2
                    rgba[dst + 3] = v
                }
            }
        }
        return makeRgbaCGImage(bytes: rgba, width: totalW, height: bins)
    }

    static func makeVectorscopeImage(b64: String, size: Int) -> CGImage? {
        guard let raw = Data(base64Encoded: b64), size > 0, raw.count >= size * size else {
            return nil
        }
        var rgba = [UInt8](repeating: 0, count: size * size * 4)
        let half = Double(size) * 0.5
        for y in 0..<size {
            for x in 0..<size {
                let v = raw[y * size + x]
                if v == 0 { continue }
                let u = (Double(x) - half) / max(1.0, half - 2.0)
                let cr = (half - Double(y)) / max(1.0, half - 2.0)
                // Reconstruct approximate RGB hue from BT.601 Cb/Cr at neutral Y=0.62
                let r = (0.62 + 1.402 * cr * 0.5).clamped(to: 0.15...1.0)
                let g = (0.62 - 0.344 * u * 0.5 - 0.714 * cr * 0.5).clamped(to: 0.15...1.0)
                let b = (0.62 + 1.772 * u * 0.5).clamped(to: 0.15...1.0)
                let dst = (y * size + x) * 4
                rgba[dst] = UInt8((r * 255.0).rounded())
                rgba[dst + 1] = UInt8((g * 255.0).rounded())
                rgba[dst + 2] = UInt8((b * 255.0).rounded())
                rgba[dst + 3] = v
            }
        }
        return makeRgbaCGImage(bytes: rgba, width: size, height: size)
    }

    static func makeRgbaCGImage(bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(bytes) as CFData) else {
            return nil
        }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}
