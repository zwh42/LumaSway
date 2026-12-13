import Foundation

/// A compact, in-memory projection of the same allowlisted fields as CLI photo-info.
struct LibraryEXIF: Sendable {
    enum Field: CaseIterable, Sendable {
        case camera, lens, focalLength, aperture, shutter, iso, date, orientation

        func title(_ language: AppLanguage) -> String {
            let zh = language == .zhCN
            switch self {
            case .camera: return zh ? "相机" : "Camera"
            case .lens: return zh ? "镜头" : "Lens"
            case .focalLength: return zh ? "焦距" : "Focal Length"
            case .aperture: return zh ? "光圈" : "Aperture"
            case .shutter: return zh ? "快门" : "Shutter"
            case .iso: return "ISO"
            case .date: return zh ? "照片日期" : "Photo Date"
            case .orientation: return zh ? "画幅方向" : "Orientation"
            }
        }

        func label(_ value: String, _ language: AppLanguage) -> String {
            guard self == .orientation, language == .zhCN else { return value }
            switch value {
            case "Landscape": return "横幅"
            case "Portrait": return "竖幅"
            case "Square": return "正方形"
            default: return value
            }
        }
    }

    typealias Selections = [Field: Set<String>]
    typealias Counts = [Field: [String: Int]]
    typealias Cache = [LibraryDeletion.File: LibraryEXIF]
    let values: [Field: String]
    private let searchable: String

    init(_ metadata: IngestPhotoMetadata) {
        var values: [Field: String] = [:]
        values[.camera] = metadata.cameraModel ?? metadata.cameraMake
        values[.lens] = metadata.lensModel
        values[.iso] = metadata.iso.map { "ISO \($0)" }
        values[.aperture] = metadata.fNumber.map { String(format: "f/%.3g", $0) }
        values[.focalLength] = metadata.focalLengthMm.map { String(format: "%.4g mm", $0) }
        values[.shutter] = metadata.exposureTime
        // A file timestamp is not an EXIF date.
        if metadata.timeSource.hasPrefix("exif-"), !metadata.dateLabel.isEmpty {
            values[.date] = metadata.dateLabel
        }
        if var width = metadata.width, var height = metadata.height, width > 0, height > 0 {
            if (5...8).contains(metadata.orientation ?? 1) { swap(&width, &height) }
            values[.orientation] = width == height ? "Square" : width > height ? "Landscape" : "Portrait"
        }
        self.values = values
        var tokens = Array(values.values)
        for key in [Field.focalLength, .iso] {
            if let token = values[key] { tokens.append(token.replacingOccurrences(of: " ", with: "")) }
        }
        if let make = metadata.cameraMake { tokens.append(make) }
        if let orientation = values[.orientation] { tokens.append(Field.orientation.label(orientation, .zhCN)) }
        searchable = tokens.joined(separator: "\n")
    }

    func contains(_ term: String) -> Bool {
        searchable.localizedStandardContains(term)
    }

    /// Count a field against the other constraints only. This keeps alternative
    /// cameras selectable after choosing the first one, even with a lens filter.
    static func matches(_ record: Self?, selections: Selections, counts: inout Counts) -> Bool {
        guard let record else { return selections.isEmpty }
        var failed: Field?
        for (field, allowed) in selections where record.values[field].map(allowed.contains) != true {
            if failed != nil { return false }
            failed = field
        }
        for (field, value) in record.values where failed == nil || failed == field {
            counts[field, default: [:]][value, default: 0] += 1
        }
        return failed == nil
    }
}

extension LibraryPhoto {
    var exifFile: LibraryDeletion.File? { portableFile ?? sourceFiles.first }
}

/// Match whole subject names, never fragments such as "a" from "landscape".
/// The local classifier only distinguishes these broad topics.
struct LibrarySearchTerm {
    let text: String
    let topic: LibraryTopic?

    init(_ text: String) {
        self.text = text
        topic = Self.topics[text.lowercased()]
    }

    private static let topics: [String: LibraryTopic] = {
        let synonyms: [LibraryTopic: [String]] = [
            .scene(.landscape): ["风景", "景色", "landscape", "scenery"],
            .scene(.street): ["街拍", "街道", "streets", "streetscape"],
            .scene(.architecture): ["建筑物", "楼宇", "building", "buildings"],
            .scene(.people): ["人像", "人群", "person", "portraiture"],
            .scene(.animals): ["animal", "fauna"],
            .scene(.plants): ["植被", "花草", "plant", "flora"],
            .scene(.food): ["食物", "菜肴", "cuisine"],
            .scene(.stillLife): ["still", "life", "still-life"],
            .other: ["未分类"],
            .unavailable: ["unavailable"]
        ]
        var result = [String: LibraryTopic]()
        for topic in LibraryTopic.ordered {
            for keyword in [topic.title(.zhCN), topic.title(.en)] + (synonyms[topic] ?? []) {
                result[keyword.lowercased()] = topic
            }
        }
        return result
    }()
}
