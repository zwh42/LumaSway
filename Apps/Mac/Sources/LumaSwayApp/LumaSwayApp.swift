import LumaSwayCore
import SwiftUI

@main
struct LumaSwayApp: App {
    @State private var vm = EditorViewModel()

    var body: some Scene {
        WindowGroup(vm.strings.appTitle) {
            MainWorkspaceView(vm: vm)
                .frame(minWidth: 880, minHeight: 580)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1220, height: 770)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(vm.strings.openPhoto) {
                    vm.openPhotoPanel()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button(vm.strings.openProject) {
                    vm.openProjectPanel()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button(vm.strings.loadDemo) {
                    vm.loadBuiltInDemo()
                }

                Divider()

                Button(vm.strings.exportPhoto) {
                    vm.showExportSheet = true
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(!vm.hasProject)
            }

            CommandGroup(replacing: .appSettings) {
                Button(vm.strings.aiSettings) { vm.showSettingsSheet = true }
                    .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(replacing: .undoRedo) {
                Button(vm.strings.undo) {
                    vm.undo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(vm.inspect?.canUndo != true)

                Button(vm.strings.redo) {
                    vm.redo()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(vm.inspect?.canRedo != true)
            }

            CommandMenu("Studio") {
                Button(vm.strings.agentPanelToggle) {
                    vm.showAgentStudio.toggle()
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(!vm.hasProject)

                Divider()

                Button(vm.strings.basicMode) {
                    vm.inspectorTab = .basic
                }
                .keyboardShortcut("1", modifiers: .command)

                Button(vm.strings.proMode) {
                    vm.inspectorTab = .pro
                }
                .keyboardShortcut("2", modifiers: .command)

                Button(vm.strings.presetsMode) {
                    vm.inspectorTab = .presets
                }
                .keyboardShortcut("3", modifiers: .command)

                Divider()

                Button(vm.strings.cropPhoto) { vm.startCropping() }
                    .disabled(vm.inspect?.readOnly != false)
                Button(vm.strings.photoInfo) { vm.showExifEditor = true }
                    .keyboardShortcut("i", modifiers: .command)
                    .disabled(!vm.hasProject)

                Button(vm.strings.compareSplit) {
                    vm.showSplitCompare.toggle()
                }
                .keyboardShortcut("\\", modifiers: [])
                .disabled(!vm.hasProject)
            }
        }
    }
}
