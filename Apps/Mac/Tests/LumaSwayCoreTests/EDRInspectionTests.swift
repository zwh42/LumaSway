import CoreImage
import Testing
@testable import LumaSwayCore

@Test func edrScreenCapabilityDiffersFromTemporaryBrightness() {
    #expect(!EDRDisplay(available: 1, potential: 1).supported)
    #expect(EDRDisplay(available: 1, potential: 2).supported)
}

@Test func edrPreviewKeepsFloatHighlightsAndRemovesTemporaryFiles() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appending(path: "LumaSway-edr-test-\(UUID())")
    let cache = root.appending(path: "inspection")
    try fm.createDirectory(at: cache, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let source = root.appending(path: "input.png")
    try RustSession.createDemoPhoto(at: source)
    let session = try RustSession.create(inputURL: source, projectDir: root.appending(path: "source.photoproj"))
    let initial = try session.inspect(includeStats: false).project
    let plan = EditPlanPayload(schemaVersion: 1, assetId: initial.assetId, baseRevision: 0, requestId: "edr",
                               summary: nil, intentUnderstanding: nil,
                               operations: [EditOperationPayload(op: "set", id: "light.exposure", value: .number(3))])
    _ = try session.applyPlan(plan, strength: 1)
    let engine = EDRInspection()
    await #expect(throws: HDRGainMap.Failure.changedRevision) {
        try await engine.render(session: session, revision: 0, temporaryRoot: cache)
    }
    let result = try await engine.render(session: session, revision: 1, temporaryRoot: cache)
    #expect(try fm.contentsOfDirectory(atPath: cache.path).isEmpty)
    #expect(result.base.width == result.image.width && result.base.height == result.image.height)
    #expect(result.base.bitsPerComponent == 16)
    #expect(!result.base.bitmapInfo.contains(.floatComponents))
    #expect(result.image.bitsPerComponent == 16)
    #expect(result.image.bitmapInfo.contains(.floatComponents))
    #expect(result.image.contentHeadroom > 1.01)
    let linear = try #require(CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3))
    let context = CIContext(options: [.workingFormat: CIFormat.RGBAf, .workingColorSpace: linear])
    let peak = HDRGainMap.peak(CIImage(cgImage: result.image), context: context, space: linear)
    #expect(peak > 1.01)
    #expect(abs(peak - result.peak) < 0.02)
    #expect(try session.inspect(includeStats: false).project.currentRevision == 1)
}
