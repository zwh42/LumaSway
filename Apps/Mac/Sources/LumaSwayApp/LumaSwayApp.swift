import LumaSwayCore
import SwiftUI

@main
struct LumaSwayApp: App {
    @State private var vm = EditorViewModel()

    var body: some Scene {
        WindowGroup(vm.strings.appTitle) {
            MainWorkspaceView(vm: vm)
                .frame(minWidth: 960, minHeight: 620)
        }
        .windowStyle(.automatic)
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

            CommandMenu("View") {
                Button(vm.strings.basicMode) {
                    vm.mode = .basic
                }
                .keyboardShortcut("1", modifiers: .command)

                Button(vm.strings.proMode) {
                    vm.mode = .pro
                }
                .keyboardShortcut("2", modifiers: .command)

                Divider()

                Button(vm.strings.compareSplit) {
                    vm.showSplitCompare.toggle()
                }
                .keyboardShortcut("\\", modifiers: [])
                .disabled(!vm.hasProject)
            }
        }
    }
}
