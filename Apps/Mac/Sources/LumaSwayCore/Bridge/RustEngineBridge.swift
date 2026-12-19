import CLumaSway
import CoreGraphics
import Foundation
import LocalAuthentication
import Security

public enum BridgeError: LocalizedError, Sendable {
    case rustError(String)
    case decodingError(String)
    case imageConversionFailed

    public var errorDescription: String? {
        switch self {
        case .rustError(let msg): msg
        case .decodingError(let msg): "Decode error: \(msg)"
        case .imageConversionFailed: "Failed to create CGImage from rendered RGBA buffer."
        }
    }
}

struct PhotoEditsOnly: Error {
    static func allows(_ prompt: String, model: String) -> Bool {
        lumasway_photo_edit_allowed(prompt, model)
    }
}

public struct AgentPlanFailure: Error, Sendable {
    public let exitCode: Int32
    public let httpStatus: UInt16
    var requestTimedOut = false

    var isTimeout: Bool { requestTimedOut || httpStatus == 408 || httpStatus == 504 }
}

/// Box passed as CGDataProvider `info` to release Rust's RGBA8 allocation directly (zero copy!).
private final class RustRgbaBox {
    let buffer: LumaSwayRgbaBuffer
    init(buffer: LumaSwayRgbaBuffer) {
        self.buffer = buffer
    }
}

private func releaseRustRgbaBuffer(
    info: UnsafeMutableRawPointer?,
    data: UnsafeRawPointer,
    size: Int
) {
    guard let info else { return }
    let box = Unmanaged<RustRgbaBox>.fromOpaque(info).takeRetainedValue()
    lumasway_buffer_free(box.buffer)
}

/// Borrow key bytes for a single synchronous FFI call. Never encode them as
/// part of the model, configuration preview or photo request.
public final class ProviderCredential: @unchecked Sendable {
    private var bytes: Data
    let grant: UInt64
    let allowed: (@convention(c) (UInt64) -> Bool)?

    init(_ bytes: Data, grant: UInt64 = 0, allowed: (@convention(c) (UInt64) -> Bool)? = nil) {
        self.bytes = bytes
        self.grant = grant
        self.allowed = allowed
    }

    deinit { bytes.resetBytes(in: bytes.startIndex..<bytes.endIndex) }

    fileprivate static func withBytes<T>(_ credential: ProviderCredential?, fallback: String?,
                                          _ body: (LumaSwayCredential) -> T) -> T {
        guard let value = credential ?? fallback.flatMap({ $0.isEmpty ? nil : Self(Data($0.utf8)) }) else {
            return body(LumaSwayCredential())
        }
        if value.bytes.isEmpty {
            return body(LumaSwayCredential(bytes: nil, len: 0, grant: value.grant, allowed: value.allowed))
        }
        return value.bytes.withUnsafeBytes { buffer in
            body(LumaSwayCredential(bytes: buffer.bindMemory(to: UInt8.self).baseAddress, len: buffer.count,
                                    grant: value.grant, allowed: value.allowed))
        }
    }

    func openRouterLimits() throws -> Data {
        let result = Self.withBytes(self, fallback: nil) { lumasway_openrouter_limits_json($0) }
        guard let result else { throw BridgeError.rustError("Key limits unavailable") }
        defer { lumasway_string_free(result) }
        return Data(bytes: result, count: strlen(result))
    }
}

/// Safe Swift facade over `liblumasway_ffi.a` using zero-copy CGImage ownership transfer.
public final class RustSession: @unchecked Sendable {
    private var handle: OpaquePointer?

    private init(handle: OpaquePointer) {
        self.handle = handle
    }

    deinit {
        if let handle {
            lumasway_session_free(handle)
        }
    }

    private static func takeError(_ errPtr: UnsafeMutablePointer<CChar>?) -> String {
        guard let errPtr else { return "Unknown engine error" }
        defer { lumasway_string_free(errPtr) }
        return String(cString: errPtr)
    }

    private static func takeString(_ ptr: UnsafeMutablePointer<CChar>?) -> String? {
        guard let ptr else { return nil }
        defer { lumasway_string_free(ptr) }
        return String(cString: ptr)
    }

