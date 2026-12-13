import AppKit
@preconcurrency import ColorSync

/// Display only. The Rust bridge supplies opaque 8-bit sRGB previews with RGBX byte order.
/// Keep this transform out of the document, reference samples, histogram and exports.
struct SoftProofSettings: Equatable, Sendable {
    enum Target: Hashable { case cmyk, displayP3, srgb, custom }
    enum Intent: Hashable { case relative, perceptual, absolute }

    var enabled = false
    var target: Target = .cmyk
    var intent: Intent = .relative
    var gamutWarning = false
    var custom: Profile?

    struct Profile: Sendable, Equatable {
        let name: String
        let data: Data

        init?(name: String, data: Data) {
            guard data.count >= 128, data.count <= Self.maxBytes,
                  let space = CGColorSpace(iccData: data as CFData),
                  [.rgb, .cmyk, .monochrome].contains(space.model),
                  let profile = ColorSyncProfileCreate(data as CFData, nil)?.takeRetainedValue(),
                  ColorSyncProfileVerify(profile, nil, nil) else { return nil }
            self.data = data
            self.name = name
        }

        static let maxBytes = 32 * 1024 * 1024
    }

    var targetICC: Data? {
        switch target {
        case .cmyk: NSColorSpace.genericCMYK.iccProfileData
        case .displayP3: NSColorSpace.displayP3.iccProfileData
        case .srgb: NSColorSpace.sRGB.iccProfileData
        case .custom: custom?.data
        }
    }
}

struct SoftProofRequest: Sendable, Equatable {
    let image: CGImage
    let settings: SoftProofSettings

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.image === rhs.image && lhs.settings == rhs.settings
    }
}

/// A single worker bounds memory use when adjusting a slider. Queued, superseded
/// frames return at the cancellation check before touching the pixel buffer.
actor SoftProofRenderer {
    static let shared = SoftProofRenderer()
    private var cached: (settings: SoftProofSettings, proof: ColorSyncTransform, gamut: ColorSyncTransform?)?

    private func configure(_ settings: SoftProofSettings) -> Bool {
        if cached?.settings == settings { return true }
        guard let input = NSColorSpace.sRGB.iccProfileData, let output = settings.targetICC,
              let source = ColorSyncProfileCreate(input as CFData, nil)?.takeRetainedValue(),
              let target = ColorSyncProfileCreate(output as CFData, nil)?.takeRetainedValue()
        else { return false }

        let relative = kColorSyncRenderingIntentRelative.takeUnretainedValue()
        let intent: CFString = switch settings.intent {
        case .relative: relative
        case .perceptual: kColorSyncRenderingIntentPerceptual.takeUnretainedValue()
        case .absolute: kColorSyncRenderingIntentAbsolute.takeUnretainedValue()
        }
        func step(_ profile: ColorSyncProfile, _ direction: Unmanaged<CFString>, _ rendering: CFString) -> [String: Any] {
            [
                kColorSyncProfile.takeUnretainedValue() as String: profile,
                kColorSyncTransformTag.takeUnretainedValue() as String: direction.takeUnretainedValue(),
                kColorSyncRenderingIntent.takeUnretainedValue() as String: rendering
            ]
        }
        let first = step(source, kColorSyncTransformDeviceToPCS, relative)
        let path = [
            first, step(target, kColorSyncTransformPCSToDevice, intent),
            step(target, kColorSyncTransformDeviceToPCS, relative),
            step(source, kColorSyncTransformPCSToDevice, relative)
        ]
        guard let proof = ColorSyncTransformCreate(path as CFArray, nil)?.takeRetainedValue() else { return false }
        var gamut: ColorSyncTransform?
        if settings.gamutWarning {
            let check = [first, step(target, kColorSyncTransformGamutCheck, relative)]
            gamut = ColorSyncTransformCreate(check as CFArray, nil)?.takeRetainedValue()
        }
        cached = (settings, proof, gamut)
        return true
    }

    func render(_ request: SoftProofRequest) -> CGImage? {
        let source = request.image
        guard request.settings.enabled else { return source }
        let w = source.width, h = source.height, stride = source.bytesPerRow
        guard !Task.isCancelled, source.bitsPerComponent == 8, source.bitsPerPixel == 32,
              source.alphaInfo == .noneSkipLast, source.colorSpace?.name == CGColorSpace.sRGB,
              source.colorSpace?.model == .rgb else { return nil }
        // The preview already uses sRGB. An identity transform needs no ICC gamut table.
        if request.settings.target == .srgb { return source }
        guard configure(request.settings), let cached, !Task.isCancelled,
              let bytes = source.dataProvider?.data, CFDataGetLength(bytes) >= stride * h,
              let input = CFDataGetBytePtr(bytes) else { return nil }
        defer { withExtendedLifetime(bytes) {} }

        let layout = kColorSyncAlphaNoneSkipLast.rawValue
        var output = Data(count: stride * h)
        let success = output.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
            guard let rgb = buffer.baseAddress?.assumingMemoryBound(to: UInt8.self),
                  ColorSyncTransformConvert(cached.proof, w, h, rgb, kColorSync8BitInteger, layout, stride,
                                            input, kColorSync8BitInteger, layout, stride, nil) else { return false }
            guard request.settings.gamutWarning else { return true }
            let maskStride = ((w + 31) / 32) * 4
            var mask = [UInt8](repeating: 0, count: maskStride * h)
            if let check = cached.gamut {
                guard !Task.isCancelled else { return false }
                if !ColorSyncTransformConvert(check, w, h, &mask, kColorSync1BitGamut, 0,
                        maskStride, input, kColorSync8BitInteger, layout, stride, nil) {
                    mask = [UInt8](repeating: 0, count: maskStride * h)
                }
            }
            // Some ColorSync versions return an empty mask even for saturated
            // CMYK misses. Only estimate clipping for relative colorimetry.
            let estimate = request.settings.intent == .relative
            for y in 0..<h {
                if Task.isCancelled { return false }
                for x in 0..<w {
                    let flagged = mask[y * maskStride + x / 8] & (0x80 >> (x % 8)) != 0
                    guard flagged || estimate else { continue }
                    let i = y * stride + 4 * x
                    let threshold = flagged ? 2 : 16
                    if abs(Int(rgb[i]) - Int(input[i])) <= threshold &&
                        abs(Int(rgb[i+1]) - Int(input[i+1])) <= threshold &&
                        abs(Int(rgb[i+2]) - Int(input[i+2])) <= threshold { continue }
                    rgb[i] = 255
                    rgb[i+1] = 0
                    rgb[i+2] = 255
                }
            }
            return true
        }
        guard success, !Task.isCancelled, let provider = CGDataProvider(data: output as CFData),
              let space = source.colorSpace else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride,
                       space: space, bitmapInfo: source.bitmapInfo, provider: provider, decode: nil,
                       shouldInterpolate: source.shouldInterpolate, intent: .defaultIntent)
    }
}
