import Foundation
import CryptoKit

/// A local, read-only record of the last proposal. Never restore the prompt,
/// an executable plan, file paths, model output, or reference images.
struct AgentStepRecord: Codable, Equatable, Sendable {
    struct Step: Codable, Equatable, Identifiable, Sendable {
        let id: String
        let before: String
        let after: String
    }

    let steps: [Step]
    let applied: Bool

    init(changes: [RecipeChangePayload], applied: Bool) {
        self.applied = applied
        steps = changes.compactMap { change in
            guard !change.id.hasPrefix("metadata."), !change.id.hasPrefix("export.") else { return nil }
            func display(_ value: JSONValue) -> String {
                switch value {
                case .number, .bool, .array: value.shortDisplay
                default: "—"
                }
            }
            return Step(id: change.id, before: display(change.before), after: display(change.after))
        }
    }

    private static func key(_ project: ProjectInspect) -> String {
        let url = URL(fileURLWithPath: project.projectPath).standardizedFileURL
        #if os(iOS)
        let location = url.lastPathComponent // The container UUID changes across installations.
        #else
        let location = url.path
        #endif
        let hash = SHA256.hash(data: Data((location + "|" + project.assetId).utf8))
        return "agent.steps.v1." + Data(hash).base64EncodedString()
    }

    static func read(_ project: ProjectInspect) -> Self? {
        guard let data = UserDefaults.standard.data(forKey: key(project)) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static func write(_ record: Self?, for project: ProjectInspect) {
        let name = key(project)
        guard let record, !record.steps.isEmpty, let data = try? JSONEncoder().encode(record) else {
            UserDefaults.standard.removeObject(forKey: name)
            return
        }
        UserDefaults.standard.set(data, forKey: name)
    }
}


public enum AppLanguage: String, CaseIterable, Sendable, Identifiable {
    case zhCN = "zh-CN"
    case en = "en"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .zhCN: "中文"
        case .en: "EN"
        }
    }
}

public enum InspectorTab: String, CaseIterable, Sendable, Identifiable {
    case basic
    case pro
    case presets
    case color
    case curves
    case geometry
    case analysis
    case history

    public var id: String { rawValue }
}

public enum AnalysisDisplayMode: String, CaseIterable, Sendable, Identifiable {
    case current
    case reference
    case compare

    public var id: String { rawValue }
}

public enum BroadcastScopeKind: String, CaseIterable, Sendable, Identifiable {
    case waveform
    case parade
    case vectorscope

    public var id: String { rawValue }
}

public enum HslBandKey: String, CaseIterable, Sendable, Identifiable {
    case red, orange, yellow, green, aqua, blue, purple, magenta
    public var id: String { rawValue }

    public func label(for lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.red, .zhCN): "红"
        case (.orange, .zhCN): "橙"
        case (.yellow, .zhCN): "黄"
        case (.green, .zhCN): "绿"
        case (.aqua, .zhCN): "青"
        case (.blue, .zhCN): "蓝"
        case (.purple, .zhCN): "紫"
        case (.magenta, .zhCN): "品红"
        case (.red, .en): "Red"
        case (.orange, .en): "Orange"
        case (.yellow, .en): "Yellow"
        case (.green, .en): "Green"
        case (.aqua, .en): "Aqua"
        case (.blue, .en): "Blue"
        case (.purple, .en): "Purple"
        case (.magenta, .en): "Magenta"
        }
    }
}

public enum CurveChannel: String, CaseIterable, Sendable, Identifiable {
    case master, red, green, blue
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .master: "RGB"
        case .red: "R"
        case .green: "G"
        case .blue: "B"
        }
    }

    public var controlId: String {
        switch self {
        case .master: "curve.master"
        case .red: "curve.red"
        case .green: "curve.green"
        case .blue: "curve.blue"
        }
    }
}

public enum GradingZone: String, CaseIterable, Sendable, Identifiable {
    case shadows, midtones, highlights
    public var id: String { rawValue }

