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
            // Linked CLI projects use the Rust path, which pins the saved decoder.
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
            image = ApplePhotoSource.decodeRaw(url)
            sourceKind = 1
        case "apple-embedded-preview":
            image = ApplePhotoSource.decodeEmbeddedPreview(url, maxEdge: Int(max(manifest.width, manifest.height)))
            sourceKind = 2
        default:
            return try RustSession.open(projectDir: projectDir)
        }
        guard let image else { throw CocoaError(.fileReadCorruptFile) }
        return try RustSession.openAppleImage(image, sourceKind: sourceKind, projectDir: projectDir, originalToImport: nil)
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
            if let rawImg = ApplePhotoSource.decodeRaw(inputURL) {
                decoded = (rawImg, 1)
            } else if let preview = ApplePhotoSource.decodeEmbeddedPreview(inputURL, maxEdge: 2048) {
                decoded = (preview, 2)
            } else {
                decoded = nil
            }
        } else {
            decoded = CIImage(contentsOf: inputURL, options: [.applyOrientationProperty: true]).map { ($0, 0) }
        }
        guard let (ciImage, sourceKind) = decoded else { return nil }
        return try RustSession.openAppleImage(ciImage, sourceKind: sourceKind, projectDir: projectDir, originalToImport: inputURL)
    }

    /// Read only a grid-sized camera preview. Some ImageIO readers initialize the
    /// entire RAW plug-in before showing the first tile. The ingest parser can
    /// locate an embedded JPEG without opening the sensor stream. ImageIO
    /// still performs the downsampling, color management and orientation.
    static func embeddedGridThumbnail(url: URL, maxEdge: Int) -> NSImage? {
        guard (1...1120).contains(maxEdge),
              ["cr3", "nef", "orf", "raf"].contains(url.pathExtension.lowercased()),
              url.isFileURL, (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let prefix = try? file.read(upToCount: 8 * 1024 * 1024) else { return nil }
        let range = prefix.withUnsafeBytes { bytes in
            lumasway_ingest_embedded_jpeg_range(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        guard range.offset > 0, range.offset <= prefix.count, range.len > 0, range.len <= prefix.count - range.offset else {
            return nil
        }
        let jpeg = prefix.subdata(in: range.offset..<(range.offset + range.len))
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.jpeg",
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              let photo = try? RustSession.photoMetadata(at: url),
              let originalWidth = photo.width, let originalHeight = photo.height, let orientation = photo.orientation,
              gridPreviewFits(width: width, height: height,
                              orientation: properties[kCGImagePropertyOrientation] as? Int ?? 1,
                              originalWidth: Int(originalWidth), originalHeight: Int(originalHeight),
                              originalOrientation: Int(orientation), maxEdge: maxEdge) else { return nil }
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary), max(image.width, image.height) >= min(maxEdge, 960) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    // Sensor margins may account for a few pixels. A different aspect ratio,
    // unknown rotation, small EXIF stamp or oversized image takes the normal path.
    static func gridPreviewFits(width: Int, height: Int, orientation: Int, originalWidth: Int,
                                originalHeight: Int, originalOrientation: Int, maxEdge: Int) -> Bool {
        guard width > 0, height > 0, originalWidth > 0, originalHeight > 0,
              (1...8).contains(orientation), orientation == originalOrientation,
              width <= 100_000_000 / height, max(width, height) >= min(maxEdge, 960) else { return false }
        let ratio = Double(width) / Double(height)
        return abs(ratio * Double(originalHeight) / Double(originalWidth) - 1) < 0.02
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
        if !forceFullDecode, let preview = embeddedGridThumbnail(url: url, maxEdge: maxEdge) { return preview }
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
}
