import Foundation
@testable import LumaSwayCore
import Testing

#if !LUMASWAY_LOCAL_ADVISOR_ONLY
@Test func agentExamplesAreEditablePhotoRequestsInBothLanguages() {
    let chinese = AppStrings(.zhCN)
    let english = AppStrings(.en)
    #expect(chinese.editExamples.map(\.id) == english.editExamples.map(\.id))
    for strings in [chinese, english] {
        #expect(Set(strings.aiQuickChips).count == 6)
        for example in strings.editExamples {
            #expect(PhotoEditsOnly.allows(example.prompt, model: "deepseek-flash"))
        }
    }
}

@Test @MainActor func agentOffersConnectionsWithoutIssuingRequestsOrChangingDrafts() throws {
    let vm = EditorViewModel()
    #expect(vm.connectionHint == .offline)
    vm.prepareAIDraft("Grade this picture")
    vm.openConnectionChoices()
    #expect(vm.showSettingsSheet && vm.showingConnectionChoices && !vm.isGeneratingAI)
    vm.chooseModelProvider("glm-coding")
    #expect(vm.selectedProviderId == "mock")
    vm.chooseModelProvider("ollama")
    #expect(vm.connectionHint == .untested)
    #expect(!vm.aiSendPreview)
    #expect(vm.showSettingsSheet && !vm.showingConnectionChoices)
    vm.verifiedConnection = vm.currentConnection
    #expect(vm.connectionHint == nil)
    vm.customModelId = "new-model"
    #expect(vm.connectionHint == .untested)
    vm.chooseModelProvider("custom")
    #expect(vm.connectionHint == .missing)
    #expect(vm.aiPrompt == "Grade this picture")
}

@Test @MainActor func agentPlansKeepPhotoConsentBoundToEachProfile() throws {
    let vm = EditorViewModel()
    vm.providers = try RustSession.loadProviders()
    let plans = vm.providers.filter(\.interactivePlan)
    #expect(plans.count == 10)
    for plan in plans {
        vm.chooseModelProvider(plan.id)
        #expect(vm.usingInteractivePlan && !vm.aiSendPreview)
        #expect(vm.currentConnection.endpoint == plan.baseUrl)
        #expect(vm.canSendPhoto == plan.supportsVision)
        vm.aiSendPreview = vm.canSendPhoto
    }
    vm.chooseModelProvider("minimax-plan")
    vm.aiSendPreview = true
    vm.customModelId = "another-model"
    #expect(!vm.canSendPhoto && !vm.aiSendPreview)
}

@Test @MainActor func agentPhotosRequireSelectedModelEvidence() throws {
    let vm = EditorViewModel()
    vm.providers = try RustSession.loadProviders()
    vm.selectedProviderId = "glm"
    #expect(vm.canSendPhoto && !vm.aiSendPreview)
    vm.aiSendPreview = true
    vm.customModelId = "unknown-vision"
    #expect(!vm.canSendPhoto && !vm.aiSendPreview)
    vm.imageInputModels = [.init(declaredImageInput: true, id: vm.customModelId, supportsVision: true)]
    #expect(vm.canSendPhoto)
    vm.aiSendPreview = true
    vm.selectedProviderId = "custom"
    #expect(!vm.canSendPhoto && !vm.aiSendPreview)
}

@Test func hostConfigurationsArePublicAndRestrictMCP() throws {
    for acp in [false, true] {
        let text = try ExternalAgentBridge.configuration(acp: acp)
        let config = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: [String: [String: Any]]])
        #expect(config.count == 1)
        let server = try #require(config[acp ? "agent_servers" : "mcpServers"]?["lumasway"])
        let expected: Set<String> = acp ? ["command", "args", "type"] : ["command", "args"]
        #expect(Set(server.keys) == expected)
        if acp { #expect(server["type"] as? String == "custom") }
        #expect(server["command"] as? String == "/Applications/LumaSway.app/Contents/Helpers/lumasway")
        #expect(server["args"] as? [String] == (acp ? ["acp"] : ["mcp", "--catalog-only"]))
    }
}
#endif

@Test func agentHandoffRejectsPathsMalformedValuesAndArbitraryText() throws {
    let controls = try RustSession.loadSchema().controls
    for operation in [#"{"op":"set","id":"look.mask","value":1}"#,
                      #"{"op":"set","id":"metadata.exif","value":{}}"#,
                      #"{"op":"set","id":"geometry.crop","value":{"path":"bad"}}"#,
                      #"{"op":"set","id":"curve.master","value":["private"]}"#,
                      #"{"op":"set","id":"light.exposure","value":"/private/location"}"#] {
        #expect(throws: BridgeError.self) {
            try ExternalAgentBridge.readProposal("{\"operations\":[\(operation)]}", controls: controls, language: .en)
        }
    }
}

