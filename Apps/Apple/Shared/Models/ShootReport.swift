import Foundation

struct ShootReviewOptions: Codable, Equatable, Sendable {
    var limit = 30
    var perGroup: Int?
    var locked: [String] = []
    var excluded: [String] = []
    var tags: [String] = []
    var cell: Int?
    var referenceId: String?
    var colorWeight: Int?
}

struct ShootReport: Decodable, Sendable {
    struct Frame: Decodable, Identifiable, Sendable {
        let itemId, source, reason: String
        let tags: [String]
        let quality, detail, noise: Int?
        let alternativeId: String?
        var id: String { itemId }
    }
    struct Alignment: Decodable, Sendable {
        let dx, dy, agreementPct, overlapPct: Int
        let changedCell: Int?
    }
    struct Comparison: Decodable, Sendable {
        let fromCell, toCell, fromDetail, toDetail: Int
    }
    struct Link: Decodable, Sendable {
        let from, to: String
        let similarityPct: Int
        let crossGroup: Bool
        let alignment: Alignment?
        let comparison: Comparison?
    }
    struct Sequence: Decodable, Sendable {
        let kind: String
        let itemIds: [String]
    }
    struct Hit: Decodable, Sendable {
        let itemId: String
        let scorePct, colorPct, layoutPct: Int
    }
    let referenceHits: [Hit]?
    let frames: [Frame]
    let links: [Link]
    let sequences: [Sequence]
    let selectedIds, conflicts: [String]
    let truncated: Bool
}

extension ShootReport {
    private static let labels: [String: String] = [
        "low-key":"低调", "high-key":"高调", "warm":"偏暖", "cool":"偏冷", "warm-accent":"冷底暖色",
        "open-top":"上方留白", "vertical-lines":"竖向边缘", "portrait":"竖幅", "landscape":"横幅",
        "square":"方形", "long-lens":"长焦", "wide-angle":"广角", "clipped":"预览剪切",
        "noisy":"噪声较高", "unknown":"证据不足", "burst":"连拍", "bracket":"包围曝光",
        "panorama":"疑似全景", "focus-stack":"疑似焦点堆栈", "time-lapse":"疑似延时",
        "similar":"相似画面", "locked":"已锁定", "excluded":"已排除", "sequence":"整组复核",
        "filtered":"条件不符", "reserve":"备选", "coverage":"组内首选", "detail":"补充画面",
        "similar-reserve":"相似备选"
    ]

    static func label(_ key: String, zh: Bool) -> String {
        if zh { return Self.labels[key] ?? key }
        switch key {
        case "portrait": return "Vertical format"
        case "landscape": return "Horizontal format"
        case "open-top": return "Open upper third"
        case "detail": return "Additional view"
        case "sequence": return "Review together"
        case "coverage": return "Group pick"
        case "unknown": return "Insufficient evidence"
        case "panorama", "focus-stack", "time-lapse": return "Possible " + key.replacingOccurrences(of: "-", with: " ")
        default: return key.replacingOccurrences(of: "-", with: " ").capitalized
        }
    }
}
