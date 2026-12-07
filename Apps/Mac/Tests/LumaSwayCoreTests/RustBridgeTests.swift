import Foundation
import LumaSwayCore
import Testing

@Test func swiftBridgeProControlsRagAndFastScrubBenchmark() throws {
    let schema = try RustSession.loadSchema()
    #expect(schema.controls.count >= 55)
    #expect(schema.presets.count == 16)
    #expect(schema.presets.allSatisfy { !$0.sources.isEmpty })

    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("LumaSwaySwiftBench-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let demoURL = tmp.appendingPathComponent("demo.png")
    let projDir = tmp.appendingPathComponent("demo.photoproj", isDirectory: true)
    try RustSession.createDemoPhoto(at: demoURL)

    let session = try RustSession.create(inputURL: demoURL, projectDir: projDir)
    let env = try session.inspect(includeStats: true)
    #expect(env.stats?.histogramR32.count == 32)
    #expect(env.stats?.histogramLuma32.count == 32)

    var recipe = env.project.recipe
    recipe.lightExposure = 0.45
    recipe.lightContrast = 18
    recipe.lightDehaze = 14
    recipe.hsl.orange.lum = 12
    recipe.grading.shadows.hue = 200
    recipe.grading.shadows.sat = 26
    recipe.effectsFade = 10

    // Warm up LUT once, then measure 10 runs of 768px interactive scrub AND 1600px settled preview.
    _ = try session.renderPreview(recipe: recipe, maxEdge: 768)
    var scrubTimes: [Double] = []
    for _ in 0..<10 {
        let t0 = CFAbsoluteTimeGetCurrent()
        let img = try session.renderPreview(recipe: recipe, maxEdge: 768)
        scrubTimes.append((CFAbsoluteTimeGetCurrent() - t0) * 1000.0)
        #expect(img.width == 768)
    }
    scrubTimes.sort()
    let scrubP50 = scrubTimes[5]

    var hiresTimes: [Double] = []
    for _ in 0..<5 {
        let t0 = CFAbsoluteTimeGetCurrent()
        let img = try session.renderPreview(recipe: recipe, maxEdge: 1600)
        hiresTimes.append((CFAbsoluteTimeGetCurrent() - t0) * 1000.0)
        #expect(img.width == 1200)
    }
    hiresTimes.sort()
    let hiresP50 = hiresTimes[2]
    print(String(format: "[perf] Zero-copy 768px interactive scrub p50: %.2f ms | 1200px hi-res p50: %.2f ms", scrubP50, hiresP50))

    // Verify RAG reasoning + citations + per-action rationale.
    let aiResp = try session.proposeAiPlan(
        profile: "mock",
        model: nil,
        baseUrl: nil,
        apiKey: nil,
        sendPreview: false,
        prompt: "帮我调成王家卫港风复古霓虹",
        requestId: "swift-rag-1"
    )
    #expect(!aiResp.intentUnderstanding.isEmpty)
    #expect(!aiResp.knowledgeReferences.isEmpty)
    #expect(aiResp.knowledgeReferences[0].styleId == "wong-kar-wai-hk")
    #expect(aiResp.plan.operations.allSatisfy { ($0.reason ?? "").isEmpty == false })

    let applied = try session.applyPlan(aiResp.plan, strength: 0.85)
    #expect(applied.applied)
    #expect(applied.committedRevision == 1)

    // Verify full photographic analysis, broadcast scopes, and reference comparison over FFI.
    let analysisEnv = try session.analyze(recipe: applied.recipe, includeScopes: true)
    #expect(analysisEnv.analysis.tonal.zones.count == 11)
    #expect(analysisEnv.analysis.radar.count == 6)
    #expect(!analysisEnv.analysis.palette.isEmpty)
    #expect(analysisEnv.scopes?.waveformCols == 128)
    #expect(analysisEnv.scopes?.vectorscopeSize == 128)

    let cmpEnv = try session.compareReference(recipe: applied.recipe, referenceURL: demoURL, includeScopes: false)
    #expect(cmpEnv.diff.radarDeltas.count == 6)
    #expect(!cmpEnv.diff.highlights.isEmpty)

    let outTiff = tmp.appendingPathComponent("out.tif")
    let report = try session.export(to: outTiff, format: "tiff16", colorSpace: "srgb", quality: 92, maxEdge: 0)
    #expect(report.bytesWritten > 0)

    // Verify provider catalog, OAuth/Coding Plan metadata, auth statuses, and offline probe over FFI.
    let catalog = try RustSession.loadProviderCatalog()
    #expect(catalog.providers.contains { $0.id == "chatgpt-codex" && $0.supportsBrowserOAuth })
    #expect(catalog.providers.contains { $0.id == "github-copilot" && $0.supportsDeviceOAuth })
    #expect(catalog.providers.contains { $0.id == "glm-coding" && $0.category == "codingPlan" })
    #expect((catalog.advisories ?? []).contains { $0.id == "anthropic-claude-subscription" })

    let authEnv = try RustSession.loadAuthStatuses()
    #expect(authEnv.statuses.contains { $0.provider == "mock" && $0.authenticated })

    let probe = try RustSession.testProviderConnection(profile: "mock")
    #expect(probe.ok)
    #expect(probe.provider == "mock")

    // Verify BYOK request-path preview, '#' verbatim mode, API key mismatch hint, and local discovery.
    let preview = try RustSession.previewProviderConfig(
        profile: "custom",
        baseUrl: "https://proxy.example.com/custom#",
        apiKeyDraft: "sk-ant-api03-wrong"
    )
    #expect(preview.resolvedEndpoint == "https://proxy.example.com/custom")
    #expect(preview.keyHint != nil)

    let mockModels = try RustSession.discoverProviderModels(profile: "mock")
    #expect(mockModels.count == 1)

    let localRuntimes = try RustSession.discoverLocalRuntimes()
    #expect(localRuntimes.contains { $0.provider == "ollama" })
    #expect(localRuntimes.contains { $0.provider == "lmstudio" })
}
