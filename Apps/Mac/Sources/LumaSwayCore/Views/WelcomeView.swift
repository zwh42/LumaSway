import SwiftUI

/// The library is the home workspace, including when it has no photos yet.
struct WelcomeView: View {
    @FocusState private var gridFocused: Bool
    @Bindable var vm: EditorViewModel
    let isDropTargeted: Bool
    @Environment(\.scenePhase) private var scenePhase
    private var library: LibraryBrowser { vm.library }
    private var zh: Bool { vm.language == .zhCN }

    private struct LibraryInput: Equatable {
        let imports: [FavoritePhotoEntry]
        let recent: [RecentProject]
        let revision: Int
    }

    var body: some View {
        let input = LibraryInput(imports: vm.favoriteLibrary.entries, recent: vm.recentProjects.items,
                                 revision: library.revision)
        HSplitView {
            if library.sidebarVisible {
                LibrarySidebar(vm: vm, focusGrid: { gridFocused = true })
                    .frame(minWidth: 240, idealWidth: 254, maxWidth: 310, maxHeight: .infinity)
                    .disabled(library.importer.isRunning)
            }
            VStack(spacing: 0) {
                if let progress = library.importer.progress {
                    VStack(alignment: .leading, spacing: 6) {
                        if let folder = library.importer.sourceName {
                            Label(folder, systemImage: "folder").foregroundStyle(.secondary).lineLimit(1)
                        }
                        PhotoImportProgressView(progress: progress, language: vm.language)
                    }
                    .padding(16)
                    Divider()
                } else if let result = library.importer.result {
                    importResult(result)
                    Divider()
                }
                if library.loading {
                    ProgressView(zh ? "正在读取图库…" : "Loading library…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if library.visible.isEmpty {
                    emptyState.disabled(library.importer.isRunning)
                } else {
                    LibraryGrid(vm: vm, focused: $gridFocused).disabled(library.importer.isRunning)
                }
                if let undo = library.bulkMarkUndo {
                    Divider()
                    HStack(spacing: 12) {
                        Text(undo.message(vm.language))
                            .lineLimit(2).monospacedDigit()
                            .accessibilityAddTraits(.updatesFrequently)
                        Spacer(minLength: 4)
                        Button(zh ? "撤销批量标记" : "Undo Batch", systemImage: "arrow.uturn.backward") {
                            vm.undoLibraryMark()
                        }
                        .disabled(vm.isImporting || vm.isOpening || vm.showDeletionSheet)
                        .help(zh ? "恢复每张照片之前的标记　⌘Z" : "Restore each photo’s previous marks    ⌘Z")
                        Button(zh ? "关闭" : "Dismiss", systemImage: "xmark") { library.lastBulkMark = nil }
                            .labelStyle(.iconOnly).buttonStyle(.plain)
                    }
                    .font(.callout)
                    .padding(.horizontal, 15).padding(.vertical, 7)
                    .background(StudioStyle.panel)
                }
            }
            .frame(minWidth: 476, maxWidth: .infinity, maxHeight: .infinity)
            .layoutPriority(1)
            .background(Color(nsColor: .textBackgroundColor))
        }
        .overlay {
            if isDropTargeted {
                Rectangle().strokeBorder(StudioStyle.tint, lineWidth: 4).allowsHitTesting(false)
            }
        }
        .modifier(StudioShortcutScope())
        .onKeyPress(.escape, phases: .down) { _ in
            guard library.isPreviewing || !library.sidebarVisible else { return .ignored }
            library.exitPreview()
            return .handled
        }
        .task(id: input) { await library.reload(imports: input.imports, recent: input.recent) }
        .task(id: library.exifRequest) { await library.indexEXIF() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { library.revision += 1 }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            library.revision += 1
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
            library.revision += 1
        }
        .onChange(of: library.importer.result?.id, initial: true) {
            if let result = library.importer.result, result.added + result.updated > 0 {
                library.sidebarVisible = true
                library.choose(.imported)
                library.selection = vm.favoriteLibrary.entries.first?.primaryURL.standardizedFileURL.path
            }
        }
    }

    private func importResult(_ result: LibraryImport.Result) -> some View {
        HStack(spacing: 10) {
            Image(systemName: result.errors.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
            VStack(alignment: .leading, spacing: 4) {
                Text(zh ? "新增 \(result.added) 张，更新 \(result.updated) 张" :
                        "\(result.added) added, \(result.updated) updated")
                    .fontWeight(.medium)
                if let error = result.errors.first {
                    Text(result.errors.count > 1 ? "\(error) (+\(result.errors.count - 1))" : error)
                        .font(.callout).lineLimit(2).help(result.errors.joined(separator: "\n"))
                        .textSelection(.enabled)
                } else {
                    Text(zh ? "按 P 加入已选，按 Delete 标记待删除。按住 ⌘ 滚动可缩放照片。" :
                            "Press P to pick, Delete to mark for deletion. Hold ⌘ and scroll to zoom.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if result.added + result.updated > 0 {
                Button(zh ? "开始选片" : "Start Review", systemImage: "rectangle.stack") {
                    if !library.hasFilters, let batch = library.lastImport { library.choose(batch) }
                    vm.reviewPhotos()
                }
                    .labelStyle(.titleAndIcon).fixedSize()
                    .help(zh ? "查看本次导入的照片" : "Review the photos from this import")
                    .disabled(library.loading || library.selected?.imported == nil)
            }
            Button(vm.strings.close, systemImage: "xmark") { library.importer.result = nil }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help(vm.strings.close)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(StudioStyle.panel)
    }

    @ViewBuilder
    private var emptyState: some View {
        if library.hasFilters && library.exifLoading {
            ProgressView(zh ? "正在读取拍摄信息…" : "Reading camera information…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if library.hasFilters {
            ContentUnavailableView {
                Label(zh ? "没有匹配的照片" : "No Matching Photos", systemImage: "magnifyingglass")
            } actions: {
                Button(zh ? "清除搜索和筛选" : "Clear Search and Filters") { library.clearFilters() }
            }
        } else if library.collection == .picked {
            ContentUnavailableView {
                Label(zh ? "还没有已选照片" : "No Picks Yet", systemImage: "heart")
            } description: {
                Text(zh ? "在照片上点爱心，或按 P，把想精修的照片放到这里。" :
                        "Click the heart on a photo or press P to collect photos for editing.")
            } actions: {
                if library.photos.isEmpty {
                    Button(vm.strings.importPhotos, systemImage: "square.and.arrow.down") { vm.importPhotos() }
                } else {
                    Button(zh ? "去选片" : "Review Photos", systemImage: "rectangle.stack") {
                        library.choose(.all)
                        vm.reviewPhotos()
                    }
                }
            }
        } else if library.collection == .quick || library.collection == .marked || library.collection == .unimported || library.collection.isRating {
            ContentUnavailableView {
                Label(library.collection.title(vm.language), systemImage: library.collection.symbol)
            } description: {
                if library.collection == .quick {
                    Text(zh ? "在所有照片中选择照片，按 Q 加入当前相册。再按一次即可移出。" :
                            "Select photos in All Photos and press Q to collect them. Press Q again to remove them.")
                } else if library.collection == .marked {
                    Text(zh ? "点照片左上角的红色垃圾桶，或按 Delete 标记。小钟表示等待确认，再点一次可撤销。" :
                            "Click the red bin or press Delete. A clock means deletion is pending. Click again to undo the mark.")
                } else {
                    Text(zh ? "当前分类中没有照片。" : "No photos in this collection.")
                }
            } actions: {
                Button(LibraryCollection.all.title(vm.language), systemImage: LibraryCollection.all.symbol) {
                    library.choose(.all)
                }
            }
        } else if library.collection == .edited {
            ContentUnavailableView(zh ? "还没有编辑过的照片" : "No Edited Photos", systemImage: "pencil",
                                   description: Text(zh ? "在图库中双击照片进暗房，保存调整后就能在这里查看。" :
                                                    "Double-click a photo to edit it. Saved edits appear here."))
        } else {
            LibraryWelcome(vm: vm)
        }
    }
}

/// A first print on the light table. Use a compact crop when a narrow window stacks the actions.
private struct LibraryWelcome: View {
    private static let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) }
    let vm: EditorViewModel
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 708
            let layout = wide ? AnyLayout(HStackLayout(spacing: 54)) : AnyLayout(VStackLayout(spacing: 24))
            let width = min(392, geometry.size.width * 0.42, (geometry.size.height - 110) * 0.8)
            let printWidth = wide ? width : min(420, geometry.size.width - 64)
            layout {
                VStack(spacing: 10) {
                    StudioSample(language: vm.language)
                        .frame(width: printWidth, height: wide ? printWidth * 1.25 : min(310, geometry.size.height * 0.44))
                        .padding(9)
                        .background(Color.white)
                        .shadow(color: .black.opacity(0.17), radius: 14, y: 7)
                    HStack {
                        Text(zh ? "原片" : "Original")
                        Spacer()
                        Text(zh ? "铂金柔调" : "Platinum Print")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: printWidth + 18)
                    .accessibilityHidden(true)
                }

                VStack(alignment: wide ? .leading : .center, spacing: 16) {
                    if wide, let icon = Self.icon {
                        HStack(spacing: 6) {
                            Image(nsImage: icon).resizable().frame(width: 36, height: 36).accessibilityHidden(true)
                            Text(zh ? "弄影  LumaSway" : "LumaSway")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.primary.opacity(0.8))
                        }
                        .padding(.leading, -3)
                    }
                    Text(zh ? "从一张照片开始" : "Start with a photo")
                        .font(.system(size: wide ? 32 : 26, weight: .medium, design: .serif))
                        .accessibilityAddTraits(.isHeader)
                    Text(zh ? "拖入照片或文件夹，开始选片。也可以直接打开一张照片进入暗房。原片始终留在原处。" :
                            "Drop photos or a folder here to start a selection, or open one photo in the darkroom. Originals stay in place.")
                        .font(.system(size: 14)).lineSpacing(4)
                        .foregroundStyle(.primary.opacity(0.7))
                        .multilineTextAlignment(wide ? .leading : .center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: wide ? 288 : 376, alignment: wide ? .leading : .center)
                    HStack(spacing: 10) {
                        Button(vm.strings.importPhotos, systemImage: "square.and.arrow.down") { vm.importPhotos() }
                            .buttonStyle(StudioActionStyle())
                        Button(vm.strings.openPhoto, systemImage: "photo.badge.plus") { vm.openPhotoPanel() }
                            .buttonStyle(.bordered)
                    }
                    .controlSize(.large)
                    .padding(.top, 6)
                    Button { vm.loadBuiltInDemo() } label: {
                        HStack(spacing: 6) {
                            Text(zh ? "试修《雨后街角》" : "Try editing After the Rain")
                            Image(systemName: "arrow.right").font(.caption.weight(.semibold))
                        }
                        .font(.system(size: 13, weight: .medium))
                        .frame(minHeight: 24)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(vm.strings.loadDemo)
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

}

private struct LibrarySidebar: View {
    @FocusState private var searchFocused: Bool
    let vm: EditorViewModel
    let focusGrid: () -> Void
    private var library: LibraryBrowser { vm.library }
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(zh ? "照片或 EXIF" : "Photos or EXIF", text: Bindable(library).query)
                    .textFieldStyle(.plain)
                    .help(zh ? "按文件名、文件夹或拍摄信息搜索，例如“35mm”" :
                            "Search names, folders or EXIF. Try “35mm”.")
                    .focused($searchFocused)
                    .task(id: library.searchRequested) {
                        guard library.searchRequested else { return }
                        searchFocused = true
                        library.searchRequested = false
                    }
                    .onSubmit { searchFocused = false; focusGrid() }
                    .onExitCommand { searchFocused = false; focusGrid() }
                if !library.query.isEmpty {
                    Button(zh ? "清除搜索" : "Clear Search", systemImage: "xmark.circle.fill") { library.query = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 9))
            .padding(.horizontal, 12).padding(.vertical, 12)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if !library.photos.isEmpty || library.hasFilters {
                        LibraryEXIFFilters(library: library, language: vm.language)
                    }
                    row(.all)
                        .help(zh ? "已导入照片和项目中的照片" : "Imported photos and photos from projects")
                    row(.imported)
                        .help(zh ? "已记录原片位置" : "Original locations saved")
                    row(.picked)
                        .help(zh ? "点爱心挑出的精修照片。移出已选会保留导入记录和原片。" :
                                "Photos you picked for editing. Removing a pick keeps the import and original.")
                    HStack(spacing: 2) {
                        row(.quick)
                            .help(zh ? "按 Q 加入或移出当前收藏相册" : "Press Q to add or remove photos")
                        QuickAlbumMenu(albums: library.quick, zh: zh, changed: library.refreshQuickAlbum)
                    }
                    row(.marked)
                        .help(zh ? "按 Delete 切换标记。在这里按 ⌘⌫ 核对全部待删除文件。" :
                                "Press Delete to toggle a mark. Press ⌘⌫ here to review all marked files.")
                    if let last = library.lastImport { row(last) }
                    if library.counts[.unimported] != nil || library.collection == .unimported {
                        row(.unimported)
                            .help(zh ? "只有编辑项目的照片。首次选片标记会将照片加入图库，保留已有调整。" :
                                    "Photos with projects only. The first review mark adds the photo to the library and keeps existing edits.")
                    }
                    row(.edited)
                    if library.counts[.offline] != nil { row(.offline) }

                    if library.counts[.rated, default: 0] > 0 || library.collection.isRating {
                        heading(zh ? "星级" : "Ratings")
                        row(.rated)
                        ForEach([5, 4, 3, 2, 1] as [UInt8], id: \.self) { stars in
                            if library.counts[.stars(stars), default: 0] > 0 || library.collection == .stars(stars) {
                                row(.stars(stars))
                            }
                        }
                    }
                    if library.counts[.imported] != nil {
                        Toggle(zh ? "Apple Vision 题材与人眼精筛" : "Vision subjects & eye detail",
                               isOn: Bindable(vm.batchImport).enableVisionRefinement)
                            .toggleStyle(.checkbox).font(.caption).padding(.horizontal, 10)
                            .help(zh ? "本次运行有效。关闭时图库与导入选片仅使用本地非模型分析。" :
                                    "For this session. Turn off for model-free library and import review.")
                        if vm.batchImport.enableVisionRefinement { topics }
                    }
                    if !library.types.isEmpty {
                        heading(zh ? "照片类型" : "Photo Types")
                        ForEach(library.types, id: \.self) { row(.type($0)) }
                    }
                    if !library.folders.isEmpty {
                        heading(zh ? "文件夹" : "Folders")
                        ForEach(library.folders, id: \.path) { folder in
                            row(.folder(folder)).help(folder.path)
                        }
                    }
                    if !vm.sdMonitor.volumes.isEmpty {
                        heading(zh ? "外接设备" : "Devices")
                        ForEach(vm.sdMonitor.volumes, id: \.volumeURL) { card in
                            Button {
                                vm.openBatchImport(volume: card)
                            } label: {
                                sidebarLabel(card.name, symbol: card.hasDCIM ? "sdcard" : "externaldrive")
                            }
                            .buttonStyle(LibraryRowStyle(selected: false))
                            .help(vm.strings.batchImport + " · " + card.name)
                        }
                    }
                    if !vm.recentProjects.items.isEmpty {
                        recent
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
            }
            Divider()
            HStack {
                Button(vm.strings.openProject, systemImage: "folder") { vm.openProjectPanel() }
                    .labelStyle(.titleAndIcon).buttonStyle(.borderless)
                    .help(vm.strings.openProject + "  ⇧⌘O")
                Spacer()
                Button(zh ? "刷新图库" : "Refresh Library", systemImage: "arrow.clockwise") {
                    library.revision += 1
                }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .help(zh ? "刷新图库" : "Refresh Library")
            }.padding(14)
        }
        .background(StudioStyle.panel)
    }

    @ViewBuilder private var topics: some View {
        let progress = library.classification
        let shown = LibraryTopic.ordered.filter { library.counts[.topic($0)] != nil }
        HStack(alignment: .lastTextBaseline) {
            heading(zh ? "自动分类" : "Subjects")
            Spacer()
            if progress.running {
                Text(zh ? "分析中 \(progress.completed)/\(progress.total)" :
                        "Analyzing \(progress.completed)/\(progress.total)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).padding(.trailing, 10)
            }
        }
        .help(zh ? "Apple Vision 只在本机分析已导入照片。一张照片可归入多个题材。" :
                "Apple Vision analyzes imports on this Mac. A photo can match more than one subject.")
        if progress.running {
            ProgressView(value: Double(progress.completed), total: Double(progress.total))
                .progressViewStyle(.linear).controlSize(.small)
                .accessibilityLabel(zh ? "正在本机分类" : "Classifying on this Mac")
                .padding(.horizontal, 10).padding(.bottom, 6)
        } else if shown.isEmpty {
            Text(zh ? "连接原片后自动分类" : "Connect originals to classify")
                .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 10)
        }
        ForEach(shown, id: \.self) { topic in
            row(.topic(topic))
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.leading, 10).padding(.top, 16).padding(.bottom, 5)
            .accessibilityAddTraits(.isHeader)
    }

    private func sidebarLabel(_ name: String, symbol: String, count: Int? = nil) -> some View {
        HStack(spacing: 9) {
            StudioGlyph(name: symbol, size: 14)
            Text(name).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.9)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let count { Text("\(count)").font(.callout.monospacedDigit()).fixedSize().opacity(0.7) }
        }
        .frame(height: 32).padding(.horizontal, 10).contentShape(Rectangle())
    }

    private func row(_ category: LibraryCollection) -> some View {
        let selected = library.collection == category
        var name = category == .quick ? library.quick.target.title(zh) : category.title(vm.language)
        if case .folder(let url) = category, library.folders.contains(where: {
            $0 != url && $0.lastPathComponent == url.lastPathComponent
        }) {
            name = url.deletingLastPathComponent().lastPathComponent + " / " + name
        }
        return Button {
            library.importer.result = nil
            library.choose(category)
        } label: {
            sidebarLabel(name, symbol: category.symbol, count: library.counts[category, default: 0])
        }
        .buttonStyle(LibraryRowStyle(selected: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var recent: some View {
        HStack(alignment: .lastTextBaseline) {
            heading(zh ? "最近项目" : "Recent Projects")
            Spacer()
            Button(zh ? "清除记录" : "Clear Recents") { vm.recentProjects.clear() }
                .buttonStyle(.borderless).font(.caption).padding(.trailing, 8)
        }
        ForEach(vm.recentProjects.items) { item in
            Button {
                vm.openExistingProject(at: item.url)
            } label: {
                sidebarLabel(item.photoName, symbol: "clock")
            }
            .buttonStyle(LibraryRowStyle(selected: false))
            .help(item.url.path)
            .contextMenu {
                Button(vm.strings.enterDarkroom, systemImage: StudioStyle.darkroomSymbol) {
                    vm.openExistingProject(at: item.url)
                }
                if let photo = library.photos.first(where: { $0.projectURL == item.url }) {
                    Button(zh ? "在图库中选片" : "Review in Library", systemImage: "rectangle.stack") {
                        if !library.visible.contains(where: { $0.id == photo.id }) { library.choose(.all) }
                        library.selection = photo.id
                        vm.reviewPhotos()
                    }
                }
                Divider()
                Button(zh ? "从列表移除" : "Remove from Recents", systemImage: "minus.circle") {
                    vm.recentProjects.remove(item)
                }
                Button(zh ? "在访达中显示" : "Show in Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                }
            }
        }
    }
}

private struct LibraryRowStyle: ButtonStyle {
    let selected: Bool
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(selected ? StudioStyle.onTint : StudioStyle.tint)
            .background(selected ? StudioStyle.tint :
                            Color.primary.opacity(configuration.isPressed ? 0.12 : hovered ? 0.07 : 0),
                        in: .rect(cornerRadius: 8))
            .onHover { hovered = $0 }
    }
}