    public static func loadSchema() throws -> SchemaDocument {
        guard let raw = takeString(lumasway_schema_json()),
              let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError("Failed to read schema JSON from Rust core")
        }
        return try JSONDecoder().decode(SchemaDocument.self, from: data)
    }

    public static func loadProviderCatalog() throws -> ProvidersResponse {
        guard let raw = takeString(lumasway_providers_json()),
              let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError("Failed to read provider catalog")
        }
        return try JSONDecoder().decode(ProvidersResponse.self, from: data)
    }

    public static func loadProviders() throws -> [ProviderPreset] {
        try loadProviderCatalog().providers
    }

    public static func loadAuthStatuses() throws -> AuthStatusEnvelope {
        var errPtr: UnsafeMutablePointer<CChar>?
        guard let raw = takeString(lumasway_auth_status_json(&errPtr)),
              let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return try JSONDecoder().decode(AuthStatusEnvelope.self, from: data)
    }

    public static func logoutProvider(_ profile: String) throws {
        var errPtr: UnsafeMutablePointer<CChar>?
        let ok = profile.withCString { cProfile in
            lumasway_auth_logout(cProfile, &errPtr)
        }
        if !ok {
            throw BridgeError.rustError(takeError(errPtr))
        }
    }

    public static func loginProviderViaBrowser(_ profile: String, timeoutSecs: UInt64 = 180) throws -> ProviderAuthStatus {
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = profile.withCString { cProfile in
            lumasway_auth_browser_login_json(cProfile, timeoutSecs, &errPtr)
        }
        guard let raw = takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return try JSONDecoder().decode(ProviderAuthStatus.self, from: data)
    }

    struct PrivateDeviceGrant: Decodable, Sendable {
        let status: String
        let intervalSecs: UInt64?
        let accessToken: String?
        let refreshToken: String?
        let expiresAt: UInt64?
    }

    static func validPublicClientID(_ value: String) -> Bool {
        value.range(of: #"^(?!hf_|sk-)[A-Za-z0-9_-]{4,128}$"#, options: .regularExpression) != nil
    }

    private static func privateDeviceResult<T: Decodable>(_ raw: UnsafeMutablePointer<CChar>?) throws -> T {
        guard let raw else { throw BridgeError.rustError("Hugging Face authorization failed") }
        defer { lumasway_secret_free(raw) }
        let bytes = Data(bytesNoCopy: raw, count: strlen(raw), deallocator: .none)
        return try JSONDecoder().decode(T.self, from: bytes)
    }

    static func refreshHFLogin(_ client: String, _ refresh: String) throws -> PrivateDeviceGrant {
        try client.withCString { id in
            try refresh.withCString { try privateDeviceResult(lumasway_auth_hf_refresh_json(id, $0)) }
        }
    }

    static func beginHFLogin(clientID: String) throws -> DeviceLoginSession {
        try clientID.withCString { try privateDeviceResult(lumasway_auth_hf_device_json($0, nil)) }
    }

    static func pollHFLogin(_ session: DeviceLoginSession) throws -> PrivateDeviceGrant {
        var data = try JSONEncoder().encode(session)
        data.append(0)
        defer { data.resetBytes(in: 0..<data.count) }
        return try data.withUnsafeBytes {
            try privateDeviceResult(lumasway_auth_hf_device_json(nil, $0.bindMemory(to: CChar.self).baseAddress))
        }
    }

    public static func startDeviceLogin(_ profile: String) throws -> DeviceLoginSession {
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = profile.withCString { cProfile in
            lumasway_auth_start_device_login_json(cProfile, &errPtr)
        }
        guard let raw = takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return try JSONDecoder().decode(DeviceLoginSession.self, from: data)
    }

    public static func pollDeviceLogin(_ profile: String, session: DeviceLoginSession) throws -> DevicePollOutcome {
        let encoded = try JSONEncoder().encode(session)
        let jsonStr = String(decoding: encoded, as: UTF8.self)
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = profile.withCString { cProfile in
            jsonStr.withCString { cSession in
                lumasway_auth_poll_device_login_json(cProfile, cSession, &errPtr)
            }
        }
        guard let raw = takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return try JSONDecoder().decode(DevicePollOutcome.self, from: data)
    }

    public static func testProviderConnection(
        profile: String,
        model: String? = nil,
        baseUrl: String? = nil,
        apiKey: String? = nil
    ) throws -> ProviderTestResult {
        struct Req: Encodable {
            let profile: String
            let model: String?
            let baseUrl: String?
        }
        let body = Req(
            profile: profile,
            model: model?.isEmpty == true ? nil : model,
            baseUrl: baseUrl?.isEmpty == true ? nil : baseUrl
        )
        let encoded = try JSONEncoder().encode(body)
        let jsonStr = String(decoding: encoded, as: UTF8.self)
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = ProviderCredential.withBytes(nil, fallback: apiKey) { secret in
            jsonStr.withCString { lumasway_provider_test_with_credential_json($0, &errPtr, secret) }
        }
        guard let raw = takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return try JSONDecoder().decode(ProviderTestResult.self, from: data)
    }

    public static func discoverProviderModels(
        profile: String,
        baseUrl: String? = nil,
        apiKey: String? = nil,
        credential: ProviderCredential? = nil
    ) throws -> [DiscoveredModel] {
        struct Req: Encodable {
            let profile: String
            let model: String?
            let baseUrl: String?
        }
        struct Env: Decodable { let models: [DiscoveredModel] }
        let body = Req(
            profile: profile,
            model: nil,
            baseUrl: baseUrl?.isEmpty == true ? nil : baseUrl
        )
        let encoded = try JSONEncoder().encode(body)
        let jsonStr = String(decoding: encoded, as: UTF8.self)
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = ProviderCredential.withBytes(credential, fallback: apiKey) { secret in
            jsonStr.withCString { lumasway_provider_models_with_credential_json($0, &errPtr, secret) }
        }
        guard let raw = takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return try JSONDecoder().decode(Env.self, from: data).models
    }

    public static func discoverLocalRuntimes() throws -> [LocalRuntimeDiscovery] {
        struct Env: Decodable { let runtimes: [LocalRuntimeDiscovery] }
        var errPtr: UnsafeMutablePointer<CChar>?
        guard let raw = takeString(lumasway_provider_local_json(&errPtr)),
              let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return try JSONDecoder().decode(Env.self, from: data).runtimes
    }

    public static func previewProviderConfig(
        profile: String,
        baseUrl: String? = nil,
        apiKeyDraft: String? = nil
    ) throws -> ProviderConfigPreview {
        struct Req: Encodable {
            let profile: String
            let baseUrl: String?
        }
        let body = Req(
            profile: profile,
            baseUrl: baseUrl?.isEmpty == true ? nil : baseUrl
        )
        let encoded = try JSONEncoder().encode(body)
        let jsonStr = String(decoding: encoded, as: UTF8.self)
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = ProviderCredential.withBytes(nil, fallback: apiKeyDraft) { secret in
            jsonStr.withCString { lumasway_provider_preview_config_with_credential_json($0, &errPtr, secret) }
        }
        guard let raw = takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return try JSONDecoder().decode(ProviderConfigPreview.self, from: data)
    }

    public static func loadLicenses() throws -> LicensesResponse {
        guard let raw = takeString(lumasway_licenses_json()),
              let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError("Failed to read license notices")
        }
        return try JSONDecoder().decode(LicensesResponse.self, from: data)
    }

    public static func createDemoPhoto(at url: URL) throws {
        var errPtr: UnsafeMutablePointer<CChar>?
        let ok = url.path.withCString { cPath in
            lumasway_create_demo_photo(cPath, &errPtr)
        }
        if !ok {
            throw BridgeError.rustError(takeError(errPtr))
        }
    }

    public static func create(
        inputURL: URL,
        projectDir: URL,
        portable: Bool = false
    ) throws -> RustSession {
        var errPtr: UnsafeMutablePointer<CChar>?
        let ptr = inputURL.path.withCString { cInput in
            projectDir.path.withCString { cProj in
                lumasway_session_create(cInput, cProj, portable, &errPtr)
            }
        }
        guard let ptr else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return RustSession(handle: ptr)
    }

    public static func open(projectDir: URL) throws -> RustSession {
        var errPtr: UnsafeMutablePointer<CChar>?
        let ptr = projectDir.path.withCString { cProj in
            lumasway_session_open(cProj, &errPtr)
        }
        guard let ptr else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return RustSession(handle: ptr)
    }

    /// Shares decoded images with a private staging copy after both originals have been verified.
    func openVerifiedCopy(at project: URL, originalSha256: String) throws -> RustSession? {
        var error: UnsafeMutablePointer<CChar>?
        let copy = project.path.withCString { path in
            originalSha256.withCString { digest in
                lumasway_session_open_verified_copy(handle, digest, path, &error)
            }
        }
        if let error { throw BridgeError.rustError(Self.takeError(error)) }
        return copy.map { RustSession(handle: $0) }
    }

    /// Moves a validated, exclusively owned staging session into the project library.
    func publishStagedProject(to destination: URL) throws {
        var error: UnsafeMutablePointer<CChar>?
        let published = destination.path.withCString {
            lumasway_session_publish_staged_project(handle, $0, &error)
        }
        guard published else { throw BridgeError.rustError(Self.takeError(error)) }
    }

    static func stageCameraReceipt(project: URL, input: URL, digest: [UInt8], width: UInt32, height: UInt32) throws {
        guard digest.count == 32 else { throw BridgeError.rustError("Invalid original SHA-256") }
        var error: UnsafeMutablePointer<CChar>?
        let ok = lumasway_project_create_camera_receipt(project.path, input.path, digest, width, height, &error)
        guard ok else { throw BridgeError.rustError(takeError(error)) }
    }

    public static func openPlatformDecoded(
        projectDir: URL,
        originalToImport: URL?,
        frame: inout LumaSwayLinearFrame
    ) throws -> RustSession {
        var error: UnsafeMutablePointer<CChar>?
        let pointer = projectDir.path.withCString { project in
            if let originalToImport {
                return originalToImport.path.withCString { source in
                    lumasway_session_create_with_linear_frame(source, project, true, &frame, &error)
                }
            }
            return lumasway_session_open_with_linear_frame(project, &frame, &error)
        }
        guard let pointer else { throw BridgeError.rustError(takeError(error)) }
        return RustSession(handle: pointer)
    }

    public static func openPlatformRendered(
        projectDir: URL, originalToImport: URL?, width: UInt32, height: UInt32, sourceKind: UInt32,
        context: UnsafeMutableRawPointer, render: LumaSwayRenderLinearFrame
    ) throws -> RustSession {
        var error: UnsafeMutablePointer<CChar>?
        let pointer = projectDir.path.withCString { project in
            if let originalToImport {
                return originalToImport.path.withCString { source in
                    lumasway_session_with_linear_renderer(project, source, width, height, sourceKind,
                                                          context, render, &error)
                }
            }
            return lumasway_session_with_linear_renderer(project, nil, width, height, sourceKind,
                                                         context, render, &error)
        }
        if Task.isCancelled {
            if let pointer { lumasway_session_free(pointer) }
            _ = takeError(error)
            throw CancellationError()
        }
        guard let pointer else { throw BridgeError.rustError(takeError(error)) }
        return RustSession(handle: pointer)
    }

    public func inspect(includeStats: Bool = true) throws -> SessionInspectEnvelope {
        try inspect(includeStats: includeStats, recentOnly: false)
    }

    func inspectRecent(includeStats: Bool = true) throws -> SessionInspectEnvelope {
        try inspect(includeStats: includeStats, recentOnly: true)
    }

    private func inspect(includeStats: Bool, recentOnly: Bool) throws -> SessionInspectEnvelope {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        var errPtr: UnsafeMutablePointer<CChar>?
        let result = recentOnly
            ? lumasway_session_inspect_recent_json(handle, includeStats, &errPtr)
            : lumasway_session_inspect_json(handle, includeStats, &errPtr)
        guard let raw = Self.takeString(result),
              let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        return try JSONDecoder().decode(SessionInspectEnvelope.self, from: data)
    }

    func historyPage(through revision: UInt64, limit: UInt32) throws -> [RevisionRecord] {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        var error: UnsafeMutablePointer<CChar>?
        guard let page = Self.takeString(lumasway_session_history_page_json(handle, revision, limit, &error)) else {
            throw BridgeError.rustError(Self.takeError(error))
        }
        return try JSONDecoder().decode([RevisionRecord].self, from: Data(page.utf8))
    }

    /// Zero-copy render from Rust's cached pyramid (`<=768` uses fast scrub tier; `<=1600` uses work tier).
    public func renderPreview(recipe: EditRecipe?, maxEdge: UInt32 = 1600) throws -> CGImage {
        try renderFrame(recipe: recipe, maxEdge: maxEdge).image
    }

    public func renderFrame(
        recipe: EditRecipe?,
        maxEdge: UInt32 = 1600,
        includeStats: Bool = false
    ) throws -> (image: CGImage, stats: ImageStats?) {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        var buf = LumaSwayRgbaBuffer(width: 0, height: 0, data: nil, len: 0)
        var errPtr: UnsafeMutablePointer<CChar>?

        let ok: Bool
        if let recipe {
            let encoded = try JSONEncoder().encode(recipe)
            let jsonStr = String(decoding: encoded, as: UTF8.self)
            ok = jsonStr.withCString { cRecipe in
                lumasway_session_render_rgba(handle, cRecipe, maxEdge, &buf, &errPtr)
            }
        } else {
            ok = lumasway_session_render_rgba(handle, nil, maxEdge, &buf, &errPtr)
        }

        if !ok {
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        let stats: ImageStats?
        do {
            if includeStats {
                let rawPtr = lumasway_session_preview_stats_json(handle, &buf, &errPtr)
                guard let raw = Self.takeString(rawPtr) else {
                    throw BridgeError.rustError(Self.takeError(errPtr))
                }
                stats = try JSONDecoder().decode(ImageStats.self, from: Data(raw.utf8))
            } else {
                stats = nil
            }
        } catch {
            lumasway_buffer_free(buf)
            throw error
        }
        return (try Self.makeZeroCopyCGImage(takingOwnershipOf: buf), stats)
    }

    func localMaskCoverage(recipe: EditRecipe, slot: Int) throws -> CGImage {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        guard let index = UInt32(exactly: slot) else { throw BridgeError.rustError("Invalid mask index") }
        var buf = LumaSwayRgbaBuffer(width: 0, height: 0, data: nil, len: 0)
        var error: UnsafeMutablePointer<CChar>?
        let encoded = try JSONEncoder().encode(recipe)
        let ok = String(decoding: encoded, as: UTF8.self).withCString {
            lumasway_session_local_mask_rgba(handle, $0, index, &buf, &error)
        }
        guard ok else { throw BridgeError.rustError(Self.takeError(error)) }
        return try Self.makeZeroCopyCGImage(takingOwnershipOf: buf)
    }

    public func renderOriginal(maxEdge: UInt32 = 1600) throws -> CGImage {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        var buf = LumaSwayRgbaBuffer(width: 0, height: 0, data: nil, len: 0)
        var errPtr: UnsafeMutablePointer<CChar>?
        let ok = lumasway_session_render_original_rgba(handle, maxEdge, &buf, &errPtr)
        if !ok {
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        return try Self.makeZeroCopyCGImage(takingOwnershipOf: buf)
    }

    public func analyze(recipe: EditRecipe?, includeScopes: Bool = true) throws -> SessionAnalyzeEnvelope {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr: UnsafeMutablePointer<CChar>?
        if let recipe {
            let encoded = try JSONEncoder().encode(recipe)
            let jsonStr = String(decoding: encoded, as: UTF8.self)
            rawPtr = jsonStr.withCString { cRecipe in
                lumasway_session_analyze_json(handle, cRecipe, includeScopes, &errPtr)
            }
        } else {
            rawPtr = lumasway_session_analyze_json(handle, nil, includeScopes, &errPtr)
        }
        guard let raw = Self.takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        return try JSONDecoder().decode(SessionAnalyzeEnvelope.self, from: data)
    }

    public func compareReference(
        recipe: EditRecipe?,
        referenceURL: URL,
        includeScopes: Bool = true
    ) throws -> ReferenceCompareEnvelope {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr: UnsafeMutablePointer<CChar>? = referenceURL.path.withCString { cRef in
            if let recipe,
               let encoded = try? JSONEncoder().encode(recipe) {
                let jsonStr = String(decoding: encoded, as: UTF8.self)
                return jsonStr.withCString { cRecipe in
                    lumasway_session_compare_reference_json(handle, cRecipe, cRef, includeScopes, &errPtr)
                }
            }
            return lumasway_session_compare_reference_json(handle, nil, cRef, includeScopes, &errPtr)
        }
        guard let raw = Self.takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        return try JSONDecoder().decode(ReferenceCompareEnvelope.self, from: data)
    }

    private static func readFileJSON<Result: Decodable>(
        _ url: URL,
        using read: (UnsafePointer<CChar>, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> UnsafeMutablePointer<CChar>?
    ) throws -> Result {
        var error: UnsafeMutablePointer<CChar>?
        let pointer = url.path.withCString { read($0, &error) }
        guard let json = takeString(pointer) else { throw BridgeError.rustError(takeError(error)) }
        return try JSONDecoder().decode(Result.self, from: Data(json.utf8))
    }

    public static func photoMetadata(at url: URL) throws -> IngestPhotoMetadata {
        try readFileJSON(url) { lumasway_photo_metadata_json($0, $1) }
    }

    public func learnLook(before: URL, after: URL, language: AppLanguage) throws -> LearnedLook {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        return try Self.readFileJSON(before) { path, error in
            after.path.withCString { lumasway_session_learn_look_json(handle, path, $0, language == .zhCN, error) }
        }
    }

    public enum MatchMode: String, Sendable, CaseIterable {
        case color, tone, full
    }

    public func matchLook(reference: URL, mode: MatchMode, strength: Double = 1,
                          protectSkin: Bool, language: AppLanguage) throws -> LearnedLook {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        return try Self.readFileJSON(reference) { path, error in
            mode.rawValue.withCString {
                lumasway_session_match_look_json(handle, path, $0, strength, protectSkin, language == .zhCN, error)
            }
        }
    }

    public func parseTutorial(_ text: String, language: AppLanguage) throws -> LearnedLook {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        guard !text.utf8.contains(0) else { throw BridgeError.rustError(language == .zhCN ? "文字含无效字符" : "Invalid text") }
        var error: UnsafeMutablePointer<CChar>?
        let pointer = text.withCString { lumasway_session_parse_tutorial_json(handle, $0, language == .zhCN, &error) }
        guard let json = Self.takeString(pointer) else { throw BridgeError.rustError(Self.takeError(error)) }
        return try JSONDecoder().decode(LearnedLook.self, from: Data(json.utf8))
    }

    static func presetOperations(recipe: EditRecipe, operations: [EditOperationPayload]) throws -> [EditOperationPayload] {
        let encoder = JSONEncoder()
        let values = String(decoding: try encoder.encode(recipe), as: UTF8.self)
        let edits = String(decoding: try encoder.encode(operations), as: UTF8.self)
        var error: UnsafeMutablePointer<CChar>?
        let pointer = values.withCString { input in
            edits.withCString { lumasway_preset_operations_json(input, $0, &error) }
        }
        guard let json = takeString(pointer) else { throw BridgeError.rustError(takeError(error)) }
        return try JSONDecoder().decode([EditOperationPayload].self, from: Data(json.utf8))
    }

    public func importPreset(at url: URL) throws -> ImportedPreset {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        return try Self.readFileJSON(url) { lumasway_session_import_preset_json(handle, $0, $1) }
    }

    public func importMask(at url: URL) throws -> MaskRecord {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        return try Self.readFileJSON(url) { lumasway_session_import_mask_json(handle, $0, $1) }
    }

    public func importLut(cubeURL: URL, name: String? = nil) throws -> LutRecord {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr: UnsafeMutablePointer<CChar>? = cubeURL.path.withCString { cPath in
            if let name, !name.isEmpty {
                return name.withCString { cName in
                    lumasway_session_import_lut(handle, cPath, cName, &errPtr)
                }
            }
            return lumasway_session_import_lut(handle, cPath, nil, &errPtr)
        }
        guard let raw = Self.takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        return try JSONDecoder().decode(LutRecord.self, from: data)
    }

    public func previewPlan(_ plan: EditPlanPayload, strength: Double) throws -> PreviewPlanResult {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        let encoded = try JSONEncoder().encode(plan)
        let planStr = String(decoding: encoded, as: UTF8.self)
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = planStr.withCString { cPlan in
            lumasway_session_preview_plan_recipe_json(handle, cPlan, strength, &errPtr)
        }
        guard let raw = Self.takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        return try JSONDecoder().decode(PreviewPlanResult.self, from: data)
    }

    func prepareEditHistory() {
        _ = lumasway_session_prepare_edit_history(handle)
    }

    public func applyPlan(_ plan: EditPlanPayload, strength: Double = 1.0, dryRun: Bool = false) throws -> ApplyPlanResult {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        let encoded = try JSONEncoder().encode(plan)
        let planStr = String(decoding: encoded, as: UTF8.self)
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = planStr.withCString { cPlan in
            lumasway_session_apply_plan_json(handle, cPlan, strength, dryRun, &errPtr)
        }
        guard let raw = Self.takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        return try JSONDecoder().decode(ApplyPlanResult.self, from: data)
    }

    public func undo() throws -> ProjectInspect {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        var errPtr: UnsafeMutablePointer<CChar>?
        guard let raw = Self.takeString(lumasway_session_undo(handle, &errPtr)),
              let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        return try JSONDecoder().decode(ProjectInspect.self, from: data)
    }

    public func redo() throws -> ProjectInspect {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        var errPtr: UnsafeMutablePointer<CChar>?
        guard let raw = Self.takeString(lumasway_session_redo(handle, &errPtr)),
              let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        return try JSONDecoder().decode(ProjectInspect.self, from: data)
    }

    public func proposeAiPlan(
        profile: String,
        model: String?,
        baseUrl: String?,
        apiKey: String?,
        credential: ProviderCredential? = nil,
        sendPreview: Bool,
        referenceAfter: URL? = nil,
        referenceBefore: URL? = nil,
        prompt: String,
        requestId: String,
        expectedAssetId: String? = nil,
        expectedRevision: UInt64? = nil,
        classifyFailures: Bool = false,
        mobileExtendedWait: Bool? = nil,
        mobileMainland: Bool? = nil,
        onToken: (@Sendable (String) -> Void)? = nil
    ) throws -> AiPlanResponse {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        struct Req: Encodable {
            let profile: String
            let model: String?
            let baseUrl: String?
            let sendPreview: Bool
            let referenceAfter: String?
            let referenceBefore: String?
            let prompt: String
            let requestId: String
            let expectedAssetId: String?
            let expectedRevision: UInt64?
            let mobileExtendedWait: Bool?
            let mobileMainland: Bool?
        }
        final class TokenStreamBox {
            let callback: @Sendable (String) -> Void
            init(_ callback: @escaping @Sendable (String) -> Void) {
                self.callback = callback
            }
        }
        let body = Req(
            profile: profile,
            model: model?.isEmpty == true ? nil : model,
            baseUrl: baseUrl?.isEmpty == true ? nil : baseUrl,
            sendPreview: sendPreview,
            referenceAfter: referenceAfter?.path,
            referenceBefore: referenceBefore?.path,
            prompt: prompt,
            requestId: requestId,
            expectedAssetId: expectedAssetId,
            expectedRevision: expectedRevision,
            mobileExtendedWait: mobileExtendedWait,
            mobileMainland: mobileMainland
        )
        let encoded = try JSONEncoder().encode(body)
        let jsonStr = String(decoding: encoded, as: UTF8.self)
        var errPtr: UnsafeMutablePointer<CChar>?
        var failure = LumaSwayAiFailure(exit_code: 0, http_status: 0)
        let rawPtr = ProviderCredential.withBytes(credential, fallback: apiKey) { secret in
            jsonStr.withCString { cReq in
                let box = onToken.map { Unmanaged.passRetained(TokenStreamBox($0)) }
                defer { box?.release() }
                let callback: LumaSwayAiTokenCallback = { context, bytes, len in
                    guard let context, let bytes, len > 0 else { return }
                    let holder = Unmanaged<TokenStreamBox>.fromOpaque(context).takeUnretainedValue()
                    let chunk = String(decoding: UnsafeBufferPointer(start: bytes, count: len), as: UTF8.self)
                    if !chunk.isEmpty { holder.callback(chunk) }
                }
                return withUnsafeMutablePointer(to: &failure) { status in
                    lumasway_session_ai_plan_streaming_with_credential_json(
                        handle, cReq, box?.toOpaque(), box == nil ? nil : callback,
                        classifyFailures ? status : nil, &errPtr, secret
                    )
                }
            }
        }
        guard let raw = Self.takeString(rawPtr), let data = raw.data(using: .utf8) else {
            let message = Self.takeError(errPtr)
            if message == "PHOTO_EDITS_ONLY" { throw PhotoEditsOnly() }
            if classifyFailures, failure.exit_code != 0 {
                throw AgentPlanFailure(exitCode: failure.exit_code, httpStatus: failure.http_status,
                                       requestTimedOut: message == "PROVIDER_TIMEOUT")
            }
            throw BridgeError.rustError(message)
        }
        return try JSONDecoder().decode(AiPlanResponse.self, from: data)
    }

    public func export(
        to outURL: URL,
        format: String,
        colorSpace: String,
        quality: UInt8,
        maxEdge: UInt32,
        checkingCancellation: Bool = false
    ) throws -> ExportReport {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = outURL.path.withCString { cOut in
            format.withCString { cFmt in
                colorSpace.withCString { cCs in
                    if checkingCancellation {
                        return lumasway_session_export_json_cancellable(
                            handle, cOut, cFmt, cCs, quality, maxEdge, nil, { _ in Task.isCancelled }, &errPtr
                        )
                    }
                    return lumasway_session_export_json(handle, cOut, cFmt, cCs, quality, maxEdge, &errPtr)
                }
            }
        }
        let output = Self.takeString(rawPtr)
        if checkingCancellation && Task.isCancelled {
            if let errPtr { lumasway_string_free(errPtr) }
            throw CancellationError()
        }
        guard let output, let data = output.data(using: .utf8) else {
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        return try JSONDecoder().decode(ExportReport.self, from: data)
    }

    private static func makeZeroCopyCGImage(takingOwnershipOf buf: LumaSwayRgbaBuffer) throws -> CGImage {
        guard let ptr = buf.data, buf.width > 0, buf.height > 0, buf.len > 0 else {
            lumasway_buffer_free(buf)
            throw BridgeError.imageConversionFailed
        }
        let box = RustRgbaBox(buffer: buf)
        let retained = Unmanaged.passRetained(box).toOpaque()
        guard let provider = CGDataProvider(
            dataInfo: retained,
            data: ptr,
            size: buf.len,
            releaseData: releaseRustRgbaBuffer
        ) else {
            let released = Unmanaged<RustRgbaBox>.fromOpaque(retained).takeRetainedValue()
            lumasway_buffer_free(released.buffer)
            throw BridgeError.imageConversionFailed
        }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(
                width: Int(buf.width),
                height: Int(buf.height),
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: Int(buf.width) * 4,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else {
            // Provider deinit releases the Rust buffer automatically.
            throw BridgeError.imageConversionFailed
        }
        return image
    }

    // MARK: - Batch Ingest & Non-LLM Grouping

    // Rust serializes callbacks, even when a parallel scan reports from different workers.
    private final class IngestProgressBox {
        let callback: @Sendable (Int, Int) -> Void
        private var lastUpdate: ContinuousClock.Instant?

        init(_ callback: @escaping @Sendable (Int, Int) -> Void) {
            self.callback = callback
        }

        func report(_ processed: Int, _ total: Int) {
            let now = ContinuousClock.now
            // Coalesce large, fast scans without dropping either endpoint.
            if total > 100, processed > 0, processed < total,
               let lastUpdate, now - lastUpdate < .milliseconds(40) { return }
            lastUpdate = now
            callback(processed, total)
        }
    }

    private static func withIngestProgress<T>(
        _ progress: (@Sendable (Int, Int) -> Void)?,
        _ invoke: (UnsafeMutableRawPointer?, LumaSwayIngestProgress?) -> T
    ) -> T {
        guard let progress else { return invoke(nil, nil) }
        let box = Unmanaged.passRetained(IngestProgressBox(progress))
        defer { box.release() }
        return invoke(box.toOpaque()) { context, processed, total in
            guard let context else { return }
            Unmanaged<IngestProgressBox>.fromOpaque(context).takeUnretainedValue().report(processed, total)
        }
    }

    public static func ingestScan(
        sourceDir: URL, options: ScanOptions = ScanOptions(),
        selectedFiles: [URL]? = nil,
        progress: (@Sendable (Int, Int) -> Void)? = nil
    ) throws -> IngestCatalog {
        struct Req: Encodable {
            let sourceDir: String
            let options: ScanOptions
            let selectedFiles: [String]?
        }
        let encoded = try JSONEncoder().encode(Req(
            sourceDir: sourceDir.path, options: options, selectedFiles: selectedFiles?.map(\.path)
        ))
        let jsonStr = String(decoding: encoded, as: UTF8.self)
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = jsonStr.withCString { cReq in
            withIngestProgress(progress) { context, callback in
                lumasway_ingest_scan_json_with_progress(cReq, context, callback, &errPtr)
            }
        }
        guard let raw = takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return try JSONDecoder().decode(IngestCatalog.self, from: data)
    }

    public static func ingestRegroup(
        catalog: IngestCatalog, grouping: GroupingOptions, preserveGroups: Bool = false, modelFree: Bool = false
    ) throws -> IngestCatalog {
        struct Req: Encodable {
            let catalog: IngestCatalog
            let grouping: GroupingOptions
            let preserveGroups: Bool
            let modelFree: Bool
        }
        let encoded = try JSONEncoder().encode(Req(catalog: catalog, grouping: grouping, preserveGroups: preserveGroups, modelFree: modelFree))
        let jsonStr = String(decoding: encoded, as: UTF8.self)
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = jsonStr.withCString { cReq in
            lumasway_ingest_regroup_json(cReq, &errPtr)
        }
        guard let raw = takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return try JSONDecoder().decode(IngestCatalog.self, from: data)
    }

    #if os(macOS)
    static func snapshot(_ request: SnapshotRequest) throws -> SnapshotRequest.Response {
        let data = try JSONEncoder().encode(request)
        var error: UnsafeMutablePointer<CChar>?
        let result = String(decoding: data, as: UTF8.self).withCString {
            lumasway_snapshot_json($0, request.action != "list", &error)
        }
        guard let text = takeString(result) else { throw BridgeError.rustError(takeError(error)) }
        return try JSONDecoder().decode(SnapshotRequest.Response.self, from: Data(text.utf8))
    }

    static func exportJob(_ request: ExportJobRequest) throws -> ExportJobReport {
        let data = try JSONEncoder().encode(request)
        var error: UnsafeMutablePointer<CChar>?
        let result = String(decoding: data, as: UTF8.self).withCString {
            lumasway_batch_export_json($0, request.action != "status", &error)
        }
        guard let text = takeString(result) else { throw BridgeError.rustError(takeError(error)) }
        return try JSONDecoder().decode(ExportJobReport.self, from: Data(text.utf8))
    }

    func probe(_ request: CanvasProbe) throws -> CanvasProbe.Result {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        let data = try JSONEncoder().encode(request)
        var error: UnsafeMutablePointer<CChar>?
        let result = String(decoding: data, as: UTF8.self).withCString {
            lumasway_session_probe_json(handle, $0, &error)
        }
        guard let text = Self.takeString(result) else { throw BridgeError.rustError(Self.takeError(error)) }
        return try JSONDecoder().decode(CanvasProbe.Result.self, from: Data(text.utf8))
    }

    #endif

    static func series(_ request: SeriesRequest, confirm: Bool = false) throws -> SeriesReport {
        let data = try JSONEncoder().encode(request)
        var error: UnsafeMutablePointer<CChar>?
        let result = String(decoding: data, as: UTF8.self).withCString {
            lumasway_series_json($0, confirm, &error)
        }
        guard let text = takeString(result) else { throw BridgeError.rustError(takeError(error)) }
        return try JSONDecoder().decode(SeriesReport.self, from: Data(text.utf8))
    }

    static func reviewShoot(_ catalog: IngestCatalog, options: ShootReviewOptions) throws -> ShootReport {
        struct Request: Encodable {
            let catalog: IngestCatalog
            let options: ShootReviewOptions
        }
        let data = try JSONEncoder().encode(Request(catalog: catalog, options: options))
        var error: UnsafeMutablePointer<CChar>?
        let result = String(decoding: data, as: UTF8.self).withCString {
            lumasway_ingest_review_json($0, &error)
        }
        guard let text = takeString(result) else { throw BridgeError.rustError(takeError(error)) }
        return try JSONDecoder().decode(ShootReport.self, from: Data(text.utf8))
    }

    public static func ingestAnalyzeItems(items: [IngestPhotoItem]) throws -> [IngestPhotoItem] {
        struct Req: Encodable {
            let items: [IngestPhotoItem]
        }
        let encoded = try JSONEncoder().encode(Req(items: items))
        let jsonStr = String(decoding: encoded, as: UTF8.self)
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = jsonStr.withCString { cReq in
            lumasway_ingest_analyze_items_json(cReq, &errPtr)
        }
        guard let raw = takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return try JSONDecoder().decode([IngestPhotoItem].self, from: data)
    }

    public static func ingestCopy(
        request: BatchCopyRequest,
        progress: (@Sendable (Int, Int) -> Void)? = nil
    ) throws -> BatchCopyReport {
        let encoded = try JSONEncoder().encode(request)
        let jsonStr = String(decoding: encoded, as: UTF8.self)
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = jsonStr.withCString { cReq in
            withIngestProgress(progress) { context, callback in
                lumasway_ingest_copy_json_with_progress(cReq, context, callback, &errPtr)
            }
        }
        guard let raw = takeString(rawPtr), let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(takeError(errPtr))
        }
        return try JSONDecoder().decode(BatchCopyReport.self, from: data)
    }
}

struct KeychainReadError: Error {
    let status: OSStatus

    func message(for lang: AppLanguage) -> String {
        if status == errSecUserCanceled || status == errSecAuthFailed {
            return lang == .zhCN
                ? "钥匙串未授权读取已存的 API Key。请重试，并在系统弹窗中允许弄影访问。"
                : "Keychain access was declined. Retry and allow LumaSway to read the saved API key."
        }
        return lang == .zhCN
            ? "无法读取钥匙串中的 API Key（\(status)）。请确认钥匙串已解锁后重试。"
            : "Could not read the API key from Keychain (\(status)). Check that the keychain is unlocked and retry."
    }
}

public enum KeychainVault {
    private static let service = "com.lumasway.byok"

    public static func sanitizeKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func accountIdentifier(forProvider provider: String, endpoint: String) -> String {
        "\(provider.lowercased())|\(endpoint.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    /// Builds a strictly local, non-iCloud-synced Keychain query scoped to (provider, endpoint).
    static func baseQuery(provider: String, endpoint: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountIdentifier(forProvider: provider, endpoint: endpoint),
            kSecAttrSynchronizable as String: kCFBooleanFalse!,
        ]
    }

    /// Builds local-only insert attributes (never uploaded or synced to iCloud; readable only when unlocked).
    static func insertAttributes(keyData: Data, provider: String, endpoint: String) -> [String: Any] {
        var attrs = baseQuery(provider: provider, endpoint: endpoint)
        attrs[kSecValueData as String] = keyData
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return attrs
    }

    public static func saveKey(_ key: String, forProvider provider: String, endpoint: String) -> Bool {
        let clean = sanitizeKey(key)
        guard !clean.isEmpty, let data = clean.data(using: .utf8) else { return false }
        let query = baseQuery(provider: provider, endpoint: endpoint)
        let values: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        let insert = insertAttributes(keyData: data, provider: provider, endpoint: endpoint)
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }

    public static func hasKey(forProvider provider: String, endpoint: String) -> Bool {
        // Settings needs only the presence of the item, never permission to read its secret.
        let context = LAContext()
        context.interactionNotAllowed = true
        var query = baseQuery(provider: provider, endpoint: endpoint)
        query[kSecUseAuthenticationContext as String] = context
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnAttributes as String] = true
        var attributes: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &attributes)
        // A protected item may need the user's approval when it is actually read.
        // Keep the connection available without prompting during startup.
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    public static func removeKey(forProvider provider: String, endpoint: String) -> Bool {
        let status = SecItemDelete(baseQuery(provider: provider, endpoint: endpoint) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    public static func loadKey(forProvider provider: String, endpoint: String) -> String? {
        try? readKey(forProvider: provider, endpoint: endpoint)
    }

    static func readKey(forProvider provider: String, endpoint: String) throws -> String? {
        var query = baseQuery(provider: provider, endpoint: endpoint)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainReadError(status: status) }
        guard let data = result as? Data, let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { throw KeychainReadError(status: errSecDecode) }
        return key
    }
}

/// An OAuth item is one atomic Keychain value. The space in the prefix makes
/// it invalid as a raw bearer token, including on older app versions.
struct HFLogin: Codable, Equatable, Sendable {
    enum Failure: Error {
        case signIn, retry, invalid
        func message(_ language: AppLanguage) -> String {
            if case .retry = self {
                return language == .zhCN ? "暂时无法续期，请稍后重试。已保留原登录。" : "Could not renew access. Your saved login is intact. Try again later."
            }
            return language == .zhCN ? "登录已失效，请在设置中重新授权。" : "Your login is no longer valid. Sign in again in Settings."
        }
    }
    private static let prefix = "LumaSway-HF/1 "
    let client: String
    let access: String
    let refresh: String?
    let expires: UInt64?

    init(client: String, result: RustSession.PrivateDeviceGrant) throws {
        guard result.status == "authorized", let access = result.accessToken else { throw Failure.signIn }
        self.client = client
        self.access = access
        self.refresh = result.refreshToken
        self.expires = result.expiresAt
        try validate()
    }

    private func validate() throws {
        guard RustSession.validPublicClientID(client),
              [access, refresh].compactMap({ $0 }).allSatisfy({
                  (1...8192).contains($0.utf8.count) && $0.utf8.allSatisfy { (33...126).contains($0) }
              }) else { throw Failure.invalid }
    }

    func encoded() throws -> String {
        Self.prefix + (try JSONEncoder().encode(self)).base64EncodedString()
    }

    static func stored(_ raw: String, provider: String, endpoint: String) throws -> Self? {
        guard raw.hasPrefix(prefix) else { return nil }
        guard provider == "huggingface", endpoint == "https://router.huggingface.co/v1",
              let data = Data(base64Encoded: String(raw.dropFirst(prefix.count))),
              let login = try? JSONDecoder().decode(Self.self, from: data) else { throw Failure.invalid }
        try login.validate()
        return login
    }

    typealias Renew = @Sendable (String, String) throws -> RustSession.PrivateDeviceGrant

    func current(now: UInt64 = UInt64(Date().timeIntervalSince1970),
                 renew: Renew = RustSession.refreshHFLogin) throws -> Self {
        guard let expires, expires <= now + 60 else { return self }
        guard let refresh else {
            guard expires > now else { throw Failure.signIn }
            return self
        }
        let grant: RustSession.PrivateDeviceGrant
        do { grant = try renew(client, refresh) }
        catch { throw Failure.retry }
        return try Self(client: client, result: grant)
    }
}