@Test @MainActor func externalResultIsReboundToTheOpenPhotoAndValidatedBeforePreview() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    let limit = ContinuousClock.now + .seconds(15)
    while vm.isOpening, ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(20)) }
    let project = try #require(vm.inspect)
    let demo = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(demo.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: demo) }
    vm.prepareAIDraft("Use the reference")
    #if LUMASWAY_LOCAL_ADVISOR_ONLY
    #expect(vm.aiPrompt.isEmpty && !vm.showingConnectionChoices && !vm.isGeneratingAI)
    #else
    vm.requestAiProposal()
    #expect(vm.showingConnectionChoices && !vm.isGeneratingAI && vm.activeTurnId == nil)
    #endif
    await #expect(throws: BridgeError.self) {
        try await vm.learnPreset(.external(#"{"operations":[{"op":"set","id":"light.exposure","value":99}]}"#))
    }
    #expect(vm.activeTurnId == nil && vm.inspect?.currentRevision == project.currentRevision)
    try await vm.learnPreset(.external(#"{"assetId":"foreign","requestId":"foreign","operations":[{"op":"set","id":"light.exposure","value":0.3,"reason":"private"}]}"#))
    let turn = try #require(vm.activeTurn)
    #expect(turn.plan.assetId == project.assetId && turn.id != "foreign")
    #expect(turn.plan.operations.first?.reason == nil)
    #expect(vm.draftRecipe.lightExposure == 0.3 && vm.inspect == project)
    let preview = try #require(vm.lastAgentSteps)
    #expect(!preview.applied && preview.steps.first?.id == "light.exposure")
    #expect(AgentStepRecord.read(project) == preview)
    vm.applyTurn(id: turn.id)
    let applied = try #require(AgentStepRecord.read(project))
    #expect(applied.applied && applied.steps == preview.steps)
    vm.clearAgentThread()
    #expect(vm.lastAgentSteps == nil && AgentStepRecord.read(project) == nil)
    #expect(vm.canAdjust && vm.inspect?.recipe.lightExposure == 0.3)
    vm.undo()
    #expect(vm.draftRecipe == project.recipe)
}

@Test func agentRejectsCommonCredentialPastesBeforeComposing() {
    let sample = String(repeating: "z", count: 20)
    for prefix in ["sk-", "ghp_", "Authorization: Bearer ", "access_token=", "apiKey: "] {
        #expect(AgentInput.looksSensitive(prefix + sample))
    }
    #expect(AgentInput.looksSensitive(String(repeating: "a", count: 32) + "." + sample))
    #expect(!AgentInput.looksSensitive("曝光 +0.3，高光 -20，低调黑白"))
    #expect(!AgentInput.looksSensitive("More contrast and sky-blue tones"))
}


@Test @MainActor func agentPreviewSupportsLocalPointAndGeometry() async throws {
    let vm = EditorViewModel()
    vm.loadBuiltInDemo()
    let limit = ContinuousClock.now + .seconds(15)
    while vm.isOpening, ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(20)) }
    let project = try #require(vm.inspect)
    let demo = URL(fileURLWithPath: project.projectPath).deletingLastPathComponent()
    try #require(demo.lastPathComponent.hasPrefix("LumaSwayDemo-"))
    defer { try? FileManager.default.removeItem(at: demo) }
    try await vm.learnPreset(.external(#"""
    {"operations":[
        {"op":"set","id":"local.2.enabled","value":1},
        {"op":"set","id":"local.2.exposure","value":0.35},
        {"op":"set","id":"point.3.hue","value":15},
        {"op":"set","id":"geometry.flipH","value":true},
        {"op":"set","id":"geometry.crop","value":{"x":0.05,"y":0.05,"width":0.9,"height":0.9}},
        {"op":"reset","id":"curve.master"}
    ]}
    """#))
    let turn = try #require(vm.activeTurn)
    #expect(turn.enabledOperationIds.count == 6)
    #expect(vm.draftRecipe.geometryFlipH && vm.draftRecipe[point: 3].hue == 15)
    #expect(vm.inspect == project)
    vm.applyTurn(id: turn.id)
    #expect(vm.inspect?.currentRevision == 1)
    vm.undo()
    #expect(vm.draftRecipe == project.recipe)
}

#if !LUMASWAY_LOCAL_ADVISOR_ONLY
@Test @MainActor func agentRestoresSavedDestinationWithoutGrantingPhotoAccess() throws {
    let suite = "test.agent." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let vm = EditorViewModel()
    vm.selectedProviderId = "huggingface"
    vm.customModelId = "example/compact"
    vm.aiSendPreview = true
    vm.rememberConnection(in: defaults)
    let restored = EditorViewModel()
    restored.restoreConnection(from: defaults)
    #expect(restored.currentConnection == vm.currentConnection)
    #expect(!restored.aiSendPreview && restored.verifiedConnection == nil)
    restored.forgetConnection(in: defaults)
    #expect(defaults.persistentDomain(forName: suite)?.isEmpty ?? true)
    vm.selectedProviderId = "custom"
    vm.customModelId = "example"
    vm.customBaseUrl = "https://example.invalid/api?token=private"
    vm.rememberConnection(in: defaults)
    #expect(defaults.persistentDomain(forName: suite)?.isEmpty ?? true)
}
#endif
