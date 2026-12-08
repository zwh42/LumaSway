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
            if decoder == "apple-raw" { throw ProjectTransferError.rawDecoderUnavailable }
            if decoder == "apple-embedded-preview" { throw ProjectTransferError.embeddedPreviewUnavailable }
            throw BridgeError.rustError("The system decoder could not reopen this project’s original photo.")
        }
        recordTiming?("apple-image", filterStarted.duration(to: .now))
        let job = try LinearRenderJob(image: image, recordTiming: recordTiming)
        let session = try withExtendedLifetime(job) {
            try RustSession.openPlatformRendered(
                projectDir: project, originalToImport: importing ? input : nil,
                width: UInt32(job.bounds.width), height: UInt32(job.bounds.height), sourceKind: kind,
                context: Unmanaged.passUnretained(job).toOpaque(), render: LinearRenderJob.callback
            )
        }
        if let renderedAt = job.renderedAt {
            recordTiming?("open-rust-session", renderedAt.duration(to: .now))
        }
        return session
    }

    // Use the same oriented extent as the full renderer without materializing RAW pixels.
    static func rawDimensions(_ url: URL) -> (width: UInt32, height: UInt32)? {
        guard let extent = raw(url)?.extent.integral, !extent.isInfinite,
              let width = UInt32(exactly: extent.width), let height = UInt32(exactly: extent.height),
              width > 0, height > 0 else { return nil }
        return (width, height)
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

    private final class LinearRenderJob {
        let bounds: CGRect
        let image: CIImage
        let colorSpace: CGColorSpace
        let rowBytes: Int
        let recordTiming: ImportTiming?
        let started = ContinuousClock.now
        var renderedAt: ContinuousClock.Instant?

        init(image: CIImage, recordTiming: ImportTiming?) throws {
            let extent = image.extent.integral
            guard !extent.isInfinite, extent.width > 0, extent.height > 0,
                  extent.width <= CGFloat(UInt32.max), extent.height <= CGFloat(UInt32.max),
                  let colorSpace = CGColorSpace(name: CGColorSpace.extendedLinearITUR_2020) else {
                throw BridgeError.imageConversionFailed
            }
            self.bounds = CGRect(origin: .zero, size: extent.size)
            self.image = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            self.colorSpace = colorSpace
            self.rowBytes = Int(extent.width) * 4 * MemoryLayout<Float>.stride
            self.recordTiming = recordTiming
        }

        static let callback: LumaSwayRenderLinearFrame = { context, pixels, _ in
            guard let context, let pixels, !Task.isCancelled else { return false }
            let job = Unmanaged<LinearRenderJob>.fromOpaque(context).takeUnretainedValue()
            let renderer = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: job.colorSpace])
            renderer.render(job.image, toBitmap: pixels, rowBytes: job.rowBytes,
                            bounds: job.bounds, format: .RGBAf, colorSpace: job.colorSpace)
            renderer.clearCaches()
            let renderedAt = ContinuousClock.now
            job.renderedAt = renderedAt
            job.recordTiming?("apple-linear-pixels", job.started.duration(to: renderedAt))
            return !Task.isCancelled
        }
    }
}
