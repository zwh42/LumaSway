import Foundation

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

public enum EditorMode: String, CaseIterable, Sendable, Identifiable {
    case basic
    case pro

    public var id: String { rawValue }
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
    public let renderOrder: UInt32
}

public struct SmartPreset: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: LocalizedText
    public let description: LocalizedText
    public let tags: [String]
    public let operations: [EditOperationPayload]
}

public struct EditOperationPayload: Codable, Equatable, Sendable {
    public let op: String
    public let id: String
    public let value: JSONValue?

    public init(op: String, id: String, value: JSONValue? = nil) {
        self.op = op
        self.id = id
        self.value = value
    }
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
}

public struct SchemaDocument: Codable, Sendable {
    public let schemaVersion: UInt32
    public let renderVersion: UInt32
    public let controls: [ControlSpec]
    public let presets: [SmartPreset]
}

public struct ProviderPreset: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let displayName: LocalizedText
    public let region: String
    public let baseUrl: String
    public let defaultModel: String
    public let envVar: String
    public let supportsVision: Bool
    public let offline: Bool
}

public struct ProvidersResponse: Codable, Sendable {
    public let providers: [ProviderPreset]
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

public struct LutRef: Codable, Equatable, Sendable {
    public var sha256: String
    public var strength: Double
}

public struct EditRecipe: Codable, Equatable, Sendable {
    public var schemaVersion: UInt32
    public var renderVersion: UInt32
    public var lightExposure: Double
    public var lightContrast: Double
    public var lightHighlights: Double
    public var lightShadows: Double
    public var lightWhites: Double
    public var lightBlacks: Double
    public var wbKelvin: Double?
    public var wbTint: Double?
    public var colorWarmth: Double
    public var colorTint: Double
    public var colorVibrance: Double
    public var colorSaturation: Double
    public var curveMaster: [[Double]]
    public var detailSharpness: Double
    public var lookLut: LutRef?
    public var geometryRotate90: UInt16
    public var geometryCrop: CropRect

    public static let neutral = EditRecipe(
        schemaVersion: 1,
        renderVersion: 2,
        lightExposure: 0,
        lightContrast: 0,
        lightHighlights: 0,
        lightShadows: 0,
        lightWhites: 0,
        lightBlacks: 0,
        wbKelvin: nil,
        wbTint: nil,
        colorWarmth: 0,
        colorTint: 0,
        colorVibrance: 0,
        colorSaturation: 0,
        curveMaster: [[0.0, 0.0], [1.0, 1.0]],
        detailSharpness: 0,
        lookLut: nil,
        geometryRotate90: 0,
        geometryCrop: .identity
    )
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
    public let history: [RevisionRecord]
}

public struct EditPlanPayload: Codable, Equatable, Sendable {
    public let schemaVersion: UInt32
    public let assetId: String
    public let baseRevision: UInt64
    public let requestId: String
    public let summary: String?
    public let operations: [EditOperationPayload]
}

public struct RecipeChangePayload: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let before: JSONValue
    public let after: JSONValue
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

public struct AiPlanResponse: Codable, Sendable {
    public let provider: String
    public let model: String
    public let inputMode: String
    public let sentImageBytes: Int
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
