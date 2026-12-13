import AppKit
import SwiftUI

/// Commands for card and folder preselection. The workspace handles single keys
/// locally so that typing in a sheet never changes the import decisions.
public struct ImportReviewCommands: View {
    private let vm: EditorViewModel
    private var batch: BatchImportViewModel { vm.batchImport }
    private var zh: Bool { vm.language == .zhCN }

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    private var available: Bool {
        vm.showBatchImport && !vm.isOpening && !vm.isImporting && !vm.showSettingsSheet
            && !batch.isScanning && !batch.showSettlementSheet && !batch.showImportSheet && !batch.showShortcuts
    }

    public var body: some View {
        Group {
            Group {
                selection.disabled(batch.viewMode != .grid)
                Divider()
                decisions.disabled(batch.viewMode == .grid && batch.gridSelection.ids.isEmpty)
                command(zh ? "切换仅看保留" : "Toggle Kept Photos Only", "⇧P") {
                    batch.activeFilter = batch.activeFilter == .picked ? .all : .picked
                }
                Divider()
                navigation
                views
            }
            .disabled(batch.allItems.isEmpty)
            Divider()
            command(zh ? "显示或隐藏来源栏" : "Toggle Source Sidebar", "S") {
                batch.showSourceSidebar.toggle()
            }
            command(zh ? "快捷键与多选手势…" : "Shortcuts and Selection Gestures…") {
                batch.showShortcuts = true
            }
            .disabled(batch.allItems.isEmpty)
        }
        .disabled(!available)
    }

    @ViewBuilder private var selection: some View {
        // Leave ⌘A with the standard Edit menu. The grid intercepts it only while reviewing.
        command(zh ? "全选已展开的照片" : "Select All Expanded Photos", "⌘A / ⌃A") {
            batch.selectAllGridItems()
        }
        command(zh ? "取消全选" : "Deselect All", "⇧⌘A") { batch.deselectAllGridItems() }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(batch.gridSelection.ids.isEmpty)
        command(zh ? "反选" : "Invert Selection", "⌘I") { batch.invertGridSelection() }
        command(zh ? "向前扩选" : "Extend Selection Backward", "⇧←") {
            batch.moveInGrid(by: -1, extending: true)
        }
        command(zh ? "向后扩选" : "Extend Selection Forward", "⇧→") {
            batch.moveInGrid(by: 1, extending: true)
        }
    }

    @ViewBuilder private var decisions: some View {
        command(zh ? "保留" : "Keep", "P / ↑") { batch.applyReviewFlag(.picked) }
        command(zh ? "跳过" : "Skip", "X / ↓") { batch.applyReviewFlag(.rejected) }
        command(zh ? "改回待定" : "Clear Mark", "U") { batch.applyReviewFlag(.unflagged) }
        Menu(zh ? "星级" : "Rating") {
            ForEach(1...5, id: \.self) { rating in
                command(LibraryCollection.stars(UInt8(rating)).title(vm.language), String(rating)) {
                    batch.applyReviewRating(UInt8(rating))
                }
            }
            command(zh ? "清除星级" : "Clear Rating", "0") { batch.applyReviewRating(0) }
        }
        Menu(zh ? "颜色标签" : "Color Label") {
            ForEach(Array(ColorLabel.taggedCases.enumerated()), id: \.element) { index, label in
                command(label.title(vm.language), index < 4 ? String(index + 6) : "") {
                    batch.applyReviewLabel(label)
                }
            }
            command(zh ? "清除色标" : "Clear Color Label") { batch.applyReviewLabel(.none) }
        }
    }

    private var navigation: some View {
        Menu(zh ? "浏览" : "Navigate") {
            command(zh ? "上一张" : "Previous Photo", "←") { batch.navigateReviewPhoto(-1) }
            command(zh ? "下一张" : "Next Photo", "→") { batch.navigateReviewPhoto(1) }
            command(zh ? "上一组" : "Previous Group", "[") { batch.selectPreviousGroup() }
            command(zh ? "下一组" : "Next Group", "]") { batch.selectNextGroup() }
        }
    }

    @ViewBuilder private var views: some View {
        command(zh ? "分组" : "Groups", "G") { batch.viewMode = .grid }
        command(zh ? "大图" : "Loupe", "E") { batch.viewMode = .loupe }
        command(zh ? "切换对比" : "Toggle Compare", "C") {
            batch.viewMode = batch.viewMode == .compare ? .loupe : .compare
        }
        command(zh ? "切换大图和分组" : "Toggle Loupe and Groups", zh ? "空格" : "Space") {
            batch.viewMode = batch.viewMode == .loupe ? .grid : .loupe
        }
        command(zh ? "返回分组并显示来源栏" : "Show Groups and Source Sidebar", "Esc") {
            batch.returnToGroups()
        }
        command(zh ? "缩略图带" : "Filmstrip", "T") { batch.showFilmstrip.toggle() }
            .disabled(batch.viewMode != .loupe)
        command(zh ? "照片信息" : "Photo Info", "I") { batch.showLoupeInspector.toggle() }
            .disabled(batch.viewMode != .loupe)
        command(zh ? "对焦框" : "Focus Overlay", "F") { batch.showFocusOverlay.toggle() }
        command(zh ? "查焦" : "Focus Zoom", "Z") { batch.toggleReviewZoom() }
            .disabled(batch.viewMode == .grid)
    }

    private func command(_ title: String, _ hint: String = "", action: @escaping () -> Void) -> some View {
        Button(hint.isEmpty ? title : "\(title)    \(hint)") {
            guard available, let window = NSApp.keyWindow, window.attachedSheet == nil,
                  window.sheetParent == nil, NSApp.modalWindow == nil,
                  !(window.firstResponder is NSTextView) else { return }
            action()
        }
    }
}
