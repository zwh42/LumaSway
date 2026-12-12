import LumaSwayCore
import SwiftUI

@main
struct LumaSwayApp: App {
    @State private var vm = EditorViewModel()
    #if LUMASWAY_LOCAL_ADVISOR_ONLY
    @Environment(\.openWindow) private var openWindow
    #endif

    var body: some Scene {
        WindowGroup(vm.strings.darkroomTitle) {
            MainWorkspaceView(vm: vm)
                .navigationTitle(vm.showBatchImport ? vm.strings.batchImport : (vm.hasProject && !vm.showHome ? vm.strings.darkroomTitle : vm.strings.photoLibrary))
                .frame(minWidth: 880, minHeight: 580)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1220, height: 770)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(vm.language == .zhCN ? "关于弄影" : "About LumaSway", systemImage: "info.circle") {
                    NSApp.orderFrontStandardAboutPanel(options: [.applicationName: vm.strings.appTitle])
                }
                #if LUMASWAY_LOCAL_ADVISOR_ONLY
                Button(vm.strings.privacyPolicy, systemImage: "hand.raised") {
                    openWindow(id: "privacy")
                }
                Button(vm.strings.thirdPartyNotices, systemImage: "doc.text") {
                    openWindow(id: "notices")
                }
                #endif
            }

            CommandGroup(replacing: .newItem) {
                Button(vm.strings.openPhoto, systemImage: "photo.badge.plus") {
                    vm.showBatchImport = false
                    vm.openPhotoPanel()
                }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(vm.isImporting)

                Button(vm.strings.importPhotos, systemImage: "square.and.arrow.down") { vm.importPhotos() }
                .disabled(vm.isImporting || vm.isOpening || vm.batchImport.showSettlementSheet || vm.batchImport.showImportSheet)

                Button(vm.strings.batchImport, systemImage: "sdcard") { vm.openBatchImport() }
                    .disabled(vm.isImporting || vm.isOpening)

                Button(vm.strings.reviewPhotos, systemImage: "rectangle.stack") { vm.reviewPhotos() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                    .disabled(vm.isImporting || vm.isOpening || vm.favoriteLibrary.count == 0)

                Button(vm.strings.importedPhotos, systemImage: "photo.on.rectangle.angled") {
                    vm.showLibrary(imported: true)
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(vm.isImporting || vm.batchImport.showSettlementSheet || vm.batchImport.showImportSheet || vm.isOpening)

                Button(vm.strings.pickedPhotos, systemImage: "heart.fill") { vm.showPicks() }
                    .disabled(vm.isImporting || vm.isOpening)

                Button(vm.strings.openProject, systemImage: "folder") {
                    vm.showBatchImport = false
                    vm.openProjectPanel()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(vm.isImporting)

                Button(vm.strings.loadDemo, systemImage: "photo") {
                    vm.loadBuiltInDemo()
                }
                .disabled(vm.isImporting)

                Divider()

                Button(vm.strings.exportPhoto, systemImage: "square.and.arrow.up") {
                    vm.requestExport()
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(!vm.isEditing || vm.isGeneratingAI)
            }

            #if !LUMASWAY_LOCAL_ADVISOR_ONLY
            CommandGroup(replacing: .appSettings) {
                Button(vm.strings.aiSettings, systemImage: "cpu") { vm.showSettingsSheet = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
            #endif

            CommandGroup(replacing: .undoRedo) {
                Button(vm.strings.undo, systemImage: "arrow.uturn.backward") {
                    vm.undo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!vm.canAdjust || vm.inspect?.canUndo != true)

                Button(vm.strings.redo, systemImage: "arrow.uturn.forward") {
                    vm.redo()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!vm.canAdjust || vm.inspect?.canRedo != true)
            }

            CommandMenu(vm.language == .zhCN ? "暗房" : "Studio") {
                Button { vm.showAgentStudio.toggle() } label: {
                    Label { Text(vm.strings.agentPanelToggle) } icon: { Image(nsImage: AgentRobotIcon.menuImage) }
                }
                    .keyboardShortcut("l", modifiers: .command)
                    .disabled(!vm.isEditing)
                Button(vm.language == .zhCN ? "切换调整面板" : "Toggle Inspector", systemImage: "sidebar.right") { vm.toggleInspector() }
                    .keyboardShortcut("i", modifiers: [.option, .command])
                    .disabled(!vm.isEditing)
                Divider()
                ForEach(Array(InspectorTab.allCases.enumerated()), id: \.element) { index, tool in
                    Button(tool.title(vm.language), systemImage: tool.symbol) { vm.selectTool(tool) }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                        .disabled(!vm.isEditing)
                }
                Divider()
                Button(vm.strings.cropPhoto, systemImage: "crop") { vm.startCropping() }
                    .disabled(!vm.canAdjust)
                Button(vm.strings.photoInfo, systemImage: "info.circle") { vm.showExifEditor = true }
                    .keyboardShortcut("i", modifiers: .command)
                    .disabled(!vm.isEditing || vm.activeTurnId != nil)
                Button(vm.strings.compareSplit, systemImage: "rectangle.split.2x1") {
                    vm.showSplitCompare = vm.peekingOriginal || !vm.showSplitCompare
                    vm.peekingOriginal = false
                }
                .keyboardShortcut("\\", modifiers: [])
                .disabled(!vm.isEditing)
            }

            CommandGroup(after: .toolbar) {
                Button(vm.language == .zhCN ? "重置缩放" : "Reset Zoom", systemImage: "arrow.up.left.and.arrow.down.right") { vm.zoom(by: 0) }
                    .keyboardShortcut("0", modifiers: .command)
                    .disabled(!vm.canZoom)
                Button(vm.language == .zhCN ? "放大" : "Zoom In", systemImage: "plus.magnifyingglass") { vm.zoom(by: 1) }
                    .keyboardShortcut("=", modifiers: .command)
                    .disabled(!vm.canZoom)
                Button(vm.language == .zhCN ? "缩小" : "Zoom Out", systemImage: "minus.magnifyingglass") { vm.zoom(by: -1) }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(!vm.canZoom)
            }
        }

        #if LUMASWAY_LOCAL_ADVISOR_ONLY
        Window(vm.strings.privacyPolicy, id: "privacy") {
            BundledDocument(resource: vm.language == .zhCN ? "PrivacyPolicy-zh-Hans.txt" : "PrivacyPolicy-en.txt",
                            language: vm.language)
        }
        .defaultSize(width: 600, height: 520)
        Window(vm.strings.thirdPartyNotices, id: "notices") {
            BundledDocument(resource: "THIRD_PARTY_NOTICES", language: vm.language)
        }
        .defaultSize(width: 640, height: 520)
        #endif
    }
}

#if LUMASWAY_LOCAL_ADVISOR_ONLY
private struct BundledDocument: View {
    let resource: String
    let language: AppLanguage

    var body: some View {
        ScrollView {
            if let url = Bundle.main.url(forResource: resource, withExtension: nil),
               let text = try? String(contentsOf: url, encoding: .utf8) {
                Text(verbatim: text)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
            } else {
                ContentUnavailableView(language == .zhCN ? "无法读取文档" : "Unable to open document",
                                       systemImage: "doc.text")
            }
        }
        .frame(minWidth: 380, minHeight: 300)
    }
}
#endif
