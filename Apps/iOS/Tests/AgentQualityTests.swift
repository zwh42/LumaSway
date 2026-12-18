import CryptoKit
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import LumaSway

@MainActor final class AgentQualityTests: XCTestCase {
    private static let domesticProfiles = ["glm", "deepseek", "minimax", "kimi"]

    private struct Case: Decodable {
        struct Check: Decodable {
            enum Direction: String, Decodable { case increase, decrease, unchanged }
            let control: String
            let direction: Direction
            let maximumChange: Double?
        }
        let id: String
        let locale: String
        let prompt: String
        let checks: [Check]
        let seed: [EditOperationPayload]?
        let monochrome: Bool?
    }

    private struct Inputs {
        let cases: [Case]
        let photo: URL
        let originalDigest: SHA256.Digest
        let schema: SchemaDocument
    }

    private struct Outcome: Encodable {
        let id: String
        let mechanicalIssue: String?
        let directionIssues: [String]?
    }

    private struct Report: Encodable {
        let schemaVersion = 1
        let inputMode = "summary"
        let sourceSHA256: String
        let provider: String
        let model: String
        let evidence: String
        let elapsedSeconds: TimeInterval
        let completedAt: Date
        let outcomes: [Outcome]
    }

    private enum CheckFailure: String, Error {
        case consent, timedOut, candidate, preview, commit, sourceChanged, reviewImage, fixtureOrStorage
    }

