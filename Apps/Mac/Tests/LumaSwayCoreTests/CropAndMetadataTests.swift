import CoreGraphics
import Foundation
import ImageIO
@testable import LumaSwayCore
import Testing

@Test func cropGuidesAndLockedHandlesFollowThePhysicalFrame() throws {
    for size in [CGSize(width: 1200, height: 800), CGSize(width: 800, height: 1200)] {
        for choice in CropAspect.allCases {
            guard let ratio = choice.ratio(in: size) else { continue }
            let crop = CropRect.identity.fitted(to: ratio, in: size)
            for corner in CropCorner.allCases {
                for delta in [CGSize(width: 170, height: -80), CGSize(width: -5000, height: 5000)] {
                    let result = crop.resized(corner, delta: delta, in: size, ratio: ratio)
                    let pixels = result.frame(in: size)
                    #expect(abs(pixels.width / pixels.height - ratio) < 1e-8)
                    #expect(result.x >= 0 && result.y >= 0 && result.x + result.width <= 1.000000001 && result.y + result.height <= 1.000000001)
                }
            }
        }
    }
    let r = CropRect(x: 0.2, y: 0.1, width: 0.6, height: 0.4)
    #expect(r.moved(dx: -2, dy: 2).x == 0)
    #expect(r.moved(dx: -2, dy: 2).y == 0.6)
    let pinched = r.magnified(by: 2, around: CGPoint(x: 0.5, y: 0.3), in: CGSize(width: 1000, height: 1000))
    #expect(pinched.width == 0.3 && abs(pinched.x - 0.35) < 1e-9)
    #expect(CompositionGuide.automatic.geometry(for: 1).points == [CGPoint(x: 0.5, y: 0.5)])
    let thirds = CompositionGuide.automatic.geometry(for: 1.5).points
    #expect(thirds.count == 4)
    #expect(thirds.contains(CGPoint(x: 1.0 / 3.0, y: 2.0 / 3.0)))
    let golden = CompositionGuide.golden.geometry(for: 9.0 / 16)
    #expect(abs(golden.points[0].x - 0.381966) < 0.000001)
    for aspect in [0.5625, 1.0, 1.77778] {
        let lines = CompositionGuide.triangle.geometry(for: aspect).lines
        for (a, b) in lines.dropFirst() {
            #expect(abs((b.x - a.x) * aspect * aspect + b.y - a.y) < 1e-8)
        }
    }
}

@Test @MainActor func rotatedCropAndExifSurviveExportUndoAndReopen() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let input = dir.appendingPathComponent("original.png")
    let project = dir.appendingPathComponent("test.photoproj")
    try RustSession.createDemoPhoto(at: input)
    let original = try Data(contentsOf: input)
    let session = try RustSession.create(inputURL: input, projectDir: project, portable: true)
    let vm = EditorViewModel()
    vm.openExistingProject(at: project)
    for _ in 0..<150 where !vm.hasProject { try await Task.sleep(for: .milliseconds(40)) }
    vm.startCropping()
    let editor = try #require(vm.cropEditor)
    var recipe = editor.project.recipe
    recipe.geometryCrop = CropRect(x: 0.125, y: 0.25, width: 0.5, height: 0.375)
    let initial = recipe
    recipe.rotateCrop(clockwise: true)
    #expect(recipe.geometryCrop == CropRect(x: 0.375, y: 0.125, width: 0.375, height: 0.5))
    var restored = recipe
    restored.rotateCrop(clockwise: false)
    #expect(restored == initial)
    let preview = try await editor.preview(recipe: recipe)
    #expect(preview.width == Int(editor.project.height))
    #expect(try session.inspect().project.currentRevision == 0)
    try vm.commitCrop(recipe, editor: editor)
    vm.cropEditor = nil
    #expect(vm.inspect?.currentRevision == 1)
    vm.undo()
    #expect(vm.inspect?.recipe.geometryCrop == .identity)
    vm.redo()
    #expect(vm.inspect?.recipe == recipe)

    let values = ["artist": "弄影", "description": "雨后", "copyright": "Studio",
                  "make": "Example", "model": "Camera", "lensModel": "35mm",
                  "dateTimeOriginal": "2024:02:29 12:34:56", "iso": "400",
                  "exposureTime": "1/125", "fNumber": "2.8", "focalLength": "35"]
    let base = try #require(vm.inspect)
    #expect(throws: (any Error).self) { try vm.saveExif(["dateTimeOriginal": "2023:02:29 12:00:00"], for: base) }
    try vm.saveExif(values, for: base)
    vm.undo()
    #expect(vm.inspect?.recipe.metadataExif == nil)
    vm.redo()
    let reopened = try RustSession.open(projectDir: project)
    let info = try reopened.inspect().project
    #expect(info.recipe.metadataExif == values && info.recipe.geometryCrop == recipe.geometryCrop)
    for (format, ext) in [("jpeg", "jpg"), ("png", "png"), ("tiff16", "tif"), ("webp", "webp")] {
        let url = dir.appendingPathComponent("out.\(ext)")
        let report = try reopened.export(to: url, format: format, colorSpace: "display-p3", quality: 95, maxEdge: 0)
        #expect(report.width == UInt32((Double(info.height) * 0.375).rounded()))
        #expect(report.height == info.width / 2)
        let read = try PhotoMetadata.read(from: url)
        for key in values.keys where !["exposureTime", "fNumber", "focalLength"].contains(key) {
            #expect(read.fields[key] == values[key], "\(format) \(key)")
        }
        #expect(abs((Double(read.fields["exposureTime"] ?? "") ?? 0) - 0.008) < 1e-6, "\(format)")
        #expect(abs((Double(read.fields["fNumber"] ?? "") ?? 0) - 2.8) < 1e-6, "\(format)")
        #expect(Double(read.fields["focalLength"] ?? "") == 35)
    }
    let sparse = ["artist": "弄影测试", "dateTimeOriginal": "2026:12:08 10:15:00"]
    try vm.saveExif(sparse, for: info)
    let sparseURL = dir.appendingPathComponent("sparse.jpg")
    _ = try reopened.export(to: sparseURL, format: "jpeg", colorSpace: "srgb", quality: 94, maxEdge: 256)
    #expect(try PhotoMetadata.read(from: sparseURL).fields == sparse)
    #expect(try Data(contentsOf: input) == original)
}
