import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import LocalAuthentication
import Security
import XCTest
@testable import LumaSway

private final class WaitingProjectPresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    let release = DispatchSemaphore(value: 0)
    private let waiting: XCTestExpectation

    init(url: URL, waiting: XCTestExpectation) {
        presentedItemURL = url
        self.waiting = waiting
    }

    func relinquishPresentedItem(toReader reader: @escaping @Sendable ((@Sendable () -> Void)?) -> Void) {
        waiting.fulfill()
        _ = release.wait(timeout: .now() + 12)
        reader(nil)
    }
}

@MainActor final class EditorTests: XCTestCase {
    private func temporaryLibrary() -> (URL, ProjectLibrary) {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        return (root, ProjectLibrary(root: root))
    }

    func testSearchReachesBeyondFirstTenAndKeepsDistinctProjects() {
        let base = URL(fileURLWithPath: "/test")
        let items = (0..<14).map { i in
            MobileProject(directory: base.appending(path: String(i)),
                          name: i >= 12 ? "Café 雨后 03" : "Main-\(i)",
                          modified: .distantPast, thumbnail: base, source: .other, canCreateFullRAWProject: false)
        }
        XCTAssertEqual(items.matchingProjectNames("   ").map(\.id), items.map(\.id))
        XCTAssertEqual(items.matchingProjectNames("03 cafe 雨后").map(\.id), items.suffix(2).map(\.id))
        XCTAssertTrue(items.matchingProjectNames("Main 雨后").isEmpty)
    }

