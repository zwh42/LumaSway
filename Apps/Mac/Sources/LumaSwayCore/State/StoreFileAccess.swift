import Foundation

#if LUMASWAY_MAC_APP_STORE

/// Keep grants in the app container, never in a project, import manifest or export.
/// The grid, background analysis and Rust can all read the same files concurrently.
actor StoreFileAccess {
    // Unbundled SwiftPM clients have no app container or persistent scope.
    static let shared = StoreFileAccess(file: Bundle.main.bundleURL.pathExtension == "app"
        ? URL.applicationSupportDirectory.appending(path: "LumaSway/Access.plist") : nil)
    private let file: URL?
    private var bookmarks: [String: Data]
    private var active: [String: URL] = [:]

    init(file: URL?) {
        self.file = file
        bookmarks = file.flatMap { try? PropertyListDecoder().decode([String: Data].self, from: Data(contentsOf: $0)) } ?? [:]
    }

    deinit {
        for url in active.values { url.stopAccessingSecurityScopedResource() }
    }

    /// Only call with the URL the user selected, never a derived parent directory.
    /// The open panel already grants access for this launch.
    func remember(_ urls: [URL]) {
        guard file != nil else { return }
        var changed = false
        for url in urls where url.isFileURL {
            let path = url.standardizedFileURL.path
            guard !path.hasPrefix(URL.applicationSupportDirectory.path + "/"),
                  let data = try? url.bookmarkData(options: .withSecurityScope,
                                                  includingResourceValuesForKeys: nil, relativeTo: nil) else { continue }
            bookmarks[path] = data
            changed = true
        }
        if changed { save() }
    }

    /// Resolve only grants that cover a path actually needed by this library.
    /// Disconnected drives should stay offline rather than trigger a mount prompt.
    func restore(_ paths: [String]) {
        guard !bookmarks.isEmpty else { return }
        var checked = Set<String>()
        var changed = false
        for path in paths where path.hasPrefix("/") {
            var candidate = URL(fileURLWithPath: path, isDirectory: false).standardizedFileURL
            while candidate.path != "/" {
                let key = candidate.path
                if active[key] != nil || !checked.insert(key).inserted { break }
                candidate.deleteLastPathComponent()
                guard let data = bookmarks[key] else { continue }
                var stale = false
                guard let url = try? URL(resolvingBookmarkData: data,
                                         options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                         relativeTo: nil, bookmarkDataIsStale: &stale),
                      url.standardizedFileURL.path == key,
                      url.startAccessingSecurityScopedResource() else { continue }
                active[key] = url
                if stale, let fresh = try? url.bookmarkData(options: .withSecurityScope,
                                                          includingResourceValuesForKeys: nil, relativeTo: nil) {
                    bookmarks[key] = fresh
                    changed = true
                }
                break
            }
        }
        if changed { save() }
    }

    private func save() {
        // A failed bookmark must not drop a successfully imported photo. Selecting
        // it again refreshes the grant without losing revisions or library marks.
        guard let file else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListEncoder().encode(bookmarks).write(to: file, options: .atomic)
        } catch { return }
    }
}

#endif