    public func label(for lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.shadows, .zhCN): "阴影"
        case (.midtones, .zhCN): "中间调"
        case (.highlights, .zhCN): "高光"
        case (.shadows, .en): "Shadows"
        case (.midtones, .en): "Midtones"
        case (.highlights, .en): "Highlights"
        }
    }
}

public struct LocalizedText: Codable, Equatable, Sendable {
    public let en: String
    public let zhCn: String

    public func text(for lang: AppLanguage) -> String {
        switch lang {
        case .zhCN: zhCn
        case .en: en
        }
    }
}

public struct StyleSource: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(author)-\(title)" }
    public let author: String
    public let title: String
    public let url: String
}

public struct ControlSpec: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let group: String
    public let level: String
    public let label: LocalizedText
    public let plainLabel: LocalizedText
    public let hint: LocalizedText
    public let lowLabel: LocalizedText?
    public let highLabel: LocalizedText?
    public let unit: String
    public let kind: String
    public let applicability: String
    public let interpolation: String
    public let min: Double?
    public let max: Double?
    public let step: Double?
    public let defaultValue: JSONValue?
    public let renderOrder: UInt32
}

public struct EditOperationPayload: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(op)-\(controlId)" }
    public let op: String
    public let controlId: String
    public let value: JSONValue?
    public let reason: String?

    enum CodingKeys: String, CodingKey {
        case op
        case controlId = "id"
        case value
        case reason
    }

    public init(op: String, id: String, value: JSONValue? = nil, reason: String? = nil) {
        self.op = op
        self.controlId = id
        self.value = value
        self.reason = reason
    }
}

public struct SmartPreset: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let category: String
    public let name: LocalizedText
    public let description: LocalizedText
    public let tags: [String]
    public let guidance: String
    public let pitfalls: String
    public let sources: [StyleSource]
    public let operations: [EditOperationPayload]
}

public enum JSONValue: Codable, Equatable, Sendable {
    case number(Double)
    case string(String)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let d = try? container.decode(Double.self) {
            self = .number(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .number(let d): try container.encode(d)
        case .string(let s): try container.encode(s)
        case .bool(let b): try container.encode(b)
        case .array(let a): try container.encode(a)
        case .object(let o): try container.encode(o)
        case .null: try container.encodeNil()
        }
    }

    public var shortDisplay: String {
        switch self {
        case .number(let d):
            if abs(d.rounded() - d) < 1e-3 {
                return String(format: "%+.0f", d)
            }
            return String(format: "%+.2f", d)
        case .string(let s): return s
        case .bool(let b): return b ? "On" : "Off"
        case .array(let a): return "\(a.count) pts"
        case .object(let fields):
            if fields.isEmpty { return "—" }
            if case .string(let hash) = fields["sha256"] {
                let prefix = String(hash.prefix(8))
                if case .number(let strength) = fields["strength"] {
                    return prefix + " · " + strength.formatted(.percent.precision(.fractionLength(0...1)))
                }
                return fields["inverted"] == .bool(true) ? "1 − " + prefix : prefix
            }
            return fields.keys.sorted().compactMap { key in
                guard let value = fields[key] else { return nil }
                if case .number(let number) = value {
                    return key + " " + number.formatted(.number.precision(.fractionLength(0...4)))
                }
                return key + " " + value.shortDisplay
            }.joined(separator: " · ")
        case .null: return "Reset"
        }
    }
}

public struct SchemaDocument: Codable, Sendable {
    public let schemaVersion: UInt32
    public let renderVersion: UInt32
    public let controls: [ControlSpec]
    public let presets: [SmartPreset]
    let photoSkills: [PhotoSkill]
}

