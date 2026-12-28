import AppKit
import Testing
@testable import LumaSwayCore

struct ThumbnailCacheTests {
    private final class Probe: @unchecked Sendable {
        let gate = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var requests: [String] = []
        var started: [String] { lock.withLock { requests } }

        func decode(_ url: URL, _ edge: Int, _ full: Bool) -> NSImage? {
            let name = url.lastPathComponent
            lock.withLock { requests.append(name) }
            if name == "hold" { _ = gate.wait(timeout: .now() + 8) }
            return NSImage(size: NSSize(width: edge, height: edge))
        }
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(4)
        while !condition() && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(2)) }
        try #require(condition())
    }

    @Test func cameraTilesRequireMatchingFramingAndSufficientResolution() {
        func fits(_ w: Int, _ h: Int, _ orientation: Int = 1, original: Int = 1, edge: Int = 560) -> Bool {
            MacAppleImageDecoder.gridPreviewFits(width: w, height: h, orientation: orientation,
                                                 originalWidth: 6064, originalHeight: 4040,
                                                 originalOrientation: original, maxEdge: edge)
        }
        #expect(fits(6048, 4032))
        #expect(fits(960, 640, 6, original: 6, edge: 1120))
        #expect(!fits(160, 120))
        #expect(!fits(540, 360))
        #expect(!fits(640, 480))
        #expect(!fits(6000, 4000, 6))
        #expect(!fits(6000, 4000, 0, original: 0))
        #expect(!fits(6000, 0))
        #expect(!fits(120_000, 80_000))
    }

    @Test func cameraTilesRejectRenamedJpegsAndBrokenHeaders() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".cr3")
        defer { try? FileManager.default.removeItem(at: file) }
        var repo = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { repo.deleteLastPathComponent() }
        let sample = repo.appendingPathComponent("docs/planning/ios-prototype/rainy-street.jpg")
        try FileManager.default.copyItem(at: sample, to: file)
        #expect(MacAppleImageDecoder.embeddedGridThumbnail(url: file, maxEdge: 560) == nil)
        try Data("IIRO".utf8).write(to: file)
        #expect(MacAppleImageDecoder.embeddedGridThumbnail(url: file, maxEdge: 560) == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LUMASWAY_RAW_CORPUS"] != nil))
    func realCameraTilesKeepTheFullImageTierSeparate() throws {
        let root = try #require(ProcessInfo.processInfo.environment["LUMASWAY_RAW_CORPUS"])
        for name in ["cr3-canon-r6m2-craw.cr3", "nef-nikon-zf-he.nef", "nef-nikon-zf-lossless.nef",
                     "orf-olympus-em10iii.orf", "raf-fuji-xt5-6122.raf"] {
            let url = URL(fileURLWithPath: root).appendingPathComponent(name)
            let image = try #require(MacAppleImageDecoder.embeddedGridThumbnail(url: url, maxEdge: 560), "\(name)")
            #expect(max(image.size.width, image.size.height) == 560)
            if url.pathExtension == "cr3" {
                let review = try #require(MacAppleImageDecoder.embeddedGridThumbnail(url: url, maxEdge: 3072))
                #expect(max(review.size.width, review.size.height) == 3072)
            } else {
                #expect(MacAppleImageDecoder.embeddedGridThumbnail(url: url, maxEdge: 1600) == nil)
            }
        }
    }

    @Test func cancellationWithdrawsOneSubscriberAndPreservesSharedWork() async throws {
        let probe = Probe()
        let cache = IngestThumbnailCache(decode: probe.decode)
        defer { probe.gate.signal() }
        let url = URL(fileURLWithPath: "/hold")
        let first = Task { await cache.loadImage(url: url, maxEdge: 160) }
        let second = Task { await cache.loadImage(url: url, maxEdge: 160) }
        try await waitFor { cache.subscriberCount == 2 && probe.started.count == 1 }
        first.cancel()
        #expect(await first.value == nil)
        probe.gate.signal()
        let image = try #require(await second.value)
        #expect(probe.started == ["hold"])
        #expect(cache.cachedImage(for: url, maxEdge: 160) === image)
        #expect(cache.cachedImage(for: url, maxEdge: 160, forceFullDecode: true) == nil)
        #expect(cache.cachedImage(for: url, maxEdge: 160, sourceVersion: "card-2") == nil)
    }

    @Test func visibleDemandPromotesPreloadsAndDropsOffscreenCells() async throws {
        let probe = Probe()
        let cache = IngestThumbnailCache(limit: 1, decode: probe.decode)
        defer { probe.gate.signal() }
        func request(_ name: String, _ priority: IngestThumbnailCache.Priority) -> Task<NSImage?, Never> {
            Task { await cache.loadImage(url: URL(fileURLWithPath: "/" + name), maxEdge: 128, priority: priority) }
        }
        let hold = request("hold", .visible)
        try await waitFor { probe.started.count == 1 }
        let stale = request("stale", .visible)
        let grid = request("grid", .visible)
        let preload = request("preload", .prefetch)
        let promotion = request("current", .prefetch)
        try await waitFor { cache.subscriberCount == 5 }
        let loupe = request("current", .loupe)
        try await waitFor { cache.subscriberCount == 6 }
        stale.cancel()
        #expect(await stale.value == nil)
        #expect(probe.started == ["hold"])
        probe.gate.signal()
        for task in [hold, loupe, promotion, grid, preload] { #expect(await task.value != nil) }
        #expect(probe.started == ["hold", "current", "grid", "preload"])
    }

    @Test func clearingDuringDecodePreventsStaleCacheWritesAndRetainsWorkerLimit() async throws {
        let probe = Probe()
        let cache = IngestThumbnailCache(limit: 1, decode: probe.decode)
        defer { probe.gate.signal() }
        let url = URL(fileURLWithPath: "/hold")
        let old = Task { await cache.loadImage(url: url, maxEdge: 160) }
        try await waitFor { probe.started.count == 1 }
        cache.clear()
        #expect(await old.value == nil)
        let next = Task { await cache.loadImage(url: URL(fileURLWithPath: "/next"), maxEdge: 160) }
        try await waitFor { cache.subscriberCount == 1 }
        #expect(probe.started == ["hold"])
        probe.gate.signal()
        #expect(await next.value != nil)
        #expect(cache.cachedImage(for: url, maxEdge: 160) == nil)
    }
}
