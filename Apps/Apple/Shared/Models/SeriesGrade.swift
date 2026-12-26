import Foundation
import CryptoKit

struct SeriesRequest: Codable, Sendable {
    var action = "plan"
    var reference: String?
    var targets: [String]?
    var batchId: String?
    var locks: [String]?
    var matchCell: Int?
    var previews: Bool?
    var entries: [Entry]?

    struct Entry: Codable, Sendable, Equatable {
        let project, sha256: String
        let plan: EditPlanPayload
    }
}

struct SeriesReport: Decodable, Sendable {
    let referenceRevision: UInt64?
    let referenceAssetId: String?
    let rows: [Row]

    struct Row: Decodable, Sendable {
        let project, status: String
        let entry: SeriesRequest.Entry?
        let beforeJpeg, afterJpeg, exposure, error: String?
        let deltaBefore, deltaStyle, deltaAfter: Double?
        let revision: UInt64?
    }
}

// Store only the last confirmed entries for this representative. A restart
// reuses the exact request IDs, even if only some projects committed.
struct SeriesJournal {
    let file: URL

    init(reference: String, root: URL = .applicationSupportDirectory) {
        let key = SHA256.hash(data: Data(reference.utf8)).map { String(format: "%02x", $0) }.joined()
        file = root.appending(path: "LumaSway/Series/\(key).json")
    }

    func save(_ entries: [SeriesRequest.Entry]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: file, options: .atomic)
    }

    func read() throws -> [SeriesRequest.Entry] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try JSONDecoder().decode([SeriesRequest.Entry].self, from: Data(contentsOf: file))
    }
}