public struct ProviderPreset: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let vendor: String?
    public let displayName: LocalizedText
    public let category: String?
    public let region: String
    public let `protocol`: String?
    public let authMethod: String?
    public let baseUrl: String
    public let defaultModel: String
    public let envVar: String
    public let supportsVision: Bool
    public let offline: Bool
    public let policyStatus: String?
    public let policyNote: LocalizedText?
    public let docsUrl: String?
    public let lastVerified: String?

    public var interactivePlan: Bool { category == "codingPlan" }

    public var publicModelList: Bool { ["huggingface", "vercel", "opencode"].contains(id) }

    public var supportsBrowserOAuth: Bool {
        authMethod == "oauthPkceBrowser" || authMethod == "apiKeyOrPkceBrowser"
    }

    public var supportsDeviceOAuth: Bool {
        authMethod == "oauthDeviceCode" || authMethod == "apiKeyOrDeviceCode"
    }

    public var acceptsApiKey: Bool {
        authMethod == nil || authMethod == "apiKey" || authMethod == "apiKeyOrDeviceCode" || authMethod == "apiKeyOrPkceBrowser"
    }
}

public struct ProviderAdvisory: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let vendor: String
    public let title: LocalizedText
    public let policyStatus: String
    public let reason: LocalizedText
    public let recommendedProfile: String
    public let recommendedMode: String
    public let lastVerified: String
}

public struct ProvidersResponse: Codable, Sendable {
    public var mainlandIosProfiles: [String]? = nil
    public let catalogVersion: String?
    public let lastReviewed: String?
    public let providers: [ProviderPreset]
    public let advisories: [ProviderAdvisory]?
}

public struct ProviderAuthStatus: Codable, Identifiable, Equatable, Sendable {
    public var id: String { provider }
    public let provider: String
    public let authenticated: Bool
    public let credentialSource: String?
    public let authKind: String?
    public let expiresAt: UInt64?
    public let expired: Bool
    public let refreshable: Bool
    public let accountHint: String?
}

public struct AuthStatusEnvelope: Codable, Sendable {
    public let authFile: String
    public let statuses: [ProviderAuthStatus]
}

public struct DeviceLoginSession: Codable, Equatable, Sendable {
    public let clientId: String
    public let provider: String
    public let deviceCode: String
    public let userCode: String
    public let verificationUri: String
    public let verificationUriComplete: String?
    public let expiresAt: UInt64
    public var intervalSecs: UInt64
    public let codeVerifier: String?
}

public struct DevicePollOutcome: Codable, Equatable, Sendable {
    public let status: String
    public let intervalSecs: UInt64?
    public let auth: ProviderAuthStatus?
    public let detail: String?
}

public struct TokenUsage: Codable, Equatable, Sendable {
    public let inputTokens: UInt64
    public let outputTokens: UInt64
    public let totalTokens: UInt64
}

public struct DiscoveredModel: Codable, Identifiable, Equatable, Sendable {
    public let declaredImageInput: Bool?
    public let id: String
    public let supportsVision: Bool
}

public struct LocalRuntimeDiscovery: Codable, Identifiable, Equatable, Sendable {
    public var id: String { provider }
    public let provider: String
    public let baseUrl: String
    public let running: Bool
    public let models: [DiscoveredModel]
}

public struct ProviderConfigPreview: Codable, Equatable, Sendable {
    public let resolvedEndpoint: String
    public let keyHint: LocalizedText?
}

public struct ProviderTestResult: Codable, Equatable, Sendable {
    public let provider: String
    public let `protocol`: String
    public let baseUrl: String
    public let resolvedEndpoint: String?
    public let model: String
    public let authSource: String
    public let ok: Bool
    public let httpStatus: UInt16
    public let latencyMs: UInt64
    public let discoveredModels: [String]
    public let discoveredModelsDetail: [DiscoveredModel]?
    public let note: String
}

public struct LicensesResponse: Codable, Sendable {
    public let projectLicense: String
    public let notices: String
}

public struct CropRect: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public static let identity = CropRect(x: 0, y: 0, width: 1, height: 1)
}

public struct MaskRef: Codable, Equatable, Sendable {
    public var sha256: String
    public var inverted: Bool
}

public struct MaskRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: String { sha256 }
    public let sha256: String
    public let name: String
    public let relativePath: String
    public let width: Int
    public let height: Int
}

public struct LearnedLook: Codable, Equatable, Sendable {
    public let operations: [EditOperationPayload]
    public let summary: String
    public let warnings: [String]
    public let errorBefore: Double?
    public let errorAfter: Double?
}

