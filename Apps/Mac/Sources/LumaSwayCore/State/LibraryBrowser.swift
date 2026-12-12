import Foundation
import Observation

enum LibraryCollection: Hashable {
    case all, imported, picked, marked, unimported, edited, rated, offline
    case stars(UInt8)
    case lastImport(UUID)
    case topic(LibraryTopic)
    case type(String)
    case folder(URL)

    var isRating: Bool {
        switch self {
        case .rated, .stars: true
        default: false
        }
    }

    func title(_ language: AppLanguage) -> String {
        let zh = language == .zhCN
        switch self {
        case .all: return zh ? "所有照片" : "All Photos"
        case .imported: return AppStrings(language).importedPhotos
        case .picked: return AppStrings(language).pickedPhotos
        case .marked: return zh ? "待删除" : "Marked for Deletion"
        case .unimported: return zh ? "未导入" : "Not Imported"
        case .lastImport: return zh ? "上次导入" : "Last Import"
        case .topic(let topic): return topic.title(language)
        case .edited: return zh ? "已编辑" : "Edited"
        case .rated: return zh ? "已评星" : "Rated"
        case .stars(let n): return zh ? "\(n) 星" : n == 1 ? "1 Star" : "\(n) Stars"
        case .offline: return zh ? "离线照片" : "Offline"
        case .type(let name): return name
        case .folder(let url): return url.lastPathComponent
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .imported: StudioStyle.importedPhotosSymbol
        case .picked: StudioStyle.pickedPhotosSymbol
        case .marked: "trash"
        case .unimported: "doc"
        case .lastImport: "clock.arrow.circlepath"
        case .topic(let topic): topic.symbol
        case .edited: "pencil"
        case .rated: "star"
        case .stars: "star.fill"
        case .offline: "externaldrive.badge.questionmark"
        case .type("RAW"): "r.square"
        case .type: "photo"
        case .folder: "folder"
        }
    }

    @MainActor func includes(_ photo: LibraryPhoto, in browser: LibraryBrowser) -> Bool {
        switch self {
        case .all: true
        case .imported: photo.imported != nil
        case .picked: browser.isPicked(photo)
        case .marked: browser.isMarked(photo)
        case .unimported: photo.imported == nil
        case .lastImport(let batch): photo.imported?.importBatchID == batch
        case .topic(let topic): browser.topics(for: photo).contains(topic)
        case .edited: photo.isEdited
        case .rated: browser.rating(for: photo) > 0
        case .stars(let n): browser.rating(for: photo) == n
        case .offline: !photo.isAvailable
        case .type(let type): photo.typeName == type
        case .folder(let folder): photo.folderURL == folder
        }
    }
}

/// Store a preferred tile size for window resizes, but step by whole columns.
/// A fixed point increment can leave the same number of equally sized tiles.
struct LibraryGridLayout {
    static let defaultSize: CGFloat = 156
    static let spacing: CGFloat = 8
    private static let minimumSize: CGFloat = 96
    private let available: CGFloat
    let columns: Int
    var maximumColumns: Int { max(1, Int(available / Self.minimumSize)) }
    var edge: CGFloat { floor(available / CGFloat(columns)) - Self.spacing }

    init(width: CGFloat, size: CGFloat) {
        available = max(Self.minimumSize, width - 2 * Self.spacing)
        columns = max(1, Int(available / max(Self.minimumSize, size)))
    }

    func size(stepping direction: Int) -> CGFloat {
        let target = min(maximumColumns, max(1, columns - direction))
        return floor(available / CGFloat(target))
    }
}

/// The library and darkroom filmstrip share a selection, search and ordering.
@MainActor
@Observable
final class LibraryBrowser {
    let imports: FavoritePhotoLibrary
    let importer = LibraryImport()
    let deletion = LibraryDeletion()
    let analysis = LibraryReviewAnalysis()
    private(set) var snapshotID = 0
    private(set) var photos = [LibraryPhoto]()
    private(set) var visible = [LibraryPhoto]()
    private(set) var counts = [LibraryCollection: Int]()
    private(set) var folders = [URL]()
    private(set) var types = [String]()
    private(set) var classification = LibrarySceneIndex.Snapshot()
    var lastImport: LibraryCollection? {
        guard let batch = photos.first?.imported?.importBatchID,
              counts[.lastImport(batch)] != counts[.imported] else { return nil }
        return .lastImport(batch)
    }
    private(set) var collection: LibraryCollection = .all
    private(set) var loading = true
    var query = "" { didSet { filter() } }
    var alphabetical = false { didSet { filter() } }
    var selection: String?
    var sidebarVisible = true
    enum Presentation { case grid, preview, review }
    private(set) var presentation: Presentation = .grid {
        didSet { if presentation != oldValue { previewScale = 1 } }
    }
    var isPreviewing: Bool { presentation != .grid }
    private(set) var previewScale: CGFloat = 1
    var gridWidth: CGFloat = 0
    private(set) var thumbnailSize: CGFloat {
        didSet { defaults.set(thumbnailSize, forKey: "libraryThumbnailSize") }
    }
    var gridLayout: LibraryGridLayout { LibraryGridLayout(width: gridWidth, size: thumbnailSize) }
    var revision = 0

