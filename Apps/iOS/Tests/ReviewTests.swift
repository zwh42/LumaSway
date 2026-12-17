import Foundation
import XCTest
@testable import LumaSway

@MainActor final class ReviewTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var library: ProjectLibrary { ProjectLibrary(root: root.appending(path: "library")) }

    // Same files, timestamps and options as model_free_copies_and_cached_review_match_over_stdio.
    private func folder() throws -> ReviewSource {
        let folder = root.appending(path: "photos")
        try FileManager.default.createDirectory(at: folder.appending(path: "nested"), withIntermediateDirectories: true)
        let png = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "grading-source", withExtension: "png", subdirectory: "assets"))
        let jpeg = try XCTUnwrap(Bundle.main.url(forResource: "rainy-street", withExtension: "jpg"))
        for (index, name) in ["01.png", "02.jpg", "03.png", "nested/04.jpg"].enumerated() {
            let file = folder.appending(path: name)
            try FileManager.default.copyItem(at: name.hasSuffix(".png") ? png : jpeg, to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000 + Double(index))],
                                                 ofItemAtPath: file.path)
        }
        return ReviewSource(folder: folder)
    }

    func testFolderMatchesCLIAndMCPAndRemainsReadOnly() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try folder()
        let scan = try await source.scan([], in: library)
        let input = scan.catalog
        XCTAssertEqual(input.items.map(\.displayName), ["01.png", "02.jpg", "03.png"])
        let original = try input.items.map { try Data(contentsOf: $0.primaryURL) }
        var settings = ReviewSettings()
        settings.options.limit = 2
        let base = try await ReviewResult.measure(input, settings: settings)
        XCTAssertEqual(base.report.selectedIds, ["photo-00001", "photo-00002"])
        XCTAssertEqual(base.copies, ["photo-00001", "photo-00003"])
        settings.reference("photo-00001")
        settings.options.colorWeight = 25
        let ranked = try await ReviewResult.measure(input, settings: settings)
        XCTAssertEqual(ranked.report.referenceHits?.first?.itemId, "photo-00003")
        XCTAssertEqual(ranked.report.referenceHits?.first?.scorePct, 100)
        XCTAssertEqual(ranked.selected, base.selected)
        settings.reference(nil)
        XCTAssertNil(settings.options.colorWeight)
        settings.options.limit = 1
        settings.options.perGroup = 1
        settings.options.tags = ["portrait", "warm"]
        settings.mark("photo-00003", as: .rejected)
        let filtered = try await ReviewResult.measure(input, settings: settings)
        XCTAssertEqual(filtered.report.selectedIds, ["photo-00002"])
        settings.mark("photo-00001", as: .picked)
        settings.mark("photo-00003", as: .picked)
        XCTAssertTrue(settings.options.excluded.isEmpty)
        let conflict = try await ReviewResult.measure(input, settings: settings)
        XCTAssertEqual(conflict.report.conflicts, ["locked-over-limit"])
        XCTAssertEqual(conflict.selected, base.copies)
        settings.mark("photo-00001", as: .unflagged)
        XCTAssertEqual(settings.options.locked, ["photo-00003"])
        XCTAssertEqual(try input.items.map { try Data(contentsOf: $0.primaryURL) }, original)
        XCTAssertTrue(try library.list().isEmpty)
    }

    func testConfirmedImportOnlyRetriesFailuresAndRecentScanPreservesProjects() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try folder()
        let scan = try await source.scan([], in: library)
        let items = scan.catalog.items
        let missing = try XCTUnwrap(items.last?.primaryURL)
        let bytes = try Data(contentsOf: missing)
        try FileManager.default.removeItem(at: missing)
        let opener = ProjectOpener(library: library)
        var batch = ReviewImport(files: [items[0], items[2]])
        await batch.copy(using: opener) { _ in }
        XCTAssertEqual(batch.completed.count, 1)
        XCTAssertEqual(Array(batch.failures.keys), [items[2].id])
        let first = try XCTUnwrap(batch.completed[items[0].id])
        try bytes.write(to: missing)
        await batch.copy(using: opener) { _ in }
        XCTAssertTrue(batch.failures.isEmpty)
        XCTAssertEqual(batch.completed[items[0].id]?.id, first.id)
        let projects = try library.list()
        XCTAssertEqual(projects.count, 2)
        let manifests = projects.map { $0.directory.appending(path: "manifest.json") }
        let before = try manifests.map { try Data(contentsOf: $0) }
        let recent = try await ReviewSource().scan(projects, in: library)
        let result = try await ReviewResult.measure(recent.catalog, settings: ReviewSettings())
        XCTAssertEqual(result.copies, Set(projects.map(\.reviewID)))
        XCTAssertEqual(result.selected.count, 1)
        XCTAssertEqual(try manifests.map { try Data(contentsOf: $0) }, before)
        XCTAssertEqual(try Data(contentsOf: missing), bytes)
    }
}