public struct ImportedPreset: Codable, Equatable, Sendable {
    // The Camera Raw absolute and incremental WB controls apply to different input types.
    public struct Alternate: Codable, Equatable, Sendable {
        public let raw: Bool
        public let operations: [EditOperationPayload]
        public let skipped: [String]
        public let warnings: [String]
    }
    public let alternate: Alternate?
    var creator: String? = nil
    public let format: String
    public let operations: [EditOperationPayload]
    public let skipped: [String]
    public let warnings: [String]
}

public struct LutRef: Codable, Equatable, Sendable {
    public var sha256: String
    public var strength: Double
}

public struct HslBand: Codable, Equatable, Sendable {
    public var hue: Double = 0
    public var sat: Double = 0
    public var lum: Double = 0

    public var isModified: Bool {
        abs(hue) > 1e-3 || abs(sat) > 1e-3 || abs(lum) > 1e-3
    }
}

public struct HslMixer: Codable, Equatable, Sendable {
    public var red = HslBand()
    public var orange = HslBand()
    public var yellow = HslBand()
    public var green = HslBand()
    public var aqua = HslBand()
    public var blue = HslBand()
    public var purple = HslBand()
    public var magenta = HslBand()

    public subscript(key: HslBandKey) -> HslBand {
        get {
            switch key {
            case .red: red
            case .orange: orange
            case .yellow: yellow
            case .green: green
            case .aqua: aqua
            case .blue: blue
            case .purple: purple
            case .magenta: magenta
            }
        }
        set {
            switch key {
            case .red: red = newValue
            case .orange: orange = newValue
            case .yellow: yellow = newValue
            case .green: green = newValue
            case .aqua: aqua = newValue
            case .blue: blue = newValue
            case .purple: purple = newValue
            case .magenta: magenta = newValue
            }
        }
    }
}

public struct GradingWheel: Codable, Equatable, Sendable {
    public var hue: Double = 0
    public var sat: Double = 0
}

public struct ColorGrading: Codable, Equatable, Sendable {
    public var shadows = GradingWheel()
    public var midtones = GradingWheel()
    public var highlights = GradingWheel()
    public var balance: Double = 0

    public subscript(zone: GradingZone) -> GradingWheel {
        get {
            switch zone {
            case .shadows: shadows
            case .midtones: midtones
            case .highlights: highlights
            }
        }
        set {
            switch zone {
            case .shadows: shadows = newValue
            case .midtones: midtones = newValue
            case .highlights: highlights = newValue
            }
        }
    }
}

/// Numeric control values mirror the point.1...point.3 operation catalogue.
public struct PointColor: Codable, Equatable, Sendable {
    static let slots = 1...3
    public var red = 255.0
    public var green = 0.0
    public var blue = 0.0
    public var hueRange = 30.0
    public var chromaRange = 0.08
    public var lightnessRange = 0.2
    public var hue = 0.0
    public var chroma = 0.0
    public var lightness = 0.0
    public var enabled = 1.0
}

public struct LensCorrections: Codable, Equatable, Sendable {
    public var vignette = 0.0
    public var distortion = 0.0
    public var horizontal = 0.0
    public var vertical = 0.0
}

struct RepairSpot: Codable, Equatable, Sendable {
    var x = 0.5, y = 0.5, sourceX = 0.5, sourceY = 0.5, radius = 0.015, opacity = 0.0
}

struct FilmSettings: Codable, Equatable, Sendable {
    var bloom = 0.0
    var halation = 0.0
    var mono = 0.0
    var bands = Array(repeating: 0.0, count: 8)
}

