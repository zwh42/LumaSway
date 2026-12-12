import AppKit
import CLumaSway
import CoreGraphics
import CoreImage
import Foundation
import ImageIO

/// macOS native ImageIO + CIRAWFilter bridge for opening camera RAW / HEIC files in the darkroom
/// and loading ultra-fast embedded thumbnails during SD card batch culling.
enum MacAppleImageDecoder {
    private static let rawExtensions: Set<String> = [
        "raw", "dng", "arw", "cr2", "cr3", "crw", "nef", "nrw", "raf", "rw2", "pef", "orf", "srw", "rwl", "3fr", "fff"
    ]
    private static let appleRasterExtensions: Set<String> = ["heic", "heif", "hif", "avif", "jxl"]

    static func isRaw(_ url: URL) -> Bool {
        rawExtensions.contains(url.pathExtension.lowercased())
    }

    static func needsAppleDecoder(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return rawExtensions.contains(ext) || appleRasterExtensions.contains(ext)
    }

    private struct Manifest: Decodable {
        let decoder: String
        let originalPath: String
        let portable: Bool
        let width: UInt32
        let height: UInt32
    }

    /// Keep the decoder chosen at import. In particular, upgrading the OS should
    /// never silently replace a project's embedded preview with a new RAW decode.
    static func openSession(projectDir: URL) throws -> RustSession {
        guard projectDir.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let manifestURL = projectDir.appendingPathComponent("manifest.json")
        try requireFileType(.typeRegular, at: manifestURL)
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL))
        guard manifest.portable else {
            // Swift's Apple renderer always imports a portable original. Only
            // the existing Rust linked-project path supports external originals.
            guard !manifest.decoder.hasPrefix("apple-") else { throw CocoaError(.fileReadCorruptFile) }
            return try RustSession.open(projectDir: projectDir)
        }

        let url = try portableOriginal(in: projectDir, path: manifest.originalPath)
        let image: CIImage?
        let sourceKind: UInt32
        switch manifest.decoder {
        case "apple-imageio":
            image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true])
            sourceKind = 0
        case "apple-raw":
            image = decodeRaw(url)
            sourceKind = 1
        case "apple-embedded-preview":
            image = decodeEmbeddedPreview(url, maxEdge: Int(max(manifest.width, manifest.height)))
            sourceKind = 2
        default:
            return try RustSession.open(projectDir: projectDir)
        }
        guard let image else { throw CocoaError(.fileReadCorruptFile) }
        return try platformSession(image: image, sourceKind: sourceKind, projectDir: projectDir, originalToImport: nil)
    }

    // Match the portable layout written by ProjectStore. Check each component
    // before descending so a symlink cannot redirect ImageIO outside the bundle.
    static func portableOriginal(in project: URL, path: String) throws -> URL {
        let components = path.components(separatedBy: "/")
        guard components.count == 3, components[0] == "assets", components[1] == "original",
              !["", ".", ".."].contains(components[2]), !path.contains("\0") else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var location = project
        for folder in components.prefix(2) {
            location.appendPathComponent(folder, isDirectory: true)
            try requireFileType(.typeDirectory, at: location)
        }
        location.appendPathComponent(components[2], isDirectory: false)
        try requireFileType(.typeRegular, at: location)
        return location
    }

    private static func requireFileType(_ type: FileAttributeType, at url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == type else { throw CocoaError(.fileReadCorruptFile) }
    }

    /// Open a RAW or HEIC photo via Apple's CIRAWFilter / ImageIO into a Rust-owned Linear Rec.2020 session.
    static func createSessionIfNeeded(inputURL: URL, projectDir: URL) throws -> RustSession? {
        guard needsAppleDecoder(inputURL) else { return nil }
        let decoded: (CIImage, UInt32)?
        if isRaw(inputURL) {
            if let rawImg = decodeRaw(inputURL) {
                decoded = (rawImg, 1)
            } else if let preview = decodeEmbeddedPreview(inputURL, maxEdge: 2048) {
                decoded = (preview, 2)
            } else {
                decoded = nil
            }
        } else {
            decoded = CIImage(contentsOf: inputURL, options: [.applyOrientationProperty: true]).map { ($0, 0) }
        }
        guard let (ciImage, sourceKind) = decoded else { return nil }
        return try platformSession(image: ciImage, sourceKind: sourceKind, projectDir: projectDir, originalToImport: inputURL)
    }

    private static func platformSession(
        image: CIImage, sourceKind: UInt32, projectDir: URL, originalToImport: URL?
    ) throws -> RustSession {
        let job = try LinearRenderJob(image: image)
        return try withExtendedLifetime(job) {
            try RustSession.openPlatformRendered(
                projectDir: projectDir,
                originalToImport: originalToImport,
                width: UInt32(job.bounds.width),
                height: UInt32(job.bounds.height),
                sourceKind: sourceKind,
                context: Unmanaged.passUnretained(job).toOpaque(),
                render: LinearRenderJob.callback
            )
        }
    }

    /// Crisp ImageIO thumbnail / full-resolution preview loader.
    ///
    /// IMPORTANT: Never accepts tiny 160x120 EXIF thumbnails when a larger `maxEdge` is requested!
    /// - For raster formats (JPEG/HEIC/HIF/PNG/WebP/AVIF/JXL/TIFF), always decodes from the full
    ///   image stream via Apple's hardware scaler (`CreateThumbnailFromImageAlways: true`) so grid
    ///   and Loupe previews are razor-sharp on Retina displays.
    /// - For RAW files (ARW/CR3/NEF/RAF/DNG):
    ///   * For fast previews (`maxEdge <= 2048`), accepts an embedded camera JPEG ONLY if its long
    ///     edge is at least `min(maxEdge, 960)` px (rejecting 160x120 EXIF stamps).
    ///   * For high-res Loupe/Zoom (`maxEdge > 2048` or `forceFullDecode == true`), decodes full
    ///     RAW sensor resolution via ImageIO (`CreateThumbnailFromImageAlways: true`) so critical
    ///     focus inspection is tack-sharp at 1:1 / 2x Retina.
    static func loadFastThumbnail(url: URL, maxEdge: Int, forceFullDecode: Bool = false) -> NSImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldAllowFloat: false
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }

        let rawFile = isRaw(url)

        // For RAW fast-tier previews, try the large embedded camera JPEG first (e.g. Sony 1616x1080),
        // but STRICTLY reject tiny 160x120 EXIF stamps!
        if rawFile && !forceFullDecode && maxEdge <= 2048 {
            let embeddedOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
                kCGImageSourceCreateThumbnailFromImageAlways: false,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxEdge,
                kCGImageSourceShouldCacheImmediately: true
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, embeddedOptions as CFDictionary) {
                let longEdge = max(cg.width, cg.height)
                let minAcceptable = min(maxEdge, 960)
                if longEdge >= minAcceptable {
                    return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
            }
        }

        // Crisp full-stream hardware-scaled decode (JPEG/HEIC/HIF/WebP/AVIF/JXL/RAW full-res).
        let crispOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, crispOptions as CFDictionary) {
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }

        // Last-resort full image decode.
        if let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        return nil
    }

    private static func decodeRaw(_ url: URL) -> CIImage? {
        guard let filter = CIRAWFilter(imageURL: url) else { return nil }
        filter.isDraftModeEnabled = false
        filter.boostAmount = 0
        filter.boostShadowAmount = 0
        filter.localToneMapAmount = 0
        filter.isGamutMappingEnabled = false
        filter.extendedDynamicRangeAmount = 1
        return filter.outputImage
    }

    private static func decodeEmbeddedPreview(_ url: URL, maxEdge: Int) -> CIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxEdge
              ] as CFDictionary) else {
            return nil
        }
        return CIImage(cgImage: cg)
    }

    private final class LinearRenderJob {
        let bounds: CGRect
        let image: CIImage
        let colorSpace: CGColorSpace
        let rowBytes: Int

        init(image: CIImage) throws {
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
        }

        static let callback: LumaSwayRenderLinearFrame = { context, pixels, _ in
            guard let context, let pixels else { return false }
            let job = Unmanaged<LinearRenderJob>.fromOpaque(context).takeUnretainedValue()
            let renderer = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: job.colorSpace])
            renderer.render(
                job.image,
                toBitmap: pixels,
                rowBytes: job.rowBytes,
                bounds: job.bounds,
                format: .RGBAf,
                colorSpace: job.colorSpace
            )
            renderer.clearCaches()
            return true
        }
    }
}

