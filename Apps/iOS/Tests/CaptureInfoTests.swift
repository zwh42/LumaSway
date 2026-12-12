import CoreGraphics
import Foundation
import XCTest
@testable import LumaSway

final class CaptureInfoTests: XCTestCase {
    func testStagedCameraMetadata() throws {
        let folder = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus")
        let samples: [(String, String?)] = [
            ("arw-sony-a7c2-aps-c.arw", "sony-focus-location"),
            ("nef-nikon-zf-lossless.nef", "nikon-af-info-2"),
            ("raf-fuji-xt5-6122.raf", "fujifilm-focus-pixel"),
            ("dng-apple-iphone12pro-proraw.dng", nil)
        ]
        var checked = 0
        for (name, source) in samples {
            let file = folder.appending(path: name)
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            let metadata = try RustSession.photoMetadata(at: file)
            XCTAssertEqual(metadata.meteringMode, 5, name)
            XCTAssertEqual(metadata.focusPointSource, source, name)
            XCTAssertEqual(metadata.cameraFocusPoint != nil, source != nil, name)
            if source == nil { XCTAssertNotNil(metadata.subjectPointNorm, name) }
            print("Captured \(name) — AF \(source ?? "unavailable"), metering \(metadata.meteringMode ?? -1)")
            checked += 1
        }
        if checked == 0 { throw XCTSkip("Stage verified Sony, Nikon, Fuji or Apple RAW corpus files.") }
    }

    func testSubjectAndInvalidCoordinatesAreNotAutofocusPoints() throws {
        func point(_ coordinates: String) throws -> CGPoint? {
            let json = """
            {"timeSource":"file-mtime","subjectPointNorm":[0.5,0.5],"focusPointNorm":\(coordinates)}
            """
            return try JSONDecoder().decode(IngestPhotoMetadata.self, from: Data(json.utf8)).cameraFocusPoint
        }
        XCTAssertNil(try point("null"))
        XCTAssertNil(try point("[0.7]"))
        XCTAssertNil(try point("[1.001,0.2]"))
        XCTAssertEqual(try point("[0.25,0.75]"), CGPoint(x: 0.25, y: 0.75))
    }

    func testCameraFocusViewportFitsImageAndObeysCanvasZoomAndPan() {
        let landscape = CGSize(width: 600, height: 400)
        let square = CGSize(width: 300, height: 300)
        let focus = CGPoint(x: 0.25, y: 0.75)
        XCTAssertEqual(CameraFocusViewport.location(focus, image: landscape, viewport: square, scale: 1, offset: .zero),
                       CGPoint(x: 75, y: 200))
        XCTAssertEqual(CameraFocusViewport.location(focus, image: landscape, viewport: square,
                                                     scale: 2, offset: CGSize(width: 40, height: -15)),
                       CGPoint(x: 40, y: 235))
        XCTAssertNil(CameraFocusViewport.location(focus, image: landscape, viewport: square, scale: 3, offset: .zero))
        XCTAssertNil(CameraFocusViewport.location(CGPoint(x: 1.1, y: 0.2), image: landscape, viewport: square,
                                                   scale: 1, offset: .zero))
    }

    func testCameraPointTracksDisplayedRecipeAndHidesOutsideCrop() throws {
        let original = CGSize(width: 600, height: 400)
        let point = CGPoint(x: 0.25, y: 0.75)
        var edited = EditRecipe.neutral
        XCTAssertEqual(edited.projectedFocusPoint(point, sourceSize: original), point)
        edited.geometryRotate90 = 90
        edited.geometryFlipH = true
        edited.geometryCrop = CropRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        let projected = try XCTUnwrap(edited.projectedFocusPoint(point, sourceSize: original))
        XCTAssertEqual(projected.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(projected.y, 0.5, accuracy: 0.001)
        edited.geometryFlipH = false
        XCTAssertNil(edited.projectedFocusPoint(point, sourceSize: original))
    }
}