public struct EditRecipe: Codable, Equatable, Sendable {
    var repairs: [RepairSpot]? = nil
    subscript(repair number: Int) -> RepairSpot {
        get {
            guard let repairs, repairs.indices.contains(number - 1) else { return RepairSpot() }
            return repairs[number - 1]
        }
        set {
            guard (1...3).contains(number) else { return }
            var updated = repairs ?? []
            if updated.count != 3 { updated = Array(repeating: RepairSpot(), count: 3) }
            updated[number - 1] = newValue
            repairs = updated.allSatisfy { $0 == RepairSpot() } ? nil : updated
        }
    }
    var film: FilmSettings? = nil
    var filmSettings: FilmSettings {
        get {
            guard let film, film.bands.count == 8 else { return FilmSettings() }
            return film
        }
        set { film = newValue == FilmSettings() ? nil : newValue }
    }
    public var schemaVersion: UInt32
    public var renderVersion: UInt32
    public var lightExposure: Double
    public var lightContrast: Double
    public var lightHighlights: Double
    public var lightShadows: Double
    public var lightWhites: Double
    public var lightBlacks: Double
    public var lightDehaze: Double
    public var lightRolloff: Double? = nil
    public var rolloffAmount: Double {
        get { lightRolloff ?? 0 }
        set { lightRolloff = newValue == 0 ? nil : newValue }
    }
    public var wbKelvin: Double?
    public var wbTint: Double?
    public var colorWarmth: Double
    public var colorTint: Double
    public var colorVibrance: Double
    public var colorSaturation: Double
    public var hsl: HslMixer
    public var pointColors: [PointColor]? = nil

    /// Omit default points so existing projects retain their original representation.
    subscript(point slot: Int) -> PointColor {
        get {
            guard let pointColors, pointColors.indices.contains(slot - 1) else { return PointColor() }
            return pointColors[slot - 1]
        }
        set {
            guard PointColor.slots.contains(slot) else { return }
            var points = PointColor.slots.map { self[point: $0] }
            points[slot - 1] = newValue
            pointColors = points.allSatisfy { $0 == PointColor() } ? nil : points
        }
    }

    public var grading: ColorGrading
    public var curveMaster: [[Double]]
    public var curveRed: [[Double]]
    public var curveGreen: [[Double]]
    public var curveBlue: [[Double]]
    public var detailClarity: Double
    public var detailTexture: Double
    public var detailSharpness: Double
    public var detailDenoise: Double
    public var detailWaveletDenoise: Double? = nil
    public var detailBandTexture: Double? = nil
    var waveletAmount: Double {
        get { detailWaveletDenoise ?? 0 }
        set { detailWaveletDenoise = newValue == 0 ? nil : newValue }
    }
    var bandAmount: Double {
        get { detailBandTexture ?? 0 }
        set { detailBandTexture = newValue == 0 ? nil : newValue }
    }
    public var effectsVignette: Double
    public var effectsGrain: Double
    public var effectsFade: Double
    public var lookLut: LutRef?
    public var lookMask: MaskRef? = nil
    public var localLayers: [LocalAdjustmentLayer]? = nil
    var frame: PhotoFrame? = nil
    public var lens: LensCorrections? = nil
    public var optics: LensCorrections {
        get { lens ?? LensCorrections() }
        set { lens = newValue == LensCorrections() ? nil : newValue }
    }
    public var geometryRotate90: UInt16
    public var geometryStraighten: Double
    public var geometryFlipH: Bool
    public var geometryFlipV: Bool
    public var metadataExif: [String: String]? = nil
    public var geometryCrop: CropRect

    public static let neutral = EditRecipe(
        schemaVersion: 1,
        renderVersion: 3,
        lightExposure: 0,
        lightContrast: 0,
        lightHighlights: 0,
        lightShadows: 0,
        lightWhites: 0,
        lightBlacks: 0,
        lightDehaze: 0,
        wbKelvin: nil,
        wbTint: nil,
        colorWarmth: 0,
        colorTint: 0,
        colorVibrance: 0,
        colorSaturation: 0,
        hsl: HslMixer(),
        grading: ColorGrading(),
        curveMaster: [[0, 0], [1, 1]],
        curveRed: [[0, 0], [1, 1]],
        curveGreen: [[0, 0], [1, 1]],
        curveBlue: [[0, 0], [1, 1]],
        detailClarity: 0,
        detailTexture: 0,
        detailSharpness: 0,
        detailDenoise: 0,
        effectsVignette: 0,
        effectsGrain: 0,
        effectsFade: 0,
        lookLut: nil,
        geometryRotate90: 0,
        geometryStraighten: 0,
        geometryFlipH: false,
        geometryFlipV: false,
        geometryCrop: .identity
    )

