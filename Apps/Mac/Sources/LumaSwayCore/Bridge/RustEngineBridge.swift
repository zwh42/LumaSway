import CLumaSway
import CoreGraphics
import Foundation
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

public struct AgentPlanFailure: Error, Sendable {
    public let exitCode: Int32
    public let httpStatus: UInt16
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

    public static func loadProviders() throws -> [ProviderPreset] {
        guard let raw = takeString(lumasway_providers_json()),
              let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError("Failed to read provider presets")
        }
        return try JSONDecoder().decode(ProvidersResponse.self, from: data).providers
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

    public func inspect(includeStats: Bool = true) throws -> SessionInspectEnvelope {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        var errPtr: UnsafeMutablePointer<CChar>?
        guard let raw = Self.takeString(lumasway_session_inspect_json(handle, includeStats, &errPtr)),
              let data = raw.data(using: .utf8) else {
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        return try JSONDecoder().decode(SessionInspectEnvelope.self, from: data)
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
        sendPreview: Bool,
        prompt: String,
        requestId: String,
        expectedAssetId: String? = nil,
        expectedRevision: UInt64? = nil,
        classifyFailures: Bool = false
    ) throws -> AiPlanResponse {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        struct Req: Encodable {
            let profile: String
            let model: String?
            let baseUrl: String?
            let apiKey: String?
            let sendPreview: Bool
            let prompt: String
            let requestId: String
            let expectedAssetId: String?
            let expectedRevision: UInt64?
        }
        let body = Req(
            profile: profile,
            model: model?.isEmpty == true ? nil : model,
            baseUrl: baseUrl?.isEmpty == true ? nil : baseUrl,
            apiKey: apiKey?.isEmpty == true ? nil : apiKey,
            sendPreview: sendPreview,
            prompt: prompt,
            requestId: requestId,
            expectedAssetId: expectedAssetId,
            expectedRevision: expectedRevision
        )
        let encoded = try JSONEncoder().encode(body)
        let jsonStr = String(decoding: encoded, as: UTF8.self)
        var errPtr: UnsafeMutablePointer<CChar>?
        var failure = LumaSwayAiFailure(exit_code: 0, http_status: 0)
        let rawPtr = jsonStr.withCString { cReq in
            if classifyFailures {
                return lumasway_session_ai_plan_with_status_json(handle, cReq, &failure, &errPtr)
            }
            return lumasway_session_ai_plan_json(handle, cReq, &errPtr)
        }
        guard let raw = Self.takeString(rawPtr), let data = raw.data(using: .utf8) else {
            if classifyFailures, failure.exit_code != 0 {
                if let errPtr { lumasway_string_free(errPtr) }
                throw AgentPlanFailure(exitCode: failure.exit_code, httpStatus: failure.http_status)
            }
            throw BridgeError.rustError(Self.takeError(errPtr))
        }
        return try JSONDecoder().decode(AiPlanResponse.self, from: data)
    }

    public func export(
        to outURL: URL,
        format: String,
        colorSpace: String,
        quality: UInt8,
        maxEdge: UInt32
    ) throws -> ExportReport {
        guard let handle else { throw BridgeError.rustError("Session closed") }
        var errPtr: UnsafeMutablePointer<CChar>?
        let rawPtr = outURL.path.withCString { cOut in
            format.withCString { cFmt in
                colorSpace.withCString { cCs in
                    lumasway_session_export_json(handle, cOut, cFmt, cCs, quality, maxEdge, &errPtr)
                }
            }
        }
        guard let raw = Self.takeString(rawPtr), let data = raw.data(using: .utf8) else {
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
}

public enum KeychainVault {
    private static let service = "com.lumasway.byok"

    public static func saveKey(_ key: String, forProvider provider: String) {
        let account = provider.lowercased()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = key.data(using: .utf8) else {
            return
        }
        var addQuery = query
        addQuery[kSecValueData as String] = data
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    public static func loadKey(forProvider provider: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.lowercased(),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }
}
