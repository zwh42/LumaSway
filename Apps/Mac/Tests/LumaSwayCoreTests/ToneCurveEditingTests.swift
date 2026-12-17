import CoreGraphics
import Foundation
import Testing
@testable import LumaSwayCore

@Test func toneCurveEditingSelectsNearestNodeAndRejectsDuplicateInputs() {
    let points = [[0.0, 0.0], [0.49, 0.51], [0.5, 0.5], [1.0, 1.0]]
    let size = CGSize(width: 240, height: 160)
    #expect(ToneCurveEditing.hit(CGPoint(x: 120, y: 80), size: size, points: points) == 2)
    #expect(ToneCurveEditing.hit(CGPoint(x: 118, y: 78), size: size, points: points) == 1)
    #expect(ToneCurveEditing.hit(CGPoint(x: 120, y: 15), size: size, points: points) == nil)
    #expect(ToneCurveEditing.inserting(x: 0.5, y: 0.9, in: points) == nil)
    #expect(ToneCurveEditing.inserting(x: 0.5 + 1e-9, y: 0.9, in: points) == nil)
    #expect(ToneCurveEditing.inserting(x: 0.5 + 2e-9, y: 0.9, in: points)?.index == 3)
}

@Test func toneCurveEditingKeepsDenseImportedPointsAndPreservesEndpointInputs() throws {
    let points = [[0.1, 0.05], [0.500001, 0.33], [0.500002, 0.42], [0.500003, 0.49], [0.95, 0.97]]
    for targetX in [0.0, 0.500002, 1.0] {
        let changed = try #require(ToneCurveEditing.dragging(2, to: CGPoint(x: targetX, y: 0.37), in: points))
        #expect(changed[2][0] > points[1][0] + 1e-9)
        #expect(changed[2][0] + 1e-9 < points[3][0])
        #expect(changed[2][1] == 0.37)
        for i in points.indices where i != 2 { #expect(changed[i] == points[i]) }
    }
    let edge = try #require(ToneCurveEditing.dragging(0, to: CGPoint(x: 0, y: 0.2), in: points))
    #expect(edge[0] == [0.1, 0.2])
    #expect(ToneCurveEditing.replacing(2, x: 0.500003, y: 0.8, in: points) == nil)
    #expect(ToneCurveEditing.replacing(2, x: 0.5000022, y: 0.8, in: points)?[2] == [0.5000022, 0.8])
    #expect(ToneCurveEditing.coordinate(" 0,123456 ") == 0.123456)
    for invalid in ["", "nan", "inf", "-0.001", "1.01", "a", "1,2,3"] {
        #expect(ToneCurveEditing.coordinate(invalid) == nil)
    }
}

@Test func toneCurveEditingSupportsThirtyTwoPointsAndCommitsThroughRust() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let session = try RustSession.create(inputURL: root.appendingPathComponent("docs/planning/ios-prototype/rainy-street.jpg"),
                                         projectDir: tmp.appendingPathComponent("curve.photoproj"))
    let input = try session.inspect(includeStats: true)
    let project = input.project
    let stats = try #require(input.stats)
    #expect(stats.curveHistogram(.master) == stats.histogramLuma32)
    #expect(stats.curveHistogram(.red) == stats.histogramR32)
    #expect(stats.curveHistogram(.green) == stats.histogramG32)
    #expect(stats.curveHistogram(.blue) == stats.histogramB32)
    var curve = [[0.0, 0.06], [1, 0.97]]
    for _ in 2..<32 {
        let x = try #require(ToneCurveEditing.midpoint(after: 0, in: curve))
        curve = try #require(ToneCurveEditing.inserting(x: x, y: x, in: curve)).points
    }
    #expect(curve.count == 32)
    #expect(ToneCurveEditing.inserting(x: 0.3, y: 0.4, in: curve) == nil)
    let operation = EditOperationPayload(op: "set", id: "curve.green",
                                         value: .array(curve.map { .array($0.map(JSONValue.number)) }))
    let plan = EditPlanPayload(schemaVersion: 1, assetId: project.assetId, baseRevision: project.currentRevision,
                               requestId: "curve-edit", summary: nil, intentUnderstanding: nil, operations: [operation])
    let result = try session.applyPlan(plan)
    #expect(result.recipe.curveGreen.count == 32)
    for (expected, actual) in zip(curve, result.recipe.curveGreen) {
        #expect(abs(expected[0] - actual[0]) < 1e-14)
        #expect(abs(expected[1] - actual[1]) < 1e-14)
    }
    #expect(result.recipe.curveRed == project.recipe.curveRed)
    _ = try session.undo()
    #expect(try session.inspect(includeStats: false).project.recipe == project.recipe)
}

@Test func toneCurveHistogramKeepsEdgeBinsAndOmitsMissingData() throws {
    let size = CGSize(width: 240, height: 100)
    #expect(CurveHistogram.area([], in: size) == nil)
    #expect(CurveHistogram.area([0, 0], in: size) == nil)
    let area = try #require(CurveHistogram.area([1, 0, 2], in: size))
    #expect(area.contains(CGPoint(x: 1, y: 70)))
    #expect(!area.contains(CGPoint(x: 1, y: 50)))
    #expect(!area.contains(CGPoint(x: 120, y: 90)))
    #expect(area.contains(CGPoint(x: 239, y: 25)))
}
