import Foundation
@testable import LumaSwayCore
import Security
import Testing

@Test func swiftBridgeProControlsRagAndFastScrubBenchmark() throws {
    let schema = try RustSession.loadSchema()
    #expect(schema.controls.count >= 55)
    #expect(schema.presets.count == 100)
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
    #expect(aiResp.provider == "mock" && aiResp.sentImageBytes == 0)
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

    #if LUMASWAY_LOCAL_ADVISOR_ONLY
    // Catch an App Store target accidentally linked with the unrestricted Rust library.
    // A mock probe and an unknown profile cannot dispatch a real network request.
    try #require(throws: BridgeError.self) { try RustSession.testProviderConnection(profile: "mock") }
    #expect(throws: BridgeError.self) { try RustSession.discoverProviderModels(profile: "mock") }
    #expect(throws: BridgeError.self) { try RustSession.discoverLocalRuntimes() }
    for (profile, preview) in [("unavailable-provider", false), ("mock", true)] {
        do {
            _ = try session.proposeAiPlan(
                profile: profile, model: nil, baseUrl: nil, apiKey: nil, sendPreview: preview,
                prompt: "Protect highlights", requestId: "offline-boundary", classifyFailures: true
            )
            Issue.record("Unexpected provider or attachment accepted by the Mac App Store build")
        } catch let failure as AgentPlanFailure {
            #expect(failure.exitCode == 3 && failure.httpStatus == 0)
        }
    }
    #else
    // Verify provider catalog, OAuth/Coding Plan metadata, auth statuses, and offline probe over FFI.
    let catalog = try RustSession.loadProviderCatalog()
    #expect(catalog.providers.contains { $0.id == "openrouter" && $0.supportsBrowserOAuth })
    #expect(catalog.providers.allSatisfy { $0.policyStatus == "official" })
    #expect(catalog.providers.allSatisfy { $0.category != "webSubscriptionOAuth" })
    let plans = catalog.providers.filter(\.interactivePlan)
    #expect(plans.count == 10)
    for plan in plans {
        let path = try RustSession.previewProviderConfig(profile: plan.id, baseUrl: plan.baseUrl)
        #expect(path.resolvedEndpoint == plan.baseUrl + "/chat/completions")
        #expect(plan.acceptsApiKey && !plan.supportsBrowserOAuth && !plan.supportsDeviceOAuth)
    }
    let key = "sk-cp-synthetic"
    #expect(try RustSession.previewProviderConfig(profile: "minimax-plan", apiKeyDraft: key).keyHint == nil)
    #expect(try RustSession.previewProviderConfig(profile: "minimax", apiKeyDraft: key).keyHint != nil)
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
    #endif
}

#if !LUMASWAY_LOCAL_ADVISOR_ONLY
@Test @MainActor func providerCatalogDefaultsAndMacViewModelSafety() throws {
    let catalog = try RustSession.loadProviderCatalog()
    let byId = Dictionary(uniqueKeysWithValues: catalog.providers.map { ($0.id, $0) })

    for id in ["chatgpt-codex", "github-copilot", "kimi-code", "qwen-oauth", "glm-coding", "bailian-coding", "volcengine-coding"] {
        #expect(byId[id] == nil)
        #expect(catalog.advisories?.contains { $0.id == id && $0.policyStatus == "externalAgentOnly" } == true)
    }
    #expect(byId["glm"]?.defaultModel == "glm-4.6v")
    #expect(byId["minimax"]?.baseUrl == "https://api.minimax.cn/v1")
    #expect(byId["kimi-global"]?.baseUrl == "https://api.moonshot.ai/v1")
    #expect(byId["anthropic"]?.defaultModel == "claude-sonnet-5-5")
    #expect(byId["xai"]?.defaultModel == "grok-4.7")
    #expect(byId["groq"]?.defaultModel == "qwen/qwen3.8-27b")
    #expect(byId["deepseek"]?.supportsVision == false)

    // A previously configured subscription cannot be used to discover models.
    #expect(throws: BridgeError.self) {
        try RustSession.discoverProviderModels(profile: "chatgpt-codex")
    }

    // Switching providers in EditorViewModel clears stale customBaseUrl, customModelId, and preview toggle.
    let vm = EditorViewModel()
    vm.selectedProviderId = "custom"
    vm.customBaseUrl = "https://gateway.example.com/v1"
    vm.customModelId = "custom-vlm"
    vm.aiSendPreview = true

    vm.selectedProviderId = "deepseek"
    #expect(vm.customBaseUrl.isEmpty)
    #expect(vm.customModelId.isEmpty)
    #expect(vm.aiSendPreview == false)
}
#endif

