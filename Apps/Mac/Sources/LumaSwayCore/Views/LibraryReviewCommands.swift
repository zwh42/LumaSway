import SwiftUI

/// Menu actions and key equivalents use the same visible selection as the photo buttons.
public struct LibraryReviewItems: View {
    private let vm: EditorViewModel
    @FocusedValue(\.studioKeysAvailable) private var acceptsKeys
    private var library: LibraryBrowser { vm.library }
    private var zh: Bool { vm.language == .zhCN }
    private var available: Bool { !vm.showBatchImport && !vm.isEditing && !vm.isOpening && !vm.isImporting }

    public init(vm: EditorViewModel) { self.vm = vm }

    public var body: some View {
        Group {
            selection
            Divider()
            item("切换快速收藏", "Toggle Quick Collection", "q") { library.toggleQuickSelection() }
                .disabled(library.selection == nil)
            flags
            Menu(zh ? "星级" : "Rating", systemImage: "star") {
                ratings(advance: false)
                Divider()
                item("增加一星", "Increase Rating", "]") { vm.markCurrentSelection(.adjustRating(1)) }
                item("减少一星", "Decrease Rating", "[") { vm.markCurrentSelection(.adjustRating(-1)) }
            }
            .disabled(library.selection == nil)
            Menu(zh ? "标记后前进" : "Mark and Advance", systemImage: "arrow.right") {
                item("选中后前进", "Pick and Advance", "p", .shift) { vm.markCurrentSelection(.pick, advance: true) }
                item("标为待删除后前进", "Reject and Advance", "x", .shift) { vm.markCurrentSelection(.deletion, advance: true) }
                    .disabled(!canMark)
                item("清除标记后前进", "Unflag and Advance", "u", .shift) { vm.markCurrentSelection(.clearFlags, advance: true) }
                Divider()
                ratings(advance: true)
            }
            .disabled(library.selectedIDs.count != 1)
            Divider()
            viewing
            Divider()
            item("核对全部待删除文件…", "Review All Marked Files…", .delete, .command) { vm.finishReview() }
                .disabled(library.collection != .marked || vm.deletion.markedPaths.isEmpty)
        }
        .disabled(!available)
    }

    private var selection: some View {
        Group {
            item("全选照片　⌘A", "Select All Photos    ⌘A", "a", .control) { library.selectAll() }
            item("取消选择", "Deselect All", "d", .command) { library.deselectAll() }
            item("反选", "Invert Selection", "i", .command) { library.invertSelection() }
            Menu(zh ? "更多选择方式" : "More Selection Options") {
                item("取消选择", "Deselect All", "a", [.command, .shift]) { library.deselectAll() }
                item("只选当前照片", "Select Only Active Photo", "d", [.command, .shift]) {
                    if let id = library.selection { library.select(id) }
                }
                item("选择已加爱心的照片", "Select Picks", "a", [.command, .option]) { library.selectPicks() }
                item("取消选择当前照片", "Deselect Active Photo", "/") {
                    if let id = library.selection { library.select(id, toggling: true) }
                }
                Divider()
                Text(zh ? "连续选择　⇧ 点按" : "Select a range    ⇧ Click")
                Text(zh ? "逐张增减　⌘ 点按" : "Toggle a photo    ⌘ Click")
                Text(zh ? "扩展选区　⇧ 方向键" : "Extend selection    ⇧ Arrow keys")
            }
        }
        .disabled(library.isPreviewing || library.visible.isEmpty)
    }

    private var canMark: Bool {
        library.selectedIDs.count > 1 || library.selected.map { $0.canMarkForDeletion || library.isMarked($0) } == true
    }

    private var flags: some View {
        Group {
            item("切换爱心", "Toggle Pick", "p") { vm.markCurrentSelection(.pick) }
            item("切换待删除标记　⌫", "Toggle Deletion Mark    ⌫", "x") { vm.markCurrentSelection(.deletion) }.disabled(!canMark)
            item("清除爱心和待删除标记", "Clear Pick and Deletion Flags", "u") { vm.markCurrentSelection(.clearFlags) }
        }
        .disabled(library.selection == nil)
    }

    private func ratings(advance: Bool) -> some View {
        ForEach(0...5, id: \.self) { value in
            let stars = UInt8(value)
            let title = value == 0 ? (zh ? "清除星级" : "Clear Rating") : LibraryCollection.stars(stars).title(vm.language)
            Button(title) { vm.markCurrentSelection(.rating(stars), advance: advance) }
                .keyboardShortcut(shortcut(KeyEquivalent(Character(String(value))), advance ? .shift : []))
        }
    }

