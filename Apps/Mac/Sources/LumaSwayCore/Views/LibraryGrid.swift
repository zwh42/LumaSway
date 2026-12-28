import SwiftUI

struct LibraryZoomControls: View {
    let vm: EditorViewModel
    @AppStorage("libraryAlwaysShowMarks") private var alwaysShowMarks = false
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
                Divider()
                Toggle(zh ? "始终显示评分按钮" : "Always Show Rating Controls", isOn: $alwaysShowMarks)
            } label: {
                Label(zh ? "排序与显示" : "Sort and Display", systemImage: "arrow.up.arrow.down")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(zh ? "排序与显示" : "Sort and Display")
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
    @FocusState.Binding var focused: Bool
    @State private var confirmPrune = false
    @State private var comparison: LibraryComparison?
    @AppStorage("libraryFocusAndHistogram") private var showDiagnostics = false
    @AppStorage("libraryPreviewHistogram") private var showPreviewHistogram = false
    @AppStorage("libraryAlwaysShowMarks") private var alwaysShowMarks = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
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
                        LibraryReviewStage(vm: vm, photo: photo, showFocus: Bindable(library).showFocus,
                                           showInfo: Bindable(library).showInfo, showDiagnostics: showPreviewHistogram,
                                           markControls: { markControls(photo, layout: $0) },
                                           photoMenu: photoMenu) { focused = true }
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
                }
                .onChange(of: library.collection) { focused = true }
                .onChange(of: library.sidebarVisible) { if !library.searchRequested { focused = true } }
                .background(LibraryKeyboardRegion(vm: vm))
                .onKeyPress(phases: [.down, .repeat], action: reviewKey)
            }
            Divider()
            footer
        }
        .sheet(item: $comparison, onDismiss: { focused = true }) {
            LibraryComparisonSheet(selection: $0, zh: zh)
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
        if modifiers.subtracting(.shift).isEmpty,
           [.leftArrow, .rightArrow, .upArrow, .downArrow, .home, .end].contains(key.key) {
            let extending = modifiers.contains(.shift)
            let stride = library.isPreviewing ? 1 : library.gridLayout.columns
            switch key.key {
            case .leftArrow: library.move(by: -1, extending: extending)
            case .rightArrow: library.move(by: 1, extending: extending)
            case .upArrow: library.move(by: -stride, extending: extending)
            case .downArrow: library.move(by: stride, extending: extending)
            case .home: library.selectBoundary(last: false, extending: extending)
            case .end: library.selectBoundary(last: true, extending: extending)
            default: break
            }
            return .handled
        }
        guard key.phase == .down else { return .ignored }
        // Fallback for keypad Delete and keyboards that send ASCII DEL.
        switch LibraryDeleteCommand(key: key.key, modifiers: modifiers, collection: library.collection) {
        case .reviewAll: vm.finishReview()
        case .toggleMark: vm.applyLibraryMark(.deletion, to: library.selectedPhotos)
        case nil: return .ignored
        }
        return .handled
    }

    private func grid(layout: LibraryGridLayout, height: CGFloat) -> some View {
        let spacing = LibraryGridLayout.spacing
        // Reserve a stable baseline for filenames. Hovering must never move the next row.
        let rowHeight = min(layout.edge + 26, max(128, height - 24))
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(layout.edge), spacing: spacing),
                                         count: layout.columns), spacing: spacing) {
                    ForEach(library.visible) { photo in
                        tile(photo, edge: layout.edge, height: rowHeight)
                            .contentShape(Rectangle())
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

    private func tile(_ photo: LibraryPhoto, edge: CGFloat, height: CGFloat) -> some View {
        let selected = library.selectedIDs.contains(photo.id)
        let review = library.analysis.result(for: photo)
        let layout = PhotoMarkLayout(width: edge)
        let controls = alwaysShowMarks || voiceOver || hoveredPhoto == photo.id || library.selection == photo.id
        return VStack(spacing: 5) {
            LibraryThumbnail(photo: photo, language: vm.language, edge: edge, selected: selected,
                             showDiagnostics: showDiagnostics, metadata: review?.item.metadata)
                .frame(width: edge - 8, height: height - 31)
                .overlay(alignment: .leading) {
                    if library.quick.target.members.contains(photo.id) {
                        Image(systemName: "bookmark.fill").font(.caption.weight(.medium))
                            .foregroundStyle(.white).padding(5).background(.black.opacity(0.68), in: Circle())
                            .padding(5).allowsHitTesting(false)
                            .accessibilityLabel(library.quick.target.title(zh))
                    }
                }
                .overlay(alignment: .trailing) {
                    if selected && library.selectedIDs.count > 1 {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.black, .white)
                            .font(.system(size: 17, weight: .semibold))
                            .shadow(color: .black.opacity(0.5), radius: 2)
                            .padding(6).allowsHitTesting(false)
                    }
                }
            thumbnailCaption(photo, selected: selected, recommended: review?.isRecommended == true)
                .frame(width: edge - 12, height: 20)
        }
        .frame(width: edge, height: height)
        .contentShape(Rectangle())
        // Select on the first click, even while macOS is waiting to see
        // whether the user will click again to open the darkroom.
        .onTapGesture(count: 2) {
            if NSEvent.modifierFlags.intersection([.shift, .command]).isEmpty { vm.editPhoto(photo) }
        }
        .simultaneousGesture(TapGesture().onEnded {
            let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
            focused = true
            library.select(photo.id, extending: flags.contains(.shift), toggling: flags.contains(.command))
        })
        .help(photo.primaryURL.path + (zh ? "\n⇧ 点按连续选择，⌘ 点按逐张增减" :
                                        "\nShift-click for a range, ⌘-click to toggle photos"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(photo.displayName)
        .accessibilityValue(markDescription(photo))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { vm.editPhoto(photo) }
        .contextMenu { photoMenu(photo) }
        // Sibling overlays keep clicks on ratings and marks out of the editor gesture.
        .overlay(alignment: .top) {
            if controls { markControls(photo, layout: layout) }
        }
    }

    private func thumbnailCaption(_ photo: LibraryPhoto, selected: Bool, recommended: Bool) -> some View {
        let stars = library.rating(for: photo)
        return HStack(spacing: 5) {
            if recommended {
                Image(systemName: "crown.fill").help(zh ? "本组推荐" : "Recommended")
            }
            Text(photo.displayName).lineLimit(1).truncationMode(.middle)
                .fontWeight(selected ? .semibold : .regular)
            if stars > 0 {
                HStack(spacing: 2) {
                    Text("\(stars)").monospacedDigit()
                    Image(systemName: "star.fill").foregroundStyle(PhotoMarkInk.gold)
                }
                .fixedSize()
            }
            if library.isPicked(photo) {
                Image(systemName: "heart.fill").foregroundStyle(PhotoMarkInk.red)
            } else if library.isMarked(photo) {
                Image(systemName: "trash.fill")
                    .foregroundStyle(PhotoMarkInk.red)
                    .overlay(alignment: .bottomTrailing) { PendingDeletionClock(size: 10) }
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(Color.primary.opacity(selected ? 1 : 0.72))
    }

    private func markDescription(_ photo: LibraryPhoto) -> String {
        var labels: [String] = []
        if library.isPicked(photo) { labels.append(zh ? "已选" : "Picked") }
        if library.isMarked(photo) { labels.append(zh ? "待删除" : "Marked for deletion") }
        let stars = library.rating(for: photo)
        if stars > 0 { labels.append(ratingTitle(stars)) }
        if library.analysis.result(for: photo)?.isRecommended == true {
            labels.append(zh ? "本组推荐" : "Recommended")
        }
        return labels.joined(separator: ", ")
    }

    @ViewBuilder private func photoMenu(_ photo: LibraryPhoto) -> some View {
        Button(vm.strings.enterDarkroom, systemImage: StudioStyle.darkroomSymbol) {
            vm.editPhoto(photo)
        }.disabled(!photo.isAvailable)
        let viewing = library.isPreviewing && library.selection == photo.id
        Button(viewing ? (zh ? "返回网格" : "Grid") : (zh ? "查看大图" : "Preview"),
               systemImage: viewing ? "square.grid.2x2" : "eye") {
            library.selection = photo.id
            if viewing || !library.isPreviewing { library.togglePreview() }
            focused = true
        }
        let album = library.quick.target
        let ids = !library.isPreviewing && library.selectedIDs.contains(photo.id) ? library.selectedIDs : [photo.id]
        let remove = ids.isSubset(of: album.members)
        Button(remove ? (zh ? "从「\(album.title(zh))」移出" : "Remove from “\(album.title(zh))”")
                      : (zh ? "加入「\(album.title(zh))」" : "Add to “\(album.title(zh))”"),
               systemImage: remove ? "bookmark.fill" : "bookmark") { library.toggleQuick(ids) }
        if photo.canReview {
            pickButton(photo)
            Menu(zh ? "星级" : "Rating", systemImage: "star") {
                ForEach([5, 4, 3, 2, 1, 0] as [UInt8], id: \.self) { stars in
                    Button(ratingTitle(stars)) { rate(photo, stars: stars) }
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

    @ViewBuilder private func markControls(_ photo: LibraryPhoto, layout: PhotoMarkLayout) -> some View {
        if photo.canReview {
            VStack(spacing: 4) {
                HStack(spacing: 0) {
                    deletionButton(photo, onPhoto: true)
                        .buttonStyle(PhotoMarkStyle(layout: layout, kind: .deletion, active: library.isMarked(photo)))
                    Spacer(minLength: 4)
                    ratingButtons(photo, layout: layout)
                    Spacer(minLength: 4)
                    pickButton(photo)
                        .buttonStyle(PhotoMarkStyle(layout: layout, kind: .pick, active: library.isPicked(photo)))
                }
                .labelStyle(.iconOnly)
                if let count = batchCount(photo) {
                    Text(zh ? "共 \(count) 张" : "\(count) selected")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .padding(.horizontal, 8).frame(height: 19)
                        .foregroundStyle(.white).background(.black.opacity(0.78), in: Capsule())
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .padding([.horizontal, .top], layout.inset)
            // Paging to an already marked picture isn't a new pick.
            .id(photo.id)
        }
    }

    private func batchCount(_ photo: LibraryPhoto) -> Int? {
        let ids = library.selectedIDs
        return ids.count > 1 && ids.contains(photo.id) ? ids.count : nil
    }

    private func markLabel(_ title: String, photo: LibraryPhoto) -> String {
        guard let count = batchCount(photo) else { return "\(title) · \(photo.displayName)" }
        return zh ? "\(title)，应用于选中的 \(count) 张照片" : "\(title), applies to \(count) selected photos"
    }

    private func apply(_ action: LibraryMarkAction, to photo: LibraryPhoto) {
        if library.selectedIDs.contains(photo.id) && library.selectedIDs.count > 1 {
            vm.applyLibraryMark(action, to: library.selectedPhotos)
        } else {
            if library.visible.contains(where: { $0.id == photo.id }) { library.selection = photo.id }
            vm.applyLibraryMark(action, to: [photo])
        }
    }

    private func firstMarkHint(_ photo: LibraryPhoto) -> String {
        if library.selectedIDs.count > 1 && library.selectedIDs.contains(photo.id) {
            return zh ? "\n应用于选中的 \(library.selectedIDs.count) 张照片" :
                "\nApplies to \(library.selectedIDs.count) selected photos"
        }
        guard photo.imported == nil else { return "" }
        return zh ? "\n首次标记会将照片加入图库，保留已有调整。" :
            "\nYour first mark adds this photo to the library and keeps existing edits."
    }

    private func pickButton(_ photo: LibraryPhoto) -> some View {
        let picked = library.isPicked(photo)
        let multiple = library.selectedIDs.count > 1 && library.selectedIDs.contains(photo.id)
        let title = multiple ? (zh ? "切换爱心" : "Toggle Picks") :
            (picked ? vm.strings.unpickPhoto : vm.strings.pickPhoto)
        return Button(title, systemImage: picked ? StudioStyle.pickedPhotosSymbol : "heart") {
            focused = true
            apply(.pick, to: photo)
        }
        .accessibilityLabel(markLabel(title, photo: photo))
        .help("\(title)  P" + firstMarkHint(photo))
    }

    private func deletionButton(_ photo: LibraryPhoto, onPhoto: Bool = false) -> some View {
        let marked = library.isMarked(photo)
        let multiple = library.selectedIDs.count > 1 && library.selectedIDs.contains(photo.id)
        let title = multiple ? (zh ? "切换待删除标记" : "Toggle Deletion Marks") :
            marked ? (zh ? "取消删除标记" : "Unmark for Deletion") : (zh ? "标记删除" : "Mark for Deletion")
        let hint = zh ? "在「待删除」中确认后才会删除原片。" : "Review marked files before removing originals."
        let symbol = marked ? (onPhoto ? "trash.fill" : "trash.slash") : "trash"
        return Button(title, systemImage: symbol) {
            focused = true
            apply(.deletion, to: photo)
        }
        .accessibilityLabel(markLabel(title, photo: photo))
        .help(!marked && !photo.canMarkForDeletion
              ? (zh ? "原片不可用或正在查看项目副本，无法标记删除。" :
                    "The original is unavailable or this is a protected project copy.")
              : "\(title)  Delete / X\n\(hint)" + firstMarkHint(photo))
        .disabled(!marked && !photo.canMarkForDeletion)
    }

    private func ratingTitle(_ stars: UInt8) -> String {
        if stars == 0 { return zh ? "清除星级" : "Clear Rating" }
        return LibraryCollection.stars(stars).title(vm.language)
    }

    private func rate(_ photo: LibraryPhoto, stars: UInt8) {
        focused = true
        apply(.rating(stars), to: photo)
    }

    private func ratingButtons(_ photo: LibraryPhoto, layout: PhotoMarkLayout) -> some View {
        let rating = library.rating(for: photo)
        return HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { value in
                let stars = UInt8(value)
                let multiple = library.selectedIDs.count > 1 && library.selectedIDs.contains(photo.id)
                let next: UInt8 = stars == rating && !multiple ? 0 : stars
                Button {
                    rate(photo, stars: next)
                } label: {
                    Image(systemName: "star")
                        .font(.system(size: layout.starSize, weight: stars <= rating ? .light : .regular))
                        .foregroundStyle(stars <= rating ? PhotoMarkInk.goldEdge : PhotoMarkInk.outline)
                        .background {
                            if stars <= rating {
                                Image(systemName: "star.fill")
                                    .font(.system(size: layout.starSize, weight: .light))
                                    .foregroundStyle(PhotoMarkInk.gold)
                            }
                        }
                        .frame(width: layout.starWidth, height: layout.diameter)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(markLabel(ratingTitle(next), photo: photo))
                .accessibilityAddTraits(rating == stars ? .isSelected : [])
                .help("\(ratingTitle(next))  \(next)" + firstMarkHint(photo))
            }
        }
        .padding(.horizontal, 4)
        .photoControlSurface(height: layout.faceDiameter)
        .fixedSize()
    }

    private func addButton(_ photo: LibraryPhoto) -> some View {
        Button(vm.strings.addToLibrary, systemImage: "square.and.arrow.down") { vm.addToLibrary(photo) }
            .disabled(!photo.isAvailable || vm.isOpening || vm.isImporting)
            .help(zh ? "记录原片位置，保留已有调整" :
                    "Reference the original and keep existing edits.")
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
        let narrow = library.gridWidth < 730
        return HStack(spacing: narrow ? 6 : 10) {
            if library.selectedIDs.count > 1 {
                Text(zh ? "选中 \(library.selectedIDs.count) 张" : "\(library.selectedIDs.count) selected")
                    .fontWeight(.medium).monospacedDigit().fixedSize()
                if !library.isPreviewing {
                    Button(zh ? "同步对比" : "Compare", systemImage: "rectangle.split.2x1") {
                        comparison = LibraryComparison(library.selectedPhotos)
                    }
                    .labelStyle(.iconOnly)
                    .disabled(!LibraryComparison.counts.contains(library.selectedIDs.count))
                    .help(zh ? "选择 2 至 4 张照片同步缩放对比" : "Select 2 to 4 photos to compare with linked zoom")
                }
                Divider().frame(height: 16)
            } else if library.selection == nil || !narrow || (library.collection != .marked && !library.isPreviewing) {
                Text(zh ? "\(library.visible.count) 张" : library.visible.count == 1 ? "1 photo" : "\(library.visible.count) photos")
                    .monospacedDigit().foregroundStyle(.secondary).fixedSize()
                Divider().frame(height: 16)
            }
            if let photo = library.selected {
                VStack(alignment: .leading, spacing: 2) {
                    Text(photo.displayName).fontWeight(.medium).lineLimit(1)
                        .truncationMode(.middle).help(photo.primaryURL.path)
                    Text(details(photo)).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).help(details(photo))
                }
                Spacer(minLength: 0)
                diagnosticsToggle
                Divider().frame(height: 16)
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
                if photo.canReview, library.collection != .marked {
                    ViewThatFits(in: .horizontal) {
                        pickButton(photo).labelStyle(.titleAndIcon).fixedSize()
                        pickButton(photo).labelStyle(.iconOnly)
                    }
                    deletionButton(photo).labelStyle(.iconOnly)
                }
                Button {
                    if library.isPreviewing { library.exitPreview() }
                    else { library.togglePreview() }
                    focused = true
                } label: {
                    if library.isPreviewing {
                        Label(zh ? "返回网格" : "Grid", systemImage: "square.grid.2x2")
                    } else {
                        Label(zh ? "查看大图" : "Preview", systemImage: "eye")
                    }
                }
                .labelStyle(.iconOnly)
                .keyboardShortcut(library.isPreviewing ? .cancelAction : nil)
                .help(zh ? "空格键切换大图，Esc 返回网格并显示侧栏" :
                        "Space toggles preview. Esc returns to the grid and shows the sidebar.")
                DarkroomButton(language: vm.language) { vm.editPhoto(photo) }
                    .disabled(!photo.isAvailable || vm.isOpening || vm.isExporting || vm.isGeneratingAI)
            } else {
                Spacer(minLength: 0)
                diagnosticsToggle
            }
            if library.collection == .marked { deleteAllButton }
        }
        .padding(.horizontal, 14).frame(height: 50)
        .background(StudioStyle.panel)
    }

    private var diagnosticsToggle: some View {
        let preview = library.isPreviewing
        let title = preview ? (zh ? "叠加 RGB 直方图" : "Overlay RGB Histogram") : vm.strings.reviewDiagnostics
        let description = preview
            ? (zh ? "在左下角叠加直方图。按 F 单独切换对焦标记。" : "Overlay the RGB histogram. Press F to toggle focus marks separately.")
            : (zh ? "在每张照片上显示相机记录的对焦点和预览 RGB 直方图。" : "Show recorded camera focus points and a preview RGB histogram on each thumbnail.")
        return Toggle(isOn: preview ? $showPreviewHistogram : $showDiagnostics) {
            ViewThatFits(in: .horizontal) {
                Text(title).fixedSize()
                Text(preview ? (zh ? "直方图" : "Histogram") : (zh ? "焦点与直方图" : "AF & Histogram")).fixedSize()
            }
        }
        .toggleStyle(.checkbox)
        .accessibilityLabel(title)
        .help(description)
        .onChange(of: preview ? showPreviewHistogram : showDiagnostics) { focused = true }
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
                if library.gridWidth >= 730 { Text("⌘⌫").opacity(0.8).accessibilityHidden(true) }
            }
            .frame(minHeight: 34).fixedSize()
        }
        .buttonStyle(StudioActionStyle())
        .disabled(count == 0 || vm.isOpening || vm.isImporting)
        .help(zh ? "核对全部待删除的原片和配对文件，包括搜索隐藏的照片  ⌘⌫" :
                "Review all marked originals and companions, including photos hidden by search  ⌘⌫")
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
    var showDiagnostics = false
    var metadata: IngestPhotoMetadata?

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
                LibraryFocusThumbnail(photo: photo, maxEdge: previewEdge, enabled: showDiagnostics, metadata: metadata)
                    .overlay(alignment: .bottomLeading) {
                        if showDiagnostics { ReviewHistogramOverlay(source: .preview(of: photo), language: language) }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if edge > 80 && (photo.isEdited || photo.isRaw) {
                            GeometryReader { bounds in
                                let compact = showDiagnostics && bounds.size.width < 162
                                HStack(spacing: 4) {
                                    if photo.isRaw { Text(photo.isRawJpegPair ? "RAW+JPG" : "RAW") }
                                    if photo.isEdited { Image(systemName: StudioStyle.darkroomSymbol) }
                                }
                                .font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                                .padding(.horizontal, 5).padding(.vertical, 3)
                                .foregroundStyle(.white).background(.black.opacity(0.68), in: .rect(cornerRadius: 4))
                                .frame(maxWidth: compact ? bounds.size.width * 0.48 : .infinity, alignment: .trailing)
                                .padding(6)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            }
                            .allowsHitTesting(false)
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
