import SwiftUI

struct LibraryZoomControls: View {
    let vm: EditorViewModel
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        let layout = vm.library.gridLayout
        let wheel = zh ? "也可按住 ⌘ 或 ⌃ 滚动，⌘0 恢复默认大小" :
            "Scroll with ⌘ or ⌃ to zoom. Press ⌘0 to reset."
        HStack(spacing: 6) {
            Button(zh ? "缩小缩略图" : "Smaller Thumbnails", systemImage: "minus") {
                vm.zoom(by: -1)
            }
            .disabled(layout.columns >= layout.maximumColumns)
            .help((zh ? "缩小缩略图  ⌘−" : "Smaller Thumbnails  ⌘−") + "\n" + wheel)
            Button(zh ? "放大缩略图" : "Larger Thumbnails", systemImage: "plus") {
                vm.zoom(by: 1)
            }
            .disabled(layout.columns <= 1)
            .help((zh ? "放大缩略图  ⌘+" : "Larger Thumbnails  ⌘+") + "\n" + wheel)
            Divider().frame(height: 14)
            Menu {
                Picker(zh ? "排序" : "Sort", selection: Bindable(vm.library).alphabetical) {
                    Text(zh ? "最近导入优先" : "Recent Imports First").tag(false)
                    Text(zh ? "按文件名" : "Filename").tag(true)
                }
            } label: {
                Label(zh ? "排序" : "Sort", systemImage: "arrow.up.arrow.down")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(zh ? "排序" : "Sort Photos")
        }
        .labelStyle(.iconOnly)
        .disabled(vm.library.isPreviewing || !vm.canZoom)
    }
}

enum LibraryDeleteCommand {
    case toggleMark, reviewAll

    // AppKit sends ASCII DEL for a Mac's backspace key. SwiftUI's .delete is U+0008.
    init?(key: KeyEquivalent, modifiers: EventModifiers, collection: LibraryCollection) {
        guard key == .delete || key == .deleteForward || key == "\u{7f}" else { return nil }
        switch modifiers.intersection([.command, .option, .control, .shift]) {
        case []: self = .toggleMark
        case .command where collection == .marked: self = .reviewAll
        default: return nil
        }
    }
}

