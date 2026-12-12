import Foundation
import Observation

public struct RecentProject: Identifiable, Equatable, Sendable {
    public let url: URL
    public let photoName: String
    public var id: String { url.path }
}

/// Only successful opens are recorded. Listing projects never probes removable drives.
@MainActor
@Observable
public final class RecentProjectStore {
    private static let key = "studio.recentProjects.v1"
    private static let limit = 6
    private let defaults: UserDefaults
    public private(set) var items: [RecentProject] = []

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let rows = defaults.array(forKey: Self.key) as? [[String: String]] ?? []
        for row in rows.prefix(Self.limit) {
            guard let path = row["path"], path.hasPrefix("/"),
                  let name = row["photoName"], !name.isEmpty,
                  !items.contains(where: { $0.id == path }) else { continue }
            let url = URL(fileURLWithPath: path, isDirectory: true)
            items.append(RecentProject(url: url, photoName: name))
        }
    }

    public func record(url: URL, photoName: String) {
        guard url.isFileURL, !photoName.isEmpty else { return }
        let project = RecentProject(
            url: URL(fileURLWithPath: url.standardizedFileURL.path, isDirectory: true),
            photoName: photoName
        )
        items = [project] + items.filter { $0.id != project.id }.prefix(Self.limit - 1)
        save()
    }

    public func remove(_ item: RecentProject) {
        items.removeAll { $0.id == item.id }
        save()
    }

    public func clear() {
        items.removeAll()
        defaults.removeObject(forKey: Self.key)
    }

    private func save() {
        defaults.set(items.map { ["path": $0.url.path, "photoName": $0.photoName] }, forKey: Self.key)
    }
}
