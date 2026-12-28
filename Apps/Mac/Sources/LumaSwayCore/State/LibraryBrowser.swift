import Foundation
import Observation

enum LibraryCollection: Hashable {
    case all, imported, picked, quick, marked, unimported, edited, rated, offline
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
        case .quick: return zh ? "快速收藏" : "Quick Collection"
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
        case .quick: "bookmark"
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
        case .quick: browser.quick.target.members.contains(photo.id)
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
    static let defaultSize: CGFloat = 192
    static let spacing: CGFloat = 8
    // Reserve space for both corner actions and five independent star targets.
    static let minimumEdge: CGFloat = 168
    private static let minimumSize = minimumEdge + spacing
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

/// The library and pre-import grids use the same range selection rules.
/// The active end can move back across the anchor without losing the anchor.
struct GridSelection {
    private(set) var ids = Set<String>()
    private var active: String?
    private var anchor: String?
    var primary: String? {
        get { active }
        set {
            active = newValue
            anchor = newValue
            ids = newValue.map { [$0] } ?? []
        }
    }

    mutating func select(_ id: String, in order: some RandomAccessCollection<String>,
                         extending: Bool = false, toggling: Bool = false) {
        guard let target = order.firstIndex(of: id) else { return }
        if extending, let anchor, let start = order.firstIndex(of: anchor) {
            let range = order[min(start, target)...max(start, target)]
            if toggling { ids.formUnion(range) }
            else { ids = Set(range) }
            active = id
        } else if toggling {
            if ids.remove(id) != nil {
                repair(in: order, fallback: nil)
            } else {
                ids.insert(id)
                active = id
                anchor = id
            }
        } else {
            primary = id
        }
    }

    mutating func move(by offset: Int, in order: some RandomAccessCollection<String>, extending: Bool = false) {
        guard let active, let position = order.firstIndex(of: active) else {
            primary = offset < 0 ? order.last : order.first
            return
        }
        let limit = offset < 0 ? order.startIndex : order.endIndex
        guard let target = order.index(position, offsetBy: offset, limitedBy: limit), target != order.endIndex else { return }
        if extending { select(order[target], in: order, extending: true) }
        else { primary = order[target] }
    }

    mutating func selectAll(in order: some RandomAccessCollection<String>) {
        ids = Set(order)
        repair(in: order, fallback: nil)
        anchor = active
    }

    mutating func invert(in order: some RandomAccessCollection<String>) {
        ids = Set(order).subtracting(ids)
        repair(in: order, fallback: nil)
    }

    mutating func reconcile(in order: some RandomAccessCollection<String>, fallback: String?) {
        ids.formIntersection(order)
        repair(in: order, fallback: fallback)
    }

    private mutating func repair(in order: some RandomAccessCollection<String>, fallback: String?) {
        guard !ids.isEmpty else { primary = fallback; return }
        if active.map(ids.contains) != true { active = order.first(where: ids.contains) }
        if anchor.map(ids.contains) != true { anchor = active }
    }

    mutating func replaceID(_ old: String, with new: String) {
        if ids.remove(old) != nil { ids.insert(new) }
        if active == old { active = new }
        if anchor == old { anchor = new }
    }
}

/// The library and darkroom filmstrip share a selection, search and ordering.
@MainActor
@Observable
final class LibraryBrowser {
    let quick: QuickAlbums

    func refreshQuickAlbum() {
        let members = quick.target.members
        counts[.quick] = photos.lazy.filter { members.contains($0.id) }.count
        if collection == .quick { filter() }
    }

    func toggleQuick(_ ids: Set<String>) {
        quick.toggle(ids)
        refreshQuickAlbum()
    }

    func toggleQuickSelection() {
        if isPreviewing, let selection { toggleQuick([selection]) }
        else { toggleQuick(selectedIDs) }
    }

    let imports: FavoritePhotoLibrary
    let importer = LibraryImport()
    let deletion = LibraryDeletion()
    var lastBulkMark: BulkMarkUndo?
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
    var query = "" { didSet { filter(resetSelection: true) } }
    var exifExpanded = false
    private(set) var exifSelections = LibraryEXIF.Selections()
    private(set) var exifCounts = LibraryEXIF.Counts()
    private(set) var exifLoading = false
    @ObservationIgnored private var exifCache = LibraryEXIF.Cache()
    private var searchTerms: [LibrarySearchTerm] {
        query.split(whereSeparator: \.isWhitespace).map { LibrarySearchTerm(String($0)) }
    }
    var hasFilters: Bool { !query.isEmpty || !exifSelections.isEmpty }
    var exifRequest: Int? { (exifExpanded || hasFilters) && !photos.isEmpty ? snapshotID : nil }

    func toggleEXIF(_ field: LibraryEXIF.Field, value: String) {
        if exifSelections[field]?.remove(value) != nil {
            if exifSelections[field]?.isEmpty == true { exifSelections[field] = nil }
        } else {
            exifSelections[field, default: []].insert(value)
        }
        filter(resetSelection: true)
    }

