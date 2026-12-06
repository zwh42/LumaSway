import Darwin
import Foundation
import ImageIO
import XCTest
@testable import LumaSway

@MainActor final class EditorPerformanceTests: XCTestCase {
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
        let original = opened.inspection.project
        XCTAssertEqual(original.originalSha256, "409eb724212abde94e18fbd3170abf3264951fab13384c36cbf6fb4f22ea4201")
        XCTAssertEqual(original.width, 6000)
        XCTAssertEqual(original.height, 4000)
        XCTAssertEqual(original.classification, "linearRaw")

        let model = EditorModel(opened, schema: try RustSession.loadSchema(), library: library)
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
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 6000)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 4000)
        XCTAssertEqual(properties[kCGImagePropertyDepth] as? Int, 16)
        XCTAssertEqual(properties[kCGImagePropertyProfileName] as? String, "Display P3")
        XCTAssertEqual(try opened.session.inspect().project.originalSha256, original.originalSha256)

        let samples = previewTimes.dropFirst(2).sorted()
        var usage = rusage()
        XCTAssertEqual(getrusage(RUSAGE_SELF, &usage), 0)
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
