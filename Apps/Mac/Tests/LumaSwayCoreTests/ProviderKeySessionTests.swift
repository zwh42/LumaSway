import Security
import Synchronization
import Testing
@testable import LumaSwayCore

@Test func concurrentRequestsShareOneSuccessfulKeychainReadPerConnection() async throws {
    let reads = Mutex(0)
    let keys = ProviderKeySession(read: { provider, endpoint in
        reads.withLock { $0 += 1 }
        return "\(provider)@\(endpoint)"
    })
    let endpoint = "https://one.example/v1"
    try await withThrowingTaskGroup(of: String?.self) { group in
        for _ in 0..<12 {
            group.addTask { try await keys.key(for: "custom", endpoint: endpoint) }
        }
        for try await value in group { #expect(value == "custom@\(endpoint)") }
    }
    #expect(reads.withLock { $0 } == 1)
    _ = try await keys.key(for: "custom", endpoint: "https://two.example/v1")
    _ = try await keys.key(for: "another", endpoint: endpoint)
    #expect(reads.withLock { $0 } == 3)
    await keys.clear()
    _ = try await keys.key(for: "custom", endpoint: endpoint)
    #expect(reads.withLock { $0 } == 4)
}

@Test func keychainFailuresCanBeRetriedAndSuccessfulWritesReplaceCachedKeys() async throws {
    let attempts = Mutex(0)
    let keys = ProviderKeySession(read: { _, _ in
        let attempt = attempts.withLock { $0 += 1; return $0 }
        switch attempt {
        case 1: throw KeychainReadError(status: errSecUserCanceled)
        case 2: return "saved-fixture"
        default: return nil
        }
    }, write: { key, _, _ in key != "failed-fixture" }, delete: { _, _ in true })
    let endpoint = "https://example.test/v1"
    await #expect(throws: KeychainReadError.self) { try await keys.key(for: "custom", endpoint: endpoint) }
    #expect(try await keys.key(for: "custom", endpoint: endpoint) == "saved-fixture")
    #expect(await keys.save("updated-fixture", for: "custom", endpoint: endpoint))
    #expect(!(await keys.save("failed-fixture", for: "custom", endpoint: endpoint)))
    #expect(try await keys.key(for: "custom", endpoint: endpoint) == "updated-fixture")
    #expect(attempts.withLock { $0 } == 2)
    #expect(await keys.remove(for: "custom", endpoint: endpoint))
    #expect(try await keys.key(for: "custom", endpoint: endpoint) == nil)
    #expect(try await keys.key(for: "custom", endpoint: endpoint) == nil)
    #expect(attempts.withLock { $0 } == 4)
}
