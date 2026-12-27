import CryptoKit
import Darwin
import Foundation
import ImageIO
import XCTest
@testable import LumaSway

@MainActor final class EditorPerformanceTests: XCTestCase {
    func testClosingOneProjectUpdatesLargeLibraryWithoutRescanning() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileManager.default
        let library = ProjectLibrary(root: root)
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: source).project
        let manifest = project.directory.appending(path: "manifest.json")
        let manifestBytes = try Data(contentsOf: manifest)
        let projects = project.directory.deletingLastPathComponent()
        let fixtureCount = 1_500
        for index in 0..<fixtureCount {
            let entry = projects.appending(path: "fixture-\(index).photoproj", directoryHint: .isDirectory)
            try files.createDirectory(at: entry, withIntermediateDirectories: false)
            let entryManifest = entry.appending(path: "manifest.json")
            try manifestBytes.write(to: entryManifest)
            try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(index))],
                                    ofItemAtPath: entryManifest.path)
        }
        let recents = try library.list()
        XCTAssertEqual(recents.count, fixtureCount + 1)
        XCTAssertEqual(recents.first?.id, project.id)
        try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_005.25)], ofItemAtPath: manifest.path)

        var scans: [Double] = []
        var updates: [Double] = []
        for run in 0...8 {
            let scanStart = ContinuousClock.now
            let scan = try library.list()
            let scanTime = scanStart.duration(to: .now)
            let updateStart = ContinuousClock.now
            let updated = library.refresh(project, in: recents)
            let updateTime = updateStart.duration(to: .now)
            XCTAssertEqual(updated.map(\.id), scan.map(\.id))
            XCTAssertEqual(updated.map(\.modified), scan.map(\.modified))
            XCTAssertEqual(updated.map(\.name), scan.map(\.name))
            XCTAssertEqual(updated.map(\.thumbnail), scan.map(\.thumbnail))
            if run > 0 {
                scans.append(milliseconds(scanTime))
                updates.append(milliseconds(updateTime))
            }
        }
        let previous = scans.sorted()[scans.count / 2]
        let current = updates.sorted()[updates.count / 2]
        print("PERF close-library projects=\(recents.count) n=\(scans.count) scan-p50-ms=\(previous) " +
              "update-p50-ms=\(current) speedup=\(previous / current)")
        XCTAssertLessThan(current, previous)

        let unchanged = recents.filter { $0.id != project.id }
        XCTAssertEqual(library.refresh(project, in: unchanged).count, recents.count)
        try library.remove(project)
        XCTAssertEqual(library.refresh(project, in: recents).map(\.id), unchanged.map(\.id))
    }

    func testRecentlyViewedJPEGReusesFrameAndInvalidatesOnOriginalChange() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        let opener = ProjectOpener(library: library)
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let imported = try await opener.importFile(source, scoped: false)
        let model = EditorModel(imported, schema: try RustSession.loadSchema(), library: library)
        model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.5)), label: "Exposure")
        await model.render(model.previewRequest)
        await model.commitPreview()
        await model.finishThumbnailUpdate()
        XCTAssertEqual(model.info.currentRevision, 1)
        let snapshot = try XCTUnwrap(model.resumeSnapshot())
        let expectedPixels = try previewDigest(snapshot.frame)

        var cold: [Double] = []
        var warm: [Double] = []
        for run in 0...8 {
            let beforeCold = ContinuousClock.now
            let decoded = try await opener.resume(snapshot.project)
            let coldTime = beforeCold.duration(to: .now)
            await opener.remember(snapshot)
            let beforeWarm = ContinuousClock.now
            let retained = try await opener.resume(snapshot.project)
            let warmTime = beforeWarm.duration(to: .now)
            XCTAssertTrue(retained.frame === snapshot.frame)
            XCTAssertEqual(try previewDigest(decoded.frame), expectedPixels)
            XCTAssertEqual(retained.inspection.project, decoded.inspection.project)
            if run > 0 {
                cold.append(milliseconds(coldTime))
                warm.append(milliseconds(warmTime))
            }
        }
        let previous = cold.sorted()[cold.count / 2]
        let current = warm.sorted()[warm.count / 2]
        print("PERF jpeg-reopen n=\(cold.count) cold-p50-ms=\(previous) warm-p50-ms=\(current) " +
              "speedup=\(previous / current) preview-sha256=\(expectedPixels)")
        XCTAssertLessThan(current, previous)

        await opener.remember(snapshot)
        let original = snapshot.project.directory.appending(path: snapshot.inspection.project.originalPath)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 42)],
                                              ofItemAtPath: original.path)
        let refreshed = try await opener.resume(snapshot.project)
        XCTAssertFalse(refreshed.frame === snapshot.frame)
        XCTAssertEqual(try previewDigest(refreshed.frame), expectedPixels)
        XCTAssertEqual(try Data(contentsOf: original), try Data(contentsOf: source))
    }

    // Measure model-to-model latency, including the render queue, not physical presentation latency.
    // Recreate the cancellation pattern of a rapidly scrolling sheet before starting each exposure drag.
    func testCanonExposureAfterGalleryPerformance() async throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/cr3-canon-r6m2-craw.cr3")
        guard FileManager.default.fileExists(atPath: sample.path) else { throw XCTSkip("Stage the Canon RAW fixture.") }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        let opened = try await ProjectOpener(library: library).importFile(sample, scoped: false)
        let model = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)
        let baseline = model.info
        model.mode = .adjust
        model.showsHistogram = true
        await model.render(model.previewRequest)
        let pin = ComparisonPin(image: model.displayFrame.image, projectPath: baseline.projectPath,
                                recipe: model.displayFrame.recipe)
        let clock = ContinuousClock()
        var first: [Double] = [], frames: [Double] = [], settled: [Double] = []
        let presets = model.schema.presets
        XCTAssertGreaterThanOrEqual(presets.count, 80)
        for batch in 0..<10 {
            let thumbnails = presets.dropFirst(batch * 8).prefix(8).map { look in
                Task(priority: .utility) { try await model.lookThumbnail(look, gallery: true) }
            }
            try await Task.sleep(for: .milliseconds(2))
            thumbnails.forEach { $0.cancel() }
            model.interactive = true
            for tick in 0..<8 {
                let start = clock.now
                let ev = Double(1 + tick + batch * 8) / 100
                model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(ev)), label: "Exposure")
                let request = model.previewRequest
                await model.render(request)
                while model.lastRenderedRequest != request {
                    guard start.duration(to: clock.now) < .seconds(10) else {
                        XCTFail("Interactive exposure did not arrive")
                        return
                    }
                    try await Task.sleep(for: .microseconds(500))
                }
                let elapsed = milliseconds(start.duration(to: clock.now))
                if tick == 0 { first.append(elapsed) }
                frames.append(elapsed)
                XCTAssertNotNil(model.displayFrame.stats)
                XCTAssertTrue(pin.matches(path: model.info.projectPath, recipe: model.displayFrame.recipe))
            }
            model.interactive = false
            let start = clock.now
            await model.render(model.previewRequest)
            settled.append(milliseconds(start.duration(to: clock.now)))
            XCTAssertNotNil(model.currentDraftFrame)
            for task in thumbnails { _ = await task.result }
        }
        for (phase, series) in [("first", first), ("interactive", frames), ("settled", settled)] {
            let sorted = series.sorted()
            let p95 = Int(ceil(Double(sorted.count) * 0.95)) - 1
            print("PERF gallery-\(phase) n=\(series.count) p50-ms=\(sorted[series.count/2]) p95-ms=\(sorted[p95])")
        }
        print("PERF gallery-source \(baseline.width)x\(baseline.height) decoder=\(baseline.decoder)")
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(try opened.session.inspect().project.currentRevision, baseline.currentRevision)
    }

    func testManualScrubRenderPhasesPerformance() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_QA_SCRUB_PHASES"] == "1")
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try ProjectLibrary(root: root).create(from: source)
        let state = project.inspection.project
        let clock = ContinuousClock()
        var preparation: [Double] = []
        var withoutStats: [Double] = []
        var withStats: [Double] = []
        var finalStats: ImageStats?
        var finalImage: CGImage?
        for step in 0...32 {
            let plan = EditPlanPayload(schemaVersion: 1, assetId: state.assetId, baseRevision: state.currentRevision,
                                       requestId: UUID().uuidString, summary: nil, intentUnderstanding: nil,
                                       operations: [EditOperationPayload(op: "set", id: "light.exposure",
                                                                         value: .number(Double(step) / 40))])
            let started = clock.now
            let preview = try project.session.previewPlan(plan, strength: 1)
            let prepared = milliseconds(started.duration(to: clock.now))
            for includeStats in step.isMultiple(of: 2) ? [false, true] : [true, false] {
                let renderStart = clock.now
                let frame = try project.session.renderFrame(recipe: preview.recipe, maxEdge: 768, includeStats: includeStats)
                let duration = milliseconds(renderStart.duration(to: clock.now))
                if step > 0 {
                    if includeStats { withStats.append(duration) }
                    else { withoutStats.append(duration) }
                }
                if includeStats { finalImage = frame.image; finalStats = frame.stats }
            }
            if step > 0 { preparation.append(prepared) }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let stats = try encoder.encode(XCTUnwrap(finalStats))
        let statsSHA256 = SHA256.hash(data: stats).map { String(format: "%02x", $0) }.joined()
        print("PERF scrub frame-sha256=\(try previewDigest(XCTUnwrap(finalImage))) stats-sha256=\(statsSHA256)")
        for (name, values) in [("recipe", preparation), ("render", withoutStats), ("render-histogram", withStats)] {
            let sorted = values.sorted()
            let p95 = Int(ceil(Double(sorted.count) * 0.95)) - 1
            print("PERF scrub-\(name) n=\(sorted.count) p50-ms=\(sorted[sorted.count / 2]) p95-ms=\(sorted[p95])")
        }
        XCTAssertEqual(try project.session.inspect().project.currentRevision, state.currentRevision)
    }

    func testScrubRecipeWithLongRedoHistoryPerformance() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_QA_SCRUB_PHASES"] == "1")
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let opened = try ProjectLibrary(root: root).create(from: source)
        let manifestURL = opened.project.directory.appending(path: "manifest.json")
        var manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        let recipe = try XCTUnwrap(manifest["recipe"] as? [String: Any])
        let count = 4096
        manifest["redoStack"] = (0..<count).map { index in
            var entry = recipe
            entry["lightExposure"] = Double(index % 20) / 20
            return entry
        }
        let bytes = try JSONSerialization.data(withJSONObject: manifest, options: .sortedKeys)
        try bytes.write(to: manifestURL, options: .atomic)

        let state = opened.inspection.project
        var timings: [Double] = []
        for step in 0...32 {
            let value = Double(step + 1) / 40
            let plan = EditPlanPayload(schemaVersion: 1, assetId: state.assetId, baseRevision: state.currentRevision,
                                       requestId: "redo-scrub-\(step)", summary: nil, intentUnderstanding: nil,
                                       operations: [EditOperationPayload(op: "set", id: "light.exposure",
                                                                         value: .number(value))])
            let started = ContinuousClock.now
            let preview = try opened.session.previewPlan(plan, strength: 1)
            let elapsed = milliseconds(started.duration(to: .now))
            XCTAssertEqual(preview.recipe.lightExposure, value)
            XCTAssertEqual(preview.changes.map(\.id), ["light.exposure"])
            if step > 0 { timings.append(elapsed) }
        }
        let sorted = timings.sorted()
        let p95 = Int(ceil(Double(sorted.count) * 0.95)) - 1
        print("PERF scrub-long-redo entries=\(count) bytes=\(bytes.count) n=\(sorted.count) " +
              "p50-ms=\(sorted[sorted.count / 2]) p95-ms=\(sorted[p95])")
        XCTAssertEqual(try opened.session.inspect().project.currentRevision, state.currentRevision)
    }

    func testLargeLUTComparisonAndSliderPerformance() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try ProjectLibrary(root: root).create(from: source)
        let cubeURL = root.appending(path: "test-65.cube")
        let size = 65
        let channels = (0..<size).map { String(Double($0) / Double(size - 1)) }
        var cube = "LUT_3D_SIZE \(size)\n"
        for blue in channels {
            for green in channels {
                for red in channels {
                    cube += "\(blue) \(green) \(red)\n"
                }
            }
        }
        try cube.write(to: cubeURL, atomically: true, encoding: .utf8)
        let lut = try project.session.importLut(cubeURL: cubeURL)
        let renderer = EditorRenderer(project: project)
        var recipe = project.inspection.project.recipe
        recipe.lookLut = LutRef(sha256: lut.sha256, strength: 1)
        let result = PreviewRequest(source: .recipe(recipe), includeStats: true, interactive: false)
        let original = PreviewRequest(source: .recipe(.neutral), includeStats: true, interactive: false)
        let expected = try await renderer.render(result)
        let expectedDigest = try previewDigest(expected.image)
        let originalFrame = try await renderer.render(original)
        XCTAssertNotEqual(try previewDigest(originalFrame.image), expectedDigest)
        XCTAssertNotNil(expected.stats)

        var comparisons: [Double] = []
        var slider: [Double] = []
        var changedFrame = expected
        let clock = ContinuousClock()
        for step in 1...20 {
            _ = try await renderer.render(original)
            let comparisonStarted = clock.now
            let comparison = try await renderer.render(result)
            comparisons.append(milliseconds(comparisonStarted.duration(to: clock.now)))
            XCTAssertEqual(comparison.stats, expected.stats)
            XCTAssertEqual(try previewDigest(comparison.image), expectedDigest)

            recipe.lookLut?.strength = Double(step) / 21
            let request = PreviewRequest(source: .recipe(recipe), includeStats: true, interactive: true)
            let sliderStarted = clock.now
            changedFrame = try await renderer.render(request)
            slider.append(milliseconds(sliderStarted.duration(to: clock.now)))
        }
        let sliderDigest = try previewDigest(changedFrame.image)
        XCTAssertNotEqual(sliderDigest, expectedDigest)
        let cachedCube = project.project.directory.appending(path: lut.relativePath)
        // External replacements must be detected while the editor is open.
        let modified = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: cachedCube.path)[.modificationDate])
        try Data(cube.replacingOccurrences(of: "1.0", with: "0.0").utf8).write(to: cachedCube, options: .atomic)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: cachedCube.path)
        do {
            _ = try await renderer.render(result)
            XCTFail("Replacing the LUT must invalidate both caches and fail the SHA-256 check.")
        } catch is BridgeError {}
        try FileManager.default.removeItem(at: cachedCube)
        do {
            _ = try await renderer.render(result)
            XCTFail("A removed LUT must invalidate the rendered and parsed caches.")
        } catch is BridgeError {}

        for (name, samples) in [("comparison", comparisons), ("slider", slider)] {
            let sorted = samples.sorted()
            print("PERF large-lut-\(name) count=\(sorted.count) " +
                  "p50-ms=\(sorted[sorted.count / 2]) p95-ms=\(sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1])")
        }
        print("PERF large-lut-result-sha256=\(expectedDigest) slider-sha256=\(sliderDigest)")
    }

    func testLongHistoryKeepsTheFirstFrameAndPagesEveryRevision() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        let source = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        let project = try library.create(from: source)
        let directory = project.project.directory
        let history = directory.appending(path: "history", directoryHint: .isDirectory)
        let manifestURL = directory.appending(path: "manifest.json")
        let initialBytes = try Data(contentsOf: history.appending(path: "rev-000000.json"))
        var revision = try XCTUnwrap(JSONSerialization.jsonObject(with: initialBytes) as? [String: Any])
        let manifestBytes = try Data(contentsOf: manifestURL)
        var manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: manifestBytes) as? [String: Any])
        var recipe = try XCTUnwrap(revision["recipe"] as? [String: Any])
        let count = 6_500
        revision["kind"] = "apply"
        for number in 1...count {
            revision["revision"] = number
            revision["parentRevision"] = number - 1
            revision["requestId"] = "history-fixture-\(number)"
            recipe["lightExposure"] = number.isMultiple(of: 2) ? 0.5 : -0.5
            revision["recipe"] = recipe
            let file = history.appending(path: String(format: "rev-%06d.json", number))
            try JSONSerialization.data(withJSONObject: revision).write(to: file)
        }
        manifest["currentRevision"] = count
        manifest["undoStack"] = Array(0..<count)
        manifest["recipe"] = recipe
        try JSONSerialization.data(withJSONObject: manifest).write(to: manifestURL, options: .atomic)

        let session = project.session
        let expected = UInt64(count)
        var fullTimes: [Duration] = []
        var recentTimes: [Duration] = []
        var fullHistory: [RevisionRecord] = []
        for _ in 0..<3 {
            let baseline = ContinuousClock.now
            let full = try session.inspect()
            let fullDuration = baseline.duration(to: .now)
            let start = ContinuousClock.now
            let recent = try session.inspectRecent()
            let recentDuration = start.duration(to: .now)
            XCTAssertEqual(recent.project, full.project)
            XCTAssertEqual(recent.history, Array(full.history.suffix(2)))
            fullHistory = full.history
            fullTimes.append(fullDuration)
            recentTimes.append(recentDuration)
            print("PERF long-history revisions=\(count) full-inspect-ms=\(milliseconds(fullDuration)) " +
                  "recent-inspect-ms=\(milliseconds(recentDuration))")
        }
        XCTAssertEqual(fullHistory.count, count + 1)
        XCTAssertLessThan(recentTimes.sorted()[1], fullTimes.sorted()[1])

        let started = ContinuousClock.now
        let opened = try library.open(project: project.project)
        let firstFrameTime = started.duration(to: .now)
        XCTAssertEqual(opened.inspection.history.map(\.revision), [expected - 1, expected])
        XCTAssertEqual(opened.inspection.project.originalSha256, project.inspection.project.originalSha256)
        let model = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)
        model.comparison = .before
        XCTAssertEqual(model.previewRequest.source, .recipe(fullHistory[count - 1].recipe))
        let expectedFrame = try session.renderPreview(recipe: fullHistory[count].recipe, maxEdge: OpenProject.previewMaxEdge)
        XCTAssertEqual(try previewDigest(opened.frame), try previewDigest(expectedFrame))
        print("PERF long-history reopen-ms=\(milliseconds(firstFrameTime))")

        var paged: [RevisionRecord] = []
        var cursor = expected
        while true {
            let page = try await model.readHistoryPage(through: cursor, limit: 128)
            paged.append(contentsOf: page.reversed())
            let earliest = try XCTUnwrap(page.first?.revision)
            if earliest == 0 { break }
            cursor = earliest - 1
        }
        XCTAssertEqual(paged, Array(fullHistory.reversed()))

        // Exercise the same off-main-thread preparation used when the editor appears.
        let preparation = ContinuousClock.now
        await model.prepareEditHistory()
        print("PERF long-history-save prefetch-ms=\(milliseconds(preparation.duration(to: .now)))")

        // Measure writes and idempotent retries separately.
        var commitTimes: [Double] = []
        var replayTimes: [Double] = []
        model.comparison = .result
        for index in 0...7 {
            let value = 0.65 + Double(index) / 10
            model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(value)), label: "Exposure")
            await model.render(model.previewRequest)
            XCTAssertTrue(model.canApplyPreview)
            let plan = try XCTUnwrap(model.manualDraft)
            let frame = try previewDigest(model.displayFrame.image)
            let commit = ContinuousClock.now
            await model.commitPreview()
            let commitElapsed = commit.duration(to: .now)
            XCTAssertEqual(model.info.currentRevision, expected + UInt64(index) + 1)
            XCTAssertEqual(model.info.recipe.lightExposure, value)
            XCTAssertEqual(try previewDigest(model.attachmentImage), frame)

            let replay = ContinuousClock.now
            let result = try opened.session.applyPlan(plan)
            let replayElapsed = replay.duration(to: .now)
            XCTAssertTrue(result.idempotentReplay)
            XCTAssertEqual(result.currentRevision, model.info.currentRevision)
            XCTAssertEqual(result.committedRevision, model.info.currentRevision)
            if index > 0 {
                commitTimes.append(milliseconds(commitElapsed))
                replayTimes.append(milliseconds(replayElapsed))
            }
            print("PERF long-history-save-run=\(index) commit-ms=\(milliseconds(commitElapsed)) " +
                  "replay-ms=\(milliseconds(replayElapsed))")
        }
        print("PERF long-history-save count=\(commitTimes.count) commit-p50-ms=\(commitTimes.sorted()[3]) " +
              "replay-p50-ms=\(replayTimes.sorted()[3])")
        let original = opened.project.directory.appending(path: opened.inspection.project.originalPath)
        XCTAssertEqual(try Data(contentsOf: original), try Data(contentsOf: source))
        await model.finishThumbnailUpdate()
        try await measureProposalUndoRedo(model, project: opened, library: library)
        try await measureSaveAfterUndoRedo(model, session: opened.session)
        XCTAssertEqual(try Data(contentsOf: original), try Data(contentsOf: source))
    }

    private func measureSaveAfterUndoRedo(_ model: EditorModel, session: RustSession) async throws {
        await model.prepareEditHistory()
        model.mode = .adjust
        var afterUndo: [Double] = []
        var afterRedo: [Double] = []
        for index in 0..<10 {
            await model.undo()
            let includesRedo = index.isMultiple(of: 2)
            if includesRedo { await model.redo() }
            let previous = model.info.currentRevision
            let value = 0.75 + Double(index) / 20
            model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(value)), label: "Exposure")
            await model.render(model.previewRequest)
            XCTAssertTrue(model.canApplyPreview)
            let plan = try XCTUnwrap(model.manualDraft)
            let frame = try previewDigest(model.displayFrame.image)
            let start = ContinuousClock.now
            await model.commitPreview()
            let elapsed = milliseconds(start.duration(to: .now))
            if includesRedo { afterRedo.append(elapsed) } else { afterUndo.append(elapsed) }

            XCTAssertEqual(model.info.currentRevision, previous + 1)
            XCTAssertEqual(model.info.recipe.lightExposure, value)
            XCTAssertFalse(model.info.canRedo)
            XCTAssertEqual(try previewDigest(model.attachmentImage), frame)
            let replay = try session.applyPlan(plan)
            XCTAssertTrue(replay.idempotentReplay)
            XCTAssertEqual(replay.committedRevision, previous + 1)
            XCTAssertEqual(replay.currentRevision, previous + 1)
        }
        print("PERF long-history-save-after-undo-p50-ms=\(afterUndo.sorted()[2]) " +
              "save-after-redo-p50-ms=\(afterRedo.sorted()[2]) sha256=\(try previewDigest(model.attachmentImage))")
        await model.finishThumbnailUpdate()
    }

    private func measureProposalUndoRedo(_ model: EditorModel, project: OpenProject, library: ProjectLibrary) async throws {
        let before = model.info.recipe
        model.mode = .chat
        model.prompt = "Try black and white"
        try model.stageTestCandidate(model.prompt)
        let deadline = ContinuousClock.now + .seconds(8)
        while model.connectingTasks > 0 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(model.currentCandidate?.state, .staged)
        await model.render(model.previewRequest)
        XCTAssertTrue(model.canApplyPreview)
        await model.commitPreview()
        await model.finishThumbnailUpdate()
        XCTAssertEqual(model.currentCandidate?.state, .applied)
        let applied = model.info.recipe
        let recipeDigest = try previewDigest(model.attachmentImage)

        var undoTimes: [Double] = []
        var redoTimes: [Double] = []
        for _ in 0..<5 {
            let undoStart = ContinuousClock.now
            await model.undo()
            undoTimes.append(milliseconds(undoStart.duration(to: .now)))
            XCTAssertEqual(model.currentCandidate?.state, .undone)
            XCTAssertEqual(model.info.recipe, before)

            let redoStart = ContinuousClock.now
            await model.redo()
            redoTimes.append(milliseconds(redoStart.duration(to: .now)))
            XCTAssertEqual(model.currentCandidate?.state, .applied)
            XCTAssertEqual(model.info.recipe, applied)
        }
        XCTAssertEqual(try previewDigest(model.attachmentImage), recipeDigest)
        print("PERF long-history-proposal-undo-p50-ms=\(undoTimes.sorted()[2]) " +
              "redo-p50-ms=\(redoTimes.sorted()[2]) sha256=\(recipeDigest)")

        await model.undo()
        await model.undo()
        XCTAssertEqual(model.currentCandidate?.state, .undone)
        await model.redo()
        XCTAssertEqual(model.info.recipe, before)
        XCTAssertEqual(model.currentCandidate?.state, .undone, "Reapplying a pre-session edit must leave the proposal undone.")
        await model.redo()
        XCTAssertEqual(model.info.recipe, applied)
        XCTAssertEqual(model.currentCandidate?.state, .applied)

        await model.undo()
        XCTAssertEqual(model.currentCandidate?.state, .undone)
        let external = try library.open(project: project.project).session
        let info = try external.redo()
        XCTAssertEqual(info.recipe, applied)
        for index in 0..<130 {
            let plan = EditPlanPayload(schemaVersion: 1, assetId: info.assetId,
                                       baseRevision: info.currentRevision + UInt64(index), requestId: "external-\(index)",
                                       summary: nil, intentUnderstanding: nil,
                                       operations: [EditOperationPayload(op: "set", id: "light.exposure", value: .number(index.isMultiple(of: 2) ? -0.2 : 0.2))])
            _ = try external.applyPlan(plan)
        }
        await model.undo()
        XCTAssertEqual(model.info.currentRevision, info.currentRevision + 131)
        XCTAssertEqual(model.info.recipe.lightExposure, -0.2)
        XCTAssertEqual(model.currentCandidate?.state, .applied, "The external redo must be read from before the latest history page.")
        await model.redo()
        XCTAssertEqual(model.info.recipe.lightExposure, 0.2)
        XCTAssertEqual(model.currentCandidate?.state, .applied)
        await model.finishThumbnailUpdate()
    }

    func testCanonCurveHistogramPerformance() async throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/cr3-canon-r6m2-craw.cr3")
        guard FileManager.default.fileExists(atPath: sample.path) else {
            throw XCTSkip("Stage the pinned Canon CR3 fixture in Documents/LumaSway QA/RAW Corpus.")
        }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        let opened = try library.create(from: sample)
        XCTAssertEqual(opened.inspection.project.classification, "linearRaw")
        XCTAssertEqual(opened.inspection.project.width, 6_000)
        XCTAssertEqual(opened.inspection.project.height, 4_000)
        let model = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)

        model.showAdvanced = true
        model.selectControl(CurveChannel.master.controlId)
        model.stage(EditOperationPayload(op: "set", id: CurveChannel.master.controlId,
                                         value: .array([.array([.number(0), .number(0)]),
                                                        .array([.number(0.5), .number(0.35)]),
                                                        .array([.number(1), .number(1)])])), label: "Curves")

        let channels: [CurveChannel] = [.master, .red, .master, .green, .master, .blue]
        let recipes = channels.map(model.curveInputRecipe)
        XCTAssertNotEqual(recipes[0], recipes[1])
        XCTAssertEqual(recipes[1], recipes[3])
        XCTAssertEqual(recipes[1], recipes[5])
        let firstMaster = ContinuousClock.now
        let master = await model.curveInputStats(recipes[0])
        let masterElapsed = firstMaster.duration(to: .now)
        let firstRGB = ContinuousClock.now
        let rgb = await model.curveInputStats(recipes[1])
        let rgbElapsed = firstRGB.duration(to: .now)
        XCTAssertNotNil(master)
        XCTAssertNotNil(rgb)
        XCTAssertNotEqual(master, rgb)
        let expected = [master, rgb, master, rgb, master, rgb]
        var timings: [Double] = []
        for _ in 0..<8 {
            for (recipe, stats) in zip(recipes, expected) {
                let start = ContinuousClock.now
                let result = await model.curveInputStats(recipe)
                timings.append(milliseconds(start.duration(to: .now)))
                XCTAssertEqual(result, stats)
            }
        }
        let sorted = timings.sorted()
        print("PERF raw-curve-histogram n=\(sorted.count) p50-ms=\(sorted[sorted.count / 2]) " +
              "p95-ms=\(sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]) " +
              "first-master-ms=\(milliseconds(masterElapsed)) first-rgb-ms=\(milliseconds(rgbElapsed))")
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let stats = try encoder.encode([XCTUnwrap(master), XCTUnwrap(rgb)])
        let digest = SHA256.hash(data: stats).map { String(format: "%02x", $0) }.joined()
        print("PERF raw-curve-histogram stats-sha256=\(digest)")

        await model.discardCachedPreviews()
        let rebuilt = await model.curveInputStats(recipes[1])
        XCTAssertEqual(rebuilt, rgb)
        await model.render(model.previewRequest)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 1)
        XCTAssertEqual(model.info.recipe.curveMaster, recipes[1].curveMaster)
    }

    func testCanonWarmComparisonAndCommitPerformance() async throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/cr3-canon-r6m2-craw.cr3")
        guard FileManager.default.fileExists(atPath: sample.path) else {
            throw XCTSkip("Stage the pinned Canon CR3 fixture in Documents/LumaSway QA/RAW Corpus.")
        }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        let opened = try await ProjectOpener(library: library).importFile(sample, scoped: false)
        let model = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)
        let clock = ContinuousClock()

        model.showsHistogram = true
        model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.25)), label: "Exposure")
        var beforeTimes: [Double] = []
        var resultTimes: [Double] = []
        for _ in 0..<16 {
            model.comparison = .before
            let before = clock.now
            await model.render(model.previewRequest)
            beforeTimes.append(milliseconds(before.duration(to: clock.now)))
            model.comparison = .result
            let result = clock.now
            await model.render(model.previewRequest)
            resultTimes.append(milliseconds(result.duration(to: clock.now)))
        }
        let resultDigest = try previewDigest(model.displayFrame.image)
        model.comparison = .before
        await model.render(model.previewRequest)
        let beforeDigest = try previewDigest(model.displayFrame.image)
        XCTAssertNotEqual(beforeDigest, resultDigest)

        var commitTimes: [Double] = []
        for index in 1...10 {
            let value = 0.15 + Double(index) / 20
            model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(value)), label: "Exposure")
            await model.render(model.previewRequest)
            XCTAssertTrue(model.canApplyPreview)
            let start = clock.now
            await model.commitPreview()
            commitTimes.append(milliseconds(start.duration(to: clock.now)))
            XCTAssertEqual(model.info.currentRevision, UInt64(index))
        }
        XCTAssertEqual(model.info.originalSha256, opened.inspection.project.originalSha256)
        let times = [("before", Array(beforeTimes.dropFirst(2))), ("result", Array(resultTimes.dropFirst(2))),
                     ("commit", Array(commitTimes.dropFirst(1)))]
        for (step, duration) in times {
            let sorted = duration.sorted()
            print("PERF warm-\(step) count=\(sorted.count) p50-ms=\(sorted[(sorted.count - 1) / 2]) p95-ms=\(sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1])")
        }
        print("PERF warm-before-sha256=\(beforeDigest) warm-result-sha256=\(resultDigest) " +
              "warm-committed-sha256=\(try previewDigest(model.attachmentImage))")
        await model.finishThumbnailUpdate()
    }

    func testCanonOriginalBeforeAndResultPerformance() async throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/cr3-canon-r6m2-craw.cr3")
        guard FileManager.default.fileExists(atPath: sample.path) else {
            throw XCTSkip("Stage the pinned Canon CR3 fixture in Documents/LumaSway QA/RAW Corpus.")
        }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        let opened = try await ProjectOpener(library: library).importFile(sample, scoped: false)
        let editor = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)
        editor.showsHistogram = true
        editor.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.4)), label: "Exposure")
        await editor.render(editor.previewRequest)
        await editor.commitPreview()
        XCTAssertEqual(editor.info.currentRevision, 1)
        editor.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.8)), label: "Exposure")

        let comparisons: [Comparison] = [.original, .before, .result]
        var times: [Comparison: [Double]] = [:]
        var warmFrames: [Comparison: EditorFrame] = [:]
        for cycle in 0..<18 {
            for comparison in comparisons {
                editor.comparison = comparison
                let start = ContinuousClock.now
                let request = editor.previewRequest
                await editor.render(request)
                let elapsed = milliseconds(start.duration(to: .now))
                XCTAssertEqual(editor.lastRenderedRequest, request)
                XCTAssertNotNil(editor.displayFrame.stats)
                if cycle == 0 { warmFrames[comparison] = editor.displayFrame }
                if cycle >= 2 { times[comparison, default: []].append(elapsed) }
            }
        }

        var uniqueDigests = Set<String>()
        for comparison in comparisons {
            let sorted = try XCTUnwrap(times[comparison]).sorted()
            let frame = try XCTUnwrap(warmFrames[comparison])
            let digest = try previewDigest(frame.image)
            uniqueDigests.insert(digest)
            print("PERF three-way-\(comparison.rawValue) samples=\(sorted.count) " +
                  "p50-ms=\(sorted[(sorted.count - 1) / 2]) p95-ms=\(sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]) " +
                  "sha256=\(digest)")

            editor.comparison = comparison
            await editor.render(editor.previewRequest)
            XCTAssertTrue(editor.displayFrame.image === frame.image)
            XCTAssertEqual(editor.displayFrame.stats?.histogramLuma32, frame.stats?.histogramLuma32)
        }
        XCTAssertTrue(editor.attachmentImage === warmFrames[.before]?.image)
        XCTAssertEqual(uniqueDigests.count, 3)
        await editor.discardCachedPreviews()
        for comparison in comparisons {
            let frame = try XCTUnwrap(warmFrames[comparison])
            editor.comparison = comparison
            await editor.render(editor.previewRequest)
            XCTAssertFalse(editor.displayFrame.image === frame.image)
            XCTAssertEqual(try previewDigest(editor.displayFrame.image), try previewDigest(frame.image))
            XCTAssertEqual(editor.displayFrame.stats?.histogramLuma32, frame.stats?.histogramLuma32)
        }
        await editor.finishThumbnailUpdate()
    }

    private func previewDigest(_ image: CGImage) throws -> String {
        let rgba = try XCTUnwrap(image.dataProvider?.data)
        return SHA256.hash(data: rgba as Data).map { String(format: "%02x", $0) }.joined()
    }

    func testReopenCanonProjectPerformance() async throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/cr3-canon-r6m2-craw.cr3")
        guard FileManager.default.fileExists(atPath: sample.path) else {
            throw XCTSkip("Stage the pinned Canon CR3 fixture in Documents/LumaSway QA/RAW Corpus.")
        }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        let opener = ProjectOpener(library: library)
        let opened = try await opener.importFile(sample, scoped: false)
        let model = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)
        let snapshot = try XCTUnwrap(model.resumeSnapshot())
        for index in 1...3 {
            await opener.remember(snapshot)
            let start = ContinuousClock.now
            let reopened = try await opener.resume(opened.project)
            let elapsed = start.duration(to: .now)
            XCTAssertTrue(reopened.session === opened.session)
            XCTAssertTrue(reopened.frame === opened.frame)
            XCTAssertEqual(reopened.inspection.project.classification, "linearRaw")
            XCTAssertEqual(reopened.inspection.project.width, 6000)
            XCTAssertEqual(reopened.inspection.project.originalSha256,
                           "409eb724212abde94e18fbd3170abf3264951fab13384c36cbf6fb4f22ea4201")
            print("PERF reopen-canon-run=\(index) ms=\(milliseconds(elapsed))")
        }

        let edit = EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.25))
        model.stage(edit, label: "Exposure")
        await model.render(model.previewRequest)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 1)

        await opener.remember(snapshot)
        let updated = try await opener.resume(opened.project)
        XCTAssertFalse(updated.session === opened.session, "A changed revision must invalidate the saved session.")
        XCTAssertEqual(updated.inspection.project.currentRevision, 1)
        XCTAssertEqual(updated.inspection.project.originalSha256, opened.inspection.project.originalSha256)
    }

    func testOpeningRecentlyImportedCanonProject() async throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/cr3-canon-r6m2-craw.cr3")
        guard FileManager.default.fileExists(atPath: sample.path) else {
            throw XCTSkip("Stage the pinned Canon CR3 fixture in Documents/LumaSway QA/RAW Corpus.")
        }
        var previewHashes = Set<String>()
        for index in 1...6 {
            let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let library = ProjectLibrary(root: root)
            let opener = ProjectOpener(library: library)
            let start = ContinuousClock.now
            let project = try await opener.importIntoLibrary(sample, scoped: false)
            let imported = start.duration(to: .now)
            XCTAssertEqual(library.thumbnailRevision(for: project), 0)
            let retainSession = index.isMultiple(of: 2)
            if !retainSession { await opener.discardWarmProject() }
            let openStart = ContinuousClock.now
            let opened = try await opener.resume(project)
            let ready = openStart.duration(to: .now)
            XCTAssertEqual(opened.inspection.project.originalSha256,
                           "409eb724212abde94e18fbd3170abf3264951fab13384c36cbf6fb4f22ea4201")
            XCTAssertEqual(opened.inspection.project.classification, "linearRaw")
            XCTAssertEqual(opened.frame.width, Int(OpenProject.previewMaxEdge))
            XCTAssertNotNil(opened.inspection.stats)
            previewHashes.insert(try previewDigest(opened.frame))
            print("PERF library-raw-run=\(index) retain-session=\(retainSession) " +
                  "import-ms=\(milliseconds(imported)) open-ms=\(milliseconds(ready))")
        }
        XCTAssertEqual(previewHashes.count, 1)
        print("PERF library-raw-preview-sha256=\(try XCTUnwrap(previewHashes.first))")
    }

    func testCanonEmbeddedPreviewIsReadyBeforeFullRAW() async throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/cr3-canon-r6m2-craw.cr3")
        guard FileManager.default.fileExists(atPath: sample.path) else {
            throw XCTSkip("Stage the pinned Canon CR3 fixture in Documents/LumaSway QA/RAW Corpus.")
        }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let opener = ProjectOpener(library: ProjectLibrary(root: root))
        let start = ContinuousClock.now
        let thumbnail = Task.detached(priority: .userInitiated) {
            (RawEmbeddedPreview.thumbnail(sample, maxEdge: 1200), start.duration(to: .now))
        }
        async let decoded = opener.importFile(sample, scoped: false)
        let (fastFrame, firstThumbnail) = await thumbnail.value
        let frame = try XCTUnwrap(fastFrame)
        XCTAssertEqual(frame.image.width, 1200)
        XCTAssertEqual(frame.image.height, 800)

        let project = try await decoded
        let fullFrame = start.duration(to: .now)
        XCTAssertLessThan(firstThumbnail, fullFrame)
        XCTAssertEqual(project.inspection.project.classification, "linearRaw")
        XCTAssertEqual(project.inspection.project.width, 6000)
        XCTAssertEqual(project.inspection.project.originalSha256,
                       "409eb724212abde94e18fbd3170abf3264951fab13384c36cbf6fb4f22ea4201")
        print("PERF embedded-preview-ms=\(milliseconds(firstThumbnail)) full-raw-ms=\(milliseconds(fullFrame))")
    }

    func testOpeningRestoredCanonProject() async throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/cr3-canon-r6m2-craw.cr3")
        guard FileManager.default.fileExists(atPath: sample.path) else {
            throw XCTSkip("Stage the pinned Canon CR3 fixture in Documents/LumaSway QA/RAW Corpus.")
        }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        let opener = ProjectOpener(library: library)
        let source = try await opener.importIntoLibrary(sample, scoped: false)
        let backup = try await opener.prepareProjectCopy(source)
        defer { try? FileManager.default.removeItem(at: backup.deletingLastPathComponent()) }

        var previewHashes = Set<String>()
        var retainedOpenTimes: [Duration] = []
        var coldOpenTimes: [Duration] = []
        for index in 1...6 {
            let retainSession = index.isMultiple(of: 2)
            let restoreStart = ContinuousClock.now
            let (restored, _) = try await opener.restoreProject(backup)
            let restoreTime = restoreStart.duration(to: .now)
            if !retainSession { await opener.discardWarmProject() }
            let openStart = ContinuousClock.now
            let opened = try await opener.resume(restored)
            let openTime = openStart.duration(to: .now)
            if retainSession { retainedOpenTimes.append(openTime) } else { coldOpenTimes.append(openTime) }
            XCTAssertEqual(opened.inspection.project.projectPath, restored.directory.path)
            XCTAssertEqual(opened.inspection.project.classification, "linearRaw")
            XCTAssertEqual(opened.inspection.project.originalSha256,
                           "409eb724212abde94e18fbd3170abf3264951fab13384c36cbf6fb4f22ea4201")
            XCTAssertEqual(opened.frame.width, Int(OpenProject.previewMaxEdge))
            XCTAssertEqual(library.thumbnailRevision(for: restored), 0)
            previewHashes.insert(try previewDigest(opened.frame))
            print("PERF restored-raw-run=\(index) retain-session=\(retainSession) " +
                  "restore-ms=\(milliseconds(restoreTime)) open-ms=\(milliseconds(openTime))")

            if index == 6 {
                let model = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)
                model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.25)), label: "Exposure")
                await model.render(model.previewRequest)
                await model.commitPreview()
                await model.finishThumbnailUpdate()
                XCTAssertEqual(model.info.currentRevision, 1)
                XCTAssertTrue(FileManager.default.fileExists(atPath: restored.directory.appending(path: "history/rev-000001.json").path))
                XCTAssertFalse(FileManager.default.fileExists(atPath: backup.appending(path: "history/rev-000001.json").path))
                XCTAssertEqual(library.thumbnailRevision(for: restored), 1)
            }
            try await opener.remove(restored)
        }
        XCTAssertEqual(previewHashes.count, 1)
        XCTAssertLessThan(retainedOpenTimes.sorted()[1], coldOpenTimes.sorted()[1])
    }

    func testRepeatedVerifiedCanonRestoreSharesImagesAndKeepsProjectsIndependent() async throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/cr3-canon-r6m2-craw.cr3")
        guard FileManager.default.fileExists(atPath: sample.path) else {
            throw XCTSkip("Stage the pinned Canon CR3 fixture in Documents/LumaSway QA/RAW Corpus.")
        }
        let files = FileManager.default
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        let opener = ProjectOpener(library: library)
        let imported = try await opener.importIntoLibrary(sample, scoped: false)
        let backup = try await opener.prepareProjectCopy(imported)
        defer { try? files.removeItem(at: backup.deletingLastPathComponent()) }

        var coldTimes: [Duration] = []
        var reusedTimes: [Duration] = []
        for index in 1...3 {
            let start = ContinuousClock.now
            let (first, _) = try await opener.restoreProject(backup)
            let firstOpen = try await opener.resume(first)
            let cold = start.duration(to: .now)
            await opener.remember(firstOpen)
            let reuseStart = ContinuousClock.now
            let (second, _) = try await opener.restoreProject(backup)
            let secondOpen = try await opener.resume(second)
            let reused = reuseStart.duration(to: .now)
            coldTimes.append(cold)
            reusedTimes.append(reused)
            print("PERF verified-copy-run=\(index) cold-ms=\(milliseconds(cold)) reused-ms=\(milliseconds(reused))")

            XCTAssertFalse(firstOpen.session === secondOpen.session)
            XCTAssertTrue(firstOpen.frame === secondOpen.frame)
            XCTAssertEqual(secondOpen.inspection.project.projectPath, second.directory.path)
            XCTAssertEqual(secondOpen.inspection.project.originalSha256,
                           "409eb724212abde94e18fbd3170abf3264951fab13384c36cbf6fb4f22ea4201")
            if index == 3 {
                let model = EditorModel(secondOpen, schema: try RustSession.loadSchema(), library: library)
                model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(0.5)), label: "Exposure")
                await model.render(model.previewRequest)
                await model.commitPreview()
                await model.finishThumbnailUpdate()
                XCTAssertEqual(model.info.currentRevision, 1)
                XCTAssertEqual(try firstOpen.session.inspect().project.currentRevision, 0)
                XCTAssertFalse(files.fileExists(atPath: backup.appending(path: "history/rev-000001.json").path))

                let editedBackup = try await opener.prepareProjectCopy(second)
                defer { try? files.removeItem(at: editedBackup.deletingLastPathComponent()) }
                await opener.remember(firstOpen)
                let (edited, _) = try await opener.restoreProject(editedBackup)
                let editedOpen = try await opener.resume(edited)
                XCTAssertEqual(editedOpen.inspection.project.recipe, model.info.recipe)
                XCTAssertEqual(try previewDigest(editedOpen.frame), try previewDigest(model.attachmentImage))
                XCTAssertNotEqual(try previewDigest(editedOpen.frame), try previewDigest(firstOpen.frame))

                let damagedOriginal = editedBackup.appending(path: editedOpen.inspection.project.originalPath)
                try Data("damaged original".utf8).write(to: damagedOriginal, options: .atomic)
                await opener.remember(editedOpen)
                let projectIDs = try library.list().map(\.id)
                do {
                    _ = try await opener.restoreProject(editedBackup)
                    XCTFail("The cache must not accept a damaged copy.")
                } catch ProjectTransferError.checksumMismatch {
                    XCTAssertEqual(try library.list().map(\.id), projectIDs)
                }
                try await opener.remove(edited)
            }
            try await opener.remove(second)
            try await opener.remove(first)
        }
        XCTAssertLessThan(reusedTimes.sorted()[1], coldTimes.sorted()[1])
    }

    func testRepeatedRAWImportsKeepIndependentFrames() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_QA_RAW_IMPORT_BENCHMARK"] == "1")
        let corpus = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus")
        let canon = corpus.appending(path: "cr3-canon-r6m2-craw.cr3")
        let sony = corpus.appending(path: "arw-sony-a7c2-aps-c.arw")
        guard [canon, sony].allSatisfy({ FileManager.default.isReadableFile(atPath: $0.path) }) else {
            throw XCTSkip("Stage the pinned Canon CR3 and Sony ARW fixtures.")
        }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        let opener = ProjectOpener(library: library)
        let digests = try [canon, sony].map { file in
            SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        }
        var referenceFrames: [URL: String] = [:]
        for (index, source) in [canon, sony, canon, sony, canon, sony, canon, sony].enumerated() {
            let start = ContinuousClock.now
            let opened = try await opener.importFile(source, scoped: false) { phase, elapsed in
                print("RAW REPEAT run=\(index + 1) phase=\(phase) ms=\(elapsed / .milliseconds(1))")
            }
            let duration = start.duration(to: .now)
            let info = opened.inspection.project
            XCTAssertEqual(info.classification, "linearRaw")
            XCTAssertEqual(info.originalSha256, digests[index % 2])
            let frame = try previewDigest(opened.frame)
            if let expected = referenceFrames[source] { XCTAssertEqual(frame, expected) }
            referenceFrames[source] = frame
            var usage = rusage()
            XCTAssertEqual(getrusage(RUSAGE_SELF, &usage), 0)
            print("RAW REPEAT run=\(index + 1) source=\(source.pathExtension) first-frame-ms=\(milliseconds(duration)) " +
                  "peak-rss-mib=\(Double(usage.ru_maxrss) / 1_048_576) frame-sha256=\(frame)")
            try await opener.remove(opened.project)
        }
        XCTAssertEqual(Set(referenceFrames.values).count, 2)
        XCTAssertTrue(try library.list().isEmpty)
    }

    func testCanonRAWPreviewAndTIFFPerformance() async throws {
        let sample = URL.documentsDirectory.appending(path: "LumaSway QA/RAW Corpus/cr3-canon-r6m2-craw.cr3")
        guard FileManager.default.fileExists(atPath: sample.path) else {
            throw XCTSkip("Stage the pinned Canon CR3 fixture in Documents/LumaSway QA/RAW Corpus.")
        }
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(root: root)
        let opener = ProjectOpener(library: library)
        let thermalBefore = ProcessInfo.processInfo.thermalState.rawValue

        let clock = ContinuousClock()
        let importStarted = clock.now
        let opened = try await opener.importFile(sample, scoped: false) { phase, elapsed in
            print("PERF import-phase=\(phase) ms=\(elapsed / .milliseconds(1))")
        }
        let firstFrame = importStarted.duration(to: clock.now)
        var importUsage = rusage()
        XCTAssertEqual(getrusage(RUSAGE_SELF, &importUsage), 0)
        print("PERF import-peak-rss-mib=\(Double(importUsage.ru_maxrss) / 1_048_576)")
        let original = opened.inspection.project
        XCTAssertEqual(original.originalSha256, "409eb724212abde94e18fbd3170abf3264951fab13384c36cbf6fb4f22ea4201")
        XCTAssertEqual(original.width, 6000)
        XCTAssertEqual(original.height, 4000)
        XCTAssertEqual(original.classification, "linearRaw")

        let model = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)
        let initialRenderStarted = clock.now
        await model.render(model.previewRequest)
        let settled = clock.now
        XCTAssertEqual(model.lastRenderedRequest, model.previewRequest)
        XCTAssertTrue(model.displayFrame.image === opened.frame)
        print("PERF initial-editor-render-ms=\(milliseconds(initialRenderStarted.duration(to: settled))) " +
              "import-through-editor-ms=\(milliseconds(importStarted.duration(to: settled)))")
        print("PERF initial-editor-sha256=\(try previewDigest(model.displayFrame.image))")
        model.interactive = true
        model.showsHistogram = true
        var previewTimes: [Double] = []
        for index in 0..<32 {
            let start = clock.now
            model.stage(EditOperationPayload(op: "set", id: "light.exposure", value: .number(Double(index + 1) / 40)),
                        label: "Exposure")
            let request = model.previewRequest
            await model.render(request)
            while model.lastRenderedRequest != request && start.duration(to: clock.now) < .seconds(5) {
                try await Task.sleep(for: .milliseconds(1))
            }
            XCTAssertEqual(model.lastRenderedRequest, request)
            previewTimes.append(milliseconds(start.duration(to: clock.now)))
        }
        model.interactive = false
        await model.render(model.previewRequest)
        await model.commitPreview()
        XCTAssertEqual(model.info.currentRevision, 1)

        var options = ExportOptions()
        options.format = .tiff16
        options.wideGamut = true
        let exportStarted = clock.now
        let output = try await model.export(options)
        let exportTime = exportStarted.duration(to: clock.now)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(output.file as CFURL, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 6000)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 4000)
        XCTAssertEqual(properties[kCGImagePropertyDepth] as? Int, 16)
        XCTAssertEqual(properties[kCGImagePropertyProfileName] as? String, "Display P3")
        XCTAssertEqual(try opened.session.inspect().project.originalSha256, original.originalSha256)

        let samples = previewTimes.dropFirst(2).sorted()
        var usage = rusage()
        XCTAssertEqual(getrusage(RUSAGE_SELF, &usage), 0)
        let tiff = try Data(contentsOf: output.file, options: .mappedIfSafe)
        let tiffDigest = SHA256.hash(data: tiff).map { String(format: "%02x", $0) }.joined()
        print("PERF tiff-sha256=\(tiffDigest)")
        print("PERF first-frame-ms=\(milliseconds(firstFrame)) samples=\(samples.count) " +
              "preview-p50-ms=\(samples[(samples.count - 1) / 2]) " +
              "preview-p95-ms=\(samples[Int(ceil(Double(samples.count) * 0.95)) - 1]) " +
              "tiff-ms=\(milliseconds(exportTime)) peak-rss-mib=\(Double(usage.ru_maxrss) / 1_048_576) " +
              "thermal-before=\(thermalBefore) thermal-after=\(ProcessInfo.processInfo.thermalState.rawValue)")
    }

    private func milliseconds(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) * 1000 + Double(components.attoseconds) / 1_000_000_000_000_000
    }
}