    public subscript(channel: CurveChannel) -> [[Double]] {
        get {
            switch channel {
            case .master: curveMaster
            case .red: curveRed
            case .green: curveGreen
            case .blue: curveBlue
            }
        }
        set {
            switch channel {
            case .master: curveMaster = newValue
            case .red: curveRed = newValue
            case .green: curveGreen = newValue
            case .blue: curveBlue = newValue
            }
        }
    }
}

public struct LutRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: String { sha256 }
    public let sha256: String
    public let name: String
    public let title: String?
    public let size: Int
    public let relativePath: String
}

public struct ProjectInspect: Codable, Equatable, Sendable {
    public let projectPath: String
    public let formatVersion: UInt32
    public let readOnly: Bool
    public let assetId: String
    public let originalPath: String
    public let originalSha256: String
    public let originalAvailable: Bool
    public let portable: Bool
    public let classification: String
    public let decoder: String
    public let width: UInt32
    public let height: UInt32
    public let currentRevision: UInt64
    public let canUndo: Bool
    public let canRedo: Bool
    public let recipe: EditRecipe
    public let luts: [LutRecord]
    public let masks: [MaskRecord]

    public var isRaw: Bool {
        classification == "mosaicRaw" || classification == "linearRaw"
    }
}

public struct DiagnosisItem: Codable, Identifiable, Equatable, Sendable {
    public var id: String { code }
    public let code: String
    public let severity: String
    public let message: LocalizedText
    public let suggestedControl: String
    public let suggestedDirection: String
}

public struct ImageStats: Codable, Equatable, Sendable {
    public let width: UInt32
    public let height: UInt32
    public let histogramLuma16: [Float]
    public let histogramLuma32: [Float]
    public let histogramR32: [Float]
    public let histogramG32: [Float]
    public let histogramB32: [Float]
    public let lumaP05: Float
    public let lumaP25: Float
    public let lumaP50: Float
    public let lumaP75: Float
    public let lumaP95: Float
    public let shadowClipRatio: Float
    public let highlightClipRatio: Float
    public let meanSrgb: [Float]
    public let diagnoses: [DiagnosisItem]
}

public struct RevisionRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: UInt64 { revision }
    public let revision: UInt64
    public let parentRevision: UInt64?
    public let timestampUnix: UInt64
    public let kind: String
    public let requestId: String
    public let summary: String?
    public let recipe: EditRecipe
}

public struct SessionInspectEnvelope: Codable, Sendable {
    public let project: ProjectInspect
    public let stats: ImageStats?
    public let controlValues: [String: JSONValue]?
    public let history: [RevisionRecord]
}

public struct EditPlanPayload: Codable, Equatable, Sendable {
    public let schemaVersion: UInt32
    public let assetId: String
    public let baseRevision: UInt64
    public let requestId: String
    public let summary: String?
    public let intentUnderstanding: String?
    public let operations: [EditOperationPayload]
}

public struct RecipeChangePayload: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let before: JSONValue
    public let after: JSONValue
    public let reason: String?
}

public struct PreviewPlanResult: Codable, Sendable {
    public let recipe: EditRecipe
    public let changes: [RecipeChangePayload]
}

public struct ApplyPlanResult: Codable, Sendable {
    public let applied: Bool
    public let dryRun: Bool
    public let idempotentReplay: Bool
    public let committedRevision: UInt64
    public let currentRevision: UInt64
    public let changes: [RecipeChangePayload]
    public let recipe: EditRecipe
}

public struct KnowledgeCitation: Codable, Equatable, Sendable, Identifiable {
    public var id: String { styleId }
    public let styleId: String
    public let styleName: LocalizedText
    public let sources: [StyleSource]
}

public struct ReferenceDirection: Codable, Equatable, Identifiable, Sendable {
    public enum Direction: String, Codable, Sendable { case increase, decrease }
    public let id: String
    public let direction: Direction
    public let reason: String
    public let previewed: Bool