    // Linked projects store the source in the manifest. Portable projects only
    // know their in-package copy, so remember the explicit source association.
    private static let originalsKey = "studio.portableProjectSources.v1"
    private let defaults: UserDefaults
    private var originals: [String: String]
    private(set) var editingID: String?
    private var openedProjects = [String: URL]()

    init(defaults: UserDefaults = .standard, imports: FavoritePhotoLibrary = FavoritePhotoLibrary()) {
        self.imports = imports
        self.defaults = defaults
        let savedSize = defaults.double(forKey: "libraryThumbnailSize")
        thumbnailSize = savedSize.isFinite && savedSize > 0 ? savedSize : LibraryGridLayout.defaultSize
        self.originals = defaults.dictionary(forKey: Self.originalsKey) as? [String: String] ?? [:]
    }

    var selected: LibraryPhoto? { visible.first { $0.id == selection } }

    func zoom(by direction: Int) {
        if isPreviewing {
            previewScale = direction == 0 ? 1 : min(6, max(1, previewScale + CGFloat(direction) * 0.25))
        } else if direction == 0 {
            thumbnailSize = LibraryGridLayout.defaultSize
        } else if gridWidth > 0 {
            let layout = gridLayout
            guard direction > 0 ? layout.columns > 1 : layout.columns < layout.maximumColumns else { return }
            thumbnailSize = layout.size(stepping: direction)
        }
    }

    func toggleFocusZoom() {
        previewScale = previewScale > 1 ? 1 : 2.2
    }

    func reload(imports: [FavoritePhotoEntry], recent: [RecentProject]) async {
        let sources = originals.reduce(into: [URL: URL]()) { map, item in
            map[URL(fileURLWithPath: item.key, isDirectory: true)] = URL(fileURLWithPath: item.value, isDirectory: false)
        }
        let result = await PhotoLibraryIndex.load(imports: imports, recent: recent, originals: sources)
        guard !Task.isCancelled else { return }
        replace(with: result)
    }

    func replace(with result: [LibraryPhoto]) {
        analysis.reset()
        snapshotID += 1
        photos = result
        deletion.reconcile(imports.entries)
        // The fresh snapshot now has all projects created via the filmstrip.
        openedProjects.removeAll()
        var totals: [LibraryCollection: Int] = [.all: result.count, .picked: imports.pickedPaths.count,
                                                .marked: deletion.markedPaths.count]
        for photo in result {
            for category in [LibraryCollection.imported, .unimported, .edited, .offline] where category.includes(photo, in: self) {
                totals[category, default: 0] += 1
            }
            let stars = rating(for: photo)
            if stars > 0 {
                totals[.rated, default: 0] += 1
                totals[.stars(stars), default: 0] += 1
            }
            if let batch = result.first?.imported?.importBatchID, photo.imported?.importBatchID == batch {
                totals[.lastImport(batch), default: 0] += 1
            }
            totals[.folder(photo.folderURL), default: 0] += 1
            totals[.type(photo.typeName), default: 0] += 1
        }
        counts = totals
        countTopics()
        folders = Set(result.map(\.folderURL)).sorted { lhs, rhs in
            lhs.lastPathComponent == rhs.lastPathComponent ? lhs.path < rhs.path :
                lhs.lastPathComponent.localizedStandardCompare(rhs.lastPathComponent) == .orderedAscending
        }
        types = Set(result.map(\.typeName)).sorted()
        switch collection {
        case .all, .imported, .picked, .marked, .edited, .stars, .rated: break
        case .topic where classification.running: break
        default:
            if counts[collection] == nil { collection = .all }
        }
        filter()
        loading = false
    }

    func updateClassification(_ snapshot: LibrarySceneIndex.Snapshot) {
        classification = snapshot
        countTopics()
        if case .topic = collection {
            if !snapshot.running && counts[collection] == nil { collection = .imported }
            filter()
        }
    }

    func topics(for photo: LibraryPhoto) -> [LibraryTopic] {
        guard let entry = photo.imported else { return [] }
        return classification.topics[entry.primaryPath] ?? []
    }

    private func countTopics() {
        var totals = counts
        for topic in LibraryTopic.ordered { totals[.topic(topic)] = nil }
        for photo in photos {
            for topic in topics(for: photo) { totals[.topic(topic), default: 0] += 1 }
        }
        counts = totals
    }

    func choose(_ category: LibraryCollection) {
        collection = category
        presentation = .grid
        query = ""
    }

    // Review is scoped to the current imports. Never scan a parent folder to
    // reconstruct the selection, even for a single file or a mixed collection.
    func startReview() {
        importer.result = nil
        if (collection == .all && query.isEmpty) || !visible.contains(where: { $0.imported != nil }) {
            choose(.imported)
        }
        presentation = .review
        filter()
    }

