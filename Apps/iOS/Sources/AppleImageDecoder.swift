import CoreImage
import Foundation
import ImageIO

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
        return try RustSession.openAppleImage(image, sourceKind: kind, projectDir: project,
                                              originalToImport: importing ? input : nil, recordTiming: recordTiming)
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
        return ApplePhotoSource.configuredRaw(filter)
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
}
