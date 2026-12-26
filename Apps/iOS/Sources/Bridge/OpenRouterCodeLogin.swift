import CLumaSway
import Foundation

struct OpenRouterCodeLogin: Decodable, Identifiable, Sendable {
    let id = UUID()
    let authorizationURL: URL
    private let codeVerifier: String

    enum CodingKeys: String, CodingKey {
        case authorizationURL = "authorizationUrl"
        case codeVerifier
    }

    enum Failure: Error { case begin, redeem }

    static func begin() throws -> Self {
        guard ProviderConfiguration.region == .international,
              let raw = lumasway_auth_openrouter_code_login_json() else { throw Failure.begin }
        defer { lumasway_secret_free(raw) }
        return try JSONDecoder().decode(Self.self, from: Data(String(cString: raw).utf8))
    }

    func redeem(_ code: String) async throws -> String {
        try await ProviderConfiguration.checkBeforeConnection()
        let grant = AgentAccess.generation
        let apiKey = try await Task.detached(priority: .userInitiated) {
            try AgentAccess.check(grant)
            let result = code.withCString { codePointer in
                codeVerifier.withCString { verifierPointer in
                    lumasway_auth_redeem_openrouter_code(codePointer, verifierPointer)
                }
            }
            guard let result else { throw Failure.redeem }
            defer { lumasway_secret_free(result) }
            return String(cString: result)
        }.value
        try Task.checkCancellation()
        try AgentAccess.check(grant)
        return apiKey
    }
}
