import AppKit
import Foundation

/// One decode per source, size and tier. SwiftUI task lifetimes supply demand:
/// cells leaving a lazy grid withdraw their own request, never another cell's.
public final class IngestThumbnailCache: @unchecked Sendable {
    public static let shared = IngestThumbnailCache()

    public enum Priority: Int, Sendable { case prefetch, visible, loupe }

    private struct Request: Hashable {
        let url: URL
        let edge: Int
        let full: Bool
        let version: String

        var cacheKey: NSString { "\(version)#\(edge)#\(full ? 1 : 0)#\(url.path)" as NSString }
    }

    private struct Work: Hashable {
        let request: Request
        let generation: UUID
    }

    private struct Waiter {
        let priority: Priority
        let result: CheckedContinuation<NSImage?, Never>
    }

    private enum Registration {
        case waiting
        case immediate(NSImage?)
    }

    private let cache = NSCache<NSString, NSImage>()
    private let workers = DispatchQueue(label: "com.lumasway.ingest.thumbs", qos: .userInitiated, attributes: .concurrent)
    private let decode: @Sendable (URL, Int, Bool) -> NSImage?
    private let limit: Int
    // All mutable scheduler state, including cache invalidation versus publication,
    // is serialized. ImageIO work runs outside this lock.
    private let lock = NSLock()
    private var generation = UUID()
    private var waiters: [Work: [UUID: Waiter]] = [:]
    private var pending: [Work] = []
    private var running = Set<Work>()

    init(limit: Int = 2, decode: @escaping @Sendable (URL, Int, Bool) -> NSImage? = {
        MacAppleImageDecoder.loadFastThumbnail(url: $0, maxEdge: $1, forceFullDecode: $2)
    }) {
        self.limit = max(1, limit)
        self.decode = decode
        cache.countLimit = 450
        cache.totalCostLimit = 480 * 1024 * 1024
    }

    public func cachedImage(for url: URL, maxEdge: Int, forceFullDecode: Bool = false,
                            sourceVersion: String = "") -> NSImage? {
        cache.object(forKey: Request(url: url, edge: maxEdge, full: forceFullDecode, version: sourceVersion).cacheKey)
    }

    public func loadImage(url: URL, maxEdge: Int, forceFullDecode: Bool = false,
                          sourceVersion: String = "", priority: Priority = .visible) async -> NSImage? {
        guard !Task.isCancelled, maxEdge > 0 else { return nil }
        let request = Request(url: url, edge: maxEdge, full: forceFullDecode, version: sourceVersion)
        let work = lock.withLock { Work(request: request, generation: generation) }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { result in
                let registration: Registration = lock.withLock {
                    guard !Task.isCancelled, generation == work.generation else { return .immediate(nil) }
                    if let hit = cache.object(forKey: request.cacheKey) { return .immediate(hit) }
                    if waiters[work] == nil && !running.contains(work) { pending.append(work) }
                    waiters[work, default: [:]][id] = Waiter(priority: priority, result: result)
                    scheduleLocked()
                    return .waiting
                }
                if case .immediate(let image) = registration { result.resume(returning: image) }
            }
        } onCancel: {
            self.cancel(work, id: id)
        }
    }

    private func cancel(_ work: Work, id: UUID) {
        let canceled: Waiter? = lock.withLock {
            guard let waiter = waiters[work]?.removeValue(forKey: id) else { return nil }
            if waiters[work]?.isEmpty == true {
                waiters.removeValue(forKey: work)
                pending.removeAll { $0 == work }
            }
            return waiter
        }
        canceled?.result.resume(returning: nil)
    }

    private func scheduleLocked() {
        while running.count < limit, !pending.isEmpty {
            // An on-screen request joining an existing prefetch promotes it in place.
            var best = 0
            var priority = Priority.prefetch.rawValue
            for (index, work) in pending.enumerated() {
                guard let highest = waiters[work]?.values.map({ $0.priority.rawValue }).max(),
                      highest > priority else { continue }
                best = index
                priority = highest
                if highest == Priority.loupe.rawValue { break }
            }
            // Keep one decoder available for the next selection when prefetching.
            if priority == Priority.prefetch.rawValue && !running.isEmpty { return }
            let work = pending.remove(at: best)
            running.insert(work)
            workers.async { [self] in
                let request = work.request
                let image = autoreleasepool { decode(request.url, request.edge, request.full) }
                let subscribers = lock.withLock {
                    running.remove(work)
                    let subscribers = waiters.removeValue(forKey: work) ?? [:]
                    if !subscribers.isEmpty, let image {
                        let cost = Int(image.size.width * image.size.height * 4)
                        cache.setObject(image, forKey: request.cacheKey, cost: max(1, cost))
                    }
                    scheduleLocked()
                    return subscribers
                }
                for waiter in subscribers.values { waiter.result.resume(returning: image) }
            }
        }
    }

    public func clear() {
        let canceled = lock.withLock {
            generation = UUID()
            cache.removeAllObjects()
            pending.removeAll()
            // ImageIO cannot be preempted. Its slots remain occupied until it returns.
            let canceled = waiters
            waiters.removeAll()
            return canceled
        }
        for subscribers in canceled.values {
            for waiter in subscribers.values { waiter.result.resume(returning: nil) }
        }
    }

    var subscriberCount: Int { lock.withLock { waiters.values.reduce(0) { $0 + $1.count } } }
}