    private var viewing: some View {
        Group {
            item("搜索照片或文件夹", "Find Photos or Folders", "f", .command) {
                library.sidebarVisible = true
                library.searchRequested = true
            }
            item("显示或隐藏侧栏", "Toggle Sidebar", "s", [.command, .control]) { library.sidebarVisible.toggle() }
            item("返回照片网格", "Show Grid", "g") { library.exitPreview() }
            item("查看大图", "Loupe View", "e") {
                if !library.isPreviewing { library.togglePreview() }
            }.disabled(library.visible.isEmpty)
            item("切换网格与大图", "Toggle Preview", .space) { library.togglePreview() }
                .disabled(library.visible.isEmpty)
            item("进入暗房", "Enter Darkroom", "d") { edit() }.disabled(library.selected?.isAvailable != true)
            Menu(zh ? "浏览与检查" : "Browse and Inspect") {
                item("返回网格并显示侧栏", "Return to Grid with Sidebar", .escape) { library.exitPreview() }
                    .disabled(!library.isPreviewing && library.sidebarVisible)
                item("进入暗房", "Enter Darkroom", .return) { edit() }.disabled(library.selected?.isAvailable != true)
                item("在访达中显示", "Show in Finder", "r", .command) {
                    NSWorkspace.shared.activateFileViewerSelecting(library.selectedPhotos.map(\.primaryURL))
                }.disabled(library.selection == nil)
                Divider()
                item("第一张", "First Photo", .home) { library.selectBoundary(last: false) }
                item("最后一张", "Last Photo", .end) { library.selectBoundary(last: true) }
                Text(zh ? "移动选择　方向键" : "Move selection    Arrow keys")
                Divider()
                item("放大", "Zoom In", "=") { vm.zoom(by: 1) }
                item("缩小", "Zoom Out", "-") { vm.zoom(by: -1) }
                item("切换细节放大", "Toggle Detail Zoom", "z") {
                    if !library.isPreviewing { library.togglePreview() }
                    library.toggleFocusZoom()
                }
                item("显示或隐藏对焦点", "Toggle Focus Point", "f") { library.showFocus.toggle() }
                    .disabled(!library.isPreviewing)
                item("显示或隐藏照片信息", "Toggle Photo Info", "i") { library.showInfo.toggle() }
                    .disabled(!library.isPreviewing)
            }
            .disabled(library.visible.isEmpty)
        }
    }

    private func edit() {
        if let photo = library.selected { vm.editPhoto(photo) }
    }

    private func item(_ chinese: String, _ english: String, _ key: KeyEquivalent,
                      _ modifiers: EventModifiers = [], action: @escaping () -> Void) -> some View {
        Button(zh ? chinese : english, action: action).keyboardShortcut(shortcut(key, modifiers))
    }

    private func shortcut(_ key: KeyEquivalent, _ modifiers: EventModifiers) -> KeyboardShortcut? {
        available && acceptsKeys == true ? KeyboardShortcut(key, modifiers: modifiers) : nil
    }
}

private extension EditorViewModel {
    func markCurrentSelection(_ action: LibraryMarkAction, advance: Bool = false) {
        guard let photo = library.selected, !advance || library.selectedIDs.count == 1 else { return }
        if advance && (!photo.canReview || (action == .deletion && !photo.canMarkForDeletion)) { return }
        let alreadySet = advance && ((action == .pick && library.isPicked(photo)) ||
                                     (action == .deletion && library.isMarked(photo)))
        if !alreadySet { applyLibraryMark(action, to: library.selectedPhotos) }
        // Marking inside a filtered collection may already have moved the selection.
        if advance && library.selection == photo.id { library.move(by: 1) }
    }
}

extension LibraryMarkAction {
    static func shortcut(_ key: String, advancing: Bool) -> Self? {
        switch key {
        case "p": return .pick
        case "x": return .deletion
        case "u": return .clearFlags
        case "[" where !advancing: return .adjustRating(-1)
        case "]" where !advancing: return .adjustRating(1)
        default:
            guard key.count == 1, let stars = UInt8(key), stars <= 5 else { return nil }
            return .rating(stars)
        }
    }
}

/// Edit owns ⌘A, and key equivalents in dynamically built rating submenus
/// may be unavailable before the first menu update. Route these actions
/// directly in the grid window, leaving input fields and other windows alone.
struct LibraryKeyboardRegion: NSViewRepresentable {
    let vm: EditorViewModel

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak view, weak vm] event in
            guard let vm, !vm.isOpening, !vm.isImporting, !vm.isEditing, !vm.showBatchImport,
                  let window = view?.window, event.window === window,
                  StudioShortcutScope.acceptsKeys(in: window) else { return event }
            let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
            let key = event.characters(byApplyingModifiers: [])?.lowercased() ?? ""
            if flags == .command && key == "z", vm.library.bulkMarkUndo != nil {
                if !event.isARepeat { vm.undoLibraryMark() }
                return nil
            }
            if (flags == .command || flags == .control) && key == "a" && !vm.library.isPreviewing {
                vm.library.selectAll()
                return nil
            }
            if flags.isEmpty && key == "q" {
                if !event.isARepeat { vm.library.toggleQuickSelection() }
                return nil
            }
            let advance = flags == .shift
            guard flags.isEmpty || advance,
                  let action = LibraryMarkAction.shortcut(key, advancing: advance) else { return event }
            // Holding P or X must not repeatedly toggle or flag a whole sequence.
            if !event.isARepeat { vm.markCurrentSelection(action, advance: advance) }
            return nil
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
    }

    final class Coordinator { var monitor: Any? }
}
