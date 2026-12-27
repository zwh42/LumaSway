import SwiftUI

extension FocusedValues {
    @Entry var studioKeysAvailable: Bool?
}

/// Native menu key equivalents run before SwiftUI's onKeyPress. Remove them
/// while the field editor, an Agent prompt or a sheet owns the keyboard.
struct StudioShortcutScope: ViewModifier {
    @State private var available = false

    static func acceptsKeys(in window: NSWindow?) -> Bool {
        // An input method's candidate window can become key during composition.
        guard let window, window.isKeyWindow, window.isMainWindow, window.sheetParent == nil,
              window.attachedSheet == nil, NSApp.modalWindow == nil else { return false }
        return !(window.firstResponder is NSTextInputClient || window.firstResponder is NSTextField)
    }

    func body(content: Content) -> some View {
        content
            .focusedSceneValue(\.studioKeysAvailable, available)
            .onAppear { available = Self.acceptsKeys(in: NSApp.keyWindow) }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didUpdateNotification)) { note in
                guard let window = note.object as? NSWindow, window.isKeyWindow else { return }
                let enabled = Self.acceptsKeys(in: window)
                if enabled != available { available = enabled }
            }
    }
}

/// Keep the native Edit menu (including text undo) while a field or another window is active.
public struct StudioHistoryCommands: Commands {
    private let vm: EditorViewModel
    @FocusedValue(\.studioKeysAvailable) private var acceptsKeys

    public init(vm: EditorViewModel) { self.vm = vm }

    public var body: some Commands {
        if acceptsKeys == true && vm.isEditing {
            CommandGroup(replacing: .undoRedo) {
                Button(vm.strings.undo, systemImage: "arrow.uturn.backward") { vm.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!vm.canAdjust || vm.inspect?.canUndo != true)
                Button(vm.strings.redo, systemImage: "arrow.uturn.forward") { vm.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!vm.canAdjust || vm.inspect?.canRedo != true)
            }
        } else if acceptsKeys == true && !vm.showBatchImport && vm.library.bulkMarkUndo != nil {
            CommandGroup(replacing: .undoRedo) {
                Button(vm.language == .zhCN ? "撤销批量标记" : "Undo Batch Mark",
                       systemImage: "arrow.uturn.backward") { vm.undoLibraryMark() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(vm.isOpening || vm.isImporting || vm.showDeletionSheet)
            }
        }
    }
}

public struct StudioShortcutItems: View {
    private let vm: EditorViewModel
    @FocusedValue(\.studioKeysAvailable) private var available

    public init(vm: EditorViewModel) { self.vm = vm }

    public var body: some View {
        let zh = vm.language == .zhCN
        Group {
            Button(vm.strings.backToHome, systemImage: "square.grid.2x2") {
                vm.library.exitPreview()
                vm.showLibrary()
            }
            .keyboardShortcut(key("g"))
            .disabled(vm.isImporting)
            Button(zh ? "切换适配与两倍放大" : "Toggle Fit and 2× Zoom", systemImage: "magnifyingglass") {
                vm.zoomScale = vm.zoomScale > 1 ? 1 : 2
            }
            .keyboardShortcut(key("z"))
            Button(vm.pinTitle, systemImage: vm.comparisonPin == nil ? "pin" : "pin.slash") {
                vm.toggleComparisonPin()
            }
            .keyboardShortcut(key("a"))
            .disabled(vm.comparisonPin == nil && !vm.canPinPreview)
            Button(vm.strings.compareSplit, systemImage: "rectangle.split.2x1") {
                vm.showSplitCompare = vm.peekingOriginal || !vm.showSplitCompare
                vm.peekingOriginal = false
            }
            .keyboardShortcut(key("\\"))
            Button(vm.strings.photoInfo, systemImage: "info.circle") { vm.showExifEditor = true }
                .keyboardShortcut(key("i", .command))
                .disabled(vm.activeTurnId != nil)
            Divider()
            Group {
                Button(vm.strings.cropPhoto, systemImage: "crop") { vm.startCropping() }
                    .keyboardShortcut(key("r"))
                Button(vm.strings.rotateLeft, systemImage: "rotate.left") { vm.rotate(deltaClockwise: 270) }
                    .keyboardShortcut(key("[", .command))
                Button(vm.strings.rotateRight, systemImage: "rotate.right") { vm.rotate(deltaClockwise: 90) }
                    .keyboardShortcut(key("]", .command))
                Button(vm.strings.resetAll, systemImage: "arrow.counterclockwise") { vm.resetAllControls() }
                    .keyboardShortcut(key("r", [.command, .shift]))
                    .disabled(vm.draftRecipe == .neutral)
            }
            .disabled(!vm.canAdjust)
            Divider()
            Button(vm.strings.exportPhoto, systemImage: "square.and.arrow.up") { vm.requestExport() }
                .keyboardShortcut(key("e", [.command, .shift]))
                .disabled(!vm.canRequestExport)
        }
        .disabled(!vm.isEditing)
    }

    private func key(_ key: KeyEquivalent, _ modifiers: EventModifiers = []) -> KeyboardShortcut? {
        vm.isEditing && available == true ? KeyboardShortcut(key, modifiers: modifiers) : nil
    }
}