struct LibraryGrid: View {
    let vm: EditorViewModel
    @FocusState private var focused: Bool
    @State private var confirmPrune = false
    @State private var showFocus = true
    @State private var showInfo = true
    @State private var hoveredPhoto: String?
    @State private var zoomAnchor: String?
    private var library: LibraryBrowser { vm.library }
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let layout = LibraryGridLayout(width: geometry.size.width, size: library.thumbnailSize)
                ZStack {
                    if library.isPreviewing, let photo = library.selected {
                        LibraryReviewStage(vm: vm, photo: photo, showFocus: $showFocus,
                                           showInfo: $showInfo, markControls: markControls(photo)) { focused = true }
                    } else {
                        grid(layout: layout, height: geometry.size.height)
                    }
                }
                .onChange(of: geometry.size.width, initial: true) { library.gridWidth = geometry.size.width }
                .focusable()
                .focusEffectDisabled()
                .focused($focused)
                .onChange(of: library.presentation, initial: true) {
                    if library.isPreviewing || library.query.isEmpty { focused = true }
                    if library.presentation != .preview {
                        showFocus = true
                        showInfo = true
                    }
                }
                .onChange(of: library.collection) { focused = true }
                .onKeyPress(.leftArrow) { library.move(by: -1); return .handled }
                .onKeyPress(.rightArrow) { library.move(by: 1); return .handled }
                .onKeyPress(.upArrow) { library.move(by: library.isPreviewing ? -1 : -layout.columns); return .handled }
                .onKeyPress(.downArrow) { library.move(by: library.isPreviewing ? 1 : layout.columns); return .handled }
                .onKeyPress(.space, phases: .down) { _ in library.togglePreview(); return .handled }
                .onKeyPress(.escape) { library.showGrid(); return .handled }
                .onKeyPress(phases: .down, action: reviewKey)
                .onKeyPress(.return, phases: .down) { _ in
                    if library.collection == .marked { vm.finishReview() }
                    else if let photo = library.selected { vm.editPhoto(photo) }
                    return .handled
                }
            }
            Divider()
            footer
        }
        .confirmationDialog(zh ? "移除所有离线照片记录？" : "Remove all offline imports?",
                            isPresented: $confirmPrune, titleVisibility: .visible) {
            Button(zh ? "移除记录" : "Remove Entries", role: .destructive) { _ = vm.favoriteLibrary.pruneMissing() }
        } message: {
            Text(zh ? "原片和项目会保留。暂时断开的存储卡上的照片也会从导入列表移除。"
                    : "Originals and projects stay intact. This also removes import records for disconnected drives.")
        }
    }

    private func reviewKey(_ key: KeyPress) -> KeyPress.Result {
        let modifiers = key.modifiers.intersection([.command, .option, .control, .shift])
        if modifiers.subtracting(.shift) == .command, key.key == "+" || (modifiers.contains(.shift) && key.key == "=") {
            vm.zoom(by: 1)
            return .handled
        }
        switch LibraryDeleteCommand(key: key.key, modifiers: key.modifiers, collection: library.collection) {
        case .reviewAll:
            vm.finishReview()
            return .handled
        case .toggleMark:
            guard let photo = library.selected, photo.imported != nil else { return .ignored }
            vm.toggleDeletion(photo)
            return .handled
        case nil: break
        }
        guard modifiers.isEmpty, let photo = library.selected else { return .ignored }
        switch key.characters.lowercased() {
        case "i" where library.isPreviewing: showInfo.toggle()
        case "f" where library.isPreviewing: showFocus.toggle()
        case "z" where library.isPreviewing: library.toggleFocusZoom()
        case "p" where photo.imported != nil: vm.togglePick(photo)
        case "x" where photo.imported != nil: vm.toggleDeletion(photo)
        default:
            guard let rating = UInt8(key.characters), rating <= 5, photo.imported != nil else { return .ignored }
            vm.setRating(rating, for: photo)
        }
        return .handled
    }

    private func grid(layout: LibraryGridLayout, height: CGFloat) -> some View {
        let spacing = LibraryGridLayout.spacing
        let rowHeight = min(layout.edge, max(88, height - 24))
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(layout.edge), spacing: spacing),
                                         count: layout.columns), spacing: spacing) {
                    ForEach(library.visible) { photo in
                        tile(photo, edge: layout.edge, height: rowHeight)
                            .onHover { inside in
                                if inside { hoveredPhoto = photo.id }
                                else if hoveredPhoto == photo.id { hoveredPhoto = nil }
                            }
                            .id(photo.id)
                    }
                }
                .padding(.vertical, 12)
            }
            .libraryZoomWheel { step in
                // A wheel gesture may be inspecting a different row than the keyboard selection.
                vm.zoom(by: step)
                if library.gridLayout.columns != layout.columns { zoomAnchor = hoveredPhoto }
            }
            .onChange(of: library.selection, initial: true) {
                if let selection = library.selection { proxy.scrollTo(selection) }
            }
            .onChange(of: layout.columns) {
                if let anchor = zoomAnchor ?? library.selection { proxy.scrollTo(anchor, anchor: .center) }
                zoomAnchor = nil
            }
        }
    }

    private func open(_ photo: LibraryPhoto) {
        if library.collection == .marked {
            library.selection = photo.id
            library.togglePreview()
            focused = true
        } else {
            vm.editPhoto(photo)
        }
    }

    private func tile(_ photo: LibraryPhoto, edge: CGFloat, height: CGFloat) -> some View {
        let selected = library.selection == photo.id
        return LibraryThumbnail(photo: photo, language: vm.language, edge: edge, selected: selected)
            .frame(minWidth: 72, minHeight: 72)
            .contentShape(Rectangle())
            // Select on the first click, even while macOS is waiting to see
            // whether the user will click again to open the darkroom.
            .onTapGesture(count: 2) { open(photo) }
            .simultaneousGesture(TapGesture().onEnded {
                focused = true
                library.selection = photo.id
            })
            .help(photo.primaryURL.path)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(photo.displayName)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { open(photo) }
            .contextMenu {
                if library.collection != .marked {
                    Button(vm.strings.enterDarkroom, systemImage: StudioStyle.darkroomSymbol) {
                        vm.editPhoto(photo)
                    }.disabled(!photo.isAvailable)
                }
                Button(zh ? "查看大图" : "Preview", systemImage: "eye") {
                    library.selection = photo.id
                    library.togglePreview()
                    focused = true
                }
                if photo.imported != nil {
                    pickButton(photo)
                    Menu(zh ? "星级" : "Rating", systemImage: "star") {
                        ForEach([5, 4, 3, 2, 1, 0] as [UInt8], id: \.self) { stars in
                            Button(ratingTitle(stars)) { vm.setRating(stars, for: photo) }
                        }
                    }
                    deletionButton(photo)
                }
                Button(zh ? "在访达中显示" : "Show in Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([photo.primaryURL])
                }.disabled(!photo.isAvailable)
                if let entry = photo.imported, library.collection != .picked, !library.isMarked(photo) {
                    Divider()
                    Button(zh ? "从已导入照片移除，保留原片" : "Remove from Imports and Keep Original", systemImage: "minus.circle") {
                        vm.favoriteLibrary.remove(id: entry.id)
                    }
                } else if photo.imported == nil {
                    Divider()
                    addButton(photo)
                }
            }
            .overlay(alignment: .top) { markControls(photo).padding(6) }
            .overlay(alignment: .topLeading) {
                if library.analysis.result(for: photo)?.isRecommended == true {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 12)).foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(.black.opacity(0.7), in: Circle())
                        .padding(.top, 36).padding(.leading, 9)
                        .accessibilityLabel(zh ? "本组推荐" : "Recommended")
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomLeading) {
                let stars = library.rating(for: photo)
                if stars > 0 {
                    Label("\(stars)", systemImage: "star.fill")
                        .font(.caption2.weight(.medium)).padding(4)
                        .foregroundStyle(.white).background(.black.opacity(0.68), in: .rect(cornerRadius: 4))
                        .padding(6).allowsHitTesting(false)
                }
            }
            .frame(width: edge, height: height)
    }

    // Place these above the photo's gestures so a mark can never open the editor.
    @ViewBuilder private func markControls(_ photo: LibraryPhoto) -> some View {
        if photo.imported != nil {
            HStack {
                deletionButton(photo, onPhoto: true)
                    .buttonStyle(PhotoMarkStyle(active: library.isMarked(photo)))
                Spacer(minLength: 0)
                pickButton(photo)
                    .buttonStyle(PhotoMarkStyle(active: library.isPicked(photo)))
            }.labelStyle(.iconOnly)
        }
    }

    private func pickButton(_ photo: LibraryPhoto) -> some View {
        let picked = library.isPicked(photo)
        let title = picked ? vm.strings.unpickPhoto : vm.strings.pickPhoto
        return Button(title, systemImage: picked ? StudioStyle.pickedPhotosSymbol : "heart") {
            focused = true
            if library.collection != .picked { library.selection = photo.id }
            vm.togglePick(photo)
        }
        .accessibilityLabel("\(title) · \(photo.displayName)")
        .help("\(title)  P")
    }

    private func deletionButton(_ photo: LibraryPhoto, onPhoto: Bool = false) -> some View {
        let marked = library.isMarked(photo)
        let title = marked ? (zh ? "取消删除标记" : "Unmark for Deletion") : (zh ? "标记删除" : "Mark for Deletion")
        let hint = zh ? "在「待删除」中确认后才会删除原片。" : "Review marked files before removing originals."
        let symbol = marked ? (onPhoto ? "trash.fill" : "trash.slash") : "trash"
        return Button(title, systemImage: symbol) {
            focused = true
            if library.collection != .marked { library.selection = photo.id }
            vm.toggleDeletion(photo)
        }
        .accessibilityLabel("\(title) · \(photo.displayName)")
        .help(marked ? "\(title)  Delete / X" : "\(title)  Delete / X\n\(hint)")
        .disabled(!marked && !photo.isAvailable)
    }

    private func ratingTitle(_ stars: UInt8) -> String {
        if stars == 0 { return zh ? "清除星级" : "Clear Rating" }
        return LibraryCollection.stars(stars).title(vm.language)
    }

    private func ratingButtons(_ photo: LibraryPhoto) -> some View {
        let rating = library.rating(for: photo)
        return HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { value in
                let stars = UInt8(value)
                let next: UInt8 = stars == rating ? 0 : stars
                Button {
                    focused = true
                    vm.setRating(next, for: photo)
                } label: {
                    Image(systemName: stars <= rating ? "star.fill" : "star")
                        .foregroundStyle(stars <= rating ? .primary : .secondary)
                        .frame(width: 21, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ratingTitle(next))
                .accessibilityAddTraits(rating == stars ? .isSelected : [])
                .help("\(ratingTitle(next))  \(next)")
            }
        }
        .fixedSize()
    }

    private func addButton(_ photo: LibraryPhoto) -> some View {
        Button(vm.strings.addToLibrary, systemImage: "square.and.arrow.down") { vm.addToLibrary(photo) }
            .disabled(!photo.isAvailable || vm.isOpening || vm.isImporting)
            .help(zh ? "记录原片位置并在本机自动分类，保留已有调整" :
                    "Reference the original and classify it on this Mac. Existing edits stay intact.")
    }

    private func details(_ photo: LibraryPhoto) -> String {
        var labels = [photo.imported == nil ? LibraryCollection.unimported.title(vm.language) :
                        (zh ? "已导入" : "Imported")]
        labels.append(contentsOf: library.topics(for: photo).map { $0.title(vm.language) })
        if !photo.isAvailable { labels.append(zh ? "原片离线" : "Original Offline") }
        else if photo.isEdited { labels.append(zh ? "原片预览" : "Original Preview") }
        return labels.joined(separator: " · ")
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(zh ? "\(library.visible.count) 张" : library.visible.count == 1 ? "1 photo" : "\(library.visible.count) photos")
                .monospacedDigit().foregroundStyle(.secondary).fixedSize()
            if let photo = library.selected {
                Divider().frame(height: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(photo.displayName).fontWeight(.medium).lineLimit(1)
                        .truncationMode(.middle).help(photo.primaryURL.path)
                    Text(details(photo)).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).help(details(photo))
                }
                Spacer(minLength: 0)
                if photo.imported == nil && photo.isAvailable {
                    ViewThatFits(in: .horizontal) {
                        addButton(photo).labelStyle(.titleAndIcon).fixedSize()
                        addButton(photo).labelStyle(.iconOnly)
                    }
                }
                if !photo.isAvailable, photo.imported != nil, library.collection != .picked {
                    Button(zh ? "清理离线记录…" : "Remove Offline Entries…", systemImage: "folder.badge.minus") {
                        confirmPrune = true
                    }.labelStyle(.iconOnly).help(zh ? "清理离线记录…" : "Remove Offline Entries…")
                }
                if photo.imported != nil {
                    ratingButtons(photo)
                    Divider().frame(height: 16)
                    ViewThatFits(in: .horizontal) {
                        pickButton(photo).labelStyle(.titleAndIcon).fixedSize()
                        pickButton(photo).labelStyle(.iconOnly)
                    }
                    deletionButton(photo).labelStyle(.iconOnly)
                }
                Button {
                    library.togglePreview()
                    focused = true
                } label: {
                    if library.isPreviewing {
                        Label(zh ? "返回网格" : "Grid", systemImage: "square.grid.2x2")
                    } else {
                        Label(zh ? "查看大图" : "Preview", systemImage: "eye")
                    }
                }
                .labelStyle(.iconOnly)
                .help(zh ? "空格键切换大图" : "Space toggles preview.")
                if library.collection == .marked {
                    deleteAllButton
                } else {
                    DarkroomButton(language: vm.language) { vm.editPhoto(photo) }
                        .disabled(!photo.isAvailable || vm.isOpening || vm.isExporting || vm.isGeneratingAI)
                }
            }
        }
        .padding(.horizontal, 14).frame(height: 50)
        .background(StudioStyle.panel)
    }

    private var deleteAllButton: some View {
        // Finish Review always lists the whole queue, including marks hidden by a search.
        let count = vm.deletion.markedPaths.count
        let title = zh ? "删除全部 \(count) 张…" : "Delete All (\(count))…"
        return Button {
            vm.finishReview()
        } label: {
            HStack(spacing: 6) {
                StudioGlyph(name: "trash", size: 15)
                Text(title).font(.system(size: 13, weight: .semibold))
                Text("⌘⌫").opacity(0.8).accessibilityHidden(true)
            }
            .frame(minHeight: 34).fixedSize()
        }
        .buttonStyle(StudioActionStyle())
        .disabled(count == 0 || vm.isOpening || vm.isImporting)
        .help(zh ? "核对全部待删除的原片和配对文件，包括搜索隐藏的照片  ⌘⌫" :
                "Review all marked originals and companions, including photos hidden by search  ⌘⌫")
    }
}

