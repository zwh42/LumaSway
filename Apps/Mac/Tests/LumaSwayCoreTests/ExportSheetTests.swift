import Foundation
@testable import LumaSwayCore
import Testing

@Test func customLongEdgeNeverFallsBackToFullSize() {
    for invalid in ["", " ", "0", "-1", "+32", "15", "1.8", "1e3", "4294967296", "1080 px"] {
        #expect(ExportSizeChoice.custom.maxEdge(input: invalid) == nil)
    }
    #expect(ExportSizeChoice.full.maxEdge(input: "bad input") == 0)
    #expect(ExportSizeChoice.limit(2048).maxEdge(input: "") == 2048)
    #expect(ExportSizeChoice.custom.maxEdge(input: " 16\n") == 16)
    #expect(ExportSizeChoice.custom.maxEdge(input: "4294967295") == UInt32.max)
}

@Test func exportSummaryMatchesRotatedCroppedAndResizedRustOutputs() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let input = directory.appendingPathComponent("photo.png")
    try RustSession.createDemoPhoto(at: input)
    let original = try Data(contentsOf: input)
    let session = try RustSession.create(inputURL: input, projectDir: directory.appendingPathComponent("project.photoproj"))
    let project = try session.inspect().project
    var recipe = project.recipe
    recipe.geometryRotate90 = 90
    recipe.geometryCrop = CropRect(x: 0.17, y: 0.05, width: 0.5124, height: 0.7895)
    let plan = EditPlanPayload(
        schemaVersion: 1, assetId: project.assetId, baseRevision: project.currentRevision,
        requestId: "export-sheet-test", summary: "Crop", intentUnderstanding: nil,
        operations: recipe.cropOperations(from: project.recipe)
    )
    _ = try session.applyPlan(plan)
    let saved = try session.inspect().project
    for edge: UInt32 in [0, 16, 257, 3840] {
        let expected = ExportSizeChoice.outputSize(for: saved, maxEdge: edge)
        let report = try session.export(to: directory.appendingPathComponent("photo-\(edge).jpg"),
                                        format: "jpeg", colorSpace: "srgb", quality: 92, maxEdge: edge)
        #expect(Int(expected.width) == Int(report.width))
        #expect(Int(expected.height) == Int(report.height))
    }
    #expect(try session.inspect().project.currentRevision == saved.currentRevision)
    #expect(try Data(contentsOf: input) == original)
}