    func clearEXIF() {
        exifSelections.removeAll()
        filter(resetSelection: true)
    }

    func clearFilters() {
        exifSelections.removeAll()
        query = ""
    }

    /// Open files on demand, serially off the main thread. Publish a complete
    /// snapshot to avoid changing the active range repeatedly during selection.
    func indexEXIF() async {
        guard let request = exifRequest else { exifLoading = false; return }
        let missing = photos.compactMap(\.exifFile).filter { exifCache[$0] == nil }
        guard !missing.isEmpty else { exifLoading = false; return }
        exifLoading = true
        let worker = Task.detached(priority: .utility) {
            var index = LibraryEXIF.Cache()
            for file in missing {
                guard !Task.isCancelled else { break }
                if let data = try? RustSession.photoMetadata(at: file.url) {
                    index[file] = LibraryEXIF(data)
                }
            }
            return index
        }
        let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
        guard request == snapshotID, !Task.isCancelled else { return }
        exifLoading = false
        exifCache.merge(result) { _, new in new }
        filter()
    }

    var alphabetical = false { didSet { filter() } }
    private var gridSelection = GridSelection()
    var selection: String? {
        get { gridSelection.primary }
        set { gridSelection.primary = newValue }
    }
    var selectedIDs: Set<String> { gridSelection.ids }
    var selectedPhotos: [LibraryPhoto] {
        let ids = selectedIDs
        return visible.filter { ids.contains($0.id) }
    }
    var sidebarVisible = true
    var showFocus = true
    var showInfo = true
    var searchRequested = false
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
        quick = QuickAlbums(defaults: defaults)
        self.imports = imports
        self.defaults = defaults
        let savedSize = defaults.double(forKey: "libraryThumbnailSize")
        thumbnailSize = savedSize.isFinite && savedSize > 0 ? savedSize : LibraryGridLayout.defaultSize
        self.originals = defaults.dictionary(forKey: Self.originalsKey) as? [String: String] ?? [:]
    }

    var selected: LibraryPhoto? {
        guard let selection else { return nil }
        return visible.first { $0.id == selection }
    }

    func select(_ id: String, extending: Bool = false, toggling: Bool = false) {
        gridSelection.select(id, in: visible.lazy.map(\.id),
                             extending: extending && !isPreviewing, toggling: toggling && !isPreviewing)
    }

    func move(by offset: Int, extending: Bool = false) {
        gridSelection.move(by: offset, in: visible.lazy.map(\.id), extending: extending && !isPreviewing)
    }

    func selectBoundary(last: Bool, extending: Bool = false) {
        guard let photo = last ? visible.last : visible.first else { return }
        select(photo.id, extending: extending)
    }

    func selectAll() {
        guard !isPreviewing else { return }
        gridSelection.selectAll(in: visible.lazy.map(\.id))
    }

    func selectShortlist(_ ids: [String]) {
        let wanted = Set(ids)
        let matches = visible.compactMap { wanted.contains($0.id) ? $0.id : nil }
        guard !matches.isEmpty else { return }
        exitPreview()
        gridSelection.selectAll(in: matches)
    }

    func selectPicks() {
        guard !isPreviewing else { return }
        gridSelection.selectAll(in: visible.compactMap { isPicked($0) ? $0.id : nil })
    }

    func deselectAll() {
        guard !isPreviewing else { return }
        selection = nil
    }

