import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import LumaSway

@MainActor final class LearnLookInputTests: XCTestCase {
    func testPairUsesOrientedAnonymousPNGsOnlyDuringAnalysis() async throws {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "orientation", withExtension: "heic"))
        let image = try await LearnLookInput.load(source)
        XCTAssertEqual(image.image.width, 64)
        XCTAssertEqual(image.image.height, 48)
        let pixels = try XCTUnwrap(image.image.dataProvider?.data)
        let bytes = try XCTUnwrap(CFDataGetBytePtr(pixels))
        let top = 8 * image.image.bytesPerRow + 20 * 4
        let bottom = 39 * image.image.bytesPerRow + 20 * 4
        XCTAssertGreaterThan(bytes[top], bytes[top + 2])
        XCTAssertGreaterThan(bytes[bottom + 2], bytes[bottom])

        var folder: URL?
        try await LearnLookInput.withPair(image, image) { before, after in
            XCTAssertNotEqual(before, after)
            folder = before.deletingLastPathComponent()
            await Task.yield()
            for url in [before, after] {
                let png = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
                XCTAssertEqual(CGImageSourceGetType(png) as String?, UTType.png.identifier)
                let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(png, 0, nil) as? [CFString: Any])
                XCTAssertNil(properties[kCGImagePropertyGPSDictionary])
                // ImageIO synthesizes EXIF pixel dimensions and color space for a plain sRGB PNG.
                let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
                XCTAssertNil(exif?[kCGImagePropertyExifDateTimeOriginal])
                XCTAssertNil(exif?[kCGImagePropertyExifMakerNote])
                XCTAssertNil(exif?[kCGImagePropertyExifBodySerialNumber])
                XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 64)
                XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 48)
            }
        }
        let directory = try XCTUnwrap(folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testLargeReferenceIsResizedAndTemporaryPairCleanedOnCancellation() async throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: 2400, height: 1500, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try await LearnLookInput.prepare(XCTUnwrap(context.makeImage()))
        XCTAssertEqual(image.image.width, 1600)
        XCTAssertEqual(image.image.height, 1000)
        var folder: URL?
        do {
            try await LearnLookInput.withPair(image, image) { before, _ in
                folder = before.deletingLastPathComponent()
                throw CancellationError()
            }
            XCTFail("Cancellation should propagate to the sheet")
        } catch is CancellationError {}
        let directory = try XCTUnwrap(folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }
}