    func togglePreview() {
        if isPreviewing {
            showGrid()
        } else if selected != nil {
            importer.result = nil
            presentation = .preview
        }
    }

    func showGrid() {
        let wasReviewing = presentation == .review
        presentation = .grid
        if wasReviewing { filter() }
    }

    func isPicked(_ photo: LibraryPhoto) -> Bool {
        photo.imported.map { imports.pickedPaths.contains($0.primaryPath) } ?? false
    }

    func isMarked(_ photo: LibraryPhoto) -> Bool {
        photo.imported.map { deletion.markedPaths.contains($0.primaryPath) } ?? false
    }

    func rating(for photo: LibraryPhoto) -> UInt8 {
        photo.imported.map { imports.rating(for: $0) } ?? 0
    }

    func setRating(_ stars: UInt8, for photo: LibraryPhoto) throws {
        guard let entry = photo.imported else { return }
        let previous = rating(for: photo)
        guard previous != stars else { return }
        try imports.setRating(stars, for: entry)
        if previous > 0 {
            counts[.stars(previous), default: 0] -= 1
            counts[.rated, default: 0] -= 1
        }
        if stars > 0 {
            counts[.stars(stars), default: 0] += 1
            counts[.rated, default: 0] += 1
        }
        updateMembership(of: photo)
    }

    func togglePick(_ photo: LibraryPhoto) throws {
        guard let entry = photo.imported, !deletion.isRunning else { return }
        try imports.togglePick(for: entry)
        if isMarked(photo) { deletion.unmark(entry.primaryPath) }
        updateMembership(of: photo)
    }

    func toggleDeletion(_ photo: LibraryPhoto) throws {
        guard let entry = photo.imported else { return }
        try deletion.toggle(photo)
        if isPicked(photo) && isMarked(photo) {
            do { try imports.togglePick(for: entry) }
            catch {
                // Never leave a pick in the deletion queue on a failed save.
                deletion.unmark(entry.primaryPath)
                throw error
            }
        }
        updateMembership(of: photo)
    }

    // If a mark removes a photo from this filter, stay at the same position
    // (or the preceding photo at the end), even inside a sorted search.
    private func updateMembership(of photo: LibraryPhoto) {
        counts[.picked] = imports.pickedPaths.count
        counts[.marked] = deletion.markedPaths.count
        if !collection.includes(photo, in: self), let index = visible.firstIndex(where: { $0.id == photo.id }) {
            visible.remove(at: index)
            if selection == photo.id {
                selection = visible.indices.contains(index) ? visible[index].id : visible.last?.id
            }
            if visible.isEmpty { presentation = .grid }
        }
    }

    func finishReview() {
        importer.result = nil
        counts[.marked] = deletion.markedPaths.count
        if !imports.pickedPaths.isEmpty {
            choose(.picked)
        } else if collection == .marked {
            choose(.imported)
        } else {
            showGrid()
        }
    }

    private func filter() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let importsOnly = presentation == .review
        var matches = photos.filter {
            (!importsOnly || $0.imported != nil) &&
                collection.includes($0, in: self) &&
                (term.isEmpty || $0.displayName.localizedStandardContains(term)
                || $0.folderURL.lastPathComponent.localizedStandardContains(term))
        }
        if alphabetical {
            matches.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        }
        visible = matches
        if !matches.contains(where: { $0.id == selection }) { selection = matches.first?.id }
        if matches.isEmpty { presentation = .grid }
    }

    func move(by offset: Int) {
        guard let position = visible.firstIndex(where: { $0.id == selection }),
              visible.indices.contains(position + offset) else { return }
        selection = visible[position + offset].id
    }

    func track(_ project: ProjectInspect?, source: URL?) {
        guard let project else {
            editingID = nil
            return
        }
        let url = URL(fileURLWithPath: project.projectPath, isDirectory: true).standardizedFileURL
        if project.portable, let source {
            originals[url.path] = source.standardizedFileURL.path
            defaults.set(originals, forKey: Self.originalsKey)
        }
        // Use the same path normalization as the index. Rust manifests can
        // contain /private/tmp where Foundation presents /tmp.
        let original = project.portable ? url.appendingPathComponent(project.originalPath) :
            URL(fileURLWithPath: project.originalPath, isDirectory: false)
        let id = photos.first { $0.projectURL?.path == url.path }?.id
            ?? source?.standardizedFileURL.path ?? originals[url.path] ?? original.standardizedFileURL.path
        editingID = id
        openedProjects[id] = url
        if visible.contains(where: { $0.id == id }) || (collection == .all && query.isEmpty) {
            selection = id
        }
        showGrid()
    }

    func project(for photo: LibraryPhoto) -> URL? {
        openedProjects[photo.id] ?? photo.projectURL
    }

    // Review can reopen a photo before the library has taken a new snapshot.
    func openedProject(for source: URL) -> URL? {
        openedProjects[source.standardizedFileURL.path]
    }
}