    func title(_ name: String, language: AppLanguage) -> String {
        let up = direction == .increase
        let verb = language == .zhCN ? (up ? "调高" : "调低") : (up ? "Increase " : "Decrease ")
        return (up ? "↑ " : "↓ ") + verb + name
    }
}

public struct AiPlanResponse: Codable, Sendable {
    public let directions: [ReferenceDirection]?
    public let provider: String
    public let model: String
    public let inputMode: String
    public let sentImageBytes: Int
    public let usage: TokenUsage?
    public let intentUnderstanding: String
    public let knowledgeReferences: [KnowledgeCitation]
    public let plan: EditPlanPayload
}

public struct ExportReport: Codable, Sendable {
    public let outPath: String
    public let format: String
    public let width: UInt32
    public let height: UInt32
    public let colorSpace: String
    public let bytesWritten: UInt64
}

public enum ProposalStatus: Equatable, Sendable {
    case advice
    case staged
    case applied(revision: UInt64)
    case discarded
}

public struct AgentTurn: Identifiable, Equatable, Sendable {
    public let id: String
    public let userPrompt: String
    public let providerLabel: String
    public let intentUnderstanding: String
    public let summary: String
    public let citations: [KnowledgeCitation]
    public let plan: EditPlanPayload
    public var enabledOperationIds: Set<String>
    public var strength: Double
    public var status: ProposalStatus
    public var appliedRecipe: EditRecipe?
    public let usage: TokenUsage?
    public let streamedOutput: String
    public let directions: [ReferenceDirection]

    public init(
        id: String,
        userPrompt: String,
        providerLabel: String,
        intentUnderstanding: String,
        summary: String,
        citations: [KnowledgeCitation],
        plan: EditPlanPayload,
        enabledOperationIds: Set<String>,
        strength: Double,
        status: ProposalStatus,
        usage: TokenUsage? = nil,
        directions: [ReferenceDirection] = [],
        streamedOutput: String = ""
    ) {
        self.id = id
        self.userPrompt = userPrompt
        self.providerLabel = providerLabel
        self.intentUnderstanding = intentUnderstanding
        self.summary = summary
        self.citations = citations
        self.plan = plan
        self.enabledOperationIds = enabledOperationIds
        self.strength = strength
        self.status = status
        self.usage = usage
        self.directions = directions
        self.streamedOutput = streamedOutput
    }
}

// MARK: - Photographic Analysis, Scopes & Reference Comparison

public struct TonalAnalysisData: Codable, Equatable, Sendable {
    public let zones: [Float]
    public let key: String
    public let contrast: String
    public let isFullRange: Bool
    public let label: LocalizedText
    public let description: LocalizedText
    public let meanLuma: Float
    public let medianLuma: Float
    public let stdLuma: Float
    public let lumaP01: Float
    public let lumaP99: Float
    public let lumaSpan: Float
    public let overClipRatio: Float
    public let underClipRatio: Float
    public let warmthScore: Float
    public let approxCctKelvin: UInt32?
}

public struct PaletteSwatchData: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(hex)-\(role)-\(Int(weight * 1000))" }
    public let hex: String
    public let srgb: [Float]
    public let hsl: [Float]
    public let weight: Float
    public let isAccent: Bool
    public let role: String
}

public struct ColorHarmonyData: Codable, Equatable, Sendable {
    public let kind: String
    public let score: Float
    public let keyHues: [Float]
    public let label: LocalizedText
    public let description: LocalizedText
    public let chromaticRatio: Float
    public let meanHueDegrees: Float?
    public let hueHist36: [Float]
    public let satHist20: [Float]
    public let meanSaturation: Float
    public let saturationStd: Float
}

public struct ZoneBiasEntryData: Codable, Equatable, Sendable {
    public let share: Float
    public let hex: String
    public let labD65: [Double]
    public let chromaSpread: Float
    public let castLabel: LocalizedText
}

public struct ZoneColorBiasData: Codable, Equatable, Sendable {
    public let shadows: ZoneBiasEntryData?
    public let midtones: ZoneBiasEntryData?
    public let highlights: ZoneBiasEntryData?
    public let overall: ZoneBiasEntryData
    public let splitToneDistance: Float
}

