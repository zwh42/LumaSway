import Foundation
import LumaSwayCore
import Testing

@Test func swiftBridgeRoundtripAndRenderLatencyCheck() throws {
    let schema = try RustSession.loadSchema()
    #expect(schema.controls.count >= 15)
    #expect(schema.presets.count == 5)

    let providers = try RustSession.loadProviders()
    #expect(providers.contains(where: { $0.id == "mock" }))
    #expect(providers.contains(where: { $0.id == "glm" }))

    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("LumaSwaySwiftTest-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let demoURL = tmp.appendingPathComponent("demo.png")
    let projDir = tmp.appendingPathComponent("demo.photoproj", isDirectory: true)
    try RustSession.createDemoPhoto(at: demoURL)

    let session = try RustSession.create(inputURL: demoURL, projectDir: projDir)
    let env = try session.inspect(includeStats: true)
    #expect(env.project.width == 1200)
    #expect(env.project.height == 800)
    #expect(env.stats != nil)

    // Measure warm in-memory slider render latency (preview at 1200px).
    var recipe = env.project.recipe
    recipe.lightExposure = 0.65
    recipe.lightContrast = 18
    let start = CFAbsoluteTimeGetCurrent()
    let cgImage = try session.renderPreview(recipe: recipe, maxEdge: 1200)
    let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
    #expect(cgImage.width == 1200)
    #expect(cgImage.height == 800)
    print(String(format: "[perf] Swift->Rust in-memory preview render (1200x800): %.2f ms", elapsedMs))

    // Propose offline AI plan, preview at 50% strength, commit, undo, redo, export.
    let aiResp = try session.proposeAiPlan(
        profile: "mock",
        model: nil,
        baseUrl: nil,
        apiKey: nil,
        sendPreview: false,
        prompt: "Keep sky detail and cool slightly",
        requestId: "swift-ai-1"
    )
    let previewed = try session.previewPlan(aiResp.plan, strength: 0.5)
    #expect(!previewed.changes.isEmpty)

    let applied = try session.applyPlan(aiResp.plan, strength: 0.5)
    #expect(applied.applied)
    #expect(applied.committedRevision == 1)

    let undone = try session.undo()
    #expect(undone.currentRevision == 2)
    let redone = try session.redo()
    #expect(redone.currentRevision == 3)

    let outTiff = tmp.appendingPathComponent("out.tif")
    let report = try session.export(to: outTiff, format: "tiff16", colorSpace: "srgb", quality: 92, maxEdge: 0)
    #expect(report.bytesWritten > 0)
    #expect(FileManager.default.fileExists(atPath: outTiff.path))
}
