import Foundation
import Security
import Synchronization
import Testing
@testable import LumaSwayCore

@Test(.enabled(if: ProcessInfo.processInfo.environment["LUMASWAY_TEST_LOCAL_KEYCHAIN"] == "1"))
func manualKeyPersistsAcrossSessionsInLocalKeychain() async throws {
    let endpoint = "https://\(UUID().uuidString.lowercased()).invalid/v1"
    let provider = "custom"
    let first = ProviderKeySession()
    let key = UUID().uuidString
    defer { _ = KeychainVault.removeKey(forProvider: provider, endpoint: endpoint) }
    try #require(await first.save(key, for: provider, endpoint: endpoint))
    await first.clear()
    let reopened = ProviderKeySession()
    #expect(KeychainVault.hasKey(forProvider: provider, endpoint: endpoint))
    #expect(try await reopened.key(for: provider, endpoint: endpoint) == key)
    #expect(try await reopened.key(for: provider, endpoint: endpoint + "/other") == nil)
    let replacement = UUID().uuidString
    try #require(await reopened.save(replacement, for: provider, endpoint: endpoint))
    await reopened.clear()
    let last = ProviderKeySession()
    #expect(try await last.key(for: provider, endpoint: endpoint) == replacement)
    #expect(await last.remove(for: provider, endpoint: endpoint))
    #expect(!KeychainVault.hasKey(forProvider: provider, endpoint: endpoint))
    #expect(try await ProviderKeySession().key(for: provider, endpoint: endpoint) == nil)
}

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

@Test func savedDeviceLoginSurvivesRestartAndRenewsOnce() async throws {
    let endpoint = "https://router.huggingface.co/v1"
    let stored = Mutex<String?>(nil)
    let renewals = Mutex(0)
    let old = try HFLogin(client: "public-test", result: .init(status: "authorized", intervalSecs: nil,
        accessToken: "synthetic-old", refreshToken: "synthetic-refresh", expiresAt: 1))
    let first = ProviderKeySession(write: { raw, _, _ in stored.withLock { $0 = raw }; return true })
    #expect(await first.saveLogin(old, endpoint: endpoint))
    await first.clear()
    let offline = ProviderKeySession(read: { _, _ in stored.withLock { $0 } }, renew: { _, _ in throw HFLogin.Failure.retry })
    await #expect(throws: HFLogin.Failure.self) { try await offline.key(for: "huggingface", endpoint: endpoint) }
    let reopened = ProviderKeySession(read: { _, _ in stored.withLock { $0 } },
        write: { raw, _, _ in stored.withLock { $0 = raw }; return true },
        delete: { _, _ in stored.withLock { $0 = nil }; return true }, renew: { client, refresh in
            guard client == "public-test", refresh == "synthetic-refresh" else { throw HFLogin.Failure.invalid }
            renewals.withLock { $0 += 1 }
            return .init(status: "authorized", intervalSecs: nil, accessToken: "synthetic-new",
                         refreshToken: "synthetic-rotated", expiresAt: 4_000_000_000)
        })
    try await withThrowingTaskGroup(of: Bool.self) { group in
        for _ in 0..<5 {
            group.addTask { try await reopened.key(for: "huggingface", endpoint: endpoint) == "synthetic-new" }
        }
        for try await ok in group { #expect(ok) }
    }
    #expect(renewals.withLock { $0 } == 1)
    let saved = try #require(stored.withLock { $0 })
    let current = try HFLogin.stored(saved, provider: "huggingface", endpoint: endpoint)
    #expect(current?.refresh == "synthetic-rotated")
    #expect(throws: HFLogin.Failure.self) {
        try HFLogin.stored(saved, provider: "custom", endpoint: endpoint)
    }
    #expect(await reopened.remove(for: "huggingface", endpoint: endpoint))
    #expect(try await reopened.key(for: "huggingface", endpoint: endpoint) == nil)
}