    /// The loopback provider derives operations from the actual prompt. Compare
    /// against the independent Swift schema to catch omissions at either boundary.
    func testEveryApplicableAgentControl() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let endpoint = env["AGENT_QA_STUB_URL"] else { throw XCTSkip("Start test_ios_provider_stub.py") }
        let configuration = ProviderConfiguration(profile: "ollama", endpoint: endpoint, model: "ios-qa")
        guard configuration.host == "127.0.0.1" else { throw CheckFailure.consent }
        let inputs = try loadInputs()
        let raw = URL.documentsDirectory.appending(path: "LumaSway QA/arw-sony-a7c2-aps-c.arw")
        var photos = [inputs.photo]
        if env["AGENT_QA_RAW"] == "1" { photos.append(raw) }
        var seen = Set<String>()
        for photo in photos {
            let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let library = ProjectLibrary(root: root)
            let project = try library.create(from: photo)
            let lut = root.appending(path: "private-look.cube")
            try "LUT_3D_SIZE 2\n0.02 0.02 0.05\n1 0.02 0.03\n0.02 1 0.05\n1 1 0.05\n0.02 0.02 0.96\n1 0.02 0.96\n0.02 1 0.96\n1 1 0.96\n"
                .write(to: lut, atomically: true, encoding: .utf8)
            _ = try project.session.importLut(cubeURL: lut)
            let file = root.appending(path: "private-mask.png")
            // Match the oriented 3:2 Sony frame or the 4:5 bundled JPEG.
            let (width, height) = photo == raw ? (3, 2) : (4, 5)
            let pixels = try XCTUnwrap(CGDataProvider(data: Data(repeating: 180, count: width * height) as CFData))
            let gray = try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: pixels,
                                            decode: nil, shouldInterpolate: false, intent: .defaultIntent))
            try writePNG(gray, to: file)
            let mask = try project.session.importMask(at: file)
            let model = EditorModel(try library.open(project: project.project), schema: inputs.schema, library: library)
            let before = model.info
            XCTAssertEqual(before.isRaw, photo == raw)
            model.mode = .chat
            model.prompt = "QA catalog EXIF artist QA-Test"
            let approval = try XCTUnwrap(model.prepareAgentRequest(configuration: configuration, language: .en))
            model.send(configuration: configuration, language: .en, approved: approval)
            let deadline = ContinuousClock.now + .seconds(60)
            while model.connectingTasks > 0 && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(25))
            }
            let candidate = try XCTUnwrap(model.currentCandidate)
            let expected = Set(inputs.schema.controls.filter {
                $0.applicability == "all" || $0.applicability == (before.isRaw ? "rawOnly" : "rasterOnly")
            }.map(\.id))
            let actual = Set(candidate.plan.operations.map(\.controlId))
            XCTAssertEqual(actual, expected)
            XCTAssertEqual(candidate.plan.operations.count, expected.count)
            seen.formUnion(actual)
            let followUp = AgentRequest.Proposal(candidate, masks: before.masks)
            XCTAssertFalse(followUp.operations.contains { $0.controlId == "metadata.exif" })
            XCTAssertEqual(followUp.operations.first { $0.controlId == "look.mask" }?.value,
                           .object(["number": .number(1), "inverted": .bool(true)]))
            let first = try XCTUnwrap(candidate.plan.operations.first)
            model.toggleOperation(first)
            XCTAssertEqual(model.currentCandidate?.filteredPlan.operations.count, expected.count - 1)
            model.toggleOperation(first)
            model.updateStrength(0.5)
            await model.render(model.previewRequest)
            XCTAssertTrue(model.canApplyPreview)
            XCTAssertEqual(try project.session.inspect().project.currentRevision, 0)
            model.updateStrength(1)
            await model.render(model.previewRequest)
            XCTAssertTrue(model.canApplyPreview)
            await model.commitPreview()
            XCTAssertEqual(model.info.currentRevision, 1)
            let applied = model.info.recipe
            XCTAssertEqual(applied.lookMask?.sha256, mask.sha256)
            XCTAssertEqual(applied.lookMask?.inverted, true)
            XCTAssertEqual(applied.lookLut?.sha256, before.luts.first?.sha256)
            var options = ExportOptions()
            options.longestEdge = 640
            let output = try await model.export(options)
            XCTAssertNotNil(CGImageSourceCreateWithURL(output.file as CFURL, nil))
            await model.undo()
            XCTAssertEqual(model.info.recipe, before.recipe)
            await model.redo()
            XCTAssertEqual(model.info.recipe, applied)
            let original = project.project.directory.appending(path: before.originalPath)
            XCTAssertEqual(try Data(contentsOf: original), try Data(contentsOf: photo))
            await model.finishThumbnailUpdate()
        }
        if photos.count == 2 { XCTAssertEqual(seen, Set(inputs.schema.controls.map(\.id))) }
    }

    func testBilingualOfflineQualityCases() async throws {
        let inputs = try loadInputs()
        for test in inputs.cases {
            do {
                let issues = try await validate(test, inputs: inputs, configuration: ProviderConfiguration(profile: "mock"))
                XCTAssertTrue(issues.isEmpty, "\(test.id): \(issues.joined(separator: ", "))")
            } catch {
                XCTFail("\(test.id): \(error)")
            }
        }
    }

    func testBilingualLocalVisionWithApprovedPreview() async throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["AGENT_QA_LOCAL_VISION"] == "1")
        var configuration = try providerConfiguration(profile: "lmstudio", environment: environment)
        let models = try await AgentConnection().models(configuration, draft: "", language: .en, grant: AgentAccess.generation)
        configuration.updateImageInput(from: models)
        configuration.setPhotoPermission(true)
        XCTAssertTrue(configuration.canAttachPhoto)
        let inputs = try loadInputs()
        let cases = inputs.cases.filter { $0.monochrome == true }
        XCTAssertEqual(Set(cases.map(\.locale)), ["en", "zh-CN"])
        XCTAssertEqual(cases.count, 2)
        let output = URL.documentsDirectory.appending(path: "LumaSway QA/Agent Reviews")
            .appending(path: UUID().uuidString.lowercased(), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for test in cases {
            do {
                let issues = try await validate(test, inputs: inputs, configuration: configuration,
                                                reviewDirectory: output.appending(path: test.id), attachApprovedPreview: true)
                XCTAssertTrue(issues.isEmpty, "\(test.id): \(issues.joined(separator: ", "))")
            } catch {
                XCTFail("\(test.id): \(error)")
            }
        }
        print("AGENT VISION REVIEW \(output.lastPathComponent) local-vision")
    }

    func testProviderQualityReadiness() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AGENT_QA_PREFLIGHT"] == "1")
        let presets = try RustSession.loadProviders()
        for profile in Self.domesticProfiles {
            let preset = try XCTUnwrap(presets.first { $0.id == profile })
            let configuration = ProviderConfiguration(profile: profile, endpoint: preset.baseUrl)
            let available = ProviderKeyStore().contains(for: configuration)
            print("AGENT QA KEY \(profile) \(available ? "configured" : "missing")")
            XCTAssertTrue(available, "Save the \(profile) key in Agent settings for the preset endpoint.")
        }
    }

    func testBilingualProviderQualityCases() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let profile = environment["AGENT_QA_PROFILE"], !profile.isEmpty else {
            throw XCTSkip("Set the QA provider before running this opt-in test.")
        }
        let configuration = try providerConfiguration(profile: profile, environment: environment)
        let inputs = try loadInputs()
        let output = URL.documentsDirectory
            .appending(path: "LumaSway QA/Agent Reviews")
            .appending(path: UUID().uuidString.lowercased(), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let started = Date()
        var outcomes: [Outcome] = []

        for test in inputs.cases {
            do {
                let issues = try await validate(test, inputs: inputs, configuration: configuration,
                                                reviewDirectory: output.appending(path: test.id))
                outcomes.append(Outcome(id: test.id, mechanicalIssue: nil, directionIssues: issues))
            } catch {
                let failure = (error as? CheckFailure) ?? .fixtureOrStorage
                outcomes.append(Outcome(id: test.id, mechanicalIssue: failure.rawValue, directionIssues: nil))
            }
        }

        let evidence = switch profile {
        case "ollama": "loopback-substitute"
        case "lmstudio" where environment["AGENT_QA_REPLAY"] == "1": "local-inference-replay"
        case "lmstudio": "local-inference"
        default: "live-provider"
        }
        let report = Report(
            sourceSHA256: inputs.originalDigest.map { String(format: "%02x", $0) }.joined(),
            provider: profile, model: configuration.model, evidence: evidence,
            elapsedSeconds: Date().timeIntervalSince(started), completedAt: Date(), outcomes: outcomes
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(report).write(to: output.appending(path: "quality.json"), options: .atomic)
        print("AGENT QUALITY REVIEW \(output.lastPathComponent) \(evidence)")

        for outcome in outcomes {
            if let issue = outcome.mechanicalIssue {
                XCTFail("\(outcome.id): \(issue)")
            } else if evidence == "loopback-substitute" {
                XCTAssertEqual(outcome.directionIssues, [], outcome.id)
            }
        }
    }

    func testLocalInferenceStopAndRetry() async throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["AGENT_QA_PROFILE"] == "lmstudio")
        let configuration = try providerConfiguration(profile: "lmstudio", environment: environment)
        let inputs = try loadInputs()
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        let project = try library.create(from: inputs.photo)
        let model = EditorModel(project, schema: inputs.schema, library: library)
        let prompt = try XCTUnwrap(inputs.cases.first { $0.id == "lift-en" }).prompt

        model.mode = .chat
        model.prompt = prompt
        let firstApproval = try XCTUnwrap(model.prepareAgentRequest(configuration: configuration, language: .en))
        model.send(configuration: configuration, language: .en, approved: firstApproval)
        XCTAssertEqual(model.connectingTasks, 1)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(model.connectingTasks, 1, "Stop should run while the model request is in flight.")
        model.cancelRequest()
        XCTAssertEqual(model.prompt, prompt)
        XCTAssertNil(model.currentCandidate)

        model.mode = .adjust
        model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.15)), label: "Exposure")
        await model.render(model.previewRequest)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 1)
        await model.finishThumbnailUpdate()

        model.mode = .chat
        model.send(configuration: configuration, language: .en, approved: firstApproval)
        XCTAssertEqual(model.prompt, prompt)
        XCTAssertNotNil(model.providerIssue)

        // Let the first request drain before retrying against a single-slot inference server.
        try await waitForLocalInference(model)
        XCTAssertTrue(model.turns.isEmpty, "A stopped response must not stage a proposal.")
        XCTAssertNil(model.currentCandidate)
        let freshApproval = try XCTUnwrap(model.prepareAgentRequest(configuration: configuration, language: .en))
        XCTAssertNotEqual(freshApproval.id, firstApproval.id)
        XCTAssertEqual(freshApproval.revision, 1)
        model.send(configuration: configuration, language: .en, approved: freshApproval)

        try await waitForLocalInference(model)
        XCTAssertEqual(model.turns.count, 1)
        let candidate = try XCTUnwrap(model.currentCandidate)
        XCTAssertEqual(candidate.plan.baseRevision, 1)
        XCTAssertEqual(candidate.state, .staged)
        await model.render(model.previewRequest)
        XCTAssertTrue(model.canApplyPreview)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 2)
        await model.finishThumbnailUpdate()
        let original = project.project.directory.appending(path: model.info.originalPath)
        XCTAssertEqual(SHA256.hash(data: try Data(contentsOf: original)), inputs.originalDigest)
    }

    private func waitForLocalInference(_ model: EditorModel) async throws {
        let deadline = ContinuousClock.now + .seconds(65)
        while model.connectingTasks > 0 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(model.connectingTasks, 0)
    }

    private func loadInputs() throws -> Inputs {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "agent-quality-cases", withExtension: "json"))
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: fixture))
        XCTAssertEqual(cases.count, 20)
        XCTAssertEqual(Set(cases.map(\.id)).count, 20)
        XCTAssertEqual(cases.filter { $0.locale == "zh-CN" }.count, 10)
        XCTAssertEqual(cases.filter { $0.locale == "en" }.count, 10)
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let digest = SHA256.hash(data: try Data(contentsOf: photo))
        return Inputs(cases: cases, photo: photo, originalDigest: digest, schema: try RustSession.loadSchema())
    }

    private func providerConfiguration(profile: String, environment: [String: String]) throws -> ProviderConfiguration {
        if profile == "ollama" || profile == "lmstudio" {
            let endpoint = try XCTUnwrap(environment[profile == "ollama" ? "AGENT_QA_STUB_URL" : "AGENT_QA_LOCAL_URL"])
            let model = profile == "ollama" ? "ios-qa" : try requiredModel(environment)
            let target = ProviderConfiguration(profile: profile, endpoint: endpoint, model: model)
            try target.validate()
            guard ["127.0.0.1", "localhost"].contains(target.host.lowercased()) else {
                throw CheckFailure.consent
            }
            return target
        }

        guard Self.domesticProfiles.contains(profile) else { throw CheckFailure.consent }
        let preset = try XCTUnwrap(RustSession.loadProviders().first { $0.id == profile })
        let model = try requiredModel(environment)
        let configuration = ProviderConfiguration(profile: profile, endpoint: preset.baseUrl, model: model)
        try configuration.validate()
        guard ProviderKeyStore().contains(for: configuration) else {
            throw ProviderConfigurationError.missingKey
        }
        return configuration
    }

    private func requiredModel(_ environment: [String: String]) throws -> String {
        let model = try XCTUnwrap(environment["AGENT_QA_MODEL"]?.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !model.isEmpty else { throw CheckFailure.consent }
        return model
    }

    private func validate(_ test: Case, inputs: Inputs, configuration: ProviderConfiguration,
                          reviewDirectory: URL? = nil, attachApprovedPreview: Bool = false) async throws -> [String] {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        var project = try library.create(from: inputs.photo)
        if let seed = test.seed {
            let plan = EditPlanPayload(schemaVersion: 1, assetId: project.inspection.project.assetId,
                                       baseRevision: 0, requestId: "seed", summary: nil, intentUnderstanding: nil,
                                       operations: seed)
            _ = try project.session.applyPlan(plan)
            project = try library.open(project: project.project)
        }

        let model = EditorModel(project, schema: inputs.schema, library: library)
        model.mode = .chat
        model.prompt = test.prompt
        let language = try XCTUnwrap(AppLanguage(rawValue: test.locale))
        let approval: AgentRequest?
        if configuration.isUnconfigured {
            approval = nil
        } else {
            if attachApprovedPreview {
                let summary = try XCTUnwrap(model.prepareAgentRequest(configuration: configuration, language: language))
                XCTAssertFalse(summary.attachPreview)
                model.discardApproval(summary.id)
                model.sendPhoto = true
                let cancelled = try XCTUnwrap(model.prepareAgentRequest(configuration: configuration, language: language))
                XCTAssertTrue(cancelled.attachPreview)
                model.discardApproval(cancelled.id)
                model.send(configuration: configuration, language: language, approved: cancelled)
                guard model.connectingTasks == 0, model.currentCandidate == nil, model.providerIssue != nil else {
                    throw CheckFailure.consent
                }
            }
            guard let request = try model.prepareAgentRequest(configuration: configuration, language: language),
                  request.attachPreview == attachApprovedPreview else { throw CheckFailure.consent }
            approval = request
        }
        if configuration.isUnconfigured { try model.stageTestCandidate(test.prompt) }
        else { model.send(configuration: configuration, language: language, approved: approval) }
        if attachApprovedPreview { XCTAssertFalse(model.sendPhoto) }
        let deadline = ContinuousClock.now + .seconds(configuration.isUnconfigured ? 8 : 65)
        while model.connectingTasks > 0 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        guard model.connectingTasks == 0 else {
            model.cancelRequest()
            throw CheckFailure.timedOut
        }
        guard let candidate = model.currentCandidate,
              candidate.generatedByAI == !configuration.isUnconfigured,
              candidate.provider == configuration.profile,
              !candidate.plan.operations.isEmpty, candidate.state == .staged,
              try project.session.inspect().project.currentRevision == candidate.plan.baseRevision else {
            throw CheckFailure.candidate
        }

        if let reviewDirectory {
            try FileManager.default.createDirectory(at: reviewDirectory, withIntermediateDirectories: false)
            model.comparison = .before
            let before = model.previewRequest
            await model.render(before)
            guard model.lastRenderedRequest == before else { throw CheckFailure.preview }
            try writePNG(model.displayFrame.image, to: reviewDirectory.appending(path: "before.png"))
            model.comparison = .result
        }
        await model.render(model.previewRequest)
        guard model.canApplyPreview else { throw CheckFailure.preview }
        let issues = try directions(for: test, frame: model.displayFrame)
        if let reviewDirectory {
            try writePNG(model.displayFrame.image, to: reviewDirectory.appending(path: "after.png"))
        }

        await model.commitPreview()
        let stored = try project.session.inspect().project
        guard stored.currentRevision == candidate.plan.baseRevision + 1 else { throw CheckFailure.commit }
        let original = project.project.directory.appending(path: stored.originalPath)
        guard SHA256.hash(data: try Data(contentsOf: original)) == inputs.originalDigest else {
            throw CheckFailure.sourceChanged
        }
        return issues
    }

    private func directions(for test: Case, frame: EditorFrame) throws -> [String] {
        var issues = test.checks.compactMap { check -> String? in
            let change = frame.changes.first { $0.id == check.control }
            if check.direction == .unchanged {
                return change == nil ? nil : "\(check.control) changed"
            }
            guard let change, case .number(let before) = change.before, case .number(let after) = change.after else {
                return "\(check.control) was not adjusted"
            }
            if let maximum = check.maximumChange, abs(after - before) > maximum + 1e-9 {
                return "\(check.control) changed by more than \(maximum)"
            }
            let matched = check.direction == .increase ? after > before : after < before
            return matched ? nil : "\(check.control) moved in the opposite direction"
        }
        if test.monochrome == true, try monochromeChannelSpread(frame.image) > 2 {
            issues.append("Monochrome RGB channel spread exceeded 2")
        }
        return issues
    }

    private func monochromeChannelSpread(_ image: CGImage) throws -> Int {
        let pixels = try XCTUnwrap(image.dataProvider?.data)
        let bytes = try XCTUnwrap(CFDataGetBytePtr(pixels))
        var maximumGap = 0
        for y in stride(from: 0, to: image.height, by: 7) {
            for x in stride(from: 0, to: image.width, by: 7) {
                let offset = y * image.bytesPerRow + x * 4
                let r = Int(bytes[offset]), g = Int(bytes[offset + 1]), b = Int(bytes[offset + 2])
                maximumGap = max(maximumGap, max(r, g, b) - min(r, g, b))
            }
        }
        return maximumGap
    }

    private func writePNG(_ image: CGImage, to output: URL) throws {
        guard let encoder = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw CheckFailure.reviewImage }
        CGImageDestinationAddImage(encoder, image, nil)
        guard CGImageDestinationFinalize(encoder) else { throw CheckFailure.reviewImage }
    }
}