public struct RadarAxisData: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let label: LocalizedText
    public let value: UInt8
}

public struct SkinToneAnalysisData: Codable, Equatable, Sendable {
    public let pixelRatio: Float
    public let hex: String
    public let labD65: [Double]
    public let hueDegrees: Float
    public let saturation: Float
    public let value: Float
    public let inNaturalRange: Bool
    public let note: LocalizedText
}

struct ColorLayout: Codable, Equatable, Sendable {
    struct Accent: Codable, Equatable, Sendable {
        let center: [Double]
        let areaRatio: Double
        let hueDegrees: Int
        let touchesBorder: Bool
    }
    struct Advice: Codable, Equatable, Sendable {
        let intent, evidence: String
        let edit, nextShot: LocalizedText
        let operation: EditOperationPayload?
    }
    let version: Int
    let warmRatio, coolRatio, borderBrightRatio, interiorBrightRatio: Double
    let warmGrid, coolGrid: [Double]
    let accents: [Accent]
    let advice: [Advice]
}

public struct CompositionAnalysisData: Codable, Equatable, Sendable {
    let colorLayout: ColorLayout?
    public let edgeDensity: Float
    public let orientations12: [Float]
    public let dominantAngleDegrees: UInt16
    public let horizonAngleDegrees: Float?
    public let horizonConfidence: Float
    public let visualCenter: [Float]
    public let thirdsDistance: Float
    public let nearRuleOfThirds: Bool
    public let horizontalSymmetry: Float
    public let brightnessGrid3x3: [Float]
    public let centerLuma: Float
    public let edgeLuma: Float
    public let sharpnessScore: Float
    public let noiseSigma: Float
}

public struct PhotoAnalysisData: Codable, Equatable, Sendable {
    public let width: UInt32
    public let height: UInt32
    public let classification: String
    public let decoder: String
    public let tonal: TonalAnalysisData
    public let palette: [PaletteSwatchData]
    public let harmony: ColorHarmonyData
    public let zoneBias: ZoneColorBiasData
    public let radar: [RadarAxisData]
    public let skin: SkinToneAnalysisData?
    public let composition: CompositionAnalysisData
}

public struct BroadcastScopesData: Codable, Equatable, Sendable {
    public let waveformCols: UInt16
    public let waveformBins: UInt16
    public let lumaWaveformB64: String
    public let paradeCols: UInt16
    public let paradeBins: UInt16
    public let paradeRB64: String
    public let paradeGB64: String
    public let paradeBB64: String
    public let vectorscopeSize: UInt16
    public let vectorscopeB64: String
    public let skinLineDegrees: Float
}

public struct RadarDeltaData: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let label: LocalizedText
    public let current: UInt8
    public let reference: UInt8
    public let delta: Int16
}

public struct ZoneBiasDeltaData: Codable, Equatable, Sendable, Identifiable {
    public var id: String { zone }
    public let zone: String
    public let deltaL: Double
    public let deltaA: Double
    public let deltaB: Double
    public let deltaE2000: Double
}

public struct PhotoAnalysisDiffData: Codable, Equatable, Sendable {
    public let meanLumaDelta: Float
    public let lumaSpanDelta: Float
    public let warmthDelta: Float
    public let splitToneDelta: Float
    public let tonalKeyMatches: Bool
    public let harmonyMatches: Bool
    public let radarDeltas: [RadarDeltaData]
    public let zoneDeltas: [ZoneBiasDeltaData]
    public let skinDeltaE2000: Double?
    public let skinHueDelta: Float?
    public let highlights: [LocalizedText]
}

public struct SessionAnalyzeEnvelope: Codable, Equatable, Sendable {
    public let analysis: PhotoAnalysisData
    public let scopes: BroadcastScopesData?
}

public struct ReferenceCompareEnvelope: Codable, Equatable, Sendable {
    public let current: PhotoAnalysisData
    public let reference: PhotoAnalysisData
    public let currentScopes: BroadcastScopesData?
    public let referenceScopes: BroadcastScopesData?
    public let diff: PhotoAnalysisDiffData
}