/// Thread-safe LRU cache for batch culling grid thumbnails and loupe previews.
public final class IngestThumbnailCache: @unchecked Sendable {
    public static let shared = IngestThumbnailCache()

    private let cache = NSCache<NSString, NSImage>()
    private let queue = DispatchQueue(label: "com.lumasway.ingest.thumbs", qos: .userInitiated, attributes: .concurrent)

    private init() {
        cache.countLimit = 450
        cache.totalCostLimit = 480 * 1024 * 1024
    }

    public func cachedImage(for url: URL, maxEdge: Int, forceFullDecode: Bool = false,
                            sourceVersion: String = "") -> NSImage? {
        cache.object(forKey: key(url, maxEdge, forceFullDecode, sourceVersion) as NSString)
    }

    public func loadImage(url: URL, maxEdge: Int, forceFullDecode: Bool = false,
                          sourceVersion: String = "") async -> NSImage? {
        let keyStr = key(url, maxEdge, forceFullDecode, sourceVersion)
        if let hit = cache.object(forKey: keyStr as NSString) {
            return hit
        }
        return await withCheckedContinuation { continuation in
            queue.async { [self] in
                let nsKey = keyStr as NSString
                if let hit = self.cache.object(forKey: nsKey) {
                    continuation.resume(returning: hit)
                    return
                }
                let img = MacAppleImageDecoder.loadFastThumbnail(
                    url: url,
                    maxEdge: maxEdge,
                    forceFullDecode: forceFullDecode
                )
                if let img {
                    let cost = Int(img.size.width * img.size.height * 4)
                    self.cache.setObject(img, forKey: nsKey, cost: max(1, cost))
                }
                continuation.resume(returning: img)
            }
        }
    }

    public func clear() {
        cache.removeAllObjects()
    }

    private func key(_ url: URL, _ maxEdge: Int, _ forceFullDecode: Bool, _ version: String) -> String {
        "\(version)#\(maxEdge)#\(forceFullDecode ? 1 : 0)#\(url.path)"
    }
}
