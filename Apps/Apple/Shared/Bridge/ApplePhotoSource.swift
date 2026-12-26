import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Common RAW processing and working space for both Apple apps and the CLI helper.
enum ApplePhotoSource {
    static func decodeRaw(_ url: URL) -> CIImage? {
        // CIRAWFilter alone accepts a JPEG with an ARW suffix on some systems.
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let type = CGImageSourceGetType(source),
              UTType(type as String)?.conforms(to: .rawImage) == true,
              let filter = CIRAWFilter(imageURL: url) else { return nil }
        return configuredRaw(filter)
    }

    static func configuredRaw(_ filter: CIRAWFilter) -> CIImage? {
        filter.isDraftModeEnabled = false
        filter.boostAmount = 0
        filter.boostShadowAmount = 0
        filter.localToneMapAmount = 0
        filter.isGamutMappingEnabled = false
        filter.extendedDynamicRangeAmount = 1
        return filter.outputImage
    }

    static func decodeEmbeddedPreview(_ url: URL, maxEdge: Int) -> CIImage? {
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

    final class LinearRenderJob {
        let bounds: CGRect
        let image: CIImage
        let colorSpace: CGColorSpace
        let rowBytes: Int

        init(image: CIImage) throws {
            let extent = image.extent.integral
            guard !extent.isInfinite, extent.width > 0, extent.height > 0,
                  extent.width <= CGFloat(UInt32.max), extent.height <= CGFloat(UInt32.max),
                  let colorSpace = CGColorSpace(name: CGColorSpace.extendedLinearITUR_2020) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            self.bounds = CGRect(origin: .zero, size: extent.size)
            self.image = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            self.colorSpace = colorSpace
            self.rowBytes = Int(extent.width) * 4 * MemoryLayout<Float>.stride
        }

        func render(into pixels: UnsafeMutableRawPointer) {
            let renderer = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: colorSpace])
            renderer.render(image, toBitmap: pixels, rowBytes: rowBytes, bounds: bounds,
                            format: .RGBAf, colorSpace: colorSpace)
            renderer.clearCaches()
        }
    }
}
