import Foundation

struct StyleProfile: Codable, Sendable {
    struct Band: Codable, Sendable {
        let p25, p50, p75: Double
    }
    let version, count: Int
    let median, spread, chroma, warm, cool: Band
}

struct LookPreference: Codable, Sendable {
    let order: [String]
    let reason: String
}

struct StyleRequest: Encodable, Sendable {
    var presets: [String]
    var references: [String] = []
    var series: [String] = []
    var profile: StyleProfile?
    var preference: LookPreference?
}

struct SelectionQuality: Decodable, Sendable {
    let coverage, ambiguous: Double
    let skip: String?
    func explanation(_ zh: Bool) -> String? {
        switch skip {
        case "tooSmall": zh ? "选区太小" : "Selection too small"
        case "tooLarge": zh ? "选区几乎覆盖全图" : "Selection covers almost the whole photo"
        case "uncertain": zh ? "半透明区域过多" : "Too much uncertain coverage"
        default: nil
        }
    }
}

struct StyleReview: Decodable, Sendable {
    struct Detail: Decodable, Sendable {
        let shadows, highlights, inside, outside: Double?
    }
    struct Measure: Decodable, Sendable {
        let median, spread, chroma, warm, cool, white, black, saturated: Double
        let detail: Detail
    }
    struct Fit: Decodable, Sendable, Identifiable {
        let id: String
        let cautions: [String]
    }
    struct Candidate: Decodable, Sendable, Identifiable {
        let id: String
        let strength: Double
        let after: Measure
        let reasons, risks: [String]
        let outside: [String]?
        let plan: EditPlanPayload
    }
    struct SeriesItem: Decodable, Sendable {
        let index: Int
        let outside: [String]
    }
    let series: [SeriesItem]
    let assetId, classification: String
    let baseRevision: UInt64
    let before: Measure
    let mask: SelectionQuality?
    let fits: [Fit]
    let candidates: [Candidate]
    let profile: StyleProfile?
    let outside: [String]?
    let preference: LookPreference?

    func matches(_ project: ProjectInspect) -> Bool {
        project.assetId == assetId && project.currentRevision == baseRevision
    }
}
