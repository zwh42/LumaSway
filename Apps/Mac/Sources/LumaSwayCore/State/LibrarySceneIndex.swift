import Foundation

/// Topics are independent filters. A picture can appear in several, but never
/// twice in the grid. No match and an unreadable preview are different states.
enum LibraryTopic: Hashable, Sendable {
    case scene(LibraryScene), other, unavailable

    static var ordered: [Self] { LibraryScene.allCases.map(Self.scene) + [.other, .unavailable] }

    func title(_ language: AppLanguage) -> String {
        let zh = language == .zhCN
        switch self {
        case .scene(.landscape): return zh ? "风光" : "Landscapes"
        case .scene(.street): return zh ? "街景" : "Street"
        case .scene(.architecture): return zh ? "建筑" : "Architecture"
        case .scene(.people): return zh ? "人物" : "People"
        case .scene(.animals): return zh ? "动物" : "Animals"
        case .scene(.plants): return zh ? "植物" : "Plants"
        case .scene(.food): return zh ? "美食" : "Food"
        case .scene(.stillLife): return zh ? "静物" : "Still Life"
        case .other: return zh ? "未识别题材" : "Uncategorized"
        case .unavailable: return zh ? "无法分析" : "Analysis Unavailable"
        }
    }

    var symbol: String {
        switch self {
        case .scene(.landscape): "mountain.2"
        case .scene(.street): "road.lanes"
        case .scene(.architecture): "building.2"
        case .scene(.people): "person.2"
        case .scene(.animals): "pawprint"
        case .scene(.plants): "leaf"
        case .scene(.food): "fork.knife"
        case .scene(.stillLife): "camera"
        case .other: "questionmark.square.dashed"
        case .unavailable: "exclamationmark.triangle"
        }
    }
}

/// The import list owns membership. This disposable cache owns only local
/// recognition results. Never block an import or an edit on a Vision request.
actor LibrarySceneIndex {
    struct Snapshot: Sendable {
        var topics = [String: [LibraryTopic]]()
        var completed = 0
        var total = 0
        var running: Bool { completed < total }
    }

    private struct FileStamp: Codable, Hashable {
        let device: UInt64
        let inode: UInt64
        let bytes: UInt64
        let modified: Date

        init?(_ path: String) {
            guard path.hasPrefix("/"), !path.contains("\0"),
                  let info = try? FileManager.default.attributesOfItem(atPath: path),
                  info[.type] as? FileAttributeType == .typeRegular,
                  let device = info[.systemNumber] as? NSNumber,
                  let inode = info[.systemFileNumber] as? NSNumber,
                  let bytes = info[.size] as? NSNumber,
                  let modified = info[.modificationDate] as? Date else { return nil }
            self.device = device.uint64Value
            self.inode = inode.uint64Value
            self.bytes = bytes.uint64Value
            self.modified = modified
        }
    }

    private struct Source: Codable, Hashable {
        let primary: FileStamp
        let companion: FileStamp?

        init?(_ entry: FavoritePhotoEntry) {
            guard let primary = FileStamp(entry.primaryPath) else { return nil }
            self.primary = primary
            companion = entry.companionPath.flatMap(FileStamp.init)
        }
    }

    private struct Record: Codable, Equatable {
        let source: Source
        let scenes: [LibraryScene]
        var topics: [LibraryTopic] { scenes.isEmpty ? [.other] : scenes.map(LibraryTopic.scene) }
    }

    private let cacheURL: URL
    private let analyze: @Sendable (URL, URL?) -> [LibraryScene]?
    private var records: [String: Record]?
    private var generation = 0

    init(cacheURL: URL, analyze: @escaping @Sendable (URL, URL?) -> [LibraryScene]? = LibrarySceneAnalyzer.analyze(primary:companion:)) {
        self.cacheURL = cacheURL
        self.analyze = analyze
    }

    func update(_ entries: [FavoritePhotoEntry], publish: @MainActor @Sendable (Snapshot) -> Void) async {
        guard !Task.isCancelled else { return }
        #if LUMASWAY_MAC_APP_STORE
        await StoreFileAccess.shared.restore(entries.map(\.primaryPath) + entries.compactMap(\.companionPath))
        guard !Task.isCancelled else { return }
        #endif
        generation += 1
        let current = generation
        if records == nil {
            records = (try? JSONDecoder().decode([String: Record].self, from: Data(contentsOf: cacheURL))) ?? [:]
        }
        var snapshot = Snapshot()
        var valid = [String: Record]()
        var pending = [(FavoritePhotoEntry, Source)]()
        for entry in entries {
            guard !Task.isCancelled else { return }
            let key = entry.primaryPath
            let source = Source(entry)
            if let record = records?[key], source == nil || record.source == source {
                // Keep the last known collection when a drive is disconnected.
                valid[key] = record
                snapshot.topics[key] = record.topics
            } else if let source {
                pending.append((entry, source))
            }
        }
        snapshot.total = pending.count
        let changed = records != valid
        records = valid
        if changed { save() }
        await publish(snapshot)
        guard current == generation, !pending.isEmpty, !Task.isCancelled else { return }

        // A single worker bounds memory. Reuse recognition for hard links,
        // without merging the separate paths or their edit histories.
        var bySource = [Source: Record]()
        for record in valid.values { bySource[record.source] = record }
        var lastUpdate = ContinuousClock.now
        for (entry, source) in pending {
            guard !Task.isCancelled else { return }
            let key = entry.primaryPath
            let scenes = bySource[source]?.scenes ?? analyze(entry.primaryURL, source.companion == nil ? nil : entry.companionURL)
            guard !Task.isCancelled else { return }
            if let scenes {
                let record = Record(source: source, scenes: scenes)
                records?[key] = record
                bySource[source] = record
                snapshot.topics[key] = record.topics
            } else {
                // Retry on refresh instead of persisting a transient decode failure.
                snapshot.topics[key] = [.unavailable]
            }
            snapshot.completed += 1
            if !snapshot.running || snapshot.completed.isMultiple(of: 256) { save() }
            if !snapshot.running || ContinuousClock.now - lastUpdate >= .milliseconds(250) {
                await publish(snapshot)
                guard current == generation else { return }
                lastUpdate = .now
            }
        }
    }

    private func save() {
        guard let records else { return }
        if records.isEmpty {
            try? FileManager.default.removeItem(at: cacheURL)
        } else {
            // The adjacent library directory already exists after a successful import.
            try? JSONEncoder().encode(records).write(to: cacheURL, options: .atomic)
        }
    }
}
