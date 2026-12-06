import CLumaSway
import CoreImage
import Foundation
import ImageIO

typealias ImportTiming = @Sendable (String, Duration) -> Void

struct AppleImageDecoder {
    private static let rawExtensions: Set<String> = ["raw", "dng", "arw", "cr2", "cr3", "nef", "nrw", "raf", "rw2", "pef", "orf", "srw", "rwl"]
    private static let rasterExtensions: Set<String> = ["heic", "heif", "avif", "jxl"]

    static func isRaw(_ url: URL) -> Bool { rawExtensions.contains(url.pathExtension.lowercased()) }

    static func open(input: URL, project: URL, importing: Bool, decoder: String? = nil,
                     recordTiming: ImportTiming? = nil) throws -> RustSession? {
        let filterStarted = ContinuousClock.now
        let ext = input.pathExtension.lowercased()
        let decoded: (CIImage, UInt32)?
        switch decoder {
        case "apple-raw": decoded = raw(input).map { ($0, 1) }
        case "apple-embedded-preview": decoded = embedded(input).map { ($0, 2) }
        case "apple-imageio": decoded = raster(input).map { ($0, 0) }
        case nil:
            if isRaw(input) {
                if let image = raw(input) { decoded = (image, 1) }
                else { decoded = embedded(input).map { ($0, 2) } }
            } else if rasterExtensions.contains(ext) {
                decoded = raster(input).map { ($0, 0) }
            } else {
                return nil
            }
        default: return nil
        }
        guard let (image, kind) = decoded else {
            if decoder == nil { return nil }
            throw BridgeError.rustError("The system decoder could not reopen this project’s original photo.")
        }
        recordTiming?("apple-image", filterStarted.duration(to: .now))
        let pixelsStarted = ContinuousClock.now
        return try withLinearFrame(image, kind: kind) { frame in
            recordTiming?("apple-linear-pixels", pixelsStarted.duration(to: .now))
            let sessionStarted = ContinuousClock.now
            let session = try RustSession.openPlatformDecoded(projectDir: project,
                                                               originalToImport: importing ? input : nil, frame: &frame)
            recordTiming?("open-rust-session", sessionStarted.duration(to: .now))
            return session
        }
    }

    private static func raster(_ url: URL) -> CIImage? {
        CIImage(contentsOf: url, options: [.applyOrientationProperty: true])
    }

    private static func raw(_ url: URL) -> CIImage? {
        guard let filter = CIRAWFilter(imageURL: url) else { return nil }
        filter.isDraftModeEnabled = false
        filter.boostAmount = 0
        filter.boostShadowAmount = 0
        filter.localToneMapAmount = 0
        filter.isGamutMappingEnabled = false
        filter.extendedDynamicRangeAmount = 1
        return filter.outputImage
    }

    private static func embedded(_ url: URL) -> CIImage? {
        if let preview = RawEmbeddedPreview.open(url) { return preview }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1600
              ] as CFDictionary) else { return nil }
        return CIImage(cgImage: image)
    }

    private static func withLinearFrame<T>(
        _ image: CIImage, kind: UInt32, _ use: (inout LumaSwayLinearFrame) throws -> T
    ) throws -> T {
        let extent = image.extent.integral
        guard !extent.isInfinite, extent.width > 0, extent.height > 0,
              extent.width <= CGFloat(UInt32.max), extent.height <= CGFloat(UInt32.max),
              let colorSpace = CGColorSpace(name: CGColorSpace.extendedLinearITUR_2020) else {
            throw BridgeError.imageConversionFailed
        }
        let width = Int(extent.width)
        let height = Int(extent.height)
        let (count, overflow) = width.multipliedReportingOverflow(by: height * 4)
        guard !overflow, count < Int.max / MemoryLayout<Float>.stride else { throw BridgeError.imageConversionFailed }
        let data = UnsafeMutablePointer<Float>.allocate(capacity: count)
        defer { data.deallocate() }
        let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: colorSpace])
        let upright = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        context.render(upright, toBitmap: data, rowBytes: width * 4 * MemoryLayout<Float>.stride,
                       bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBAf, colorSpace: colorSpace)
        context.clearCaches()
        var frame = LumaSwayLinearFrame(width: UInt32(width), height: UInt32(height), rgba: UnsafePointer(data),
                                        len: count, source_kind: kind)
        return try use(&frame)
    }
}
