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

    func testBilingualOfflineQualityCases() async throws {
        let inputs = try loadInputs()
        for test in inputs.cases {
            do {
                let issues = try await validate(test, inputs: inputs, configuration: ProviderConfiguration())
                XCTAssertTrue(issues.isEmpty, "\(test.id): \(issues.joined(separator: ", "))")
            } catch {
                XCTFail("\(test.id): \(error)")
            }
        }
    }

    func testProviderQualityReadiness() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AGENT_QA_PREFLIGHT"] == "1")
        let presets = try RustSession.loadProviders()
        for profile in Self.domesticProfiles {
            let preset = try XCTUnwrap(presets.first { $0.id == profile })
            let configuration = ProviderConfiguration(profile: profile, endpoint: preset.baseUrl)
            let available = try ProviderKeyStore().load(for: configuration)?.isEmpty == false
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

        let evidence = profile == "ollama" ? "loopback-substitute" : "live-provider"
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
        if profile == "ollama" {
            let endpoint = try XCTUnwrap(environment["AGENT_QA_STUB_URL"])
            let target = ProviderConfiguration(profile: profile, endpoint: endpoint, model: "ios-qa")
            try target.validate()
            guard ["127.0.0.1", "localhost"].contains(target.host.lowercased()) else {
                throw CheckFailure.consent
            }
            return target
        }

        guard Self.domesticProfiles.contains(profile) else { throw CheckFailure.consent }
        let preset = try XCTUnwrap(RustSession.loadProviders().first { $0.id == profile })
        let model = try XCTUnwrap(environment["AGENT_QA_MODEL"]?.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !model.isEmpty else { throw CheckFailure.consent }
        let configuration = ProviderConfiguration(profile: profile, endpoint: preset.baseUrl, model: model)
        try configuration.validate()
        guard try ProviderKeyStore().load(for: configuration)?.isEmpty == false else {
            throw ProviderConfigurationError.missingKey
        }
        return configuration
    }

    private func validate(_ test: Case, inputs: Inputs, configuration: ProviderConfiguration,
                          reviewDirectory: URL? = nil) async throws -> [String] {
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
        if configuration.isLocalAdvisor {
            approval = nil
        } else {
            guard let request = try model.prepareAgentRequest(configuration: configuration, language: language),
                  !request.attachPreview else { throw CheckFailure.consent }
            approval = request
        }
        model.send(configuration: configuration, language: language, approved: approval)
        let deadline = ContinuousClock.now + .seconds(configuration.isLocalAdvisor ? 8 : 65)
        while model.connectingTasks > 0 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        guard model.connectingTasks == 0 else {
            model.cancelRequest()
            throw CheckFailure.timedOut
        }
        guard let candidate = model.currentCandidate,
              candidate.generatedByAI == !configuration.isLocalAdvisor,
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