    func invertSelection() {
        guard !isPreviewing else { return }
        gridSelection.invert(in: visible.lazy.map(\.id))
    }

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
        if !exifCache.isEmpty {
            let current = Set(result.compactMap(\.exifFile))
            exifCache = exifCache.filter { current.contains($0.key) }
        }
        deletion.reconcile(imports.entries)
        // The fresh snapshot now has all projects created via the filmstrip.
        openedProjects.removeAll()
        countPhotos()
        folders = Set(result.map(\.folderURL)).sorted { lhs, rhs in
            lhs.lastPathComponent == rhs.lastPathComponent ? lhs.path < rhs.path :
                lhs.lastPathComponent.localizedStandardCompare(rhs.lastPathComponent) == .orderedAscending
        }
        types = Set(result.map(\.typeName)).sorted()
        let previous = collection
        switch collection {
        case .all, .quick, .imported, .unimported, .picked, .marked, .edited, .stars, .rated: break
        case .topic where classification.running: break
        default:
            if counts[collection] == nil { collection = .all }
        }
        filter(resetSelection: previous != collection)
        loading = false
    }

    private func countPhotos() {
        let result = photos
        var totals: [LibraryCollection: Int] = [.all: result.count, .picked: imports.pickedPaths.count,
                                                .marked: deletion.markedPaths.count]
        for photo in result {
            for category in [LibraryCollection.imported, .quick, .unimported, .edited, .offline] where category.includes(photo, in: self) {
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
    }

    func updateClassification(_ snapshot: LibrarySceneIndex.Snapshot) {
        classification = snapshot
        countTopics()
        if case .topic = collection {
            let changed = !snapshot.running && counts[collection] == nil
            if changed { collection = .imported }
            filter(resetSelection: changed)
        } else if searchTerms.contains(where: { $0.topic != nil }) {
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
        clearFilters()
    }

    // Review the same rows, including project-only photos in mixed collections.
    // Never expand an empty search to unrelated photos.
    func startReview() {
        guard !visible.isEmpty else { return }
        selection = selected?.id ?? visible.first?.id
        importer.result = nil
        presentation = .review
    }

    func togglePreview() {
        if isPreviewing {
            showGrid()
        } else if !visible.isEmpty {
            selection = selected?.id ?? visible.first?.id
            importer.result = nil
            presentation = .preview
        }
    }

    func showGrid() {
        presentation = .grid
    }

    /// Escape restores the full library layout without ending the review
    /// session, changing the active filter or discarding marks.
    func exitPreview() {
        showGrid()
        sidebarVisible = true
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

    /// Make the new reference usable immediately, before the asynchronous
    /// library refresh. Keep the original file stamps for deletion checks.
    func referenceProjectPhoto(_ photo: LibraryPhoto) async throws -> LibraryPhoto {
        guard !deletion.isRunning else { throw CocoaError(.fileLocking) }
        var referenced = photo
        let entry = try await imports.referenceProjectPhoto(photo)
        referenced.imported = entry
        referenced.id = entry.primaryPath
        if let index = photos.firstIndex(of: photo) {
            remapReference(photo.id, to: referenced.id)
            photos[index] = referenced
            counts[.imported, default: 0] += 1
            let remaining = counts[.unimported, default: 0] - 1
            counts[.unimported] = remaining > 0 ? remaining : nil
            if let index = visible.firstIndex(of: photo) { visible[index] = referenced }
            updateMembership(of: referenced)
        }
        return referenced
    }

    private func remapReference(_ old: String, to new: String) {
        guard old != new else { return }
        quick.replace(old, with: new)
        gridSelection.replaceID(old, with: new)
        if editingID == old { editingID = new }
        if let project = openedProjects.removeValue(forKey: old) { openedProjects[new] = project }
    }

    /// All marks are committed before the filter runs. Changing a rating in a
    /// filtered grid must never bring the next photo into the same operation.
    func refreshAfterBulkMark(_ references: [String: FavoritePhotoEntry]) {
        if !references.isEmpty {
            for index in photos.indices {
                let id = photos[index].id
                guard let entry = references[id], photos[index].imported == nil else { continue }
                remapReference(id, to: entry.primaryPath)
                photos[index].id = entry.primaryPath
                photos[index].imported = entry
            }
        }
        countPhotos()
        filter()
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
            if let file = photo.exifFile, let metadata = exifCache[file] {
                var revised = exifCounts
                for (field, value) in metadata.values {
                    revised[field]?[value, default: 0] -= 1
                    if revised[field]?[value] == 0 { revised[field]?[value] = nil }
                    if revised[field]?.isEmpty == true { revised[field] = nil }
                }
                exifCounts = revised
            }
            visible.remove(at: index)
            if selectedIDs.contains(photo.id) {
                let fallback = visible.indices.contains(index) ? visible[index].id : visible.last?.id
                gridSelection.reconcile(in: visible.lazy.map(\.id), fallback: fallback)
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

    private func filter(resetSelection: Bool = false) {
        let terms = searchTerms
        var counts = LibraryEXIF.Counts()
        let constraints = exifSelections
        var matches = photos.filter { photo in
            guard collection.includes(photo, in: self) else { return false }
            let metadata = exifCache.isEmpty ? nil : photo.exifFile.flatMap { exifCache[$0] }
            guard terms.allSatisfy({ term in
                photo.displayName.localizedStandardContains(term.text)
                    || photo.folderURL.lastPathComponent.localizedStandardContains(term.text)
                    || metadata?.contains(term.text) == true
                    || term.topic.map { topics(for: photo).contains($0) } == true
            }) else { return false }
            return LibraryEXIF.matches(metadata, selections: constraints, counts: &counts)
        }
        exifCounts = counts
        if alphabetical {
            matches.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        }
        let keepEmpty = !resetSelection && !visible.isEmpty && selectedIDs.isEmpty
        visible = matches
        if resetSelection {
            selection = selected?.id ?? matches.first?.id
        } else {
            gridSelection.reconcile(in: matches.lazy.map(\.id), fallback: keepEmpty ? nil : matches.first?.id)
        }
        if matches.isEmpty { presentation = .grid }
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
        if visible.contains(where: { $0.id == id }) || (collection == .all && !hasFilters) {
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