private struct PhotoMarkStyle: ButtonStyle {
    let active: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(active ? .black : .white)
            .frame(width: 26, height: 26)
            .background(active ? Color.white : .black.opacity(0.65), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.35)))
            .shadow(color: .black.opacity(0.25), radius: 1)
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.7 : 1)
            .contentShape(Circle())
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct LibraryFilmstrip: View {
    let vm: EditorViewModel
    let current: String

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(vm.library.visible) { photo in
                        Button {
                            vm.editPhoto(photo)
                        } label: {
                            LibraryThumbnail(photo: photo, language: vm.language, edge: 52, selected: current == photo.id)
                                .frame(width: 52, height: 52)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).id(photo.id)
                        .accessibilityLabel(photo.displayName)
                        .accessibilityAddTraits(current == photo.id ? .isSelected : [])
                        .help(photo.displayName)
                        .disabled(!photo.isAvailable || vm.isOpening || vm.isGeneratingAI || vm.isExporting || vm.activeTurn != nil)
                    }
                }
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .onChange(of: current, initial: true) { proxy.scrollTo(current) }
        }
        .background(StudioStyle.panel)
    }
}

struct LibraryThumbnail: View {
    let photo: LibraryPhoto
    let language: AppLanguage
    let edge: CGFloat
    let selected: Bool