    func testPreparedFileTracksOptionsAndNeverReusesADeletedOrStaleOutput() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        var settings = ExportOptions()
        let sized = try await model.export(settings)
        let delivery = try await model.export(settings, reusing: sized)
        XCTAssertTrue(delivery === sized)
        XCTAssertEqual(sized.byteCount, try Data(contentsOf: delivery.file).count)
        try FileManager.default.removeItem(at: sized.file)
        let restored = try await model.export(settings, reusing: sized)
        XCTAssertNotEqual(restored.file, sized.file)
        XCTAssertNotNil(restored.byteCount)
        settings.format = .png
        let png = try await model.export(settings, reusing: restored)
        XCTAssertNotEqual(png.file, restored.file)
        XCTAssertEqual(png.file.pathExtension, "png")
        let other = try RustSession.open(projectDir: project.project.directory)
        let plan = EditPlanPayload(schemaVersion: 1, assetId: model.info.assetId, baseRevision: 0,
                                   requestId: "stale-export", summary: nil, intentUnderstanding: nil,
                                   operations: [.init(op: "set", id: "light.exposure", value: .number(0.3))])
        _ = try other.applyPlan(plan)
        do {
            _ = try await model.export(settings, reusing: png)
            XCTFail("A prepared file must pass the project check again before delivery.")
        } catch StoreExport.Conflict.changedRevision {}
    }

    func testExportRejectsRevisionChangedByAnotherSessionAndPreservesDraft() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        model.rotateClockwise(label: "Rotate")
        let draft = try XCTUnwrap(model.manualDraft)
        let other = try RustSession.open(projectDir: project.project.directory)
        let plan = EditPlanPayload(schemaVersion: 1, assetId: model.info.assetId, baseRevision: 0,
                                   requestId: "other-session", summary: nil, intentUnderstanding: nil,
                                   operations: [.init(op: "set", id: "light.exposure", value: .number(0.3))])
        _ = try other.applyPlan(plan)
        do {
            _ = try await model.export(ExportOptions())
            XCTFail("An export must match the saved version the user saw")
        } catch StoreExport.Conflict.changedRevision {}
        XCTAssertEqual(model.manualDraft?.operations, draft.operations)
        XCTAssertEqual(model.info.currentRevision, 0)
        XCTAssertEqual(try other.inspect().project.currentRevision, 1)
    }

    func testMeasuredProposalApprovalIsBoundToEffectiveEdits() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        model.mode = .chat
        let plan = EditPlanPayload(schemaVersion: 1, assetId: model.info.assetId, baseRevision: 0,
                                   requestId: "review", summary: nil, intentUnderstanding: nil,
                                   operations: [.init(op: "set", id: "light.exposure", value: .number(3))])
        model.turns = [AgentCandidate(prompt: "Grade", explanation: "", provider: "local", generatedByAI: false,
                                      plan: plan, enabled: ["light.exposure"])]
        model.checks.revision = 0
        model.checks.points = [.init(x: 0.5, y: 0.5, goal: .color)]
        await model.render(model.previewRequest)
        let input = try XCTUnwrap(model.reviewInput)
        await model.checks.refresh(input, session: model.session)
        let report = try XCTUnwrap(model.checks.result)
        XCTAssertEqual(report.checks.count, 1)
        XCTAssertTrue(report.confirm.contains("exposure"))
        XCTAssertGreaterThan(report.after.nearWhite, report.before.nearWhite)
        XCTAssertEqual(report.targets["light.exposure"], 3)
        model.sendPhoto = true
        model.draftReview(try XCTUnwrap(model.currentCandidate), language: .zhCN, focus: "light.exposure")
        XCTAssertTrue(model.prompt.contains("仅微调 light.exposure"))
        XCTAssertTrue(model.prompt.contains("复测"))
        XCTAssertFalse(model.sendPhoto)
        XCTAssertNil(model.pendingPrompt)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 0)
        XCTAssertEqual(model.checks.pending, input)
        model.checks.pending = nil
        model.updateStrength(0.5)
        await model.commitPreview(approved: input)
        XCTAssertEqual(model.info.currentRevision, 0)
        model.updateStrength(1)
        await model.commitPreview()
        let approved = try XCTUnwrap(model.checks.pending)
        await model.commitPreview(approved: approved)
        XCTAssertEqual(model.info.currentRevision, 1)
        XCTAssertThrowsError(try model.session.review(input))
    }

    func testExternalOperationsAreLocalAndCanBeRevisited() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let json = #"{"assetId":"foreign","operations":[{"id":"light.exposure","op":"set","value":0.5}]}"#
        try await model.learnTutorial(json, language: .en)
        let first = try XCTUnwrap(model.currentCandidate)
        XCTAssertEqual(first.plan.assetId, model.info.assetId)
        XCTAssertEqual(first.plan.operations.first?.value, .number(0.5))
        try await model.learnTutorial("Exposure +0.2 EV", language: .en)
        model.revisit(try XCTUnwrap(model.turns.first))
        XCTAssertEqual(model.currentCandidate?.id, first.id)
        XCTAssertEqual(model.info.currentRevision, 0)
        XCTAssertNil(model.pendingPrompt)
    }

    func testStyleReviewPreviewCommitAndUndo() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let model = EditorModel(try library.create(from: photo), schema: try RustSession.loadSchema(), library: library)
        let ids = ["fuji-classic-chrome", "atlas-night-ferry"]
        let original = model.info.recipe
        let report = try model.session.styleReview(StyleRequest(presets: ids))
        XCTAssertTrue(report.matches(model.info))
        XCTAssertEqual(report.fits.count, 100)
        XCTAssertEqual(report.candidates.map(\.id), ids)
        let choice = try XCTUnwrap(report.candidates.last)
        let look = try XCTUnwrap(model.galleryPresets.first { $0.id == choice.id })
        let expected = try model.session.previewPlan(choice.plan, strength: choice.strength)
        model.mode = .looks
        model.selectPreset(look, name: look.name.en)
        model.presetStrength = choice.strength
        await model.render(model.previewRequest)
        XCTAssertEqual(model.info.currentRevision, 0)
        XCTAssertEqual(model.presetDraft?.operations, choice.plan.operations)
        print("Style parity", choice.strength, choice.after.median, choice.after.chroma)
        await model.commitPreview()
        XCTAssertEqual(model.info.recipe, expected.recipe)
        XCTAssertFalse(report.matches(model.info))
        await model.undo()
        XCTAssertEqual(model.info.recipe, original)
        XCTAssertEqual(model.info.currentRevision, 2)
        await model.finishThumbnailUpdate()
    }

    func testBundledFilmsAndCameraGuard() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        XCTAssertThrowsError(try project.session.matchCamera(language: .en))
        for film in FilmLook.allCases {
            await model.previewFilm(film, language: .en)
            let selected = try XCTUnwrap(model.previewLUT)
            XCTAssertEqual(selected.strength, 0.85)
            XCTAssertEqual(model.info.luts.first { $0.sha256 == selected.sha256 }?.size, 64)
            XCTAssertEqual(model.info.currentRevision, 0)
        }
        XCTAssertEqual(Set(model.info.luts.map(\.sha256)).count, 4)
        let plan = EditPlanPayload(schemaVersion: 1, assetId: model.info.assetId, baseRevision: 0,
                                   requestId: UUID().uuidString, summary: "FilmSim", intentUnderstanding: nil,
                                   operations: try XCTUnwrap(model.manualDraft?.operations))
        _ = try project.session.previewPlan(plan, strength: 1)
        XCTAssertEqual(try project.session.applyPlan(plan).currentRevision, 1)
        XCTAssertNil(try project.session.undo().recipe.lookLut)
    }

    func testNewLookTools() throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let tools = StudioTool.available(in: model, language: .en)
        let values = ["detail.waveletDenoise": 42.0, "detail.bandTexture": -20.0, "effects.fade": 14.0]
        model.stageScalars(values, label: "Detail")
        for (id, expected) in values {
            XCTAssertTrue(tools.contains { $0.id == id })
            XCTAssertEqual(model.scalar(id), expected)
        }
        let plan = EditPlanPayload(schemaVersion: 1, assetId: model.info.assetId, baseRevision: 0,
                                   requestId: UUID().uuidString, summary: "Detail", intentUnderstanding: nil,
                                   operations: try XCTUnwrap(model.manualDraft?.operations))
        let recipe = try project.session.applyPlan(plan).recipe
        XCTAssertEqual(recipe.detailBandTexture, -20)
        let report = try project.session.exportCube(to: root.appending(path: "look.cube"), size: 17, strength: 1)
        XCTAssertEqual(report.included, ["effects.fade"])
        XCTAssertEqual(report.skipped.count, 2)
        let image = try project.session.renderOriginal()
        var brush = MaskBrush(try VisionMask.manual.generate(from: image))
        try brush.apply([CGPoint(x: 0.5, y: 0.5)], in: CGSize(width: 1, height: 1), tool: .protect,
                        diameter: 20, feather: 0.5, tolerance: 0.2, source: image)
        XCTAssertTrue(brush.canUndo)
        _ = try project.session.export(to: root.appending(path: "strict.png"), format: "png16",
                                       colorSpace: "srgb", quality: 92, maxEdge: 256, verification: .strict)
    }

    func testFilmControlsRoundTripThroughDraft() throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let tools = StudioTool.available(in: model, language: .en)
        XCTAssertEqual(tools.filter { $0.id.hasPrefix("film.") }.count, 11)
        XCTAssertEqual(tools.filter { $0.id.hasPrefix("repair.") }.count, 18)
        let updates = ["repair.1.sourceX": 0.7, "repair.1.opacity": 1, "film.mono": 100.0, "film.orange": -35, "film.bloom": 12, "film.halation": 25]
        model.stageScalars(updates, label: "Film")
        for (id, expected) in updates { XCTAssertEqual(model.scalar(id), expected) }
        XCTAssertEqual(model.manualDraft?.operations.count, 6)
    }

    func testParameterScalePreservesFineStepsAndSignalsOnlyOnCrossingOrArrival() throws {
        let exposure = ParameterScale(range: -5...5, step: 0.05, reference: 0, tickInterval: 1)
        XCTAssertEqual(exposure.bounded(0.052), 0.05, accuracy: 1e-15)
        XCTAssertEqual(exposure.bounded(-0.0).bitPattern, Double(0.0).bitPattern)
        XCTAssertEqual(exposure.bounded(.nan), 0)
        XCTAssertEqual(exposure.ticks, (-5...5).map(Double.init))
        XCTAssertEqual(exposure.detent(from: -0.05, to: 0.05), .reference)
        XCTAssertNil(exposure.detent(from: 0, to: 0.05))
        XCTAssertEqual(exposure.detent(from: 4.95, to: 5), .limit)
        XCTAssertNil(exposure.detent(from: 5, to: 5))

        let kelvin = ParameterScale(range: 2000...12000, step: 50, reference: 5500, tickInterval: 1000)
        XCTAssertTrue(kelvin.ticks.contains(5500))
        XCTAssertEqual(kelvin.bounded(12060), 12000)
        XCTAssertEqual(kelvin.detent(from: 5600, to: 5450), .reference)

        let zeroInterval = ParameterScale(range: 0...1, step: 0, tickInterval: 0)
        XCTAssertEqual(zeroInterval.ticks, [0, 1])
        XCTAssertEqual(zeroInterval.bounded(0.37), 0.37, accuracy: 1e-12)

        let fpTicks = ParameterScale(range: 0.1...0.9, tickInterval: 0.2).ticks
        XCTAssertEqual(fpTicks.count, 5)

        let schema = try RustSession.loadSchema()
        let exposureSpec = try XCTUnwrap(schema.controls.first { $0.id == "light.exposure" })
        XCTAssertEqual(exposureSpec.formattedNumber(-0.0), "0.00 EV")
        XCTAssertEqual(exposureSpec.formattedNumber(-0.001), "0.00 EV")
        XCTAssertEqual(exposureSpec.formattedNumber(0.05), "+0.05 EV")
    }

    func testSelectingCurvesAfterSpecialtyRetainsDraftAndRestoresBasicGroup() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let tools = StudioTool.available(in: model, language: .en)
        let curves = try XCTUnwrap(tools.first { $0.id == CurveChannel.master.controlId })
        let grading = try XCTUnwrap(tools.first { $0.id == "grading" })
        let whites = try XCTUnwrap(tools.first { $0.id == "light.whites" })
        let exposure = try XCTUnwrap(tools.first { $0.id == "light.exposure" })

        // Changing tools keeps a single editable draft until Done or Cancel.
        model.selectTool(curves)
        XCTAssertEqual(model.selectedControl, CurveChannel.master.controlId)
        model.selectTool(grading)
        model.stageGrade([.init(op: "set", id: "grading.shadows.hue", value: .number(215)),
                          .init(op: "set", id: "grading.shadows.sat", value: .number(18))], language: .en)
        XCTAssertNotNil(model.manualDraft)
        model.selectTool(curves)
        XCTAssertNil(model.specialty)
        XCTAssertEqual(model.manualDraft?.operations.count, 2)
        XCTAssertEqual(model.scalar("grading.shadows.sat"), 18)
        model.stage(.init(op: "set", id: "curve.master", value: .array([
            .array([.number(0), .number(0)]), .array([.number(0.55), .number(0.7)]),
            .array([.number(1), .number(1)])])), label: "Curves")
        XCTAssertEqual(model.manualDraft?.operations.count, 3)
        let upstream = await model.curveInputStats(for: .master)
        XCTAssertNotNil(upstream)
        model.selectTool(grading)
        model.stageGrade([.init(op: "set", id: "grading.shadows.sat", value: .number(25))], language: .en)
        XCTAssertEqual(model.manualDraft?.operations.count, 3)
        model.selectTool(curves)
        XCTAssertEqual(model.curvePoints(.master)[1], [0.55, 0.7])
        let analysis = try XCTUnwrap(tools.first { $0.specialty == .analysis })
        let before = model.manualDraft
        model.selectTool(analysis)
        model.stageAnalysis([.init(op: "set", id: "light.contrast", value: .number(5))], label: "Match")
        XCTAssertEqual(model.manualDraft?.operations.count, 4)
        model.stageAnalysis([], label: "")
        XCTAssertEqual(model.manualDraft, before)

        // Closing a Pro Light tool and freshly opening Exposure must restore the cross-group Basic canvasControls list.
        model.selectTool(whites)
        XCTAssertTrue(model.showAdvanced)
        XCTAssertFalse(model.canvasControls.contains { $0.id == "color.warmth" })
        model.showsAdjustmentControls = false
        model.discardManualDraft()
        model.selectTool(exposure)
        XCTAssertFalse(model.showAdvanced)
        XCTAssertTrue(model.canvasControls.contains { $0.id == "color.warmth" })

        // Tool search trims whitespace and matches both technical and plain labels.
        let basicTools = StudioTool.available(in: model, language: .zhCN, basicLabels: true)
        let basicExposure = try XCTUnwrap(basicTools.first { $0.id == "light.exposure" })
        XCTAssertTrue(basicExposure.matches("曝光"))
        XCTAssertTrue(basicExposure.matches("画面明暗"))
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

    func testLocalBatchRetainsEarlyAndLateSuccessAndRetriesOnlyFailedFiles() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let opener = ProjectOpener(library: library)
        let jpeg = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let heic = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "orientation", withExtension: "heic"))
        let damaged = root.appending(path: "retry.jpg")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("unreadable photo".utf8).write(to: damaged)
        let sources: [LocalPhotoSource] = [.file(jpeg, scoped: false), .file(damaged, scoped: false), .file(heic, scoped: false)]
        var imported: [MobileProject] = []
        var steps: [Int] = []
        let failed = await LocalPhotoBatch.run(sources, opener: opener, isCurrent: { true }) { step, project in
            steps.append(step)
            if let project { imported.append(project) }
        }
        XCTAssertEqual(steps, [1, 2, 3])
        XCTAssertEqual(failed.count, 1)
        XCTAssertEqual(imported.count, 2)
        let retry = try XCTUnwrap(failed.first)
        guard case .file(let retryURL, _) = retry.source else { return XCTFail("Expected the failed file.") }
        XCTAssertEqual(retryURL, damaged)
        XCTAssertEqual(retry.filename, "retry.jpg")
        XCTAssertEqual(retry.index, 1)
        for (project, source) in zip(imported, [jpeg, heic]) {
            let thumbnail = try XCTUnwrap(CGImageSourceCreateWithURL(project.thumbnail as CFURL, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(thumbnail, 0, nil))
            XCTAssertLessThanOrEqual(max(image.width, image.height), 360)
            XCTAssertEqual(library.thumbnailRevision(for: project), 0)
            let opened = try library.open(project: project)
            if source == jpeg {
                XCTAssertEqual(max(opened.frame.width, opened.frame.height), Int(OpenProject.previewMaxEdge))
            }
            let original = project.directory.appending(path: opened.inspection.project.originalPath)
            XCTAssertEqual(try Data(contentsOf: original), try Data(contentsOf: source))
        }

        try Data(contentsOf: jpeg).write(to: damaged, options: .atomic)
        let remaining = await LocalPhotoBatch.run(failed.map(\.source), opener: opener, isCurrent: { true }) { _, _ in }
        XCTAssertTrue(remaining.isEmpty)
        XCTAssertEqual(try library.list().count, 3)
        XCTAssertTrue(Set(imported.map(\.id)).isSubset(of: Set(try library.list().map(\.id))))
    }

    func testStoppingLocalBatchDiscardsUnclaimedProjectAndKeepsCompletedPhoto() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let opener = ProjectOpener(library: library)
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let source = LocalPhotoSource.file(photo, scoped: false)
        var completed: [MobileProject] = []
        // Stop after the second import has written a project, before the library claims it.
        let failed = await LocalPhotoBatch.run([source, source, source], opener: opener, isCurrent: {
            completed.isEmpty || (try? library.list().count) == 1
        }) { _, project in
            if let project { completed.append(project) }
        }
        XCTAssertEqual(completed.count, 1)
        XCTAssertTrue(failed.isEmpty)
        XCTAssertEqual(try library.list().map(\.id), completed.map(\.id))
        XCTAssertTrue(FileManager.default.fileExists(atPath: photo.path))
    }

    func testDeletingProjectKeepsTheSourceAndOtherProject() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let opener = ProjectOpener(library: library)
        let sample = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appending(path: "source.jpg")
        try FileManager.default.copyItem(at: sample, to: source)
        let sourceHash = SHA256.hash(data: try Data(contentsOf: source))

        let kept = try await opener.importIntoLibrary(source, scoped: false)
        let opened = try await opener.importFile(source, scoped: false)
        let editor = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)
        editor.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.5)), label: "Exposure")
        await editor.render(editor.previewRequest)
        await editor.commitPreview()
        await editor.finishThumbnailUpdate()
        XCTAssertEqual(editor.info.currentRevision, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: opened.project.thumbnail.path))

        try await opener.remove(opened.project)

        XCTAssertEqual(try library.list().map(\.id), [kept.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: opened.project.directory.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: opened.project.thumbnail.path))
        XCTAssertEqual(SHA256.hash(data: try Data(contentsOf: source)), sourceHash)
        let reopened = try library.open(project: kept)
        let retainedCopy = kept.directory.appending(path: reopened.inspection.project.originalPath)
        XCTAssertEqual(SHA256.hash(data: try Data(contentsOf: retainedCopy)), sourceHash)
        XCTAssertEqual(reopened.inspection.project.currentRevision, 0)
    }

    func testInterruptedProjectRemovalIsFinishedWhenListingProjects() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.createLibraryItem(from: photo).project
        let kept = try library.createLibraryItem(from: photo).project
        let pending = root.appending(path: "PendingDeletion", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: pending, withIntermediateDirectories: true)
        let moved = pending.appending(path: project.directory.lastPathComponent, directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: project.directory, to: moved)

        XCTAssertEqual(try library.list().map(\.id), [kept.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: moved.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.thumbnail.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.thumbnail.path))
    }

    func testPortableProjectCopyRestoresOriginalHistoryAndLUT() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let opener = ProjectOpener(library: library)
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try await opener.importFile(source, scoped: false)
        let schema = try RustSession.loadSchema()
        let editor = EditorModel(project, schema: schema, library: library)
        let lutURL = root.appending(path: "identity.cube")
        try """
            LUT_3D_SIZE 2
            0 0 0
            1 0 0
            0 1 0
            1 1 0
            0 0 1
            1 0 1
            0 1 1
            1 1 1
            """.write(to: lutURL, atomically: true, encoding: .utf8)
        await editor.importLUT(lutURL)
        let lut = try XCTUnwrap(editor.info.luts.first)
        editor.chooseLUT(lut, language: .en)
        await editor.render(editor.previewRequest)
        await editor.commitPreview()
        XCTAssertEqual(editor.info.recipe.lookLut?.sha256, lut.sha256)
        await editor.undo()
        await editor.finishThumbnailUpdate()
        XCTAssertEqual(editor.info.currentRevision, 2)
        XCTAssertTrue(editor.info.canRedo)

        let backup = try await opener.prepareProjectCopy(project.project)
        defer { try? FileManager.default.removeItem(at: backup.deletingLastPathComponent()) }
        XCTAssertEqual(backup.pathExtension, "photoproj")
        XCTAssertFalse(FileManager.default.fileExists(atPath: backup.appending(path: ".lock").path))
        let (restored, _) = try await opener.restoreProject(backup)
        XCTAssertNotEqual(restored.id, project.project.id)
        let restoredProject = try await opener.resume(restored)
        XCTAssertEqual(try restoredProject.session.inspect(includeStats: false).history,
                       try project.session.inspect(includeStats: false).history)
        XCTAssertEqual(restoredProject.inspection.project.originalSha256, editor.info.originalSha256)
        XCTAssertEqual(restoredProject.inspection.project.luts, [lut])
        let original = restored.directory.appending(path: editor.info.originalPath)
        XCTAssertEqual(try Data(contentsOf: original), try Data(contentsOf: source))

        let reopened = EditorModel(restoredProject, schema: schema, library: library)
        await reopened.redo()
        await reopened.finishThumbnailUpdate()
        XCTAssertEqual(reopened.info.recipe.lookLut?.sha256, lut.sha256)
        XCTAssertEqual(try project.session.inspect().project.currentRevision, 2)
        XCTAssertEqual(try library.list().count, 2)
    }

    func testBuiltInLooksAreAttributedAndExposeManualControls() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let editor = EditorModel(try library.create(from: source), schema: try RustSession.loadSchema(), library: library)
        let tools = Set(StudioTool.available(in: editor, language: .zhCN).map(\.id))
        let categories = Set(editor.schema.presets.map(\.category))
        XCTAssertEqual(editor.schema.presets.count, 100)
        for category in ["ins", "photographers"] {
            let collection = editor.schema.presets.filter { $0.category == category }
            XCTAssertEqual(collection.count, 10)
            XCTAssertNotEqual(AppStrings(.en).categoryLabel(category), category)
            for preset in collection {
                let thumbnail = try await editor.lookThumbnail(preset)
                XCTAssertGreaterThan(thumbnail.width, 0, preset.id)
            }
        }
        XCTAssertTrue(categories.isSuperset(of: ["film", "cinematic", "japanese", "landscape", "monochrome",
                                                  "street", "travel", "portrait", "night", "still-life"]))
        editor.mode = .looks
        for preset in editor.schema.presets {
            XCTAssertFalse(preset.sources.isEmpty, preset.id)
            XCTAssertNotEqual(AppStrings(.zhCN).categoryLabel(preset.category), preset.category)
            editor.selectPreset(preset, name: preset.name.en)
            let plan = try XCTUnwrap(editor.presetDraft)
            let changes = try await editor.lookChanges(plan, strength: 1)
            XCTAssertFalse(changes.isEmpty, preset.id)
            for change in changes {
                let tool = change.id.hasPrefix("curve.") ? "curve.master" : change.id
                XCTAssertTrue(tools.contains(tool), "\(preset.id) → \(change.id)")
            }
        }
        XCTAssertEqual(editor.info.currentRevision, 0)
    }

    func testPhotoSkillsAndPresetBatch() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let schema = try RustSession.loadSchema()
        let editor = EditorModel(try library.create(from: source), schema: schema, library: library)
        XCTAssertEqual(schema.photoSkills.count, 6)
        let notices = try RustSession.loadLicenses().notices
        XCTAssertTrue(notices.contains("RapidRAW-Presets"))
        XCTAssertTrue(notices.contains("dancancer/RawLab/releases/tag/v0.18.0"))
        XCTAssertTrue(notices.contains("感谢 dancancer"))
        XCTAssertTrue(notices.contains("Thank you to dancancer"))
        let rapid = root.appending(path: "Street.rrpreset")
        let pp3 = root.appending(path: "Light.pp3")
        try #"{"creator":"Test artist","presets":[{"preset":{"adjustments":{"exposure":0.6,"contrast":12}}}]}"#
            .write(to: rapid, atomically: true, encoding: .utf8)
        try "[Luminance Curve]\nEnabled=true\nLCurve=3;0;0;0.5;0.61;1;1;".write(to: pp3, atomically: true, encoding: .utf8)
        editor.mode = .looks
        let message = await editor.importPresets([rapid, pp3, rapid, source], language: .en)
        XCTAssertTrue(message?.contains("Saved 2") == true)
        XCTAssertNil(editor.presetDraft)
        XCTAssertEqual(editor.info.currentRevision, 0)
        let item = try XCTUnwrap(editor.galleryPresets.first { $0.name.en == "Street" })
        XCTAssertTrue(item.description.zhCn.contains("Test artist"))
        editor.selectPreset(item, name: item.name.en)
        editor.presetStrength = 0.5
        await editor.render(editor.previewRequest)
        XCTAssertEqual(editor.displayFrame.recipe.lightExposure, 0.3, accuracy: 0.0001)
        await editor.commitPreview()
        XCTAssertEqual(editor.info.recipe.lightContrast, 6)
        await editor.undo()
        XCTAssertEqual(editor.info.recipe.lightExposure, 0)
    }

    func testFilmstripCodesCoverTheCatalogInSeriesOrder() throws {
        let presets = try RustSession.loadSchema().presets
        let strip = FilmstripLook.ordered(presets)
        let codes = strip.compactMap(\.code)
        XCTAssertEqual(Set(strip.map(\.id)), Set(presets.map(\.id)))
        XCTAssertEqual(Set(codes).count, presets.count)
        XCTAssertEqual(codes, codes.sorted())
        XCTAssertEqual(strip.first?.code, "A01")
        XCTAssertEqual(strip.first { $0.id == "atlas-sunlit-salt" }?.code, "M01")
        XCTAssertEqual(strip.last?.code, "N16")
        XCTAssertEqual(strip.first?.id, "ins-oat")
        XCTAssertEqual(strip.first { $0.id == "leiter-umbrella" }?.code, "B01")
        XCTAssertEqual(strip.first { $0.id == "kodak-portra-400" }?.code, "C01")
    }

    func testApplyLookStaysEnabledAcrossStrengthFrames() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let preset = try XCTUnwrap(model.galleryPresets.first { $0.id == "ins-oat" })
        model.mode = .looks
        model.selectPreset(preset, name: preset.name.en)
        XCTAssertFalse(model.canApplyPreview)
        await model.render(model.previewRequest)
        XCTAssertTrue(model.canApplyPreview)
        for dragging in [false, true] {
            model.interactive = dragging
            for strength in [0.8, 0.35, 0.65] {
                model.presetStrength = strength
                XCTAssertTrue(model.canApplyPreview, "Apply look disabled before frame at \(strength)")
                await model.render(model.previewRequest)
                XCTAssertTrue(model.canApplyPreview)
            }
        }
        model.interactive = false
        XCTAssertTrue(model.canApplyPreview)
        model.presetStrength = 0
        XCTAssertFalse(model.canApplyPreview)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 0)
        model.presetStrength = 0.42
        model.showsHistogram = true
        model.isHoldingOriginal = true
        XCTAssertFalse(model.canApplyPreview)
        model.isHoldingOriginal = false
        XCTAssertTrue(model.canApplyPreview)
        let expected = try project.session.previewPlan(XCTUnwrap(model.presetDraft), strength: 0.42)
        await model.commitPreview()
        XCTAssertEqual(model.info.recipe, expected.recipe)
        XCTAssertEqual(model.info.currentRevision, 1)
        model.presetDraft = EditPlanPayload(
            schemaVersion: 1, assetId: model.info.assetId, baseRevision: 1,
            requestId: UUID().uuidString, summary: "Unchanged exposure", intentUnderstanding: nil,
            operations: [.init(op: "set", id: "light.exposure", value: .number(model.info.recipe.lightExposure))]
        )
        model.presetStrength = 1
        await model.render(model.previewRequest)
        XCTAssertFalse(model.canApplyPreview)
        model.presetStrength = 0.5
        XCTAssertFalse(model.canApplyPreview, "A no-op look should not flash enabled between frames")
        await model.finishThumbnailUpdate()
    }

    func testProposalButtonsStayEnabledAndUseLatestStrength() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        try await model.learnTutorial("曝光 +0.6 EV\n高光 -20", language: .zhCN)
        await model.render(model.previewRequest)
        let candidate = try XCTUnwrap(model.currentCandidate)
        let operation = try XCTUnwrap(candidate.plan.operations.first)
        model.toggleOperation(operation)
        XCTAssertFalse(model.canApplyPreview)
        XCTAssertFalse(model.canSaveProposal)
        model.toggleOperation(operation)
        model.interactive = true
        for strength in [0.35, 0.9, 0.5] {
            model.updateStrength(strength)
            XCTAssertTrue(model.canApplyPreview)
            XCTAssertTrue(model.canSaveProposal)
            await model.render(model.previewRequest)
        }
        model.interactive = false
        model.updateStrength(0.25)
        let didSave = await model.saveProposal(named: "Quarter", language: .en)
        XCTAssertTrue(didSave)
        let saved = try XCTUnwrap(model.galleryPresets.first { $0.name.en == "Quarter" })
        XCTAssertEqual(saved.operations.first { $0.controlId == "light.exposure" }?.value, .number(0.15))
        model.updateStrength(0.75)
        let expected = try project.session.previewPlan(candidate.filteredPlan, strength: 0.75)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 1)
        XCTAssertEqual(model.info.recipe, expected.recipe)
        XCTAssertEqual(model.currentCandidate?.acceptedRecipe, expected.recipe)
        XCTAssertEqual(model.lastAgentSteps, AgentStepRecord(changes: expected.changes, applied: true))
        await model.finishThumbnailUpdate()
    }

    func testFeaturedLooksCommitHalfStrengthAndUndo() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let schema = try RustSession.loadSchema()
        for id in ["ins-oat", "leiter-umbrella"] {
            let project = try library.create(from: source)
            let editor = EditorModel(project, schema: schema, library: library)
            let initial = editor.info.recipe
            let preset = try XCTUnwrap(editor.galleryPresets.first { $0.id == id })
            editor.mode = .looks
            editor.selectPreset(preset, name: preset.name.zhCn)
            editor.presetStrength = 0.5
            await editor.render(editor.previewRequest)
            XCTAssertEqual(editor.info.currentRevision, 0)
            let preview = try project.session.previewPlan(XCTUnwrap(editor.presetDraft), strength: 0.5)
            await editor.commitPreview()
            XCTAssertEqual(editor.info.currentRevision, 1)
            XCTAssertEqual(editor.info.recipe, preview.recipe)
            let output = root.appending(path: "\(id).png")
            _ = try project.session.export(to: output, format: "png", colorSpace: "srgb", quality: 92, maxEdge: 320)
            let digest = SHA256.hash(data: try Data(contentsOf: output))
            print("[preset parity] \(id) \(digest)")
            await editor.undo()
            XCTAssertEqual(editor.info.recipe, initial)
            await editor.finishThumbnailUpdate()
        }
    }

    func testTutorialSavesOnlySelectedAdjustmentsAtPreviewStrengthForManualEditing() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: source)
        let editor = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let exposure = try XCTUnwrap(editor.schema.controls.first { $0.id == "light.exposure" })
        let tutorial = "曝光 +0.3 EV\n高光 -25\n阴影 +18\n自然饱和度 +10"
        try await editor.learnTutorial(tutorial, language: .zhCN)
        XCTAssertEqual(editor.mode, .chat)
        let proposal = try XCTUnwrap(editor.currentCandidate)
        XCTAssertEqual(proposal.learningSource, .tutorial)
        XCTAssertFalse(proposal.prompt.contains(tutorial))
        let skip = try XCTUnwrap(proposal.plan.operations.first { $0.controlId == "light.highlights" })
        editor.toggleOperation(skip)
        editor.updateStrength(0.5)
        XCTAssertFalse(editor.canSaveProposal)
        await editor.render(editor.previewRequest)
        let didSave = await editor.saveProposal(named: "半强度", language: .zhCN)
        XCTAssertTrue(didSave, editor.errorMessage ?? "")
        XCTAssertEqual(editor.info.currentRevision, 0)
        await editor.commitPreview()
        XCTAssertEqual(editor.info.currentRevision, 1)
        XCTAssertTrue(editor.canSaveProposal)
        let applied = editor.info.recipe
        XCTAssertEqual(applied.lightExposure, 0.15, accuracy: 0.0001)
        XCTAssertEqual(applied.lightHighlights, 0)
        XCTAssertEqual(applied.lightShadows, 9)
        XCTAssertEqual(applied.colorVibrance, 5)
        editor.mode = .adjust
        editor.selectControl(exposure.id)
        XCTAssertEqual(editor.number(exposure), applied.lightExposure, accuracy: 0.0001)
        let edited = StudioTool.available(in: editor, language: .zhCN).filter { $0.isEdited(in: editor) }
        XCTAssertEqual(Set(edited.map(\.id)), ["light.exposure", "light.shadows", "color.vibrance"])
        editor.setNumber(0.25, for: exposure, language: .zhCN)
        await editor.render(editor.previewRequest)
        await editor.commitPreview()
        XCTAssertEqual(editor.info.recipe.lightExposure, 0.25)
        XCTAssertEqual(editor.info.recipe.lightShadows, applied.lightShadows)

        let next = EditorModel(try library.create(from: source), schema: editor.schema, library: library)
        let saved = try XCTUnwrap(next.galleryPresets.first { $0.name.zhCn == "半强度" })
        XCTAssertEqual(saved.category, "imported")
        let strip = FilmstripLook.ordered(next.galleryPresets)
        XCTAssertEqual(strip.first?.id, saved.id)
        XCTAssertNil(strip.first?.code)
        XCTAssertEqual(strip.first { $0.id == "ins-oat" }?.code, "A01")
        XCTAssertFalse(saved.operations.contains { $0.controlId == skip.controlId })
        next.mode = .looks
        next.selectPreset(saved, name: saved.name.zhCn)
        await next.render(next.previewRequest)
        await next.commitPreview()
        XCTAssertEqual(next.info.recipe, applied)
        XCTAssertEqual(next.number(exposure), applied.lightExposure, accuracy: 0.0001)
    }

    func testBeforeAfterProposalFitsRenderedPhotoAndSavesAfterApplying() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: source)
        let editor = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let before = root.appending(path: "before.png")
        let after = root.appending(path: "after.png")
        _ = try project.session.export(to: before, format: "png", colorSpace: "srgb", quality: 92, maxEdge: 960)
        editor.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.65)), label: "Exposure")
        await editor.render(editor.previewRequest)
        await editor.commitPreview()
        _ = try project.session.export(to: after, format: "png", colorSpace: "srgb", quality: 92, maxEdge: 960)
        await editor.undo()
        let base = editor.info.currentRevision
        let beforeInput = try await LearnLookInput.load(before)
        let afterInput = try await LearnLookInput.load(after)
        try await editor.matchReference(afterInput, language: .zhCN)
        let single = try XCTUnwrap(editor.currentCandidate)
        XCTAssertEqual(single.learningSource, .reference)
        XCTAssertFalse(single.generatedByAI)
        XCTAssertNil(editor.references)
        XCTAssertFalse(editor.sendPhoto)
        XCTAssertEqual(single.plan.baseRevision, base)
        // Single-reference fitting targets the look, not the source adjustment.
        let expected = try project.session.matchLook(reference: after, mode: .full, protectSkin: true, language: .zhCN)
        XCTAssertEqual(single.plan.operations, expected.operations)
        XCTAssertFalse(single.directions.isEmpty)
        await editor.render(editor.previewRequest)
        for hint in single.directions {
            let change = try XCTUnwrap(editor.displayFrame.changes.first { $0.id == hint.id })
            guard case let .number(from) = change.before, case let .number(to) = change.after else {
                return XCTFail("Expected a numeric control for \(hint.id)")
            }
            XCTAssertNotEqual(from, to)
            XCTAssertEqual(hint.direction, to > from ? .increase : .decrease)
            XCTAssertTrue(hint.previewed)
        }
        XCTAssertNotEqual(editor.displayFrame.recipe, editor.info.recipe)
        XCTAssertEqual(editor.info.currentRevision, base)
        try await LearnLookInput.withPair(beforeInput, afterInput) { first, second in
            try await editor.learnPair(before: first, after: second, language: .en)
        }
        let proposal = try XCTUnwrap(editor.currentCandidate)
        XCTAssertEqual(proposal.learningSource, .pair)
        XCTAssertTrue(proposal.directions.contains { $0.id == "light.exposure" && $0.direction == .increase })
        XCTAssertEqual(proposal.plan.baseRevision, base)
        XCTAssertFalse(proposal.plan.operations.isEmpty)
        await editor.render(editor.previewRequest)
        let preview = editor.displayFrame.recipe
        XCTAssertGreaterThan(preview.lightExposure, 0)
        XCTAssertEqual(editor.info.currentRevision, base)
        await editor.commitPreview()
        XCTAssertEqual(editor.info.recipe, preview)
        let didSave = await editor.saveProposal(named: "Brighter", language: .en)
        XCTAssertTrue(didSave, editor.errorMessage ?? "")
        let item = try XCTUnwrap(editor.galleryPresets.first { $0.name.en == "Brighter" })
        XCTAssertEqual(item.tags, ["PAIR"])
        let savedOriginal = project.project.directory.appending(path: editor.info.originalPath)
        XCTAssertEqual(try Data(contentsOf: savedOriginal), try Data(contentsOf: source))
    }

    func testNonuniform3DLMatchesCLIExport() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try await ProjectOpener(library: library).importFile(source, scoped: false)
        let editor = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let file = root.appending(path: "Knots.3dl")
        var table = "0 64 1024\n"
        for r in 0..<3 {
            for g in 0..<3 {
                for b in 0..<3 { table += "\(b * 511) \(g * 511) \(r * 511)\n" }
            }
        }
        try table.write(to: file, atomically: true, encoding: .utf8)
        await editor.importLUT(file)
        let lut = try XCTUnwrap(editor.info.luts.first)
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(editor.info.currentRevision, 0)
        editor.chooseLUT(lut, strength: 0.5, language: .en)
        await editor.render(editor.previewRequest)
        XCTAssertEqual(editor.displayFrame.recipe.lookLut?.strength, 0.5)
        await editor.commitPreview()
        XCTAssertEqual(editor.info.recipe.lookLut?.sha256, lut.sha256)
        let output = root.appending(path: "mesh.png")
        _ = try project.session.export(to: output, format: "png", colorSpace: "srgb", quality: 92, maxEdge: 320)
        let digest = SHA256.hash(data: try Data(contentsOf: output)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(digest, "97f27e1c16b2b0448aac6d761160156d6a82517453b20fb3735c2c370fb694ba")
    }

    func testImportedPresetMaskAndCSPRoundTrip() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let opener = ProjectOpener(library: library)
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try await opener.importFile(source, scoped: false)
        let editor = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let original = try XCTUnwrap(project.frame.dataProvider?.data) as Data

        let xmp = root.appending(path: "Exposure.xmp")
        try """
            <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
            <rdf:Description xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/" crs:Exposure2012="+1.0">
              <crs:MaskGroupBasedCorrections><rdf:Seq><rdf:li crs:Exposure2012="+4"/></rdf:Seq></crs:MaskGroupBasedCorrections>
            </rdf:Description></rdf:RDF>
            """.write(to: xmp, atomically: true, encoding: .utf8)
        editor.mode = .looks
        await editor.importPreset(xmp)
        XCTAssertEqual(editor.importedPreset?.skipped, ["MaskGroupBasedCorrections"])
        XCTAssertEqual(editor.info.currentRevision, 0)
        editor.presetStrength = 0.5
        await editor.render(editor.previewRequest)
        XCTAssertEqual(editor.displayFrame.recipe.lightExposure, 0.5)
        await editor.commitPreview()
        XCTAssertNil(editor.importedPreset)

        editor.mode = .adjust
        let csp = root.appending(path: "Inverse.csp")
        let pre = String(repeating: "2\n0 1\n0 1\n", count: 3)
        try "CSPLUTV100\n1D\n\(pre)2\n1 1 1\n0 0 0\n".write(to: csp, atomically: true, encoding: .utf8)
        await editor.importLUT(csp)
        let lut = try XCTUnwrap(editor.info.luts.first)
        XCTAssertEqual(editor.previewLUT?.strength, 0.85)
        XCTAssertEqual(lut.relativePath, "assets/luts/\(lut.sha256).csp")
        editor.chooseLUT(lut, strength: 0.65, language: .en)
        await editor.render(editor.previewRequest)
        await editor.commitPreview()
        XCTAssertEqual(editor.info.recipe.lookLut?.strength, 0.65)
        let graded = try XCTUnwrap(editor.displayFrame.image.dataProvider?.data) as Data
        XCTAssertNotEqual(original, graded)

        // Black protects the entire original. Inverting restores both adjustments.
        let file = root.appending(path: "Protect.png")
        let pixels = try XCTUnwrap(CGDataProvider(data: Data(repeating: 0, count: 20) as CFData))
        let gray = try XCTUnwrap(CGImage(width: 4, height: 5, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 4,
                                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: pixels,
                                       decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let output = try XCTUnwrap(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(output, gray, nil)
        XCTAssertTrue(CGImageDestinationFinalize(output))
        await editor.importMask(file, language: .en)
        let mask = try XCTUnwrap(editor.info.masks.first)
        XCTAssertEqual(editor.previewMask?.sha256, mask.sha256)
        XCTAssertEqual(editor.info.currentRevision, 2)
        await editor.render(editor.previewRequest)
        XCTAssertEqual(try XCTUnwrap(editor.displayFrame.image.dataProvider?.data) as Data, original)
        editor.chooseMask(mask, inverted: true, language: .en)
        await editor.render(editor.previewRequest)
        XCTAssertEqual(try XCTUnwrap(editor.displayFrame.image.dataProvider?.data) as Data, graded)
        await editor.commitPreview()
        await editor.undo()
        await editor.finishThumbnailUpdate()
        let backup = try await opener.prepareProjectCopy(project.project)
        defer { try? FileManager.default.removeItem(at: backup.deletingLastPathComponent()) }
        let (restored, _) = try await opener.restoreProject(backup)
        let reopened = try await opener.resume(restored)
        let copy = EditorModel(reopened, schema: editor.schema, library: library)
        let importedLook = try XCTUnwrap(copy.galleryPresets.first(where: { $0.category == "imported" }))
        XCTAssertEqual(importedLook.name.en, "Exposure")
        copy.removeImportedPreset(importedLook)
        XCTAssertFalse(copy.galleryPresets.contains(where: { $0.category == "imported" }))
        await copy.redo()
        XCTAssertEqual(copy.info.recipe.lookMask, MaskRef(sha256: mask.sha256, inverted: true))
        XCTAssertEqual(copy.info.recipe.lookLut?.sha256, lut.sha256)
        XCTAssertEqual(copy.info.originalSha256, editor.info.originalSha256)
        XCTAssertEqual(copy.info.formatVersion, 2)
        await copy.render(copy.previewRequest)
        XCTAssertEqual(try XCTUnwrap(copy.displayFrame.image.dataProvider?.data) as Data, graded)
        await copy.finishThumbnailUpdate()

        try FileManager.default.removeItem(at: restored.directory.appending(path: mask.relativePath))
        await copy.render(copy.previewRequest)
        XCTAssertNil(copy.lastRenderedRequest, "A missing mask must invalidate the preview cache.")
        try Data([1]).write(to: backup.appending(path: mask.relativePath))
        XCTAssertThrowsError(try PortableProject.copy(from: backup, to: root.appending(path: "broken.photoproj"))) { error in
            guard case ProjectTransferError.checksumMismatch = error else { return XCTFail("Unexpected error \(error)") }
        }
    }

    func testCancellingAProjectRestoreWhileTheFileProviderWaits() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let opener = ProjectOpener(library: library)
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let original = try await opener.importFile(source, scoped: false)
        let backup = try await opener.prepareProjectCopy(original.project)
        defer { try? FileManager.default.removeItem(at: backup.deletingLastPathComponent()) }
        let manifestURL = backup.appending(path: "manifest.json")
        let manifest = try Data(contentsOf: manifestURL)
        let staging = PortableProject.stagingRoot
        let stagedBefore = Set(try FileManager.default.contentsOfDirectory(atPath: staging.path))

        let waiting = expectation(description: "File provider received a coordination request")
        let stopped = expectation(description: "Cancelled restore returned")
        let presenter = WaitingProjectPresenter(url: backup, waiting: waiting)
        NSFileCoordinator.addFilePresenter(presenter)
        let request = Task {
            defer { stopped.fulfill() }
            return try await opener.restoreProject(backup)
        }
        await fulfillment(of: [waiting], timeout: 5)
        request.cancel()
        await fulfillment(of: [stopped], timeout: 5)
        presenter.release.signal()
        NSFileCoordinator.removeFilePresenter(presenter)

        do {
            _ = try await request.value
            XCTFail("A cancelled restore should not return a library project.")
        } catch is CancellationError {
            XCTAssertEqual(try library.list().map(\.id), [original.project.id])
            XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: staging.path)), stagedBefore)
            XCTAssertEqual(try Data(contentsOf: manifestURL), manifest)
        }
        let (retry, _) = try await opener.restoreProject(backup)
        XCTAssertEqual(Set(try library.list().map(\.id)), [original.project.id, retry.id])
        let restored = try await opener.resume(retry)
        XCTAssertEqual(restored.inspection.project.originalSha256, original.inspection.project.originalSha256)
    }

    func testCancelledProjectCopyPreparationLeavesTheProjectAvailable() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let opener = ProjectOpener(library: library)
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let original = try await opener.importFile(source, scoped: false)
        let staging = PortableProject.stagingRoot
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let stagedBefore = Set(try FileManager.default.contentsOfDirectory(atPath: staging.path))

        let request = Task { try await opener.prepareProjectCopy(original.project) }
        request.cancel()
        do {
            _ = try await request.value
            XCTFail("A cancelled preparation should not leave a copy.")
        } catch is CancellationError {
            XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: staging.path)), stagedBefore)
            XCTAssertEqual(try library.list().map(\.id), [original.project.id])
        }
        let retry = try await opener.prepareProjectCopy(original.project)
        defer { try? FileManager.default.removeItem(at: retry.deletingLastPathComponent()) }
        let copy = retry.appending(path: original.inspection.project.originalPath)
        XCTAssertEqual(try Data(contentsOf: copy), try Data(contentsOf: source))
    }

    func testInvalidPortableProjectDoesNotCreateALibraryEntry() throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: source)
        let backup = try library.prepareProjectCopy(project.project)
        defer { try? FileManager.default.removeItem(at: backup.deletingLastPathComponent()) }
        let manifestFile = backup.appending(path: "manifest.json")
        let original = backup.appending(path: project.inspection.project.originalPath)
        let manifestData = try Data(contentsOf: manifestFile)
        var manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: manifestData) as? [String: Any])
        manifest["originalPath"] = "assets/original/.."
        try JSONSerialization.data(withJSONObject: manifest).write(to: manifestFile)
        XCTAssertThrowsError(try library.restoreProject(from: backup))

        try manifestData.write(to: manifestFile)
        try Data("changed".utf8).write(to: original)
        XCTAssertThrowsError(try library.restoreProject(from: backup)) { error in
            guard case ProjectTransferError.checksumMismatch = error else { return XCTFail("Expected checksum mismatch.") }
        }
        try FileManager.default.removeItem(at: original)
        try FileManager.default.copyItem(at: source, to: original)
        let history = backup.appending(path: "history")
        let initialRevision = history.appending(path: "rev-000000.json")
        let renamedRevision = history.appending(path: "rev-0.json")
        try FileManager.default.moveItem(at: initialRevision, to: renamedRevision)
        XCTAssertThrowsError(try library.restoreProject(from: backup))
        try FileManager.default.moveItem(at: renamedRevision, to: initialRevision)

        try FileManager.default.removeItem(at: original)
        try FileManager.default.createSymbolicLink(at: original, withDestinationURL: source)
        XCTAssertThrowsError(try library.restoreProject(from: backup))
        XCTAssertEqual(try library.list().map(\.id), [project.project.id])
        let folders = try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "Projects").path)
        XCTAssertEqual(folders, [project.project.directory.lastPathComponent])
    }

    func testIncomingProjectURLRequiresLocalProjectPackage() throws {
        XCTAssertTrue(PortableProject.isProjectURL(URL(filePath: "/tmp/Photo.photoproj", directoryHint: .isDirectory)))
        XCTAssertTrue(PortableProject.isProjectURL(URL(filePath: "/tmp/Photo.PHOTOPROJ", directoryHint: .isDirectory)))
        XCTAssertFalse(PortableProject.isProjectURL(URL(filePath: "/tmp/Photo.photoproj.zip")))
        XCTAssertFalse(PortableProject.isProjectURL(try XCTUnwrap(URL(string: "https://example.invalid/Photo.photoproj"))))
    }

    func testDraftStepsGroupDragsBranchAndKeepVersionHistory() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let model = EditorModel(try library.create(from: photo), schema: try RustSession.loadSchema(), library: library)
        let exposure = try XCTUnwrap(model.activeControl)
        model.interactive = true
        for i in 1...50 { model.setNumber(Double(i) / 100, for: exposure, language: .en) }
        model.interactive = false
        model.selectCanvasControl("light.contrast")
        let contrast = try XCTUnwrap(model.activeControl)
        model.setNumber(15, for: contrast, language: .en)
        model.setNumber(nil, for: contrast, language: .en)
        await model.stepBack()
        XCTAssertEqual(model.number(contrast), 15)
        await model.stepBack()
        XCTAssertEqual(model.number(exposure), 0.5)
        XCTAssertEqual(model.number(contrast), 0)
        await model.stepBack()
        XCTAssertNil(model.manualDraft)
        XCTAssertFalse(model.canUndoStep)
        await model.stepForward()
        XCTAssertEqual(model.number(exposure), 0.5)
        model.setNumber(22, for: contrast, language: .en)
        XCTAssertFalse(model.canRedoStep)
        XCTAssertEqual(model.info.currentRevision, 0)
        await model.commitPreview()
        XCTAssertFalse(model.hasDraftHistory)
        XCTAssertEqual(model.info.currentRevision, 1)
        await model.stepBack()
        XCTAssertEqual(model.info.recipe.lightExposure, 0)
        await model.stepForward()
        XCTAssertEqual(model.info.recipe.lightContrast, 22)
        model.setNumber(33, for: contrast, language: .en)
        model.discardManualDraft()
        XCTAssertFalse(model.hasDraftHistory)
    }

    func testSplitReferencePreservesGeometryAndDraft() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let model = EditorModel(try library.create(from: photo), schema: try RustSession.loadSchema(), library: library)
        model.setNumber(1.3, for: try XCTUnwrap(model.activeControl), language: .en)
        model.rotateClockwise(label: "Rotate")
        await model.render(model.previewRequest)
        let draft = model.manualDraft
        let reference = model.splitReference
        XCTAssertEqual(reference.geometryRotate90, 90)
        XCTAssertEqual(reference.lightExposure, 0)
        let image = try await model.comparisonImage(for: reference)
        XCTAssertEqual(image.width, model.displayFrame.image.width)
        XCTAssertEqual(image.height, model.displayFrame.image.height)
        XCTAssertEqual(model.manualDraft, draft)
        XCTAssertEqual(model.info.currentRevision, 0)
        await model.stepBack()
        XCTAssertEqual(model.number(try XCTUnwrap(model.activeControl)), 1.3)
        await model.stepBack()
        XCTAssertNil(model.manualDraft)
    }

    func testNoImplicitAdvisorWhenKeyIsMissing() throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let model = EditorModel(try library.create(from: photo), schema: try RustSession.loadSchema(), library: library)
        model.mode = .chat
        model.prompt = "Lift the shadows"
        for config in [ProviderConfiguration(), ProviderConfiguration(profile: "mock")] {
            XCTAssertThrowsError(try model.prepareAgentRequest(configuration: config, language: .en))
            model.send(configuration: config, language: .en)
            XCTAssertEqual(model.connectingTasks, 0)
            XCTAssertNil(model.currentCandidate)
            XCTAssertEqual(model.prompt, "Lift the shadows")
        }
    }

    func testCanvasNumericDraftResetCancelAndGroupedUndo() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let exposure = try XCTUnwrap(model.activeControl)
        model.setNumber(0.35, for: exposure, language: .en)
        model.selectCanvasControl("wb.kelvin")
        XCTAssertEqual(model.selectedControl, exposure.id, "RAW-only temperature is unavailable on JPEG.")
        model.selectCanvasControl("light.contrast")
        let contrast = try XCTUnwrap(model.activeControl)
        model.setNumber(12, for: contrast, language: .en)
        model.setNumber(nil, for: contrast, language: .en)
        XCTAssertEqual(model.number(contrast), 0)
        XCTAssertEqual(model.number(exposure), 0.35)
        model.discardManualDraft()
        XCTAssertEqual(model.number(exposure), 0)
        XCTAssertEqual(model.info.currentRevision, 0)

        model.setNumber(12, for: contrast, language: .en)
        model.selectCanvasControl(exposure.id)
        model.setNumber(0.35, for: exposure, language: .en)
        XCTAssertEqual(model.manualDraft?.operations.count, 2)
        await model.render(model.previewRequest)
        await model.commitPreview()
        let applied = model.info.recipe
        XCTAssertEqual(model.info.currentRevision, 1)
        XCTAssertEqual(applied.lightExposure, 0.35, accuracy: 0.0001)
        XCTAssertEqual(applied.lightContrast, 12)
        var options = ExportOptions()
        options.format = .png
        options.longestEdge = 640
        let file = try await model.export(options)
        let hash = SHA256.hash(data: try Data(contentsOf: file.file)).map { String(format: "%02x", $0) }.joined()
        print("Canvas tuning PNG SHA-256 \(hash)")
        await model.undo()
        XCTAssertEqual(model.info.recipe, project.inspection.project.recipe)
        await model.redo()
        XCTAssertEqual(model.info.recipe, applied)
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

    func testComparisonAndCommitReuseMatchingFullPreview() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: source)
        let editor = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        editor.showsHistogram = true
        editor.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.5)), label: "Exposure")
        await editor.render(editor.previewRequest)
        let draft = editor.displayFrame
        let draftStats = try XCTUnwrap(draft.stats)
        XCTAssertTrue(editor.canApplyPreview)

        editor.comparison = .before
        await editor.render(editor.previewRequest)
        let before = editor.displayFrame.image
        XCTAssertFalse(before === draft.image)
        XCTAssertTrue(editor.displayFrame.changes.isEmpty)
        editor.comparison = .result
        await editor.render(editor.previewRequest)
        XCTAssertTrue(editor.displayFrame.image === draft.image)
        XCTAssertEqual(editor.displayFrame.stats?.histogramLuma32, draftStats.histogramLuma32)
        XCTAssertTrue(editor.canApplyPreview)

        editor.comparison = .before
        await editor.render(editor.previewRequest)
        XCTAssertTrue(editor.displayFrame.image === before)
        editor.comparison = .result
        editor.showsHistogram = false
        await editor.render(editor.previewRequest)
        XCTAssertTrue(editor.displayFrame.image === draft.image)
        XCTAssertNil(editor.displayFrame.stats)
        await editor.commitPreview()
        XCTAssertEqual(editor.info.currentRevision, 1)
        XCTAssertTrue(editor.attachmentImage === draft.image)
        XCTAssertEqual(editor.info.originalSha256, project.inspection.project.originalSha256)

        editor.showsHistogram = true
        await editor.render(editor.previewRequest)
        XCTAssertTrue(editor.displayFrame.image === draft.image)
        XCTAssertTrue(editor.displayFrame.changes.isEmpty)
        XCTAssertFalse(editor.canApplyPreview)
        await editor.discardCachedPreviews()
        await editor.render(editor.previewRequest)
        XCTAssertFalse(editor.displayFrame.image === draft.image)
        XCTAssertEqual(editor.displayFrame.stats?.histogramLuma32, draftStats.histogramLuma32)
    }

    func testLibraryThumbnailFollowsUndoAndRepairsAnInterruptedUpdate() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let opened = try library.create(from: photo)
        let project = opened.project
        let originalThumbnail = try Data(contentsOf: project.thumbnail)
        let model = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)

        for value in [0.5, -0.5] {
            model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(value)), label: "Exposure")
            await model.render(model.previewRequest)
            await model.commitPreview()
        }
        await model.undo()
        let revision = model.info.currentRevision
        XCTAssertEqual(revision, 3)
        XCTAssertEqual(model.info.recipe.lightExposure, 0.5)
        await model.finishThumbnailUpdate()

        let reference = MobileProject(directory: project.directory, name: project.name, modified: project.modified,
                                      thumbnail: root.appending(path: "expected.jpg"), source: project.source,
                                      canCreateFullRAWProject: project.canCreateFullRAWProject)
        try library.updateThumbnail(for: reference, with: model.attachmentImage, revision: revision)
        XCTAssertEqual(library.thumbnailRevision(for: project), revision)
        XCTAssertEqual(try Data(contentsOf: project.thumbnail), try Data(contentsOf: reference.thumbnail))
        XCTAssertNotEqual(try Data(contentsOf: project.thumbnail), originalThumbnail)

        try originalThumbnail.write(to: project.thumbnail, options: .atomic)
        let reopened = try library.open(project: project)
        XCTAssertEqual(reopened.inspection.project.currentRevision, revision)
        XCTAssertEqual(library.thumbnailRevision(for: project), revision)
        try library.updateThumbnail(for: reference, with: reopened.frame, revision: revision)
        XCTAssertEqual(try Data(contentsOf: project.thumbnail), try Data(contentsOf: reference.thumbnail))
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

    func testDoneRemainsAvailableAndCommitsLatestManualValues() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let model = EditorModel(try library.create(from: photo), schema: try RustSession.loadSchema(), library: library)
        let tools = StudioTool.available(in: model, language: .en)
        for id in ["light.contrast", "color.warmth", "color.tint"] {
            let tool = try XCTUnwrap(tools.first { $0.id == id }, id)
            model.selectTool(tool)
            let spec = try XCTUnwrap(model.activeControl)
            model.interactive = true
            for level in -10...10 {
                model.setNumber(Double(level), for: spec, language: .en)
                XCTAssertTrue(model.canApplyPreview, "Done must not wait for frame delivery")
                await model.render(model.previewRequest)
                XCTAssertTrue(model.canApplyPreview)
            }
            model.interactive = false
            XCTAssertTrue(model.canApplyPreview)
        }
        XCTAssertEqual(model.manualDraft?.operations.count, 3)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 1, model.errorMessage ?? "")
        for id in ["light.contrast", "color.warmth", "color.tint"] {
            XCTAssertEqual(model.scalar(id), 10, id)
        }
        model.selectTool(try XCTUnwrap(tools.first { $0.id == "light.contrast" }))
        model.setNumber(10, for: try XCTUnwrap(model.activeControl), language: .en)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 1, "A neutral edit should not add history.")
        await model.undo()
        XCTAssertEqual(model.scalar("light.contrast"), 0)
        XCTAssertEqual(model.scalar("color.warmth"), 0)
    }

    func testCurveGrabCrossesNeighborsAndCanReverseRepeatedly() throws {
        let fixed = [0.6, 0.4]
        var points = [[0.0, 0.0], [0.25, 0.3], fixed, [1.0, 1.0]]
        var index = 1
        for i in 0..<200 {
            let x = i.isMultiple(of: 2) ? 0.91 : 0.15
            let next = try XCTUnwrap(CurveTool.move(index, to: CGPoint(x: x, y: 0.65), in: points))
            index = next.index
            points = next.points
            XCTAssertEqual(points[index], [x, 0.65])
            XCTAssertTrue(points.contains(fixed))
            XCTAssertEqual(points.count, 4)
            XCTAssertTrue(zip(points, points.dropFirst()).allSatisfy { $0[0] < $1[0] })
        }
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

    func testProposalHandoffUsesCurrentStrengthAndSelectionAcrossComparisons() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let sample = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let opened = try await ProjectOpener(library: library).importFile(sample, scoped: false)
        let model = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)
        let exposure = try XCTUnwrap(model.schema.controls.first { $0.id == "light.exposure" })
        let operation = EditOperationPayload(op: "set", id: exposure.id, value: .number(0.6))
        let plan = EditPlanPayload(schemaVersion: 1, assetId: model.info.assetId, baseRevision: 0,
                                   requestId: UUID().uuidString, summary: "Brighten",
                                   intentUnderstanding: nil, operations: [operation])
        model.turns = [AgentCandidate(prompt: "Brighten", explanation: "Lift the exposure",
                                      provider: "QA", generatedByAI: false, plan: plan, enabled: [exposure.id])]

        model.mode = .chat
        model.updateStrength(0.5)
        await model.render(model.previewRequest)
        let didSave = await model.saveProposal(named: "Half-strength Agent", language: .en)
        XCTAssertTrue(didSave)
        let saved = try XCTUnwrap(model.galleryPresets.first { $0.name.en == "Half-strength Agent" })
        XCTAssertEqual(saved.tags, ["AGENT"])
        XCTAssertEqual(saved.operations.first?.value, .number(0.3))
        model.comparison = .before
        await model.render(model.previewRequest)
        XCTAssertFalse(model.canSaveProposal)
        if case .number(let value)? = model.proposalChanges.first?.after {
            XCTAssertEqual(value, 0.3, accuracy: 1e-9)
        } else {
            XCTFail("The proposal should display its strength-adjusted exposure while comparing before.")
        }
        await model.openManual(exposure.id, from: UUID().uuidString, label: "Exposure")
        XCTAssertEqual(model.mode, .chat)
        XCTAssertNil(model.manualDraft)
        await model.openManual(exposure.id, from: plan.requestId, label: "Exposure")
        XCTAssertEqual(model.mode, .adjust)
        XCTAssertEqual(model.number(exposure), 0.3, accuracy: 1e-9)
        XCTAssertEqual(model.info.currentRevision, 0)

        model.mode = .chat
        await model.render(model.previewRequest)
        model.updateStrength(0.25)
        XCTAssertTrue(model.proposalChanges.isEmpty)
        await model.openManual(exposure.id, from: plan.requestId, label: "Exposure")
        XCTAssertEqual(model.number(exposure), 0.15, accuracy: 1e-9)

        model.mode = .chat
        await model.render(model.previewRequest)
        model.toggleOperation(operation)
        XCTAssertTrue(model.proposalChanges.isEmpty)
        await model.openManual(exposure.id, from: plan.requestId, label: "Exposure")
        XCTAssertNil(model.manualDraft)
        XCTAssertEqual(model.number(exposure), 0, accuracy: 1e-9)
        XCTAssertEqual(model.info.currentRevision, 0)
    }

    func testAgentCardsFollowUndoRedoAndReopeningTheProject() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let opened = try library.create(from: photo)
        let schema = try RustSession.loadSchema()
        let model = EditorModel(opened, schema: schema, library: library)
        func applyProposal(_ prompt: String) async throws {
            model.mode = .chat
            try model.stageTestCandidate(prompt)
            XCTAssertEqual(model.currentCandidate?.state, .staged)
            await model.render(model.previewRequest)
            XCTAssertTrue(model.canApplyPreview)
            await model.commitPreview()
        }

        try await applyProposal("Try black and white")
        model.mode = .adjust
        model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.6)), label: "Exposure")
        await model.render(model.previewRequest)
        await model.commitPreview()
        try await applyProposal("Lift the shadows")
        let threeEdits = model.info.recipe
        XCTAssertEqual(model.info.currentRevision, 3)

        await model.undo()
        XCTAssertEqual(model.turns.map(\.state), [.applied, .undone])
        await model.undo()
        XCTAssertEqual(model.turns.map(\.state), [.applied, .undone])
        await model.undo()
        XCTAssertEqual(model.turns.map(\.state), [.undone, .undone])
        XCTAssertEqual(model.info.recipe, opened.inspection.project.recipe)

        await model.redo()
        XCTAssertEqual(model.turns.map(\.state), [.applied, .undone])
        await model.redo()
        await model.redo()
        XCTAssertEqual(model.turns.map(\.state), [.applied, .applied])
        XCTAssertEqual(model.info.recipe, threeEdits)

        await model.undo()
        model.mode = .adjust
        model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(-0.35)), label: "Exposure")
        await model.render(model.previewRequest)
        await model.commitPreview()
        XCTAssertEqual(model.turns.map(\.state), [.applied, .undone])
        XCTAssertFalse(model.info.canRedo)
        await model.finishThumbnailUpdate()

        let reopenedProject = try library.open(project: opened.project)
        let reopened = EditorModel(reopenedProject, schema: schema, library: library)
        XCTAssertTrue(reopened.turns.isEmpty)
        let steps = try XCTUnwrap(reopened.lastAgentSteps)
        XCTAssertTrue(steps.applied)
        XCTAssertFalse(steps.steps.isEmpty)
        XCTAssertEqual(steps, model.lastAgentSteps)
        XCTAssertFalse(reopened.hasUnappliedEdits)
        AgentStepRecord.write(nil, for: reopened.info)
        XCTAssertEqual(reopened.info.recipe, model.info.recipe)
        XCTAssertEqual(try reopenedProject.session.inspect(includeStats: false).history,
                       try opened.session.inspect(includeStats: false).history)
        XCTAssertEqual(reopened.info.originalSha256, opened.inspection.project.originalSha256)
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
        for format in ExportOptions.Format.allCases where !format.gainMap {
            let url = root.appending(path: "export-\(format.rawValue).\(format.suffix)")
            let result = try project.session.export(to: url, format: format.rawValue,
                                                    colorSpace: "display-p3", quality: 92, maxEdge: 0)
            XCTAssertEqual(result.width, info.width / 2)
            XCTAssertEqual(result.height, info.height / 2)
            XCTAssertEqual(result.colorSpace, "display-p3")
            let encoded = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(encoded, 0, nil) as? [CFString: Any])
            XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, Int(result.width))
            if format == .tiff32 { XCTAssertEqual(properties[kCGImagePropertyDepth] as? Int, 32) }
            if format == .tiff16 || format == .png16 { XCTAssertEqual(properties[kCGImagePropertyDepth] as? Int, 16) }
        }
    }

    func testRotationFlipAndCropPreviewCommitAndUndoTogether() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let opened = try await ProjectOpener(library: library).importFile(source, scoped: false)
        let model = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)
        let original = model.info

        model.rotateClockwise(label: "Rotate")
        model.stage(EditOperationPayload(op: "set", id: "geometry.flipH", value: .number(1)), label: "Flip horizontal")
        model.cropToAspectRatio(1, label: "Crop 1:1")
        model.cropToAspectRatio(4 / 5, label: "Crop 4:5")

        let draft = try XCTUnwrap(model.manualDraft)
        XCTAssertEqual(draft.operations.map(\.controlId), ["geometry.rotate90", "geometry.flipH", "geometry.crop"])
        let readyForCrop = await model.prepareCurrentPreview()
        XCTAssertTrue(readyForCrop)
        XCTAssertEqual(model.displayFrame.recipe.geometryRotate90, 90)
        let preview = model.displayFrame.image
        XCTAssertEqual(Double(preview.width) / Double(preview.height), 0.8, accuracy: 0.002)
        XCTAssertEqual(model.info.currentRevision, 0)

        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 1)
        XCTAssertEqual(model.info.recipe.geometryRotate90, 90)
        XCTAssertTrue(model.info.recipe.geometryFlipH)
        let committed = model.info.recipe

        let output = try await model.export(ExportOptions())
        let image = try XCTUnwrap(CGImageSourceCreateWithURL(output.file as CFURL, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 896)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 1120)

        await model.undo()
        XCTAssertEqual(model.info.recipe, original.recipe)
        await model.redo()
        XCTAssertEqual(model.info.recipe, committed)
        let savedOriginal = opened.project.directory.appending(path: original.originalPath)
        XCTAssertEqual(try Data(contentsOf: savedOriginal), try Data(contentsOf: source))
    }

    func testVersionChoicePreservesDraftAndChangesOnlyTheSelectedExport() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: source)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let initial = model.info
        var options = ExportOptions()
        options.format = .png
        options.longestEdge = 448
        func exported() async throws -> (data: Data, size: CGSize, color: Double) {
            let output = try await model.export(options)
            let data = try Data(contentsOf: output.file)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 160,
                                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 40, height: 40))
            let rgb = try XCTUnwrap(context.data?.assumingMemoryBound(to: UInt8.self))
            var color = 0
            for i in stride(from: 0, to: 6400, by: 4) {
                color += Int(max(rgb[i], rgb[i+1], rgb[i+2]) - min(rgb[i], rgb[i+1], rgb[i+2]))
            }
            return (data, CGSize(width: image.width, height: image.height), Double(color) / 1600)
        }

        let untouched = try await exported()
        XCTAssertGreaterThan(untouched.color, 10)
        model.rotateClockwise(label: "Rotate")
        await model.render(model.previewRequest)
        let rotation = try XCTUnwrap(model.currentDraftFrame)
        let rotatedSize = initial.outputSize(for: rotation.recipe, maxEdge: options.longestEdge)
        XCTAssertNotEqual(untouched.size, rotatedSize)
        let saved = try await exported()
        XCTAssertEqual(untouched.data, saved.data)
        XCTAssertEqual(model.draftMode, .adjust)
        XCTAssertEqual(model.info.currentRevision, 0)
        await model.commitPreview()
        let rotated = try await exported()
        XCTAssertEqual(rotated.size, rotatedSize)
        XCTAssertEqual(model.info.currentRevision, 1)

        model.mode = .looks
        let look = try XCTUnwrap(model.schema.presets.first { $0.id == "platinum-print" })
        model.selectPreset(look, name: look.name.en)
        await model.render(model.previewRequest)
        let printFrame = try XCTUnwrap(model.currentDraftFrame)
        let pin = ComparisonPin(image: printFrame.image, projectPath: model.info.projectPath,
                                recipe: printFrame.recipe, look: model.renderedLook)
        XCTAssertFalse(model.canUndoStep)
        await model.undo()
        XCTAssertEqual(model.draftMode, .looks)
        let color = try await exported()
        XCTAssertEqual(color.data, rotated.data)
        XCTAssertEqual(model.info.currentRevision, 1)
        await model.commitPreview()
        let printExport = try await exported()
        XCTAssertEqual(printExport.size, rotatedSize)
        XCTAssertLessThan(printExport.color, color.color * 0.3)
        XCTAssertEqual(model.info.currentRevision, 2)
        XCTAssertFalse(model.restorePinnedLook(pin, language: .en))
        XCTAssertNil(model.draftMode)
        let original = project.project.directory.appending(path: initial.originalPath)
        XCTAssertEqual(try Data(contentsOf: original), try Data(contentsOf: source))
        await model.finishThumbnailUpdate()
    }

    func testCancelledExportKeepsTheAppliedRevisionAndCanRetry() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: source)
        let operation = EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.5))
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        model.stage(operation, label: "Exposure")
        await model.render(model.previewRequest)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 1)
        let committed = model.info.recipe
        var settings = ExportOptions()
        settings.format = .tiff16
        settings.wideGamut = true
        let options = settings

        let cancelled = Task { try await model.export(options) }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            XCTFail("Cancelling an export must prevent it from returning a file.")
        } catch is CancellationError {
            XCTAssertEqual(model.info.currentRevision, 1)
        }

        var retry: StagedPhotoExport? = try await model.export(options)
        let retryFile = try XCTUnwrap(retry?.file)
        let expected = root.appending(path: "reference.tiff")
        _ = try project.session.export(to: expected, format: "tiff16", colorSpace: "display-p3", quality: 92, maxEdge: 0)
        XCTAssertEqual(SHA256.hash(data: try Data(contentsOf: retryFile)), SHA256.hash(data: try Data(contentsOf: expected)))
        retry = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: retryFile.deletingLastPathComponent().path))
        let saved = try project.session.inspect().project
        XCTAssertEqual(saved.currentRevision, 1)
        XCTAssertEqual(saved.recipe, committed)
        let original = project.project.directory.appending(path: saved.originalPath)
        XCTAssertEqual(try Data(contentsOf: original), try Data(contentsOf: source))
    }

    func testCancellingInFlightRAWExportRemovesItsTemporaryDirectory() async throws {
        let input = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/cr3-canon-r6m2-craw.cr3")
        guard FileManager.default.fileExists(atPath: input.path) else {
            throw XCTSkip("Stage the pinned Canon RAW sample in the RAW Corpus directory.")
        }
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let opener = ProjectOpener(library: library)
        let project = try await opener.importFile(input, scoped: false)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let directory = StagedPhotoExport.directory
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let before = Set(try files.contentsOfDirectory(atPath: directory.path))
        var settings = ExportOptions()
        settings.format = .webp
        let options = settings
        let render = Task { try await model.export(options) }
        defer { render.cancel() }

        let deadline = ContinuousClock.now + .seconds(5)
        var active: Set<String> = []
        while active.isEmpty && ContinuousClock.now < deadline {
            active = Set(try files.contentsOfDirectory(atPath: directory.path)).subtracting(before)
            if active.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        }
        XCTAssertEqual(active.count, 1)
        render.cancel()
        do {
            _ = try await render.value
            XCTFail("A stopped RAW export must not publish a file.")
        } catch is CancellationError {
            XCTAssertEqual(Set(try files.contentsOfDirectory(atPath: directory.path)), before)
        }
        let current = try project.session.inspect().project
        XCTAssertEqual(current.currentRevision, project.inspection.project.currentRevision)
        XCTAssertEqual(current.originalSha256, project.inspection.project.originalSha256)
    }

    func testLookThumbnailRendersThePresetOnTheCurrentRevision() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        let look = try XCTUnwrap(model.schema.presets.first)
        let first = try await model.lookThumbnail(look)
        let cachedFirst = try await model.lookThumbnail(look)
        XCTAssertTrue(first === cachedFirst, "Look thumbnail should reuse the cached frame on the same revision.")
        let gallery = try await model.lookThumbnail(look, gallery: true)
        let cachedGallery = try await model.lookThumbnail(look, gallery: true)
        let stillCachedStrip = try await model.lookThumbnail(look)
        XCTAssertTrue(gallery === cachedGallery)
        XCTAssertTrue(first === stillCachedStrip)
        XCTAssertEqual(max(gallery.width, gallery.height), 480)
        XCTAssertEqual(CGFloat(gallery.width) / CGFloat(gallery.height), model.info.galleryAspect, accuracy: 0.005)

        model.specialty = .grading
        model.stageGrade([.init(op: "set", id: "grading.shadows.hue", value: .number(215)),
                          .init(op: "set", id: "grading.shadows.sat", value: .number(18))], language: .en)
        model.stageGrade([.init(op: "set", id: "grading.highlights.hue", value: .number(38)),
                          .init(op: "set", id: "grading.highlights.sat", value: .number(12))], language: .en)
        XCTAssertEqual(model.manualDraft?.operations.count, 4)
        await model.render(model.previewRequest)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 1)
        let second = try await model.lookThumbnail(look)
        XCTAssertNil(model.presetDraft)
        model.selectPreset(look, name: look.name.en)
        let draft = try XCTUnwrap(model.presetDraft)
        let recipe = try project.session.previewPlan(draft, strength: 1).recipe
        let reference = try project.session.renderFrame(recipe: recipe, maxEdge: 216).image
        let actual = try XCTUnwrap(second.dataProvider?.data) as Data
        XCTAssertEqual(actual, try XCTUnwrap(reference.dataProvider?.data) as Data)
        XCTAssertNotEqual(actual, try XCTUnwrap(first.dataProvider?.data) as Data)
        XCTAssertEqual(try project.session.inspect().project.currentRevision, 1)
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
            let digest = SHA256.hash(data: try Data(contentsOf: output.file)).map { String(format: "%02x", $0) }.joined()
            XCTAssertEqual(digest, expected.sha256, "\(expected.format) \(expected.colorSpace)")
        }
    }

    func testMainlandStorefrontPolicy() throws {
        XCTAssertEqual(AgentRegion.storefront("CHN"), .mainland)
        XCTAssertTrue(try ProviderConfiguration.catalog(for: .unavailable).get().providers.isEmpty)
        let presets = try ProviderConfiguration.catalog(for: .mainland).get().providers
        XCTAssertEqual(presets.map(\.id), ["deepseek", "volcengine", "bailian", "glm", "kimi"])
        XCTAssertEqual(presets.filter(\.supportsVision).map(\.id), ["glm", "kimi"])
        for preset in presets {
            let config = ProviderConfiguration(profile: preset.id, endpoint: preset.baseUrl, model: preset.defaultModel,
                                               eligibleAccount: true, mainland: true)
            try config.validate(for: .mainland)
            XCTAssertThrowsError(try config.validate(for: .international))
            XCTAssertThrowsError(try config.validate(for: .unavailable))
            var other = config
            other.mainland = nil
            XCTAssertNotEqual(other.keyAccount, config.keyAccount)
            XCTAssertThrowsError(try other.validate(for: .mainland))
            XCTAssertFalse(AgentSendPermission.allows(config))
            XCTAssertThrowsError(try ProviderKeyStore.validate(Data("hf_test_only".utf8), config))
            for (key, replacement) in [(\ProviderConfiguration.endpoint, preset.baseUrl + "/proxy"),
                                       (\.model, ""), (\.model, "alias"), (\.profile, "openrouter")] {
                var changed = config
                changed[keyPath: key] = replacement
                XCTAssertThrowsError(try changed.validate(for: .mainland))
            }
            other = config
            other.eligibleAccount = false
            XCTAssertThrowsError(try other.validate(for: .mainland))
        }
    }

    func testMainlandConnectionRejectsForeignAndStaleSettings() async throws {
        try XCTSkipUnless(ProviderConfiguration.region == .mainland)
        let catalog = try ProviderConfiguration.catalog.get()
        let api = try XCTUnwrap(catalog.providers.first { $0.id == "deepseek" })
        var config = ProviderConfiguration(profile: api.id, endpoint: api.baseUrl, model: api.defaultModel,
                                           eligibleAccount: true, mainland: true)
        config.photoOption = .init(account: config.keyAccount, model: config.model, declaredInput: true, enabled: true)
        XCTAssertFalse(config.canAttachPhoto)
        XCTAssertEqual(ProviderConfiguration.effective(saved: try JSONEncoder().encode(config)), config)
        var foreign = config
        foreign.mainland = nil
        XCTAssertTrue(ProviderConfiguration.effective(saved: try JSONEncoder().encode(foreign)).isUnconfigured)
        XCTAssertThrowsError(try OpenRouterCodeLogin.begin())
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        AgentSendPermission.remember(config, in: defaults)
        XCTAssertFalse(AgentSendPermission.allows(config, in: defaults))
        do {
            _ = try await AgentConnection().models(config, draft: "", language: .en, grant: AgentAccess.generation)
            XCTFail("Mainland model discovery must stay disabled")
        } catch ProviderConfigurationError.profile {}
        let activity = AgentActivity()
        activity.record(config, .summary)
        XCTAssertTrue(activity.entries.first?.destination?.contains(api.defaultModel) == true)
        activity.record(foreign, .summary)
        XCTAssertEqual(activity.entries.count, 1)
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let model = EditorModel(try library.create(from: photo), schema: try RustSession.loadSchema(), library: library)
        model.prompt = "适当提亮阴影"
        let request = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .zhCN))
        XCTAssertEqual(request.photoCount, 0)
        model.prompt += "，保护高光"
        model.send(configuration: config, language: .zhCN, approved: request)
        XCTAssertNotNil(model.providerIssue)
        XCTAssertNil(model.pendingPrompt)
        XCTAssertEqual(model.info.currentRevision, 0)
    }

    func testStorefrontAndBYOKProfiles() throws {
        for region in [nil, "", "CN", "chn", "???", "ZZZ", "XXX"] {
            XCTAssertEqual(AgentRegion.storefront(region), .unavailable)
        }
        for region in ["HKG", "MAC", "TWN", "USA", "SGP"] {
            XCTAssertEqual(AgentRegion.storefront(region), .international)
        }
        let catalog = try ProviderConfiguration.catalog.get()
        let apps = catalog.providers.filter { $0.mobileGroup == .openAPI && !$0.baseUrl.isEmpty }
        #if LUMASWAY_REVIEWED_BYOK
        XCTAssertEqual(Set(apps.map(\.id)), MobileAPI.reviewed)
        XCTAssertEqual(catalog.providers.count, 27)
        #else
        XCTAssertEqual(apps.count, 37)
        #endif
        XCTAssertEqual(Set(apps.map { $0.id + "|" + $0.baseUrl }).count, apps.count)
        for id in apps.map(\.id) {
            let preset = try XCTUnwrap(catalog.providers.first { $0.id == id })
            let config = ProviderConfiguration(profile: id, endpoint: preset.baseUrl,
                                               model: preset.defaultModel.isEmpty ? "chosen-model" : preset.defaultModel)
            XCTAssertTrue(config.hasFixedEndpoint)
            let preview = try RustSession.previewProviderConfig(profile: id, baseUrl: preset.baseUrl)
            XCTAssertTrue(preview.resolvedEndpoint.hasPrefix(preset.baseUrl), id)
            XCTAssertEqual(config.modelSetup { _ in false }, .missingKey)
            XCTAssertEqual(config.modelSetup { _ in true }, .configured)
            if id == "deepseek" { XCTAssertEqual(config.model, "deepseek-flash") }
        }
    }

    func testPublicGatewayListsWithoutCredentials() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LUMASWAY_QA_PUBLIC_LISTS"] == "1")
        for id in ["huggingface", "vercel", "opencode"] {
            let preset = try XCTUnwrap(ProviderConfiguration.catalog.get().providers.first { $0.id == id })
            var config = ProviderConfiguration(profile: id, endpoint: preset.baseUrl, model: preset.defaultModel,
                                               eligibleAccount: true, oneTimeKey: true)
            XCTAssertTrue(preset.publicModelList)
            do {
                let models = try await AgentConnection().models(config, draft: "", language: .en, grant: AgentAccess.generation)
                XCTAssertTrue(models.contains { $0.id == config.model }, id)
                if id == "opencode" { XCTAssertFalse(models.contains { $0.id.hasSuffix("-free") }) }
                config.updateImageInput(from: models)
                XCTAssertEqual(config.imageInput, true, id)
                XCTAssertFalse(config.canAttachPhoto)
                print("PUBLIC MODEL LIST \(id) \(models.count)")
            } catch { XCTFail("Public model list unavailable for \(id): \(error)") }
        }
    }

    func testSavedLoginRestoresWithoutWritingSecretsToPreferences() async throws {
        let config = ProviderConfiguration(profile: "huggingface", endpoint: "https://router.huggingface.co/v1",
                                           model: "Qwen/Qwen3.5-9B", eligibleAccount: true)
        let login = try HFLogin(client: "public-test", result: .init(status: "authorized", intervalSecs: nil,
            accessToken: "synthetic-access", refreshToken: "synthetic-refresh", expiresAt: 4_000_000_000))
        let saved = try JSONEncoder().encode(config)
        for secret in [login.access, try XCTUnwrap(login.refresh), login.client] {
            XCTAssertNil(saved.range(of: Data(secret.utf8)))
        }
        let restored = ProviderConfiguration.effective(saved: saved)
        XCTAssertEqual(restored.model, config.model)
        XCTAssertEqual(restored.modelSetup { $0.keyAccount == config.keyAccount }, .configured)
        XCTAssertEqual(restored.modelSetup { _ in false }, .missingKey)
        XCTAssertFalse(restored.canAttachPhoto)
        let item = try login.encoded()
        try ProviderKeyStore.validate(Data(item.utf8), restored)
        let reopened = try XCTUnwrap(HFLogin.stored(item, provider: restored.profile, endpoint: restored.requestEndpoint))
        XCTAssertEqual(try reopened.current(now: 10) { _, _ in throw HFLogin.Failure.retry }, login)
        XCTAssertThrowsError(try HFLogin.stored(item, provider: restored.profile, endpoint: "https://other.example/v1"))
        let expired = try HFLogin(client: login.client, result: .init(status: "authorized", intervalSecs: nil,
            accessToken: login.access, refreshToken: nil, expiresAt: 9))
        XCTAssertThrowsError(try expired.current(now: 10)) { XCTAssertEqual($0 as? HFLogin.Failure, .signIn) }

        let id = UUID()
        let keys = ProviderKeyStore(isolatedTestID: id)
        defer { try? keys.delete() }
        let possible = LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        do {
            try await keys.save(login.access, for: config, mode: .everyUse, language: .en,
                                grant: AgentAccess.generation, login: login)
            XCTAssertTrue(possible)
            let newStore = ProviderKeyStore(isolatedTestID: id)
            XCTAssertEqual(try newStore.protection(for: restored), .everyUse)
            XCTAssertEqual(restored.modelSetup(hasKey: newStore.contains), .configured)
            try await newStore.save("", for: restored, mode: .everyUse, language: .en, grant: AgentAccess.generation)
            try newStore.delete()
            XCTAssertEqual(restored.modelSetup(hasKey: keys.contains), .missingKey)
        } catch AgentSecurityError.passcode {
            XCTAssertFalse(possible)
            XCTAssertFalse(keys.contains(for: restored))
        }
    }

    func testDeviceOAuthIsPinnedAndRequiresPublicClientID() throws {
        let catalog = try ProviderConfiguration.catalog.get().providers
        let hf = try XCTUnwrap(catalog.first { $0.id == "huggingface" })
        XCTAssertEqual(hf.baseUrl, "https://router.huggingface.co/v1")
        XCTAssertTrue(hf.acceptsApiKey)
        XCTAssertEqual(catalog.filter(\.supportsDeviceOAuth).map(\.id), ["huggingface"])
        var target = ProviderConfiguration(profile: hf.id, endpoint: hf.baseUrl, model: hf.defaultModel)
        XCTAssertTrue(target.canAuthorizeDevice)
        XCTAssertFalse(target.canAuthorizeOpenRouter)
        XCTAssertFalse(target.canAttachPhoto)
        target.oneTimeKey = true
        XCTAssertFalse(target.canAuthorizeDevice)
        target.oneTimeKey = nil
        target.endpoint = "https://other.example/v1"
        XCTAssertFalse(target.canAuthorizeDevice)
        XCTAssertThrowsError(try target.validate())
        XCTAssertTrue(RustSession.validPublicClientID("example-public-client"))
        XCTAssertFalse(RustSession.validPublicClientID("hf_synthetic_not_client"))
        XCTAssertFalse(RustSession.validPublicClientID("https://other.example"))
        XCTAssertThrowsError(try RustSession.beginHFLogin(clientID: ""))
        XCTAssertTrue(AgentAccess.looksLikeSecret("hf_synthetic_example_only"))
        XCTAssertEqual(MobileAPI.issuer(of: "hf_synthetic"), "huggingface")
        XCTAssertEqual(MobileAPI.results(catalog, query: "设备码").first?.id, "huggingface")
        XCTAssertEqual(MobileAPI.results(catalog, query: "zen").first?.id, "opencode")
        XCTAssertEqual(MobileAPI.results(catalog, query: "Vercel").first?.id, "vercel")
    }

    func testMobileProviderSearchAndCredentialHints() throws {
        let catalog = try ProviderConfiguration.catalog.get().providers
        func first(_ query: String) -> String? { MobileAPI.results(catalog, query: query).first?.id }
        XCTAssertEqual(first("月之暗面 国际"), "kimi-global")
        XCTAssertEqual(first("KIMI   中国站"), "kimi")
        XCTAssertEqual(first("智谱 海外"), "zai")
        XCTAssertEqual(first("MINI MAX 中国"), "minimax")
        XCTAssertEqual(first("ＧＬＭ"), "glm")
        XCTAssertEqual(first("guiji global"), "siliconflow-global")
        XCTAssertEqual(first("doubao"), "volcengine")
        XCTAssertEqual(first("腾讯"), "hunyuan")
        XCTAssertEqual(first("ernie"), "qianfan")
        XCTAssertEqual(first("https://openrouter.ai"), "openrouter")
        XCTAssertEqual(first("deepseek"), "deepseek")
        XCTAssertNil(first("nonexistent-provider"))
        XCTAssertNil(MobileAPI.issuer(of: "sk-ambiguous"))
        XCTAssertEqual(MobileAPI.issuer(of: "sk-or-v1-example"), "openrouter")
        XCTAssertEqual(MobileAPI.issuer(of: "gsk_example"), "groq")
        #if LUMASWAY_REVIEWED_BYOK
        for id in ["gemini", "anthropic", "openai", "bailian", "custom", "custom-anthropic", "glm-coding"] {
            let old = ProviderConfiguration(profile: id, endpoint: "https://example.invalid", eligibleAccount: true)
            XCTAssertThrowsError(try old.validate())
            XCTAssertTrue(ProviderConfiguration.effective(saved: try JSONEncoder().encode(old)).isUnconfigured)
        }
        var valid = ProviderConfiguration(profile: "openrouter", endpoint: "https://openrouter.ai/api/v1")
        XCTAssertTrue(ProviderConfiguration.effective(saved: try JSONEncoder().encode(valid)).isUnconfigured)
        valid.eligibleAccount = true
        XCTAssertEqual(ProviderConfiguration.effective(saved: try JSONEncoder().encode(valid)).profile, "openrouter")
        valid.endpoint = "https://example.invalid"
        XCTAssertTrue(ProviderConfiguration.effective(saved: try JSONEncoder().encode(valid)).isUnconfigured)
        #endif
    }

    // A separate, synthetic Keychain namespace exercises routing without ever
    // prompting for a real account. Only the test target writes these fixtures.
    private func stageCredential(_ value: String, config: ProviderConfiguration, namespace: UUID,
                                 mode: KeyProtection? = .everyUse) throws {
        let service = "com.lumasway.ios.agent.test." + namespace.uuidString + (mode.map { ".v2." + $0.rawValue } ?? "")
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: config.keyAccount,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecAttrSynchronizable as String: false, kSecValueData as String: Data(value.utf8)]
        let status = SecItemAdd(item as CFDictionary, nil)
        XCTAssertEqual(status, errSecSuccess)
    }

    func testProtectionRequiresPasscodeAndHasNoSilentFallback() async throws {
        let id = UUID()
        let keys = ProviderKeyStore(isolatedTestID: id)
        let config = ProviderConfiguration(profile: "openrouter", endpoint: "https://openrouter.ai/api/v1", model: "test", eligibleAccount: true)
        defer { try? keys.delete() }
        let possible = LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        do {
            try await keys.save("synthetic-device-test", for: config, mode: .everyUse, language: .en, grant: AgentAccess.generation)
            XCTAssertTrue(possible)
            XCTAssertEqual(try keys.protection(for: config), .everyUse)
            #if targetEnvironment(simulator)
            // Simulator Keychain can return bytes without honoring access-control
            // constraints. Check the explicit local-auth gate separately.
            let session = try AgentAccess.context(for: config.keyAccount, mode: .everyUse, grant: AgentAccess.generation)
            session.context.interactionNotAllowed = true
            do {
                try await session.authenticate("Verify a synthetic test key")
                XCTFail("Unauthenticated access must fail")
            } catch AgentSecurityError.authentication {}
            #else
            let context = LAContext()
            context.interactionNotAllowed = true
            let request: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "com.lumasway.ios.agent.test." + id.uuidString + ".v2.everyUse",
                kSecUseAuthenticationContext as String: context, kSecAttrSynchronizable as String: false,
                kSecAttrAccount as String: config.keyAccount, kSecReturnData as String: true]
            var result: CFTypeRef?
            let status = SecItemCopyMatching(request as CFDictionary, &result)
            XCTAssertEqual(status, errSecInteractionNotAllowed)
            XCTAssertTrue(result == nil)
            #endif
        } catch AgentSecurityError.passcode {
            XCTAssertFalse(possible)
            XCTAssertFalse(keys.contains(for: config))
        }
    }

    func testCredentialLifecycleAndLegacyIsolation() throws {
        defer { AgentAccess.lock(); AgentAccess.resume() }
        let generation = AgentAccess.generation
        let now = ContinuousClock.now
        let first = try AgentAccess.context(for: "first", mode: .fiveMinutes, grant: generation, now: now)
        XCTAssertTrue(try AgentAccess.context(for: "first", mode: .fiveMinutes, grant: generation, now: now + .seconds(299)) === first)
        XCTAssertFalse(try AgentAccess.context(for: "first", mode: .fiveMinutes, grant: generation, now: now + .seconds(300)) === first)
        let second = try AgentAccess.context(for: "second", mode: .everyUse, grant: generation)
        XCTAssertFalse(try AgentAccess.context(for: "second", mode: .everyUse, grant: generation) === second)
        XCTAssertEqual(KeyProtection.currentBiometrics.flags, .biometryCurrentSet)
        XCTAssertEqual(KeyProtection.everyUse.flags, .userPresence)
        AgentAccess.lock(background: true)
        XCTAssertThrowsError(try AgentAccess.check(AgentAccess.generation))
        AgentAccess.resume()
        XCTAssertThrowsError(try AgentAccess.check(generation))
        let config = ProviderConfiguration(profile: "openrouter", endpoint: "https://openrouter.ai/api/v1")
        let id = UUID()
        let keys = ProviderKeyStore(isolatedTestID: id)
        defer { try? keys.delete() }
        try stageCredential("previous", config: config, namespace: id, mode: nil)
        XCTAssertTrue(keys.contains(for: config))
        XCTAssertThrowsError(try keys.protection(for: config)) { error in
            guard case AgentSecurityError.migration = error else { return XCTFail() }
        }
        try stageCredential("replacement", config: config, namespace: id)
        XCTAssertThrowsError(try keys.protection(for: config)) { error in
            guard case AgentSecurityError.conflict = error else { return XCTFail() }
        }
        try keys.delete()
        XCTAssertFalse(keys.contains(for: config))
    }

    func testAgentRejectsCredentialPasteAndKeepsHistoryBounded() throws {
        for token in ["sk-or-v1-synthetic-sample", "Bearer example-only", "api_key=example-only", "gsk_syntheticexample"] {
            XCTAssertTrue(AgentAccess.looksLikeSecret("调亮照片 " + token))
        }
        XCTAssertFalse(AgentAccess.looksLikeSecret("Adjust shadows, no sky changes"))
        let config = ProviderConfiguration(profile: "openrouter", endpoint: "https://openrouter.ai/api/v1", model: "test")
        XCTAssertThrowsError(try ProviderKeyStore.validate(Data("test".utf8), config))
        let history = AgentActivity()
        for index in 0...35 { history.record(config, .summary, tokens: UInt64(index)) }
        XCTAssertEqual(history.entries.count, 30)
        XCTAssertEqual(history.entries.first?.tokens, 35)
        history.clear()
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testProviderEndpointAndSecretIsolation() throws {
        #if LUMASWAY_REVIEWED_BYOK
        let settings = ProviderConfiguration(profile: "openrouter", endpoint: "https://openrouter.ai/api/v1",
                                             model: "test", eligibleAccount: true)
        #else
        let settings = ProviderConfiguration(profile: "custom", endpoint: "https://example.invalid/\(UUID())/v1", model: "test")
        #endif
        try settings.validate()
        XCTAssertThrowsError(try ProviderConfiguration(profile: "custom", endpoint: "http://localhost.example.invalid/v1").validate())
        XCTAssertThrowsError(try ProviderConfiguration(profile: "custom", endpoint: "https://person:password@example.invalid/v1").validate())
        #if !LUMASWAY_REVIEWED_BYOK
        XCTAssertNoThrow(try ProviderConfiguration(profile: "ollama", endpoint: "http://127.0.0.1:11434/v1").validate())
        XCTAssertNoThrow(try ProviderConfiguration(profile: "ollama", endpoint: "http://[::1]:11434/v1").validate())
        #endif
        XCTAssertEqual(ProviderConfiguration.normalizedEndpoint(" HTTPS://example.invalid/v1/ "), "https://example.invalid/v1")
        let id = UUID()
        let keys = ProviderKeyStore(isolatedTestID: id)
        guard !keys.contains(for: settings) else { throw XCTSkip("Preserve an existing credential.") }
        defer { try? keys.delete(for: settings) }
        try stageCredential("synthetic-test-key", config: settings, namespace: id)
        XCTAssertEqual(settings.modelSetup(hasKey: keys.contains), .configured)
        XCTAssertTrue(keys.contains(for: settings))
        XCTAssertEqual(try keys.protection(for: settings), .everyUse)
        var other = settings
        other.endpoint += "/other"
        XCTAssertFalse(keys.contains(for: other))
        #if LUMASWAY_REVIEWED_BYOK
        XCTAssertEqual(other.modelSetup(hasKey: keys.contains), .needsSetup)
        #else
        XCTAssertEqual(other.modelSetup(hasKey: keys.contains), .missingKey)
        #endif
        #if LUMASWAY_REVIEWED_BYOK
        XCTAssertThrowsError(try other.validate())
        #else
        XCTAssertNil(try keys.protection(for: other))
        #endif
        var sameTarget = settings
        sameTarget.endpoint += "/"
        sameTarget.model = "another-model"
        let reopened = ProviderKeyStore(isolatedTestID: id)
        XCTAssertEqual(try reopened.protection(for: sameTarget), .everyUse)
        XCTAssertEqual(sameTarget.modelSetup(hasKey: reopened.contains), .configured)
        var otherProvider = settings
        otherProvider.profile = "deepseek"
        XCTAssertFalse(reopened.contains(for: otherProvider))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(settings), as: UTF8.self).contains("synthetic-test-key"))
        try keys.delete(for: settings)
        XCTAssertNil(try keys.protection(for: settings))
        XCTAssertEqual(settings.modelSetup(hasKey: keys.contains), .missingKey)
    }

    func testProviderCatalogSeparatesCodingPlansAndUnsupportedLogins() throws {
        let catalog = try ProviderConfiguration.catalog.get()
        XCTAssertFalse(catalog.providers.contains { $0.policyStatus == "communityOAuth" })
        let plans = catalog.providers.filter(\.interactivePlan)
        XCTAssertEqual(plans.count, 10)
        for plan in plans {
            var connection = ProviderConfiguration(profile: plan.id, endpoint: plan.baseUrl)
            XCTAssertNoThrow(try connection.validate())
            connection.setPhotoPermission(true)
            XCTAssertEqual(connection.canAttachPhoto, plan.supportsVision)
            connection.model = "unconfirmed"
            XCTAssertFalse(connection.canAttachPhoto)
            connection.endpoint = "https://example.invalid"
            XCTAssertThrowsError(try connection.validate())
        }
        XCTAssertEqual(MobileAPI.results(plans, query: "Kimi Code 国际").first?.id, "kimi-plan-global")
        let regular = ProviderConfiguration(profile: "minimax", endpoint: "https://api.minimax.cn/v1")
        let plan = ProviderConfiguration(profile: "minimax-plan", endpoint: regular.endpoint)
        XCTAssertNotEqual(regular.keyAccount, plan.keyAccount)
        XCTAssertFalse(catalog.providers.contains { $0.id == "mock" })
        let byUsage = try XCTUnwrap(catalog.providers.first { $0.id == "glm" })
        XCTAssertEqual(byUsage.mobileGroup, .openAPI)
        let configuration = ProviderConfiguration(profile: byUsage.id, endpoint: byUsage.baseUrl, model: byUsage.defaultModel)
        XCTAssertNoThrow(try configuration.validate())
        XCTAssertTrue(configuration.requiresKey)
        var wrongTarget = configuration
        wrongTarget.endpoint = "https://open.bigmodel.cn/api/coding/paas/v4"
        XCTAssertThrowsError(try wrongTarget.validate())
        XCTAssertNotEqual(configuration.keyAccount, wrongTarget.keyAccount)
        XCTAssertThrowsError(try ProviderConfiguration(profile: "glm-coding", endpoint: wrongTarget.endpoint).validate())
        XCTAssertThrowsError(try ProviderConfiguration(profile: "chatgpt-codex", endpoint: "https://chatgpt.com").validate())

        #if !LUMASWAY_REVIEWED_BYOK
        let lmStudio = try XCTUnwrap(catalog.providers.first { $0.id == "lmstudio" })
        XCTAssertEqual(lmStudio.mobileGroup, .local)
        XCTAssertFalse(ProviderConfiguration(profile: lmStudio.id, endpoint: lmStudio.baseUrl).requiresKey)
        XCTAssertFalse(ProviderConfiguration(profile: "deepseek").canAttachPhoto)
        XCTAssertFalse(ProviderConfiguration(profile: "custom-anthropic").canAttachPhoto)
        #endif
    }

    func testPhotoPermissionRequiresExactModelAndDestination() throws {
        let preset = try XCTUnwrap(ProviderConfiguration.catalog.get().providers.first { $0.id == "glm" })
        var config = ProviderConfiguration(profile: preset.id, endpoint: preset.baseUrl, model: preset.defaultModel)
        let old = try JSONEncoder().encode(config)
        XCTAssertFalse(try JSONDecoder().decode(ProviderConfiguration.self, from: old).canAttachPhoto)
        XCTAssertEqual(config.imageInput, true)
        config.setPhotoPermission(true)
        XCTAssertTrue(try JSONDecoder().decode(ProviderConfiguration.self, from: JSONEncoder().encode(config)).canAttachPhoto)
        var changed = config
        changed.endpoint += "/other"
        XCTAssertFalse(changed.canAttachPhoto)
        changed = config
        changed.model = "unknown-vision"
        XCTAssertFalse(changed.canAttachPhoto)
        changed.setPhotoPermission(true)
        XCTAssertFalse(changed.canAttachPhoto)
        let inferred = try JSONDecoder().decode(DiscoveredModel.self, from: Data(#"{"id":"unknown-vision","supportsVision":true}"#.utf8))
        changed.updateImageInput(from: [inferred])
        XCTAssertNil(changed.imageInput)
        changed.updateImageInput(from: [.init(declaredImageInput: true, id: changed.model, supportsVision: true)])
        XCTAssertFalse(changed.canAttachPhoto)
        changed.setPhotoPermission(true)
        XCTAssertTrue(changed.canAttachPhoto)
        changed.updateImageInput(from: [.init(declaredImageInput: false, id: changed.model, supportsVision: false)])
        XCTAssertFalse(changed.canAttachPhoto)
        config.updateImageInput(from: [.init(declaredImageInput: false, id: config.model, supportsVision: false)])
        XCTAssertFalse(config.canAttachPhoto)
        XCTAssertEqual(config.imageInput, false)
    }

    func testAgentSetupUsesOnlyTheConfiguredProviderAndNeverReadsKeysForLocalOrInvalidProfiles() {
        func unexpected(_ configuration: ProviderConfiguration) -> Bool {
            XCTFail("No credential lookup expected for \(configuration.profile)")
            return false
        }
        XCTAssertEqual(ProviderConfiguration().modelSetup(hasKey: unexpected), .needsSetup)
        let local = ProviderConfiguration(profile: "ollama", endpoint: "http://127.0.0.1:11434/v1")
        #if LUMASWAY_REVIEWED_BYOK
        XCTAssertEqual(local.modelSetup(hasKey: unexpected), .needsSetup)
        #else
        XCTAssertEqual(local.modelSetup(hasKey: unexpected), .configured)
        #endif
        let restricted = ProviderConfiguration(profile: "glm-coding", endpoint: "https://open.bigmodel.cn/api/coding/paas/v4")
        XCTAssertEqual(restricted.modelSetup(hasKey: unexpected), .needsSetup)
        let invalid = ProviderConfiguration(profile: "ollama", endpoint: "https://example.invalid/v1")
        XCTAssertEqual(invalid.modelSetup(hasKey: unexpected), .needsSetup)
        let missingModel = ProviderConfiguration(profile: "custom", endpoint: "https://example.invalid/v1")
        XCTAssertEqual(missingModel.modelSetup { _ in true }, .needsSetup)
    }

    func testOpenRouterBrowserAuthorizationUsesOnlyTheCatalogEndpoint() throws {
        let preset = try XCTUnwrap(ProviderConfiguration(profile: "openrouter").preset)
        var configuration = ProviderConfiguration(profile: preset.id, endpoint: preset.baseUrl + "/")
        XCTAssertTrue(configuration.canAuthorizeOpenRouter)
        configuration.endpoint = "https://example.invalid/api/v1"
        XCTAssertFalse(configuration.canAuthorizeOpenRouter)

        let login = try OpenRouterCodeLogin.begin()
        let url = try XCTUnwrap(URLComponents(url: login.authorizationURL, resolvingAgainstBaseURL: false))
        XCTAssertEqual(url.host, "openrouter.ai")
        XCTAssertEqual(url.path, "/auth")
        let items = url.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "code_challenge_method" }?.value, "S256")
        XCTAssertEqual(items.first { $0.name == "limit" }?.value, "5")
        XCTAssertEqual(items.first { $0.name == "expiration" }?.value, "30-days")
        XCTAssertFalse(items.contains { $0.name == "code_verifier" || $0.name == "callback_url" })
    }

    func testAnthropicModelDiscoveryAndConsentWithLoopbackSubstitute() async throws {
        try await verifyBYOK(profile: "custom-anthropic", route: "qa-anthropic", expected: "ios-qa-anthropic")
    }

    func testChatCompletionsWithKeychainAndConsent() async throws {
        try await verifyBYOK(profile: "custom", route: "qa-byok", expected: "ios-qa-byok")
    }

    private func verifyBYOK(profile: String, route: String, expected: String) async throws {
        let stub = URL.documentsDirectory.appending(path: "LumaSway QA/provider-url")
        guard let value = ProcessInfo.processInfo.environment["IOS_PROVIDER_CATALOG_STUB_URL"] ??
                (try? String(contentsOf: stub, encoding: .utf8)) else {
            throw XCTSkip("Start the local provider substitute and stage its URL.")
        }
        let base = try XCTUnwrap(URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines))).deletingLastPathComponent()
        if profile == "custom" {
            let echo = base.appending(path: "qa-echo").appending(path: UUID().uuidString.lowercased()).appending(path: "v1")
            let unsafe = ProviderConfiguration(profile: profile, endpoint: echo.absoluteString)
            do {
                _ = try await AgentConnection().models(unsafe, draft: "synthetic-ios-qa-key", language: .en, grant: AgentAccess.generation)
                XCTFail("Reject the entire response when a model ID contains the credential")
            } catch {
                XCTAssertTrue(String(describing: error).contains("blocked a response containing a credential"))
                XCTAssertFalse(String(describing: error).contains("synthetic-ios-qa-key"))
            }
        }
        var target = base.appending(path: route).appending(path: UUID().uuidString.lowercased())
        if profile == "custom" { target.append(path: "v1") }
        let configuration = ProviderConfiguration(profile: profile, endpoint: target.absoluteString)
        let models = try await AgentConnection().models(configuration, draft: "synthetic-ios-qa-key", language: .en, grant: AgentAccess.generation)
        XCTAssertEqual(models.map(\.id), [expected])
        let id = UUID()
        let keys = ProviderKeyStore(isolatedTestID: id)
        defer { try? keys.delete(for: configuration) }
        try stageCredential("unused-saved-credential", config: configuration, namespace: id)
        var selected = configuration
        selected.oneTimeKey = true
        selected.model = try XCTUnwrap(models.first?.id)
        XCTAssertEqual(selected.modelSetup { _ in XCTFail("One-time must not load a saved key"); return false }, .configured)
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let editor = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        editor.prompt = "QA summary"
        editor.send(configuration: selected, language: .en)
        XCTAssertNil(editor.pendingPrompt)
        let consent = try XCTUnwrap(editor.prepareAgentRequest(configuration: selected, language: .en))
        let connection = try AgentConnection(singleUse: consent, input: "synthetic-ios-qa-key")
        editor.send(configuration: selected, language: .en, approved: consent, connection: connection)
        let deadline = ContinuousClock.now + .seconds(10)
        while editor.pendingPrompt != nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNil(editor.providerIssue)
        XCTAssertEqual(editor.currentCandidate?.plan.operations.first?.controlId, "light.exposure")
        do {
            _ = try await connection.propose(consent, session: project.session, language: .en, grant: AgentAccess.generation)
            XCTFail("Credentials must not be replayable")
        } catch AgentSecurityError.expired {}
        XCTAssertEqual(try project.session.inspect().project.currentRevision, 0)
    }

    func testAppleRawWhenVerifiedCorpusIsStaged() throws {
        let qa = URL.documentsDirectory.appending(path: "LumaSway QA")
        let corpus = qa.appending(path: "RAW Corpus")
        let proRAW = [corpus.appending(path: "dng-apple-iphone12pro-proraw.dng"), qa.appending(path: "proraw.dng")]
        guard let sample = proRAW.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw XCTSkip("Stage the pinned iPhone 12 Pro DNG in the test app’s Documents/LumaSway QA directory.")
        }
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let project = try library.create(from: sample)
        let info = project.inspection.project
        XCTAssertEqual(info.originalSha256, "e91e77a4533ed7cce551d83330676ea5c47dd5e55fb38adda7819366afdbdfc2")
        let match = try project.session.matchCamera(language: .zhCN)
        XCTAssertFalse(match.operations.isEmpty)
        XCTAssertEqual(try project.session.inspect().project.currentRevision, 0)
        XCTAssertEqual(info.decoder, "apple-raw")
        XCTAssertEqual(info.classification, "linearRaw")
        XCTAssertGreaterThan(info.width * info.height, 10_000_000)
        let reopened = try library.open(project: project.project)
        XCTAssertEqual(reopened.inspection.project.width, info.width)
        XCTAssertEqual(reopened.inspection.project.originalSha256, info.originalSha256)

        let orf = [corpus.appending(path: "orf-olympus-em10iii.orf"), qa.appending(path: "olympus.orf")]
        if let olympus = orf.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            let decoded = try library.create(from: olympus)
            XCTAssertEqual(decoded.inspection.project.originalSha256, "11d90cbb564ad2c660c7a8d5d81d99c2c018aa27fdec45ed6c461fa5d24f942b")
            XCTAssertEqual(decoded.inspection.project.decoder, "apple-raw")
            XCTAssertGreaterThan(decoded.inspection.project.width * decoded.inspection.project.height, 10_000_000)
            print("RAW corpus: Olympus ORF decoded via \(decoded.inspection.project.decoder)")
        }
    }

    func testFullRAWProjectUsesVerifiedOriginalAndKeepsPreviewEdits() async throws {
        let raw = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/nef-nikon-zf-he.nef")
        guard FileManager.default.fileExists(atPath: raw.path) else {
            throw XCTSkip("Stage the pinned Nikon Z f High Efficiency NEF in the test app’s RAW Corpus.")
        }
        // On iOS 26 the explicit decoder recreates the project an older iOS version would save.
        let decoder: String?
        if #available(iOS 26.0, *) { decoder = "apple-embedded-preview" } else { decoder = nil }
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let preview = try library.create(from: raw, decoder: decoder)
        XCTAssertEqual(preview.project.source, .embeddedPreview)
        XCTAssertTrue(preview.project.canCreateFullRAWProject)
        let info = preview.inspection.project
        let digest = "98d6ca8e6c98048ca7ffed68ccaeda7b2b9f03807f0d320d97d5678db21748c2"
        XCTAssertEqual(info.originalSha256, digest)
        let exposure = EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.35))
        let plan = EditPlanPayload(schemaVersion: 1, assetId: info.assetId, baseRevision: info.currentRevision,
                                   requestId: UUID().uuidString, summary: nil, intentUnderstanding: nil,
                                   operations: [exposure])
        XCTAssertEqual(try preview.session.applyPlan(plan).committedRevision, 1)
        let edited = try library.open(project: preview.project)
        XCTAssertEqual(edited.inspection.project.recipe.lightExposure, 0.35)
        let beforeHistory = try edited.session.inspect(includeStats: false).history
        let manifest = edited.project.directory.appending(path: "manifest.json")
        let before = try Data(contentsOf: manifest)
        let beforeThumbnail = try Data(contentsOf: edited.project.thumbnail)
        let original = edited.project.directory.appending(path: info.originalPath)
        let originalBytes = try Data(contentsOf: raw)
        let opener = ProjectOpener(library: library)

        if ProcessInfo.processInfo.environment["IOS_QA_STAGE_FULL_RAW_PROJECT"] == "1" {
            let fixture = URL.documentsDirectory.appending(path: "LumaSway QA/FullRAWPreviewFixture.photoproj")
            try? FileManager.default.removeItem(at: fixture)
            try FileManager.default.copyItem(at: edited.project.directory, to: fixture)
        }

        let result: String
        if #available(iOS 26.0, *) {
            let full = try await opener.createFullRAWProject(from: edited.project)
            XCTAssertNotEqual(full.project.id, edited.project.id)
            XCTAssertEqual(full.project.source, .raw)
            XCTAssertFalse(full.project.canCreateFullRAWProject)
            XCTAssertEqual(full.inspection.project.decoder, "apple-raw")
            XCTAssertEqual(full.inspection.project.classification, "linearRaw")
            XCTAssertEqual(full.inspection.project.width, 6048)
            XCTAssertEqual(full.inspection.project.height, 4032)
            XCTAssertEqual(full.inspection.project.originalSha256, digest)
            XCTAssertEqual(full.inspection.project.currentRevision, 0)
            XCTAssertEqual(full.inspection.project.recipe, .neutral)
            let copiedOriginal = full.project.directory.appending(path: full.inspection.project.originalPath)
            XCTAssertEqual(try Data(contentsOf: copiedOriginal), originalBytes)
            XCTAssertEqual(library.thumbnailRevision(for: full.project), 0)
            XCTAssertEqual(Set(try library.list().map(\.id)), Set([full.project.id, edited.project.id]))
            result = "linearRaw 6048×4032, revision 0"
        } else {
            do {
                _ = try await opener.createFullRAWProject(from: edited.project)
                XCTFail("The pinned High Efficiency NEF requires a newer system RAW decoder.")
            } catch ProjectTransferError.rawDecoderUnavailable {}
            XCTAssertEqual(try library.list().map(\.id), [edited.project.id])
            result = "RAW decoder unavailable, source still embeddedPreview"
        }
        XCTAssertEqual(try Data(contentsOf: manifest), before)
        XCTAssertEqual(try Data(contentsOf: edited.project.thumbnail), beforeThumbnail)
        XCTAssertEqual(try edited.session.inspect(includeStats: false).history, beforeHistory)
        XCTAssertEqual(try Data(contentsOf: original), originalBytes)

        let projectIDs = try library.list().map(\.id)
        try Data([0x20]).write(to: original)
        do {
            _ = try await opener.createFullRAWProject(from: edited.project)
            XCTFail("Expected the saved original’s checksum to be verified before decoding.")
        } catch ProjectTransferError.checksumMismatch {}
        XCTAssertEqual(try library.list().map(\.id), projectIDs)
        XCTAssertEqual(try Data(contentsOf: manifest), before)
        print("FULL RAW PROJECT \(result) sha256=\(digest) source revision 1")
    }

    func testRestoreKeepsFullRAWProjectWhenDecoderIsUnavailable() async throws {
        let folder = URL.documentsDirectory.appending(path: "LumaSway QA")
        let fixture = folder.appending(path: "NeweriOSRAWFixture.photoproj")
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let opener = ProjectOpener(library: library)
        let backup: URL
        if #available(iOS 26.0, *) {
            let raw = folder.appending(path: "RAW Corpus/nef-nikon-zf-he.nef")
            try XCTSkipUnless(FileManager.default.fileExists(atPath: raw.path), "Stage the pinned Nikon Z f NEF.")
            let generated = try library.create(from: raw, decoder: "apple-raw")
            let info = generated.inspection.project
            let exposure = EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.45))
            let plan = EditPlanPayload(schemaVersion: 1, assetId: info.assetId, baseRevision: 0,
                                       requestId: UUID().uuidString, summary: nil, intentUnderstanding: nil,
                                       operations: [exposure])
            XCTAssertEqual(try generated.session.applyPlan(plan).committedRevision, 1)
            backup = try library.prepareProjectCopy(generated.project)
            if ProcessInfo.processInfo.environment["IOS_QA_STAGE_NEWER_RAW"] == "1" {
                try? FileManager.default.removeItem(at: fixture)
                try FileManager.default.copyItem(at: backup, to: fixture)
            }
        } else {
            try XCTSkipUnless(FileManager.default.fileExists(atPath: fixture.path), "Stage the iOS 26 Nikon project.")
            backup = fixture
        }
        defer { if backup != fixture { try? FileManager.default.removeItem(at: backup.deletingLastPathComponent()) } }

        let originalPath = "assets/original/nef-nikon-zf-he.nef"
        let filesToCompare = ["manifest.json", "history/rev-000000.json", "history/rev-000001.json", originalPath]
        let idsBefore = Set(try library.list().map(\.id))
        let (restored, needsRAWDecoder) = try await opener.restoreProject(backup)
        XCTAssertEqual(restored.source, .raw)
        XCTAssertEqual(Set(try library.list().map(\.id)), idsBefore.union([restored.id]))
        let savedAgain = try await opener.prepareProjectCopy(restored)
        defer { try? FileManager.default.removeItem(at: savedAgain.deletingLastPathComponent()) }

        if #available(iOS 26.0, *) {
            XCTAssertFalse(needsRAWDecoder)
            let opened = try await opener.resume(restored)
            XCTAssertEqual(opened.inspection.project.width, 6048)
            XCTAssertEqual(opened.inspection.project.recipe.lightExposure, 0.45)
            XCTAssertEqual(opened.inspection.project.currentRevision, 1)
        } else {
            XCTAssertTrue(needsRAWDecoder)
            do {
                _ = try await opener.resume(restored)
                XCTFail("The restored RAW project requires the newer decoder.")
            } catch ProjectTransferError.rawDecoderUnavailable {}
            let preview = try await opener.createEmbeddedPreviewProject(from: restored)
            XCTAssertNotEqual(preview.project.id, restored.id)
            XCTAssertEqual(preview.project.source, .embeddedPreview)
            XCTAssertEqual(preview.inspection.project.originalSha256,
                           "98d6ca8e6c98048ca7ffed68ccaeda7b2b9f03807f0d320d97d5678db21748c2")
            XCTAssertEqual(preview.inspection.project.currentRevision, 0)
            XCTAssertEqual(preview.inspection.project.recipe, .neutral)
            XCTAssertEqual(preview.inspection.project.width, 1600)
        }
        for relativePath in filesToCompare {
            let source = try Data(contentsOf: backup.appending(path: relativePath))
            XCTAssertEqual(try Data(contentsOf: restored.directory.appending(path: relativePath)), source)
            XCTAssertEqual(try Data(contentsOf: savedAgain.appending(path: relativePath)), source)
        }
        print("CROSS-IOS RAW RESTORE decoderUnavailable=\(needsRAWDecoder) original and both revisions verified")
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

    func testReferenceApproval() async throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        #if LUMASWAY_REVIEWED_BYOK
        var config = ProviderConfiguration(profile: "openrouter", endpoint: "https://openrouter.ai/api/v1",
                                           model: "test", eligibleAccount: true)
        #else
        var config = ProviderConfiguration(profile: "ollama", endpoint: "http://127.0.0.1:1/v1", model: "test")
        #endif
        let source = try await LearnLookInput.load(photo)
        model.prompt = "Match my references"
        model.references = AgentReferences(before: nil, after: source)
        model.sendPhoto = true
        XCTAssertThrowsError(try model.prepareAgentRequest(configuration: config, language: .en))
        config.updateImageInput(from: [.init(declaredImageInput: true, id: "test", supportsVision: true)])
        config.setPhotoPermission(true)
        model.prompt = "生成一张猫的照片"
        XCTAssertThrowsError(try model.prepareAgentRequest(configuration: config, language: .zhCN)) { error in
            let issue = ProviderIssue.from(error, language: .zhCN)
            XCTAssertEqual(issue.message, AppStrings(.zhCN).photoEditsOnly)
            XCTAssertNil(issue.recovery)
        }
        XCTAssertTrue(model.turns.isEmpty)
        model.prompt = "Match my references"
        let consent = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .en))
        XCTAssertNotNil(consent.references)
        model.references = AgentReferences(before: source, after: source)
        model.send(configuration: config, language: .en, approved: consent)
        XCTAssertNil(model.pendingPrompt)
        let pair = try XCTUnwrap(model.references)
        let folder = try await pair.withFiles { @Sendable after, before in
            XCTAssertNotNil(before)
            XCTAssertTrue(FileManager.default.fileExists(atPath: after.path))
            return after.deletingLastPathComponent()
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        model.sendPhoto = false
        XCTAssertNil(model.references)
    }

    func testAgentSendPermissionIsScopedAndRevocable() throws {
        let name = "consent-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let original = ProviderConfiguration(profile: "minimax-plan", endpoint: "https://api.minimax.cn/v1", model: "MiniMax-M4")
        XCTAssertFalse(AgentSendPermission.allows(original, in: defaults))
        AgentSendPermission.remember(original, in: defaults)
        XCTAssertTrue(AgentSendPermission.allows(original, in: defaults))
        var next = original
        next.profile = "minimax"
        XCTAssertFalse(AgentSendPermission.allows(next, in: defaults))
        next = original
        next.model = "different"
        XCTAssertFalse(AgentSendPermission.allows(next, in: defaults))
        next = original
        next.endpoint = "https://example.invalid"
        XCTAssertFalse(AgentSendPermission.allows(next, in: defaults))
        next = original
        next.oneTimeKey = true
        XCTAssertFalse(AgentSendPermission.allows(next, in: defaults))
        next = original
        next.setPhotoPermission(true)
        XCTAssertFalse(AgentSendPermission.allows(next, in: defaults))
        AgentSendPermission.remember(next, in: defaults)
        XCTAssertTrue(AgentSendPermission.allows(next, in: defaults))
        AgentSendPermission.reset(in: defaults)
        XCTAssertFalse(AgentSendPermission.allows(next, in: defaults))
    }

    func testRemoteAgentRequiresApprovalForExactRequest() throws {
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)
        #if LUMASWAY_REVIEWED_BYOK
        let config = ProviderConfiguration(profile: "openrouter", endpoint: "https://openrouter.ai/api/v1",
                                           model: "test", eligibleAccount: true)
        #else
        let config = ProviderConfiguration(profile: "ollama", endpoint: "http://127.0.0.1:1/v1", model: "test")
        #endif
        model.prompt = "sk-or-v1-synthetic-example"
        XCTAssertThrowsError(try model.prepareAgentRequest(configuration: config, language: .en))
        model.prompt = "Lift the shadows"
        let approval = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .en))
        model.send(configuration: config, language: .en)
        XCTAssertNil(model.pendingPrompt)
        XCTAssertEqual(model.prompt, approval.input)
        XCTAssertNotNil(model.providerIssue)

        model.sendPhoto = true
        XCTAssertThrowsError(try model.prepareAgentRequest(configuration: config, language: .en))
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
        guard let contents = ProcessInfo.processInfo.environment["IOS_PROVIDER_CATALOG_STUB_URL"] ??
                (try? String(contentsOf: stubURL, encoding: .utf8)) else {
            throw XCTSkip("Run scripts/test_ios_provider_stub.py and stage its URL in the test app’s Documents/LumaSway QA directory.")
        }
        let endpoint = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        let configuration = ProviderConfiguration(profile: "ollama", endpoint: endpoint, model: "ios-qa")
        let models = try await AgentConnection().models(configuration, draft: "", language: .en, grant: AgentAccess.generation)
        XCTAssertEqual(models.map(\.id), ["ios-qa"])
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let session = project.session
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
        var enabled = configuration
        enabled.updateImageInput(from: models)
        XCTAssertTrue(enabled.imageInput == true)
        XCTAssertFalse(enabled.canAttachPhoto)
        enabled.setPhotoPermission(true)
        model.prompt = "QA preview"
        let noAttachment = try XCTUnwrap(model.prepareAgentRequest(configuration: enabled, language: .en))
        XCTAssertFalse(noAttachment.attachPreview)
        model.sendPhoto = true
        let withAttachment = try XCTUnwrap(model.prepareAgentRequest(configuration: enabled, language: .en))
        XCTAssertTrue(withAttachment.attachPreview)
        model.send(configuration: enabled, language: .en, approved: withAttachment)
        XCTAssertFalse(model.sendPhoto)
        let timeout = ContinuousClock.now + .seconds(10)
        while model.pendingPrompt != nil && ContinuousClock.now < timeout {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNil(model.pendingPrompt)
        XCTAssertNil(model.providerIssue)
        XCTAssertEqual(AgentActivity.shared.entries.first?.operation, .preview)
        let original = try await LearnLookInput.load(photo)
        let context = try XCTUnwrap(CGContext(data: nil, width: 320, height: 400, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(original.image, in: CGRect(x: 0, y: 0, width: 320, height: 400))
        context.setFillColor(gray: 1, alpha: 0.15)
        context.fill(CGRect(x: 0, y: 0, width: 320, height: 400))
        let finished = try await LearnLookInput.prepare(XCTUnwrap(context.makeImage()))
        for count in [2, 3] {
            model.prompt = "QA reference \(count)"
            model.sendPhoto = true
            model.references = AgentReferences(before: count == 3 ? original : nil, after: finished)
            let consent = try XCTUnwrap(model.prepareAgentRequest(configuration: enabled, language: .en))
            model.send(configuration: enabled, language: .en, approved: consent)
            XCTAssertNil(model.references)
            let end = ContinuousClock.now + .seconds(15)
            while model.pendingPrompt != nil && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertNil(model.providerIssue)
            XCTAssertEqual(model.currentCandidate?.prompt, consent.input)
        }
        let preview = try XCTUnwrap(model.currentCandidate)
        XCTAssertEqual(preview.directions.first?.direction, .increase)
        model.prompt = "QA reference 2 advice only"
        model.sendPhoto = true
        model.references = AgentReferences(before: nil, after: finished)
        let advice = try XCTUnwrap(model.prepareAgentRequest(configuration: enabled, language: .en))
        model.send(configuration: enabled, language: .en, approved: advice)
        let end = ContinuousClock.now + .seconds(15)
        while model.pendingPrompt != nil && ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNil(model.providerIssue)
        XCTAssertEqual(model.turns.last?.state, .advice)
        XCTAssertEqual(model.turns.last?.directions.first?.direction, .decrease)
        XCTAssertEqual(model.currentCandidate?.id, preview.id)
        model.updateStrength(0.5)
        XCTAssertEqual(model.currentCandidate?.strength, 0.5)
        XCTAssertEqual(try session.inspect().project.currentRevision, 0)
        XCTAssertEqual(try session.applyPlan(preview.plan).committedRevision, 1)
    }

    func testLoopbackLateResponsesAfterStopAndRevisionChange() async throws {
        struct GateState: Decodable { let received: Bool }
        let stubURL = URL.documentsDirectory.appending(path: "LumaSway QA/provider-url")
        guard let contents = ProcessInfo.processInfo.environment["IOS_PROVIDER_CATALOG_STUB_URL"] ??
                (try? String(contentsOf: stubURL, encoding: .utf8)) else {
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

    func testAgentOutputIsBoundedAndSkipsInlineThinking() {
        let output = AgentOutputTail()
        output.append("<thi")
        XCTAssertEqual(output.text, "")
        output.append("nk>hidden\nnotes</thi")
        XCTAssertEqual(output.text, "")
        output.append("nk>光影\n  层次")
        XCTAssertEqual(output.text, "光影 层次")
        output.append(String(repeating: "蓝", count: 400))
        XCTAssertEqual(output.text, String(repeating: "蓝", count: 240))
    }

    func testAgentTimeoutClassification() {
        let timeout = AgentPlanFailure(exitCode: 5, httpStatus: 0, requestTimedOut: true)
        for language in [AppLanguage.zhCN, .en] {
            let first = ProviderIssue.from(timeout, language: language)
            let second = ProviderIssue.from(timeout, language: language, extendedWait: true)
            XCTAssertTrue(first.message.contains("60"))
            XCTAssertTrue(second.message.contains("120"))
            XCTAssertNil(second.recovery)
            for status: UInt16 in [408, 504] {
                let provider = AgentPlanFailure(exitCode: 5, httpStatus: status)
                XCTAssertTrue(provider.isTimeout)
                XCTAssertTrue(ProviderIssue.from(provider, language: language).message.contains(String(status)))
            }
            for status: UInt16 in [0, 400, 401, 403, 429, 500, 503] {
                XCTAssertFalse(AgentPlanFailure(exitCode: 5, httpStatus: status).isTimeout)
            }
        }
    }

    func testTimeoutRetryRequiresUnchangedDraftAndDestination() async throws {
        let file = URL.documentsDirectory.appending(path: "LumaSway QA/provider-url")
        guard let endpoint = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              endpoint.hasPrefix("http://127.0.0.1:") else { throw XCTSkip("Stage the local provider fixture.") }
        let config = ProviderConfiguration(profile: "ollama", endpoint: endpoint, model: "ios-qa")
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let editor = EditorModel(try library.create(from: photo), schema: try RustSession.loadSchema(), library: library)
        for scenario in ["decline", "draft", "destination", "background"] {
            let text = "QA recovery 504 \(UUID().uuidString.lowercased())"
            editor.prompt = text
            let request = try XCTUnwrap(editor.prepareAgentRequest(configuration: config, language: .zhCN))
            editor.send(configuration: config, language: .zhCN, approved: request)
            let deadline = ContinuousClock.now + .seconds(8)
            while editor.pendingPrompt != nil && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertEqual(editor.timedOutRequest, request)
            var current = config
            switch scenario {
            case "decline": editor.declineTimeoutRetry()
            case "draft": editor.prompt += " changed"
            case "destination": current.model = "different"
            default: editor.cancelRequest()
            }
            XCTAssertNil(try editor.prepareExtendedRetry(configuration: current, language: .zhCN))
            XCTAssertNil(editor.timedOutRequest)
            XCTAssertTrue(editor.prompt.hasPrefix(text))
            XCTAssertTrue(editor.turns.isEmpty)
        }
    }

    func testAgentExtendedRetryUsesRealDeadlines() async throws {
        let file = URL.documentsDirectory.appending(path: "LumaSway QA/deadline-url")
        guard let endpoint = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              endpoint.hasPrefix("http://127.0.0.1:") else { throw XCTSkip("Stage an opt-in local deadline fixture.") }
        var config = ProviderConfiguration(profile: "ollama", endpoint: endpoint, model: "ios-qa")
        let models = try await AgentConnection().models(config, draft: "", language: .en, grant: AgentAccess.generation)
        config.updateImageInput(from: models)
        config.setPhotoPermission(true)
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let editor = EditorModel(try library.create(from: photo), schema: try RustSession.loadSchema(), library: library)
        editor.mode = .chat
        editor.prompt = "QA preview deadline"
        editor.sendPhoto = true
        let first = try XCTUnwrap(editor.prepareAgentRequest(configuration: config, language: .zhCN))
        func run(_ request: AgentRequest) async throws {
            let start = ContinuousClock.now
            editor.send(configuration: config, language: .zhCN, approved: request)
            XCTAssertEqual(editor.waitingLonger, request.extendedWait)
            while editor.liveOutput?.text.isEmpty == true && ContinuousClock.now < start + .seconds(10) {
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertEqual(editor.liveOutput?.text, #"{"intentUnderstanding":"保留云层"#)
            while editor.pendingPrompt != nil && ContinuousClock.now < start + .seconds(80) {
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertNil(editor.pendingPrompt)
            XCTAssertNil(editor.liveOutput)
            XCTAssertGreaterThan(ContinuousClock.now - start, .seconds(58))
        }
        try await run(first)
        XCTAssertEqual(editor.timedOutRequest, first)
        XCTAssertTrue(editor.providerIssue?.message.contains("60") == true)
        XCTAssertEqual(editor.prompt, first.input)
        XCTAssertFalse(editor.sendPhoto)
        let second = try XCTUnwrap(editor.prepareExtendedRetry(configuration: config, language: .zhCN))
        XCTAssertNotEqual(second.id, first.id)
        XCTAssertTrue(second.attachPreview && second.extendedWait)
        XCTAssertNil(try editor.prepareExtendedRetry(configuration: config, language: .zhCN))
        try await run(second)
        XCTAssertNil(editor.providerIssue)
        XCTAssertEqual(editor.currentCandidate?.state, .staged)
        editor.prompt = "Next message"
        let next = try XCTUnwrap(editor.prepareAgentRequest(configuration: config, language: .zhCN))
        XCTAssertFalse(next.extendedWait || next.attachPreview)
    }

    func testProviderFailuresKeepTheDraftAndRequireNewConsentOnRetry() async throws {
        let stubURL = URL.documentsDirectory.appending(path: "LumaSway QA/provider-url")
        guard let contents = ProcessInfo.processInfo.environment["IOS_PROVIDER_CATALOG_STUB_URL"] ??
                (try? String(contentsOf: stubURL, encoding: .utf8)) else {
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

        for status in ["401", "408", "429", "503", "504", "invalid"] {
            let model = EditorModel(project, schema: schema, library: library)
            let input = "QA recovery \(status) \(UUID().uuidString.lowercased())"
            model.prompt = input
            let consent = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .zhCN))
            model.send(configuration: config, language: .zhCN, approved: consent)
            try await waitForRequest(model)
            let issue = try XCTUnwrap(model.providerIssue, status)
            let timeout = status == "408" || status == "504"
            XCTAssertEqual(issue.recovery, timeout ? nil : (status == "401" ? .settings : .retry(input)), status)
            XCTAssertEqual(model.timedOutRequest != nil, timeout)
            if timeout { XCTAssertTrue(issue.message.contains(status)) }
            XCTAssertFalse(issue.message.contains("upstream diagnostic marker"), status)
            XCTAssertNil(model.pendingPrompt)
            XCTAssertEqual(model.prompt, input)
            XCTAssertTrue(model.turns.isEmpty)
            XCTAssertEqual(try project.session.inspect().project.currentRevision, 0)

            model.send(configuration: config, language: .zhCN, approved: consent)
            XCTAssertNil(model.pendingPrompt)
            XCTAssertEqual(model.connectingTasks, 0)
            XCTAssertEqual(model.providerIssue?.message, "请先查看并同意本次数据发送。")
            let newConsent = try XCTUnwrap(timeout
                ? model.prepareExtendedRetry(configuration: config, language: .zhCN)
                : model.prepareAgentRequest(configuration: config, language: .zhCN))
            XCTAssertEqual(newConsent.extendedWait, timeout)
            XCTAssertNil(model.timedOutRequest)
            XCTAssertEqual(newConsent.content, consent.content)
            XCTAssertNotEqual(newConsent.id, consent.id)
            model.send(configuration: config, language: .zhCN, approved: newConsent)
            try await waitForRequest(model)
            XCTAssertNil(model.providerIssue)
            XCTAssertEqual(model.currentCandidate?.state, .staged, status)
            XCTAssertEqual(try project.session.inspect().project.currentRevision, 0)
        }
    }

    func testFollowUpRecoveryKeepsOnlyTheCurrentProposalAndRequiresFreshConsent() async throws {
        let stubURL = URL.documentsDirectory.appending(path: "LumaSway QA/provider-url")
        guard let contents = ProcessInfo.processInfo.environment["IOS_PROVIDER_CATALOG_STUB_URL"] ??
                (try? String(contentsOf: stubURL, encoding: .utf8)) else {
            throw XCTSkip("Start the local provider substitute and stage its URL.")
        }
        let endpoint = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        let config = ProviderConfiguration(profile: "ollama", endpoint: endpoint, model: "ios-qa")
        let (root, library) = temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: photo)
        let model = EditorModel(project, schema: try RustSession.loadSchema(), library: library)

        func waitForRequest() async throws {
            let deadline = ContinuousClock.now + .seconds(8)
            while model.connectingTasks > 0 && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertEqual(model.connectingTasks, 0)
        }

        model.prompt = "Try black and white"
        model.mode = .chat
        try model.stageTestCandidate(model.prompt)
        let candidate = try XCTUnwrap(model.currentCandidate)
        XCTAssertEqual(candidate.state, .staged)
        model.updateStrength(0.35)
        let omitted = try XCTUnwrap(candidate.plan.operations.last)
        XCTAssertGreaterThan(candidate.plan.operations.count, 1)
        model.toggleOperation(omitted)
        model.followUp = true
        let input = "QA recovery 429 \(UUID().uuidString.lowercased())"
        model.prompt = input
        let first = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .en))
        XCTAssertTrue(first.content.contains("Proposal context"))
        XCTAssertTrue(first.content.contains("Strength: 0.35"))
        XCTAssertFalse(first.content.contains(omitted.controlId))
        model.send(configuration: config, language: .en, approved: first)
        try await waitForRequest()
        XCTAssertEqual(model.providerIssue?.recovery, .retry(input))
        XCTAssertEqual(model.prompt, input)
        XCTAssertTrue(model.followUp)

        let retry = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .en))
        XCTAssertNotEqual(retry.id, first.id)
        XCTAssertEqual(retry.content, first.content)
        XCTAssertFalse(retry.attachPreview)
        model.send(configuration: config, language: .en, approved: first)
        XCTAssertNil(model.pendingPrompt)
        XCTAssertEqual(model.connectingTasks, 0)

        let beforeStrengthChange = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .en))
        model.updateStrength(0.6)
        model.send(configuration: config, language: .en, approved: beforeStrengthChange)
        XCTAssertNil(model.pendingPrompt)
        XCTAssertEqual(model.connectingTasks, 0)

        let stopConsent = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .en))
        XCTAssertTrue(stopConsent.content.contains("Strength: 0.6"))
        model.send(configuration: config, language: .en, approved: stopConsent)
        model.cancelRequest()
        XCTAssertEqual(model.prompt, input)
        XCTAssertTrue(model.followUp)
        try await waitForRequest()
        XCTAssertEqual(model.currentCandidate?.id, candidate.id)

        struct GateState: Decodable { let received: Bool }
        let endpointURL = try XCTUnwrap(URL(string: endpoint))
        let ticket = UUID().uuidString.lowercased()
        let gate = endpointURL.deletingLastPathComponent().appending(path: "qa").appending(path: ticket)
        let heldInput = "QA hold \(ticket)"
        model.prompt = heldInput
        let staleConsent = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .en))
        model.send(configuration: config, language: .en, approved: staleConsent)
        var received = false
        let deadline = ContinuousClock.now + .seconds(8)
        while !received && ContinuousClock.now < deadline {
            let (data, _) = try await URLSession.shared.data(from: gate)
            received = try JSONDecoder().decode(GateState.self, from: data).received
            if !received { try await Task.sleep(for: .milliseconds(50)) }
        }
        XCTAssertTrue(received)
        model.mode = .adjust
        model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.5)), label: "Manual")
        await model.render(model.previewRequest)
        await model.commitPreview()
        model.cancelRequest()
        XCTAssertEqual(model.info.currentRevision, 1)
        XCTAssertEqual(model.currentCandidate?.state, .stale)
        XCTAssertEqual(model.prompt, heldInput)
        XCTAssertFalse(model.followUp)
        let current = try XCTUnwrap(model.prepareAgentRequest(configuration: config, language: .en))
        XCTAssertEqual(current.revision, 1)
        XCTAssertFalse(current.content.contains("Proposal context"))
        XCTAssertFalse(current.attachPreview)
        var release = URLRequest(url: gate.appending(path: "release"))
        release.httpMethod = "POST"
        let (_, response) = try await URLSession.shared.data(for: release)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        try await waitForRequest()
        XCTAssertEqual(model.currentCandidate?.id, candidate.id)
    }
}

// Generate deterministic test candidates directly in the engine. The iOS Agent has no mock transport.
extension EditorModel {
    func stageTestCandidate(_ input: String) throws {
        let response = try session.proposeAiPlan(profile: "mock", model: nil, baseUrl: nil, apiKey: nil,
                                                 sendPreview: false, prompt: input, requestId: UUID().uuidString)
        if let last = turns.indices.last, turns[last].state == .staged { turns[last].state = .discarded }
        turns.append(AgentCandidate(prompt: input, explanation: response.intentUnderstanding,
                                    provider: response.provider, generatedByAI: false, plan: response.plan,
                                    enabled: Set(response.plan.operations.map(\.controlId)), state: .staged))
        prompt = ""
    }
}
