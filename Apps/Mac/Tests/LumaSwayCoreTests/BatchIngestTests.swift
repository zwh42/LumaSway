import AppKit
import Foundation
@testable import LumaSwayCore
import XCTest

final class BatchIngestTests: XCTestCase {
    private func makeSyntheticJPEG(at url: URL, seed: Int) throws {
        let width = 160
        let height = 120
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: width * 4,
            bitsPerPixel: 32
        )!
        let buf = rep.bitmapData!
        for y in 0..<height {
            for x in 0..<width {
                let (r, g, b): (UInt8, UInt8, UInt8)
                if seed == 0 {
                    if y < 55 {
                        (r, g, b) = (51, 140, 230)
                    } else if ((x / 6) + (y / 6)) % 2 == 0 {
                        (r, g, b) = (38, 158, 64)
                    } else {
                        (r, g, b) = (20, 92, 36)
                    }
                } else {
                    if x < 50 || x > 110 {
                        (r, g, b) = (217, 89, 46)
                    } else if (x / 5) % 2 == 0 {
                        (r, g, b) = (242, 204, 158)
                    } else {
                        (r, g, b) = (173, 102, 71)
                    }
                }
                let idx = (y * width + x) * 4
                buf[idx] = r
                buf[idx + 1] = g
                buf[idx + 2] = b
                buf[idx + 3] = 255
            }
        }
        let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92])!
        try data.write(to: url)
    }

    func testFfiIngestScanRegroupAndBatchCopyRoundtrip() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lumasway-ingest-\(UUID().uuidString)", isDirectory: true)
        let card = tmp.appendingPathComponent("SDCARD/DCIM/100MSDCF", isDirectory: true)
        let dest = tmp.appendingPathComponent("Imports", isDirectory: true)
        try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        // 2 RAW+JPEG pairs of scene 0 + 1 standalone JPEG of scene 1
        try makeSyntheticJPEG(at: card.appendingPathComponent("DSC0001.JPG"), seed: 0)
        try Data("ARW-STUB-1".utf8).write(to: card.appendingPathComponent("DSC0001.ARW"))
        try makeSyntheticJPEG(at: card.appendingPathComponent("DSC0002.JPG"), seed: 0)
        try Data("ARW-STUB-2".utf8).write(to: card.appendingPathComponent("DSC0002.ARW"))
        try makeSyntheticJPEG(at: card.appendingPathComponent("DSC0003.JPG"), seed: 1)

        let catalog = try RustSession.ingestScan(
            sourceDir: tmp.appendingPathComponent("SDCARD"),
            options: ScanOptions()
        )
        XCTAssertTrue(catalog.summary.hasDcimStructure)
        XCTAssertEqual(catalog.summary.totalFilesFound, 5)
        XCTAssertEqual(catalog.summary.totalItems, 3)
        XCTAssertEqual(catalog.summary.rawJpegPairs, 2)
        XCTAssertEqual(catalog.groups.count, 2)

        // Instant in-memory regroup via FFI
        let regrouped = try RustSession.ingestRegroup(
            catalog: catalog,
            grouping: GroupingPreset.tight.defaultOptions()
        )
        XCTAssertEqual(regrouped.items.count, 3)
        XCTAssertGreaterThanOrEqual(regrouped.groups.count, 2)

        // Pick first item and copy PickedOnly
        let pickId = catalog.items[0].id
        let request = BatchCopyRequest(
            destinationDir: dest.path,
            layout: .byDateAndGroup,
            scope: .pickedOnly,
            skipExisting: true,
            writeXmpSidecars: true,
            writeCullManifest: true,
            dryRun: false,
            catalog: catalog,
            decisions: [CullDecision(itemId: pickId, flag: .picked, rating: 4)]
        )
        let report1 = try RustSession.ingestCopy(request: request)
        XCTAssertEqual(report1.selectedItems, 1)
        XCTAssertEqual(report1.copiedFiles, 2) // ARW + JPG paired copy
        XCTAssertEqual(report1.xmpWritten, 1)
        XCTAssertNotNil(report1.manifestPath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: report1.records[0].destPrimary))
        XCTAssertTrue(FileManager.default.fileExists(atPath: report1.records[0].destCompanion!))

        // Incremental skip on repeat run
        let report2 = try RustSession.ingestCopy(request: request)
        XCTAssertEqual(report2.copiedFiles, 0)
        XCTAssertEqual(report2.skippedExistingFiles, 2)
    }

    @MainActor
    func testBatchImportViewModelCullingWorkflow() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lumasway-vm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        try makeSyntheticJPEG(at: tmp.appendingPathComponent("IMG_001.JPG"), seed: 0)
        try makeSyntheticJPEG(at: tmp.appendingPathComponent("IMG_002.JPG"), seed: 0)
        try makeSyntheticJPEG(at: tmp.appendingPathComponent("IMG_003.JPG"), seed: 1)

        let catalog = try RustSession.ingestScan(sourceDir: tmp, options: ScanOptions())
        let sessions = CullSessionStore(storageURL: tmp.appendingPathComponent("sessions.json"))
        let vm = BatchImportViewModel(sessionStore: sessions)
        vm.sourceURL = tmp
        vm.catalog = catalog
        vm.selectedItemId = catalog.items.first?.id
        vm.autoAdvanceOnMark = true

        // Marking Pick advances selection to item 2
        vm.setFlag(.picked, for: catalog.items[0].id)
        XCTAssertEqual(vm.pickedCount, 1)
        XCTAssertEqual(vm.selectedItemId, catalog.items[1].id)

        // Marking Reject advances selection to item 3
        vm.setFlag(.rejected, for: catalog.items[1].id)
        XCTAssertEqual(vm.rejectedCount, 1)
        XCTAssertEqual(vm.selectedItemId, catalog.items[2].id)

        // Filter to picked only
        vm.activeFilter = .picked
        XCTAssertEqual(vm.visibleItems.map(\.id), [catalog.items[0].id])

        // Pick sharpest cover per group picks covers across both groups
        vm.activeFilter = .all
        vm.pickAllRecommendedCovers(lang: .zhCN)
        XCTAssertGreaterThanOrEqual(vm.pickedCount, 2)

        // Manual group split & merge
        XCTAssertEqual(vm.allGroups.count, 2)
        let secondItemInFirstGroup = vm.allGroups[0].itemIds[1]
        XCTAssertTrue(vm.canSplitGroup(atItemId: secondItemInFirstGroup))
        vm.splitGroup(atItemId: secondItemInFirstGroup, lang: .zhCN)
        XCTAssertEqual(vm.allGroups.count, 3)

        let secondGroupId = vm.allGroups[1].id
        XCTAssertTrue(vm.canMergeWithPrevious(secondGroupId))
        vm.mergeGroupWithPrevious(secondGroupId, lang: .zhCN)
        XCTAssertEqual(vm.allGroups.count, 2)

        // Min-star & group-kind filtering
        vm.setRating(4, for: catalog.items[0].id)
        vm.minStarFilter = 4
        XCTAssertEqual(vm.visibleItems.map(\.id), [catalog.items[0].id])
        vm.minStarFilter = 0
        vm.groupKindFilter = .single
        XCTAssertEqual(vm.visibleGroups.count, 1)

        vm.resetAllFilters()
        vm.clearAllMarks()
        vm.activeFilter = .unflagged
        vm.selectItem(catalog.items[0])
        vm.setFlag(.picked, for: catalog.items[0].id)
        XCTAssertEqual(vm.selectedItemId, catalog.items[1].id)
        XCTAssertEqual(sessions.loadSession(for: tmp.path)?.lastSelectedPrimaryPath, catalog.items[1].primaryPath)
        vm.setRating(4, for: catalog.items[1].id)
        vm.setColorLabel(.blue, for: catalog.items[1].id)
        XCTAssertEqual(vm.flag(for: catalog.items[1].id), .unflagged)
        XCTAssertEqual(vm.selectedItemId, catalog.items[1].id)
        vm.setFlag(.rejected, for: catalog.items[1].id)
        XCTAssertEqual(vm.selectedItemId, catalog.items[2].id)
        vm.setFlag(.rejected, for: catalog.items[2].id)
        XCTAssertNil(vm.selectedItem)
        XCTAssertTrue(vm.reachedEndPromptVisible)
    }

    @MainActor
    func testGroupedSelectionRespectsVisibleOrderAndAppliesMarksOnce() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        for index in 1...5 {
            try makeSyntheticJPEG(at: tmp.appendingPathComponent("IMG_00\(index).JPG"), seed: index < 4 ? 0 : 1)
        }
        let sessions = CullSessionStore(storageURL: tmp.appendingPathComponent("session.json"))
        let vm = BatchImportViewModel(sessionStore: sessions)
        vm.sourceURL = tmp
        vm.catalog = try RustSession.ingestScan(sourceDir: tmp, options: ScanOptions())
        vm.viewMode = .grid
        XCTAssertEqual(vm.visibleGroups.count, 2)
        let ids = vm.gridOrder
        XCTAssertEqual(ids.count, 5)
        vm.selectGridItem(ids[1], extending: false, toggling: false)
        vm.selectGridItem(ids[3], extending: true, toggling: false)
        XCTAssertEqual(vm.gridSelection.ids, Set(ids[1...3]))
        vm.moveInGrid(by: -1, extending: true)
        XCTAssertEqual(vm.gridSelection.ids, Set(ids[1...2]))
        vm.selectGridItem(ids[4], extending: false, toggling: true)
        vm.applyReviewFlag(.picked)
        XCTAssertEqual(Set(vm.pickedItems.map(\.id)), [ids[1], ids[2], ids[4]])
        XCTAssertEqual(vm.selectedItemId, ids[4])
        vm.applyReviewRating(4, at: try XCTUnwrap(vm.itemIndex[ids[1]]))
        XCTAssertEqual(vm.ratedCount, 3)
        vm.applyReviewRating(1, at: try XCTUnwrap(vm.itemIndex[ids[0]]))
        XCTAssertEqual(vm.rating(for: ids[0]), 1)
        XCTAssertEqual(vm.rating(for: ids[4]), 4)
        vm.applyReviewLabel(.green)
        XCTAssertEqual(vm.colorLabel(for: ids[1]), .green)
        vm.applyReviewLabel(.green)
        XCTAssertEqual(vm.colorLabel(for: ids[1]), .none)
        vm.invertGridSelection()
        XCTAssertEqual(vm.gridSelection.ids, [ids[0], ids[3]])
        vm.deselectAllGridItems()
        vm.applyReviewFlag(.rejected)
        XCTAssertEqual(vm.rejectedCount, 0)

        vm.activeFilter = .picked
        vm.toggleGroupCollapsed(try XCTUnwrap(vm.allGroups.last).id)
        vm.selectAllGridItems()
        XCTAssertEqual(vm.gridSelection.ids, [ids[1], ids[2]])
        vm.applyReviewFlag(.rejected)
        XCTAssertEqual(vm.gridSelection.ids, [])
        XCTAssertEqual(Set(vm.rejectedItems.map(\.id)), [ids[1], ids[2]])
        XCTAssertEqual(vm.pickedItems.map(\.id), [ids[4]])
        XCTAssertEqual(sessions.loadSession(for: tmp.path)?.decisionsByPrimaryPath.count, 4)

        vm.activeFilter = .all
        vm.expandAllGroups()
        vm.selectAllGridItems()
        vm.showSettlementSheet = true
        vm.applyReviewFlag(.unflagged)
        XCTAssertEqual(vm.rejectedCount, 2)
        vm.showSettlementSheet = false
        vm.viewMode = .loupe
        XCTAssertEqual(vm.gridSelection.ids.count, 1)
        vm.applyReviewRating(5)
        XCTAssertEqual(ids.filter { vm.rating(for: $0) == 5 }.count, 1)
        vm.returnToGroups()
        XCTAssertEqual(vm.gridSelection.ids.count, 1)
        XCTAssertTrue(vm.showSourceSidebar)
    }

    @MainActor
    func testTwoPhotoComparisonPinsEitherSideAndStaysWithinTheGroup() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        for index in 1...4 {
            try makeSyntheticJPEG(at: tmp.appendingPathComponent("IMG_00\(index).JPG"), seed: index == 4 ? 1 : 0)
        }
        let catalog = try RustSession.ingestScan(sourceDir: tmp, options: ScanOptions())
        let vm = BatchImportViewModel()
        vm.catalog = catalog
        let ids = try XCTUnwrap(catalog.groups.first).itemIds
        XCTAssertEqual(ids.count, 3)
        let items = ids.compactMap { vm.itemIndex[$0] }
        XCTAssertEqual(vm.viewMode, .loupe)
        vm.selectItem(items[0])
        XCTAssertEqual(vm.compareItems.map(\.id), [ids[0], ids[1]])

        vm.toggleCompareReference(ids[1])
        XCTAssertEqual(vm.compareItems.map(\.id), [ids[1], ids[0]])
        vm.selectItem(try XCTUnwrap(vm.comparisonNeighbor(1)))
        XCTAssertEqual(vm.compareItems.map(\.id), [ids[1], ids[2]])
        XCTAssertNil(vm.comparisonNeighbor(1))

        vm.setFlag(.picked, for: ids[1], advanceIfEnabled: false)
        vm.activeFilter = .unflagged
        XCTAssertEqual(vm.compareItems.map(\.id), [ids[1], ids[2]])
        vm.toggleCompareReference(ids[2])
        XCTAssertEqual(vm.compareItems.first?.id, ids[2])
        XCTAssertEqual(vm.comparisonCandidate?.id, ids[0])
        vm.toggleCompareReference(ids[2])
        XCTAssertNil(vm.activeCompareReference)

        vm.selectItem(try XCTUnwrap(catalog.items.first { !ids.contains($0.id) }))
        XCTAssertEqual(vm.compareItems.map(\.id), [vm.selectedItemId])
        XCTAssertNil(vm.comparisonNeighbor(1))
    }

    @MainActor
    func testOpenPhotoStartsFolderReviewAtPairedCompanion() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("lumasway-photo-review-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = directory.resolvingSymlinksInPath()
        let first = source.appendingPathComponent("01.JPG")
        let companion = source.appendingPathComponent("02.JPG")
        let raw = source.appendingPathComponent("02.ARW")
        try makeSyntheticJPEG(at: first, seed: 0)
        try makeSyntheticJPEG(at: companion, seed: 1)
        try Data("ARW-STUB".utf8).write(to: raw)
        let originalCompanion = try Data(contentsOf: companion)

        let sessions = CullSessionStore(storageURL: source.appendingPathComponent("sessions.json"))
        let vm = BatchImportViewModel(sessionStore: sessions)
        vm.sourceURL = source
        vm.catalog = try RustSession.ingestScan(sourceDir: source, options: ScanOptions(metadataOnly: true))
        let firstItem = try XCTUnwrap(vm.allItems.first { $0.primaryPath == first.path })
        vm.selectItem(firstItem)
        vm.setFlag(.picked, for: firstItem.id, advanceIfEnabled: false)
        vm.activeFilter = .picked
        vm.viewMode = .grid

        vm.openReviewSource(at: companion)
        let deadline = ContinuousClock.now + .seconds(5)
        while vm.isScanning && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertFalse(vm.isScanning)
        XCTAssertNil(vm.scanError)
        XCTAssertEqual(vm.viewMode, .loupe)
        XCTAssertEqual(vm.activeFilter, .all)
        #if LUMASWAY_MAC_APP_STORE
        // A file grant does not authorize discovery of unselected siblings.
        XCTAssertEqual(vm.allItems.map(\.primaryURL), [companion])
        XCTAssertNil(vm.selectedItem?.companionURL)
        XCTAssertEqual(try Data(contentsOf: companion), originalCompanion)
        vm.rescanIfLoaded()
        while vm.isScanning && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(vm.allItems.map(\.primaryURL), [companion])
        #else
        XCTAssertEqual(vm.selectedItem?.primaryURL, raw)
        XCTAssertEqual(vm.selectedItem?.companionURL, companion)
        XCTAssertEqual(vm.pickedCount, 1)
        XCTAssertEqual(try Data(contentsOf: companion), originalCompanion)
        vm.selectPreviousPhoto()
        XCTAssertEqual(vm.selectedItem?.primaryURL, first)
        #endif
    }

    @MainActor
    func testPortraitReviewAndCliParity() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let fixturePath = environment["LUMASWAY_CULL_PORTRAITS"],
              let cli = environment["LUMASWAY_CULL_CLI"] else {
            throw XCTSkip("Set LUMASWAY_CULL_PORTRAITS and LUMASWAY_CULL_CLI for the portrait parity check")
        }
        let source = URL(fileURLWithPath: fixturePath, isDirectory: true)
        let options = ScanOptions(grouping: GroupingPreset.broad.defaultOptions())
        var catalog = try RustSession.ingestScan(sourceDir: source, options: options)
        XCTAssertEqual(catalog.groups.count, 1)
        XCTAssertEqual(catalog.items.count, 5)

        for index in catalog.items.indices {
            let item = catalog.items[index]
            catalog.items[index].triage = await MacVisionCullingAnalyzer.refineSingle(item: item)
            let point = try XCTUnwrap(catalog.items[index].triage.eyePointNorm)
            XCTAssertTrue((0.3...0.55).contains(point[0]))
            XCTAssertTrue((0.12...0.3).contains(point[1]))
            XCTAssertEqual(catalog.items[index].focusInspectPoint.x, Double(point[0]), accuracy: 0.0001)
        }
        let eyes = catalog.items.compactMap { $0.triage.eyePointNorm?.first }
        XCTAssertGreaterThan((eyes.max() ?? 0) - (eyes.min() ?? 0), 0.06)
        XCTAssertGreaterThan(catalog.items[0].triage.focusRoiSharpness, catalog.items[2].triage.focusRoiSharpness)
        let sharpEye = try XCTUnwrap(catalog.items[0].triage.eyeDetail)
        let blurredEye = try XCTUnwrap(catalog.items[2].triage.eyeDetail)
        XCTAssertGreaterThan(sharpEye.sharpness, blurredEye.sharpness)
        XCTAssertEqual(try XCTUnwrap(sharpEye.openness).count, 2)

        let reviewed = try RustSession.ingestRegroup(catalog: catalog, grouping: catalog.grouping, preserveGroups: true)
        XCTAssertEqual(reviewed.groups.map(\.itemIds), catalog.groups.map(\.itemIds))
        XCTAssertNotEqual(reviewed.groups.first?.recommendedCoverId, catalog.items[2].id)

        var withoutAnchors = catalog
        for index in withoutAnchors.items.indices {
            withoutAnchors.items[index].triage.eyePointNorm = nil
        }
        let reviewedWithoutAnchors = try RustSession.ingestRegroup(
            catalog: withoutAnchors, grouping: catalog.grouping, preserveGroups: true
        )
        var scoresAndFindings = reviewed
        for index in scoresAndFindings.items.indices {
            scoresAndFindings.items[index].triage.eyePointNorm = nil
        }
        XCTAssertEqual(scoresAndFindings, reviewedWithoutAnchors)

        let vm = BatchImportViewModel()
        vm.catalog = reviewed
        vm.selectItem(reviewed.items[0])
        vm.toggleCompareReference(reviewed.items[0].id)
        vm.selectItem(reviewed.items[4])
        XCTAssertEqual(vm.compareItems.first?.id, reviewed.items[0].id)
        XCTAssertTrue(vm.compareItems.contains { $0.id == reviewed.items[4].id })
        XCTAssertEqual(vm.compareItems.count, 2)

        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let input = temp.appendingPathComponent("catalog.json")
        let output = temp.appendingPathComponent("reviewed.json")
        try JSONEncoder().encode(catalog).write(to: input)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: cli)
        process.arguments = ["ingest", "regroup", "--catalog", input.path, "--preserve-groups", "--out", output.path, "--json"]
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let cliReviewed = try JSONDecoder().decode(IngestCatalog.self, from: Data(contentsOf: output))
        XCTAssertEqual(reviewed, cliReviewed)
    }

    func testEyeOpennessMeasuresRotatedLargeLandmarksAndRejectsTinyEyes() throws {
        let points = [
            CGPoint(x: -20, y: 0), CGPoint(x: -8, y: 5), CGPoint(x: 8, y: 5),
            CGPoint(x: 20, y: 0), CGPoint(x: 8, y: -5), CGPoint(x: -8, y: -5)
        ]
        let rolled = points.map { CGPoint(x: $0.x - $0.y, y: $0.x + $0.y) }
        XCTAssertEqual(try XCTUnwrap(MacVisionCullingAnalyzer.eyeOpenness(points: rolled)), 0.25, accuracy: 0.001)
        let closed = points.map { CGPoint(x: $0.x, y: $0.y * 0.25) }
        XCTAssertEqual(try XCTUnwrap(MacVisionCullingAnalyzer.eyeOpenness(points: closed)), 0.0625, accuracy: 0.001)
        XCTAssertNil(MacVisionCullingAnalyzer.eyeOpenness(
            points: points.map { CGPoint(x: $0.x / 4, y: $0.y / 4) }
        ))
    }

    @MainActor
    func testQualityTriageBurstPresetVisionRefinementAndUndoableBulkReject() async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lumasway-triage-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        // 1. Crisp photo
        try makeSyntheticJPEG(at: tmp.appendingPathComponent("DSC0001.JPG"), seed: 0)

        // 2. Flat featureless photo (triggers unclear-subject triage)
        let flatRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 200,
            pixelsHigh: 150,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 200 * 4,
            bitsPerPixel: 32
        )!
        let buf = flatRep.bitmapData!
        for i in stride(from: 0, to: 200 * 150 * 4, by: 4) {
            buf[i] = 128; buf[i + 1] = 129; buf[i + 2] = 130; buf[i + 3] = 255
        }
        try flatRep.representation(using: .jpeg, properties: [.compressionFactor: 0.90])!
            .write(to: tmp.appendingPathComponent("DSC0002.JPG"))

        let scanOpts = ScanOptions(grouping: GroupingPreset.burstSessions.defaultOptions())
        var catalog = try RustSession.ingestScan(sourceDir: tmp, options: scanOpts)
        XCTAssertEqual(catalog.grouping.preset, .burstSessions)
        XCTAssertTrue(catalog.grouping.respectCameraBurstSequences)
        XCTAssertEqual(catalog.items.count, 2)

        // Flat shot must be flagged as unclear-subject
        let flatItem = catalog.items.first { $0.stem == "DSC0002" }!
        XCTAssertTrue(flatItem.triage.hasIssue(.unclearSubject))
        XCTAssertGreaterThanOrEqual(catalog.summary.unclearSubjectItems, 1)

        // Run local Apple Vision refinement on the flat item
        let refined = await MacVisionCullingAnalyzer.refineSingle(item: flatItem)
        XCTAssertEqual(refined.analysisSource, "rust-core+apple-vision")

        // Verify TriageFilter & undoable one-click reject in ViewModel
        let sharpIndex = try XCTUnwrap(catalog.items.firstIndex { $0.stem == "DSC0001" })
        let sharpId = catalog.items[sharpIndex].id
        catalog.items[sharpIndex].triage.issues = [
            QualityIssue(
                kind: .possibleClosedEyes, severity: .warning, confidence: 0.7,
                reasonZh: "疑似闭眼", reasonEn: "Possible closed eyes", source: "rust-core-group"
            ),
            QualityIssue(
                kind: .exposureIssue, severity: .warning, confidence: 0.7,
                reasonZh: "局部曝光待复核", reasonEn: "Review local exposure", source: "rust-core-focus-exposure"
            )
        ]
        catalog.items[sharpIndex].triage.maxSeverity = .warning
        catalog.items[sharpIndex].triage.faceCount = 1
        catalog.items[sharpIndex].triage.eyePointNorm = [0.4, 0.5]
        let vm = BatchImportViewModel()
        vm.catalog = catalog
        vm.smartFilter = .people
        XCTAssertEqual(vm.visibleItems.map(\.id), [sharpId])
        vm.smartFilter = .detectedEyes
        XCTAssertEqual(vm.visibleItems.map(\.id), [sharpId])
        vm.smartFilter = .all
        vm.triageFilter = .unclearSubject
        XCTAssertEqual(vm.visibleItems.map(\.stem), ["DSC0002"])
        vm.triageFilter = .possibleClosedEyes
        XCTAssertEqual(vm.visibleItems.map(\.id), [sharpId])
        vm.triageFilter = .exposureIssue
        XCTAssertEqual(vm.visibleItems.map(\.id), [sharpId])
        vm.triageFilter = .all

        vm.rejectFlaggedIssues(criticalOnly: false, lang: .zhCN)
        XCTAssertEqual(vm.flag(for: flatItem.id), .rejected)
        XCTAssertEqual(vm.flag(for: sharpId), .unflagged)
        XCTAssertTrue(vm.canUndoBulkReject)

        vm.undoLastBulkReject(lang: .zhCN)
        XCTAssertEqual(vm.flag(for: flatItem.id), .unflagged)
        XCTAssertFalse(vm.canUndoBulkReject)

        // Verify Phase 1 fast metadata-only scan + Phase 2 FFI chunk analysis + color labels & smart filters
        let fastCatalog = try RustSession.ingestScan(
            sourceDir: tmp,
            options: ScanOptions(metadataOnly: true, grouping: GroupingPreset.burstSessions.defaultOptions())
        )
        XCTAssertEqual(fastCatalog.summary.visualFingerprintedItems, 0)
        XCTAssertEqual(fastCatalog.items.count, 2)

        let analyzedChunk = try RustSession.ingestAnalyzeItems(items: fastCatalog.items)
        XCTAssertEqual(analyzedChunk.count, 2)
        XCTAssertTrue(analyzedChunk.allSatisfy(\.fingerprint.hasVisualFeatures))

        vm.setColorLabel(.red, for: flatItem.id)
        XCTAssertEqual(vm.colorLabel(for: flatItem.id), .red)
        vm.colorLabelFilter = .red
        XCTAssertEqual(vm.visibleItems.map(\.stem), ["DSC0002"])
        vm.resetAllFilters()
        XCTAssertEqual(vm.visibleItems.count, 2)
    }

    @MainActor
    func testThreeStateReviewSettlementImportsFavoritePathsDeletesConfirmedAndLeavesPendingUntouched() async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lumasway-settle-\(UUID().uuidString)", isDirectory: true)
        let shootDir = tmp.appendingPathComponent("Shoot", isDirectory: true)
        try FileManager.default.createDirectory(at: shootDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let favURL = shootDir.appendingPathComponent("DSC0101.JPG")
        let delURL = shootDir.appendingPathComponent("DSC0102.JPG")
        let delRawURL = shootDir.appendingPathComponent("DSC0102.ARW")
        let pendingURL = shootDir.appendingPathComponent("DSC0103.JPG")
        try makeSyntheticJPEG(at: favURL, seed: 0)
        try makeSyntheticJPEG(at: delURL, seed: 0)
        try Data("RAW-PAIR-DELETE".utf8).write(to: delRawURL)
        try makeSyntheticJPEG(at: pendingURL, seed: 1)

        let libFile = tmp.appendingPathComponent("favs.json")
        let sessionFile = tmp.appendingPathComponent("sessions.json")
        let library = FavoritePhotoLibrary(storageURL: libFile)
        let store = CullSessionStore(storageURL: sessionFile)

        let catalog = try RustSession.ingestScan(sourceDir: shootDir, options: ScanOptions(metadataOnly: true))
        let vm = BatchImportViewModel(favoriteLibrary: library, sessionStore: store)
        vm.sourceURL = shootDir
        vm.catalog = catalog
        vm.autoAdvanceOnMark = false

        let favItem = catalog.items.first { $0.stem == "DSC0101" }!
        let delItem = catalog.items.first { $0.stem == "DSC0102" }!
        let pendingItem = catalog.items.first { $0.stem == "DSC0103" }!

        // 1. Mark Favorite, Mark Delete, Leave Pending untouched
        vm.setFlag(.picked, for: favItem.id, advanceIfEnabled: false)
        vm.setFlag(.rejected, for: delItem.id, advanceIfEnabled: false)
        XCTAssertEqual(vm.pickedCount, 1)
        XCTAssertEqual(vm.rejectedCount, 1)
        XCTAssertEqual(vm.unflaggedCount, 1)

        // Verify pause/resume session saved
        let saved = store.loadSession(for: shootDir.path)
        XCTAssertEqual(saved?.decisionsByPrimaryPath.count, 2)

        // 2. Settle: Favorites -> path-only reference; Deletes -> permanently delete; Pending -> untouched
        vm.favoriteImportMode = .referencePathsOnly
        vm.rejectedDeletionAction = .permanentlyDelete
        await vm.settleReview(lang: .zhCN)

        let report = try XCTUnwrap(vm.lastSettlementReport)
        XCTAssertEqual(report.favoritesAdded, 1)
        XCTAssertEqual(report.copiedFiles, 0)
        XCTAssertEqual(report.permanentlyDeletedItems, 1)
        XCTAssertEqual(report.pendingUntouchedCount, 1)
        XCTAssertTrue(report.errors.isEmpty)

        // Verify disk & library state:
        // - Favorite recorded by path & still exists on disk
        XCTAssertTrue(library.contains(primaryPath: favItem.primaryPath))
        XCTAssertTrue(FileManager.default.fileExists(atPath: favURL.path))
        // - Delete-marked RAW+JPG pair permanently deleted from disk & removed from catalog
        XCTAssertFalse(FileManager.default.fileExists(atPath: delURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: delRawURL.path))
        XCTAssertFalse(vm.allItems.contains { $0.id == delItem.id })
        // - Pending item untouched on disk and still unflagged in catalog
        XCTAssertTrue(FileManager.default.fileExists(atPath: pendingURL.path))
        XCTAssertTrue(vm.allItems.contains { $0.id == pendingItem.id })
        XCTAssertEqual(vm.flag(for: pendingItem.id), .unflagged)
    }
}
