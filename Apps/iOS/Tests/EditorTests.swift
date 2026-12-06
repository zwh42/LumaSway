import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import XCTest
@testable import LumaSway

@MainActor final class EditorTests: XCTestCase {
    private func temporaryLibrary() -> (URL, ProjectLibrary) {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        return (root, ProjectLibrary(root: root))
    }

    func testCancelledImportLeavesLibraryReadyToRetry() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let opener = ProjectOpener(library: library)
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let request = Task { try await opener.importFile(photo, scoped: false) }
        request.cancel()
        do {
            _ = try await request.value
            XCTFail("The cancelled import should not create a project.")
        } catch is CancellationError {
            XCTAssertTrue(try library.list().isEmpty)
        }
        let project = try await opener.importFile(photo, scoped: false)
        XCTAssertEqual(try library.list().map(\.id), [project.project.id])
        await opener.discardImport(project.project)
        XCTAssertTrue(try library.list().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.project.thumbnail.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: photo.path))
    }

    func testMomentaryOriginalRestoresManualPreviewAndHistogram() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: source)
        let editor = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let exposure = try XCTUnwrap(editor.activeControl)
        editor.showsHistogram = true
        editor.setNumber(0.8, for: exposure, language: .en)
        await editor.render(editor.previewRequest)
        let draft = try XCTUnwrap(editor.manualDraft)
        let edited = try XCTUnwrap(editor.displayFrame.stats)
        XCTAssertTrue(editor.canApplyPreview)

        editor.isHoldingOriginal = true
        await editor.render(editor.previewRequest)
        XCTAssertEqual(editor.displayedComparison, .original)
        XCTAssertEqual(editor.comparison, .result)
        XCTAssertEqual(editor.previewRequest.source, .recipe(.neutral))
        XCTAssertEqual(editor.manualDraft, draft)
        XCTAssertFalse(editor.canApplyPreview)
        let original = try XCTUnwrap(editor.displayFrame.stats)
        XCTAssertNotEqual(original.histogramLuma32, edited.histogramLuma32)

        editor.isHoldingOriginal = false
        await editor.render(editor.previewRequest)
        XCTAssertEqual(editor.displayedComparison, .result)
        XCTAssertEqual(editor.displayFrame.stats?.histogramLuma32, edited.histogramLuma32)
        XCTAssertEqual(editor.manualDraft, draft)
        XCTAssertTrue(editor.canApplyPreview)
        XCTAssertEqual(try project.session.inspect().project.currentRevision, 0)
    }

    func testCurvesUseUpstreamHistogramAndCommitOneRevision() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        model.showAdvanced = true
        model.selectControl(CurveChannel.master.controlId)
        let beforeMaster = model.curveInputRecipe(.master)
        let master = [[0.0, 0.0], [0.5, 0.3], [1.0, 1.0]]
        let red = [[0.0, 0.0], [0.5, 0.6], [1.0, 1.0]]

        func stage(_ channel: CurveChannel, points: [[Double]]) {
            let value = JSONValue.array(points.map { .array($0.map(JSONValue.number)) })
            model.stage(EditOperationPayload(op: "set", id: channel.controlId, value: value), label: "Curves")
        }

        stage(.master, points: master)
        XCTAssertEqual(model.curveInputRecipe(.master), beforeMaster)
        model.selectControl(CurveChannel.red.controlId)
        stage(.red, points: red)
        let beforeRed = model.curveInputRecipe(.red)
        XCTAssertEqual(beforeRed.curveMaster, master)
        XCTAssertEqual(beforeRed.curveRed, EditRecipe.neutral.curveRed)
        XCTAssertEqual(model.curvePoints(.master), master)
        XCTAssertEqual(model.curvePoints(.red), red)
        let masterHistogram = await model.curveInputStats(beforeMaster)
        let redHistogram = await model.curveInputStats(beforeRed)
        XCTAssertNotNil(masterHistogram)
        XCTAssertNotNil(redHistogram)
        XCTAssertNotEqual(masterHistogram?.histogramR32, redHistogram?.histogramR32)

        await model.render(model.previewRequest)
        await model.commitPreview()
        let committed = try project.session.inspect().project
        XCTAssertEqual(committed.currentRevision, 1)
        XCTAssertEqual(committed.recipe.curveMaster, master)
        XCTAssertEqual(committed.recipe.curveRed, red)
    }

    func testContinuousAdjustmentsPresentFramesBeforeTheGestureEnds() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        model.interactive = true
        model.showsHistogram = true
        var renderTask: Task<Void, Never>?
        var lastFrame: PreviewRequest?
        var displayedFrames = 0

        for index in 1...32 {
            renderTask?.cancel()
            model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(Double(index) / 40)),
                        label: "Exposure")
            let request = model.previewRequest
            renderTask = Task { await model.render(request) }
            try await Task.sleep(for: .milliseconds(10))
            if let rendered = model.lastRenderedRequest, rendered != lastFrame {
                lastFrame = rendered
                displayedFrames += 1
            }
        }
        renderTask?.cancel()
        XCTAssertGreaterThanOrEqual(displayedFrames, 3)
        XCTAssertEqual(model.info.currentRevision, 0)

        model.interactive = false
        let settled = model.previewRequest
        await model.render(settled)
        XCTAssertEqual(model.lastRenderedRequest, settled)
        XCTAssertEqual(model.displayFrame.stats?.histogramR32.count, 32)
        XCTAssertTrue(model.canApplyPreview)
    }

    func testPortableProjectHistogramAndStaleProposal() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let source = try Data(contentsOf: photo)
        let project = try library.create(from: photo)
        let info = project.inspection.project
        XCTAssertEqual(info.classification, "raster")
        XCTAssertEqual(info.originalSha256, SHA256.hash(data: source).map { String(format: "%02x", $0) }.joined())
        let portable = project.project.directory.appending(path: info.originalPath)
        XCTAssertEqual(try Data(contentsOf: portable), source)

        let frame = try project.session.renderFrame(recipe: info.recipe, maxEdge: 320, includeStats: true)
        let histogram = try XCTUnwrap(frame.stats)
        XCTAssertEqual(histogram.width, UInt32(frame.image.width))
        XCTAssertEqual(histogram.histogramR32.count, 32)
        XCTAssertEqual(histogram.histogramR32.reduce(0, +), 1, accuracy: 0.001)

        let draft = EditPlanPayload(schemaVersion: 1, assetId: info.assetId, baseRevision: 0,
                                    requestId: UUID().uuidString, summary: "Exposure", intentUnderstanding: nil,
                                    operations: [EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.6))])
        let first = try project.session.previewPlan(draft, strength: 1)
        let brighter = try project.session.renderFrame(recipe: first.recipe, maxEdge: 320, includeStats: true)
        XCTAssertGreaterThan(try XCTUnwrap(brighter.stats).lumaP50, histogram.lumaP50)
        XCTAssertEqual(try project.session.inspect().project.currentRevision, 0)
        XCTAssertEqual(try project.session.applyPlan(draft).committedRevision, 1)
        XCTAssertThrowsError(try project.session.previewPlan(draft, strength: 0.5))
        XCTAssertThrowsError(try project.session.proposeAiPlan(profile: "mock", model: nil, baseUrl: nil, apiKey: nil,
            sendPreview: false, prompt: "Brighten", requestId: UUID().uuidString, expectedAssetId: info.assetId, expectedRevision: 0))
        let resumed = try library.open(project: project.project)
        XCTAssertEqual(resumed.inspection.project.currentRevision, 1)
        XCTAssertEqual(try Data(contentsOf: portable), source)
    }

    func testSystemHEICOrientationAndReopen() throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "orientation", withExtension: "heic"))
        let project = try library.create(from: url)
        XCTAssertEqual(project.inspection.project.decoder, "apple-imageio")
        XCTAssertEqual(project.inspection.project.classification, "raster")
        XCTAssertEqual(project.frame.width, 64)
        XCTAssertEqual(project.frame.height, 48)
        let data = try XCTUnwrap(project.frame.dataProvider?.data)
        let bytes = try XCTUnwrap(CFDataGetBytePtr(data))
        let top = 8 * project.frame.bytesPerRow + 20 * 4
        let bottom = 39 * project.frame.bytesPerRow + 20 * 4
        XCTAssertGreaterThan(bytes[top], bytes[top + 2])
        XCTAssertGreaterThan(bytes[bottom + 2], bytes[bottom])
        let reopened = try library.open(project: project.project)
        XCTAssertEqual(reopened.inspection.project.originalSha256, project.inspection.project.originalSha256)
        XCTAssertEqual(try Data(contentsOf: url), try Data(contentsOf: reopened.project.directory.appending(path: reopened.inspection.project.originalPath)))
    }

    func testCropAndExportAcrossSupportedFormats() throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let info = project.inspection.project
        let crop = EditOperationPayload(op: "set", id: "geometry.crop", value: .object([
            "x": .number(0.25), "y": .number(0.25), "width": .number(0.5), "height": .number(0.5)
        ]))
        let plan = EditPlanPayload(schemaVersion: 1, assetId: info.assetId, baseRevision: 0,
                                    requestId: UUID().uuidString, summary: "Crop", intentUnderstanding: nil,
                                    operations: [crop])
        XCTAssertEqual(try project.session.applyPlan(plan).committedRevision, 1)
        for format in ExportOptions.Format.allCases {
            let url = root.appending(path: "export.\(format.suffix)")
            let result = try project.session.export(to: url, format: format.rawValue,
                                                    colorSpace: "display-p3", quality: 92, maxEdge: 0)
            XCTAssertEqual(result.width, info.width / 2)
            XCTAssertEqual(result.height, info.height / 2)
            XCTAssertEqual(result.colorSpace, "display-p3")
            let encoded = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(encoded, 0, nil) as? [CFString: Any])
            XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, Int(result.width))
            if format == .tiff16 { XCTAssertEqual(properties[kCGImagePropertyDepth] as? Int, 16) }
        }
    }

    func testAppExportsMatchCLIReferenceBytes() async throws {
        struct Parity: Decodable {
            struct Case: Decodable { let format, colorSpace, sha256: String }
            let sourceSha256: String
            let quality: Double
            let maxEdge: UInt32
            let operations: [EditOperationPayload]
            let cases: [Case]
        }
        let reference = URL.documentsDirectory.appending(path: "LumaSway QA/export-parity.json")
        guard FileManager.default.fileExists(atPath: reference.path) else {
            throw XCTSkip("Stage the manifest generated by scripts/prepare_ios_export_parity.py.")
        }
        let parity = try JSONDecoder().decode(Parity.self, from: Data(contentsOf: reference))
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let info = project.inspection.project
        XCTAssertEqual(info.originalSha256, parity.sourceSha256)
        let plan = EditPlanPayload(schemaVersion: 1, assetId: info.assetId, baseRevision: 0,
                                    requestId: "ios-export-parity", summary: "Export parity", intentUnderstanding: nil,
                                    operations: parity.operations)
        XCTAssertEqual(try project.session.applyPlan(plan).committedRevision, 1)
        let reopened = try library.open(project: project.project)
        let model = EditorModel(reopened, schema: try RustSession.loadSchema(), library: library)
        XCTAssertEqual(model.info.currentRevision, 1)
        XCTAssertEqual(Set(parity.cases.map { "\($0.format)-\($0.colorSpace)" }).count, 8)
        for expected in parity.cases {
            var options = ExportOptions()
            options.format = try XCTUnwrap(ExportOptions.Format(rawValue: expected.format))
            options.wideGamut = expected.colorSpace == "display-p3"
            options.quality = parity.quality
            options.longestEdge = parity.maxEdge
            let output = try await model.export(options)
            defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
            let digest = SHA256.hash(data: try Data(contentsOf: output)).map { String(format: "%02x", $0) }.joined()
            XCTAssertEqual(digest, expected.sha256, "\(expected.format) \(expected.colorSpace)")
        }
    }

    func testProviderEndpointAndSecretIsolation() throws {
        let settings = ProviderConfiguration(profile: "custom", endpoint: "https://example.invalid/\(UUID())/v1", model: "test")
        try settings.validate()
        XCTAssertThrowsError(try ProviderConfiguration(profile: "custom", endpoint: "http://localhost.example.invalid/v1").validate())
        XCTAssertThrowsError(try ProviderConfiguration(profile: "custom", endpoint: "https://person:password@example.invalid/v1").validate())
        XCTAssertNoThrow(try ProviderConfiguration(profile: "ollama", endpoint: "http://127.0.0.1:11434/v1").validate())
        let keys = ProviderKeyStore()
        defer { try? keys.delete(for: settings) }
        try keys.save("synthetic-test-key", for: settings)
        XCTAssertEqual(try keys.load(for: settings), "synthetic-test-key")
        var other = settings
        other.endpoint += "/other"
        XCTAssertNil(try keys.load(for: other))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(settings), as: UTF8.self).contains("synthetic-test-key"))
        try keys.delete(for: settings)
        XCTAssertNil(try keys.load(for: settings))
    }

    func testAppleRawWhenVerifiedCorpusIsStaged() throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/proraw.dng")
        guard FileManager.default.fileExists(atPath: sample.path) else {
            throw XCTSkip("Stage the pinned iPhone 12 Pro DNG in the test app’s Documents/LumaSway QA directory.")
        }
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let project = try library.create(from: sample)
        let info = project.inspection.project
        XCTAssertEqual(info.originalSha256, "e91e77a4533ed7cce551d83330676ea5c47dd5e55fb38adda7819366afdbdfc2")
        XCTAssertEqual(info.decoder, "apple-raw")
        XCTAssertEqual(info.classification, "linearRaw")
        XCTAssertGreaterThan(info.width * info.height, 10_000_000)
        let reopened = try library.open(project: project.project)
        XCTAssertEqual(reopened.inspection.project.width, info.width)
        XCTAssertEqual(reopened.inspection.project.originalSha256, info.originalSha256)

        let olympus = URL.documentsDirectory.appending(path: "LumaSway QA/olympus.orf")
        if FileManager.default.fileExists(atPath: olympus.path) {
            let decoded = try library.create(from: olympus)
            XCTAssertEqual(decoded.inspection.project.originalSha256, "11d90cbb564ad2c660c7a8d5d81d99c2c018aa27fdec45ed6c461fa5d24f942b")
            XCTAssertEqual(decoded.inspection.project.decoder, "apple-raw")
            XCTAssertGreaterThan(decoded.inspection.project.width * decoded.inspection.project.height, 10_000_000)
            print("RAW corpus: Olympus ORF decoded via \(decoded.inspection.project.decoder)")
        }
    }

    func testStagedRawCorpusDecoderAndOriginalRoundTrip() throws {
        struct Corpus: Decodable {
            struct Sample: Decodable {
                let id, filename, sha256: String
            }
            let samples: [Sample]
        }
        let location = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus")
        guard FileManager.default.fileExists(atPath: location.path) else {
            throw XCTSkip("Stage verified RAW corpus files in Documents/LumaSway QA/RAW Corpus.")
        }
        let manifest = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "raw-corpus", withExtension: "json"))
        let corpus = try JSONDecoder().decode(Corpus.self, from: Data(contentsOf: manifest))
        let available = corpus.samples.filter {
            FileManager.default.fileExists(atPath: location.appending(path: $0.filename).path)
        }
        XCTAssertFalse(available.isEmpty)
        print("RAW MATRIX staged \(available.count)/\(corpus.samples.count)")
        for sample in available {
            let (root, library) = temporaryLibrary()
            defer { try? FileManager.default.removeItem(at: root) }
            do {
                let clock = ContinuousClock()
                let started = clock.now
                let (project, info, previewHash) = try autoreleasepool {
                    let opened = try library.create(from: location.appending(path: sample.filename))
                    let frame = try opened.session.renderFrame(recipe: opened.inspection.project.recipe, maxEdge: 320,
                                                               includeStats: true)
                    let stats = try XCTUnwrap(frame.stats)
                    XCTAssertGreaterThan(stats.lumaP95 - stats.lumaP05, 0.01, sample.id)
                    let pixels = try XCTUnwrap(opened.frame.dataProvider?.data)
                    return (opened.project, opened.inspection.project, SHA256.hash(data: pixels as Data))
                }
                let elapsed = started.duration(to: clock.now)
                XCTAssertEqual(info.originalSha256, sample.sha256, sample.id)
                XCTAssertTrue(["mosaicRaw", "linearRaw", "embeddedPreview"].contains(info.classification), sample.id)
                XCTAssertGreaterThan(info.width, 0, sample.id)
                XCTAssertGreaterThan(info.height, 0, sample.id)
                if info.classification == "embeddedPreview" {
                    XCTAssertLessThanOrEqual(max(info.width, info.height), 1600, sample.id)
                }
                let copied = try FileHandle(forReadingFrom: project.directory.appending(path: info.originalPath))
                var copiedHash = SHA256()
                defer { try? copied.close() }
                while let bytes = try copied.read(upToCount: 1024 * 1024), !bytes.isEmpty {
                    copiedHash.update(data: bytes)
                }
                XCTAssertEqual(copiedHash.finalize().map { String(format: "%02x", $0) }.joined(), sample.sha256, sample.id)
                print("RAW MATRIX \(sample.id) \(info.decoder) \(info.classification) \(info.width)x\(info.height) \(elapsed)")
                try autoreleasepool {
                    let reopened = try library.open(project: project)
                    XCTAssertEqual(reopened.inspection.project.originalSha256, sample.sha256, sample.id)
                    XCTAssertEqual(reopened.inspection.project.classification, info.classification, sample.id)
                    XCTAssertEqual(reopened.inspection.project.recipe, info.recipe, sample.id)
                    let pixels = try XCTUnwrap(reopened.frame.dataProvider?.data)
                    XCTAssertEqual(SHA256.hash(data: pixels as Data), previewHash, sample.id)
                }
            } catch {
                XCTFail("\(sample.id): \(error.localizedDescription)")
            }
        }
    }

    func testRemoteAgentRequiresApprovalForExactRequest() throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let config = ProviderConfiguration(profile: "ollama", endpoint: "http://127.0.0.1:1/v1", model: "test")
        model.prompt = "Lift the shadows"
        let approval = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .en))
        model.send(configuration: config, language: .en)
        XCTAssertNil(model.pendingPrompt)
        XCTAssertEqual(model.prompt, approval.input)
        XCTAssertNotNil(model.providerIssue)

        model.sendPhoto = true
        model.send(configuration: config, language: .en, approved: approval)
        XCTAssertNil(model.pendingPrompt)
        XCTAssertTrue(model.sendPhoto)

        model.sendPhoto = false
        model.prompt = "Make it warmer"
        model.send(configuration: config, language: .en, approved: approval)
        XCTAssertNil(model.pendingPrompt)
        XCTAssertEqual(model.prompt, "Make it warmer")
    }

    func testLocalProviderSummaryAndExplicitMediaWhenStubIsStaged() async throws {
        let stubURL = URL.documentsDirectory.appending(path: "LumaSway QA/provider-url")
        guard let contents = try? String(contentsOf: stubURL, encoding: .utf8) else {
            throw XCTSkip("Run scripts/test_ios_provider_stub.py and stage its URL in the test app’s Documents/LumaSway QA directory.")
        }
        let endpoint = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        let configuration = ProviderConfiguration(profile: "ollama", endpoint: endpoint, model: "ios-qa")
        let models = try await ProviderModelDiscovery().list(configuration, key: nil)
        XCTAssertEqual(models, ["ios-qa"])
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let session = project.session
        let assetID = project.inspection.project.assetId
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        model.prompt = "QA summary"
        let consent = try XCTUnwrap(model.prepareAgentRequest(configuration: configuration, language: .en))
        model.send(configuration: configuration, language: .en, approved: consent)
        let deadline = ContinuousClock.now + .seconds(10)
        while model.pendingPrompt != nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNil(model.providerIssue)
        XCTAssertEqual(model.currentCandidate?.generatedByAI, true)
        XCTAssertEqual(model.currentCandidate?.plan.baseRevision, 0)
        let preview = try await Task.detached {
            try session.proposeAiPlan(profile: "ollama", model: "ios-qa", baseUrl: endpoint, apiKey: nil,
                sendPreview: true, prompt: "QA preview", requestId: "preview", expectedAssetId: assetID, expectedRevision: 0)
        }.value
        XCTAssertEqual(preview.inputMode, "preview")
        XCTAssertGreaterThan(preview.sentImageBytes, 0)
        XCTAssertEqual(try session.inspect().project.currentRevision, 0)
        XCTAssertEqual(try session.applyPlan(preview.plan).committedRevision, 1)
    }

    func testLoopbackLateResponsesAfterStopAndRevisionChange() async throws {
        struct GateState: Decodable { let received: Bool }
        let stubURL = URL.documentsDirectory.appending(path: "LumaSway QA/provider-url")
        guard let contents = try? String(contentsOf: stubURL, encoding: .utf8) else {
            throw XCTSkip("Start the local provider substitute and stage its URL.")
        }
        let endpoint = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        let fixture = try XCTUnwrap(URL(string: endpoint)).deletingLastPathComponent().appending(path: "qa")
        let config = ProviderConfiguration(profile: "ollama", endpoint: endpoint, model: "ios-qa")
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)

        func sendAndWaitForReceipt() async throws -> URL {
            let key = UUID().uuidString.lowercased()
            let gate = fixture.appending(path: key)
            model.prompt = "QA hold \(key)"
            let consent = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .en))
            model.send(configuration: config, language: .en, approved: consent)
            let deadline = ContinuousClock.now + .seconds(8)
            while ContinuousClock.now < deadline {
                let (data, _) = try await URLSession.shared.data(from: gate)
                if try JSONDecoder().decode(GateState.self, from: data).received { return gate }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw URLError(.timedOut)
        }

        func releaseAndWaitForResponse(_ gate: URL) async throws {
            var release = URLRequest(url: gate.appending(path: "release"))
            release.httpMethod = "POST"
            let (_, response) = try await URLSession.shared.data(for: release)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
            let deadline = ContinuousClock.now + .seconds(8)
            while model.connectingTasks > 0 && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertEqual(model.connectingTasks, 0)
        }

        let stopped = try await sendAndWaitForReceipt()
        model.cancelRequest()
        XCTAssertNil(model.pendingPrompt)
        XCTAssertEqual(model.prompt, "QA hold \(stopped.lastPathComponent)")
        try await releaseAndWaitForResponse(stopped)
        XCTAssertTrue(model.turns.isEmpty)
        XCTAssertNil(model.providerIssue)

        let inFlight = try await sendAndWaitForReceipt()
        model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.5)), label: "Manual")
        await model.render(model.previewRequest)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 1)
        try await releaseAndWaitForResponse(inFlight)
        XCTAssertEqual(model.currentCandidate?.state, .stale)
        XCTAssertEqual(model.currentCandidate?.plan.baseRevision, 0)
        model.mode = .chat
        XCTAssertFalse(model.canApplyPreview)
        XCTAssertEqual(try project.session.inspect().project.currentRevision, 1)
    }

    func testProviderFailuresKeepTheDraftAndRequireNewConsentOnRetry() async throws {
        let stubURL = URL.documentsDirectory.appending(path: "LumaSway QA/provider-url")
        guard let contents = try? String(contentsOf: stubURL, encoding: .utf8) else {
            throw XCTSkip("Start the local provider substitute and stage its URL.")
        }
        let endpoint = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        let config = ProviderConfiguration(profile: "ollama", endpoint: endpoint, model: "ios-qa")
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let schema = try RustSession.loadSchema()

        func waitForRequest(_ model: EditorModel) async throws {
            let deadline = ContinuousClock.now + .seconds(8)
            while model.connectingTasks > 0 && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertEqual(model.connectingTasks, 0)
        }

        for status in ["401", "429", "503", "504", "invalid"] {
            let model = EditorModel(project, schema: schema, library: library)
            let input = "QA recovery \(status) \(UUID().uuidString.lowercased())"
            model.prompt = input
            let consent = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .zhCN))
            model.send(configuration: config, language: .zhCN, approved: consent)
            try await waitForRequest(model)
            let issue = try XCTUnwrap(model.providerIssue, status)
            XCTAssertEqual(issue.recovery, status == "401" ? .settings : .retry(input), status)
            XCTAssertFalse(issue.message.contains("upstream diagnostic marker"), status)
            XCTAssertNil(model.pendingPrompt)
            XCTAssertEqual(model.prompt, input)
            XCTAssertTrue(model.turns.isEmpty)
            XCTAssertEqual(try project.session.inspect().project.currentRevision, 0)

            model.send(configuration: config, language: .zhCN, approved: consent)
            XCTAssertNil(model.pendingPrompt)
            XCTAssertEqual(model.connectingTasks, 0)
            XCTAssertEqual(model.providerIssue?.message, "请先查看并同意本次数据发送。")
            let newConsent = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .zhCN))
            XCTAssertNotEqual(newConsent.id, consent.id)
            model.send(configuration: config, language: .zhCN, approved: newConsent)
            try await waitForRequest(model)
            XCTAssertNil(model.providerIssue)
            XCTAssertEqual(model.currentCandidate?.state, .staged, status)
            XCTAssertEqual(try project.session.inspect().project.currentRevision, 0)
        }
    }
}
