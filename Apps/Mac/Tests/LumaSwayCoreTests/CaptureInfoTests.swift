import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import LumaSwayCore

private func captureRecord(_ json: String) throws -> IngestPhotoMetadata {
    try JSONDecoder().decode(IngestPhotoMetadata.self, from: Data(json.utf8))
}

@Test func captureInfoReadsLocalizedCameraDataAndSeparatesSubjectArea() throws {
    let record = try captureRecord("""
        {
          "timeSource":"exif-original","captureTimeIso":"2026-11-02T13:24:00","offsetTime":"+08:00",
          "meteringMode":3,"sonyMeteringMode":769,"flash":89,"exposureProgram":3,"whiteBalance":1,
          "focalLength35mm":75,"focalLengthMm":50,"cameraMake":"NIKON","cameraModel":"Nikon Z f",
          "focusPointNorm":[0.75,0.625],"focusPointSource":"nikon-af-info-2","orientation":6,
          "subjectPointNorm":[0.5,0.3],"subjectArea":[36,100,64,32],"focusMode":"AF-C",
          "GPSLatitude":22.2,"SerialNumber":"private","burstId":"private"
        }
        """)
    #expect(record.cameraFocusPoint == CGPoint(x: 0.75, y: 0.625))
    let en = Dictionary(uniqueKeysWithValues: record.captureRows(.en).map { ($0.title, $0.value) })
    let zh = Dictionary(uniqueKeysWithValues: record.captureRows(.zhCN).map { ($0.title, $0.value) })
    #expect(en["Metering"] == "Spot")
    #expect(zh["索尼测光"] == "标准点测光")
    #expect(en["Captured"] == "2026-11-02 13:24:00 +08:00")
    #expect(en["Camera AF"] == "X 75.0% · Y 62.5%")
    #expect(en["EXIF subject"] == "X 50.0% · Y 30.0%")
    #expect(zh["闪光灯"] == "自动 · 已闪光 · 防红眼")
    #expect(zh["机身"] == "Nikon Z f")
    #expect(zh["等效焦距"] == "75 mm")
    #expect(en["Program"] == "Aperture priority")
    #expect(!en.values.contains("private"))
}

@Test func captureInfoNeverLabelsFileTimesOrSubjectCoordinatesAsCameraEvidence() throws {
    let record = try captureRecord("""
        {"timeSource":"file-mtime","captureTimeIso":"2026-11-02T13:24:00","subjectPointNorm":[0.5,0.3]}
        """)
    #expect(record.cameraFocusPoint == nil)
    let rows = record.captureRows(.en)
    #expect(rows.contains(CaptureRow(title: "File modified", value: "2026-11-02 13:24:00 UTC")))
    #expect(!rows.contains { $0.title == "Captured" || $0.title == "Camera AF" })
    for invalid: [Float] in [[], [0.1], [.nan, 0.2], [0.1, .infinity], [-1, 0], [0, 1.01], [1, 1, 1]] {
        #expect(IngestPhotoMetadata.normalizedPoint(invalid) == nil)
    }
}

@Test func captureInfoFocusOutsideTheCropIsHiddenAndOriginalIsUnchanged() {
    let size = CGSize(width: 200, height: 100)
    let point = CGPoint(x: 0.75, y: 0.25)
    var recipe = EditRecipe.neutral
    recipe.geometryRotate90 = 90
    #expect(recipe.projectedFocusPoint(point, sourceSize: size) == CGPoint(x: 0.75, y: 0.75))
    recipe.geometryFlipH = true
    recipe.geometryFlipV = true
    recipe.geometryCrop = CropRect(x: 0.125, y: 0, width: 0.5, height: 0.5)
    #expect(recipe.projectedFocusPoint(point, sourceSize: size) == CGPoint(x: 0.26, y: 0.5))
    recipe.geometryCrop = CropRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
    #expect(recipe.projectedFocusPoint(point, sourceSize: size) == nil)
    #expect(EditRecipe.neutral.projectedFocusPoint(point, sourceSize: size) == point)
}

/// A bright dot is independent of camera metadata. Check the Swift overlay's predicted
/// position against the actual pixel rendered by Rust, including inscribed zoom.
@Test func captureInfoProjectionFollowsTheRendererThroughGeometricEdits() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appendingPathComponent("point.png")
    let width = 240, height = 160, x = 89, y = 61
    var bytes = Data(repeating: 0, count: width * height)
    bytes[y * width + x] = 255
    let provider = try #require(CGDataProvider(data: bytes as CFData))
    let source = try #require(CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: provider, decode: nil,
        shouldInterpolate: false, intent: .defaultIntent
    ))
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, source, nil)
    try #require(CGImageDestinationFinalize(destination))
    let session = try RustSession.create(inputURL: url, projectDir: root.appendingPathComponent("dot.photoproj"))
    let project = try session.inspect(includeStats: false).project
    let point = CGPoint(x: (Double(x) + 0.5) / Double(width), y: (Double(y) + 0.5) / Double(height))
    for turn: UInt16 in [0, 90, 180, 270] {
        var recipe = EditRecipe.neutral
        recipe.geometryRotate90 = turn
        recipe.geometryFlipH = (turn == 90 || turn == 180)
        recipe.geometryFlipV = turn > 90
        recipe.geometryStraighten = turn > 90 ? -5 : 7
        recipe.geometryCrop = CropRect(x: 0.133, y: 0.08, width: 0.725, height: 0.81)
        let projected = try #require(recipe.projectedFocusPoint(point, sourceSize: project.previewSourceSize()))
        let rendered = try session.renderPreview(recipe: recipe)
        let pixels = try #require(rendered.dataProvider?.data) as Data
        let col = Int(projected.x * CGFloat(rendered.width)), row = Int(projected.y * CGFloat(rendered.height))
        #expect(pixels[row * rendered.bytesPerRow + col * 4] > 24)
    }
}
