import Foundation
import Observation

/// Local library views. Member IDs never enter a photo, editing recipe or system album.
@MainActor @Observable
final class QuickAlbums {
    struct Album: Identifiable, Codable {
        let id: UUID
        var name: String?
        var members: Set<String> = []
        func title(_ zh: Bool) -> String { name ?? (zh ? "快速收藏" : "Quick Collection") }
    }

    private struct Library: Codable {
        var albums: [Album]
        var target: UUID
    }

    private static let key = "library.quickAlbums.v1"
    private let defaults: UserDefaults
    private var library: Library
    var albums: [Album] { library.albums }
    var target: Album { library.albums[index] }
    private var index: Int { library.albums.firstIndex { $0.id == library.target } ?? 0 }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(Library.self, from: data), !saved.albums.isEmpty {
            library = saved
        } else {
            let initial = Album(id: UUID())
            library = Library(albums: [initial], target: initial.id)
        }
    }

    private func save() {
        if let bytes = try? JSONEncoder().encode(library) { defaults.set(bytes, forKey: Self.key) }
    }

    func select(_ id: UUID) {
        guard albums.contains(where: { $0.id == id }) else { return }
        library.target = id
        save()
    }

    func validName(_ name: String, renaming: Bool) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= 48 && !albums.contains {
            !(renaming && target.id == $0.id) &&
                [$0.title(true), $0.title(false)].contains { $0.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }
        }
    }

    func nameAlbum(_ name: String, renaming: Bool) {
        guard validName(name, renaming: renaming) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if renaming {
            let i = index
            library.albums[i].name = trimmed
        } else {
            let album = Album(id: UUID(), name: trimmed)
            library.albums.append(album)
            library.target = album.id
        }
        save()
    }

    func deleteTarget() {
        guard albums.count > 1 else { return }
        let i = index
        library.albums.remove(at: i)
        library.target = library.albums[0].id
        save()
    }

    /// Mixed selections complete the set. A second toggle removes the whole selection.
    func toggle(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let i = index
        if ids.isSubset(of: library.albums[i].members) {
            library.albums[i].members.subtract(ids)
        } else {
            library.albums[i].members.formUnion(ids)
        }
        save()
    }

    func replace(_ old: String, with new: String? = nil) {
        guard old != new else { return }
        var changed = false
        for i in library.albums.indices where library.albums[i].members.remove(old) != nil {
            if let new { library.albums[i].members.insert(new) }
            changed = true
        }
        if changed { save() }
    }
}
