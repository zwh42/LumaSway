import Foundation

struct SnapshotRequest: Encodable, Sendable {
    let project: String
    let action: String
    var revision: UInt64?
    var name: String?
    var baseRevision: UInt64?
    var requestId: String?

    struct Response: Decodable {
        let names: [String: String]
        let committedRevision: UInt64?
        let replayed: Bool?
    }
}

enum StudioReference: Equatable {
    case revision(RevisionRecord)
    case file(URL)
}