@Test func keychainVaultEnforcesLocalOnlyNonSyncableStorageAndEndpointIsolation() {
    #expect(KeychainVault.sanitizeKey("  sk-demo-key-123 \n\t ") == "sk-demo-key-123")
    #expect(KeychainVault.sanitizeKey("   \n  ").isEmpty)

    let acctCoding = KeychainVault.accountIdentifier(
        forProvider: "glm-coding",
        endpoint: "https://open.bigmodel.cn/api/coding/paas/v4"
    )
    let acctOpen = KeychainVault.accountIdentifier(
        forProvider: "glm",
        endpoint: "https://open.bigmodel.cn/api/paas/v4"
    )
    #expect(acctCoding != acctOpen)
    #expect(acctCoding == "glm-coding|https://open.bigmodel.cn/api/coding/paas/v4")

    let attrs = KeychainVault.insertAttributes(
        keyData: Data("synthetic-secret".utf8),
        provider: "glm-coding",
        endpoint: "https://open.bigmodel.cn/api/coding/paas/v4"
    )
    let syncFlag = attrs[kSecAttrSynchronizable as String] as? Bool
    #expect(syncFlag == false)
    let accessible = attrs[kSecAttrAccessible as String] as? String
    #expect(accessible == (kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String))
}

@Test @MainActor func streamingTokenCallbackAndSessionTokenUsageAccounting() throws {
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("LumaSwayStreamTest-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let demoURL = tmp.appendingPathComponent("demo.png")
    let projDir = tmp.appendingPathComponent("demo.photoproj", isDirectory: true)
    try RustSession.createDemoPhoto(at: demoURL)
    let session = try RustSession.create(inputURL: demoURL, projectDir: projDir)

    final class ChunkCollector: @unchecked Sendable {
        let lock = NSLock()
        var chunks: [String] = []
        func append(_ chunk: String) {
            lock.lock()
            chunks.append(chunk)
            lock.unlock()
        }
    }
    let collector = ChunkCollector()
    let resp = try session.proposeAiPlan(
        profile: "mock",
        model: nil,
        baseUrl: nil,
        apiKey: nil,
        sendPreview: false,
        prompt: "柯达 Portra 400 暖胶片",
        requestId: "stream-test-1",
        onToken: { chunk in
            collector.append(chunk)
        }
    )
    #expect(!resp.plan.operations.isEmpty)
    #expect(!collector.chunks.isEmpty)
    #expect(!collector.chunks.joined().isEmpty)

    // Verify ViewModel session token accumulation and reset.
    let vm = EditorViewModel()
    #expect(vm.sessionTotalTokens == 0)
    vm.recordTokenUsage(TokenUsage(inputTokens: 400, outputTokens: 120, totalTokens: 520))
    #expect(vm.lastTokenUsage?.totalTokens == 520)
    #expect(vm.sessionInputTokens == 400)
    #expect(vm.sessionOutputTokens == 120)
    #expect(vm.sessionTotalTokens == 520)

    vm.recordTokenUsage(TokenUsage(inputTokens: 600, outputTokens: 180, totalTokens: 780))
    #expect(vm.lastTokenUsage?.totalTokens == 780)
    #expect(vm.sessionInputTokens == 1000)
    #expect(vm.sessionOutputTokens == 300)
    #expect(vm.sessionTotalTokens == 1300)

    vm.resetTokenUsageStats()
    #expect(vm.lastTokenUsage == nil)
    #expect(vm.sessionInputTokens == 0)
    #expect(vm.sessionOutputTokens == 0)
    #expect(vm.sessionTotalTokens == 0)
}