    // Reuse cache entries across adjacent zoom steps and request enough pixels for Retina.
    private var previewEdge: Int {
        if edge < 80 { return 160 }
        if edge <= 280 { return 560 }
        if edge <= 560 { return 1120 }
        return 2400
    }

    var body: some View {
        ZStack {
            if photo.isAvailable {
                AsyncIngestThumbnail(url: photo.previewURL, maxEdge: previewEdge,
                                     sourceVersion: photo.sourceFiles.last?.cacheVersion ?? "")
                    .overlay(alignment: .bottomTrailing) {
                        if edge > 80 && (photo.isEdited || photo.isRaw) {
                            HStack(spacing: 4) {
                                if photo.isRaw { Text(photo.isRawJpegPair ? "RAW+JPG" : "RAW") }
                                if photo.isEdited { Image(systemName: StudioStyle.darkroomSymbol) }
                            }
                            .font(.caption2.weight(.medium)).padding(.horizontal, 5).padding(.vertical, 3)
                            .foregroundStyle(.white).background(.black.opacity(0.68), in: .rect(cornerRadius: 4))
                            .padding(6)
                        }
                    }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "externaldrive.badge.questionmark").font(.title2)
                    if edge > 80 {
                        Text(language == .zhCN ? "原片离线" : "Original Offline").font(.callout)
                        Text(photo.displayName).lineLimit(1).truncationMode(.middle).font(.caption)
                    }
                }.foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.primary.opacity(0.05))
            }
        }
        .clipShape(.rect(cornerRadius: 5))
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 5).strokeBorder(StudioStyle.tint, lineWidth: 2.5)
                    .padding(-2)
            }
        }
    }
}
