import SwiftUI
import UniformTypeIdentifiers

extension StudioAppearance {
    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }
}

/// The confirmation has to belong to the frontmost window, including the export sheet.
struct ProposalConfirmation: ViewModifier {
    let vm: EditorViewModel
    var inExport = false

    func body(content: Content) -> some View {
        let zh = vm.language == .zhCN
        let presented = Binding(get: { vm.showExportSheet == inExport && vm.checks.pending != nil },
                                set: { if !$0 && vm.showExportSheet == inExport { vm.checks.pending = nil } })
        content.alert(zh ? "确认应用这组调整？" : "Apply these changes?",
                      isPresented: presented, presenting: vm.checks.pending) { input in
            Button(zh ? (inExport ? "返回选择" : "返回预览") : (inExport ? "Back to versions" : "Back to preview"),
                   role: .cancel) {}
            Button(zh ? "确认应用" : "Apply anyway") {
                if let id = vm.activeTurnId { vm.applyReviewedTurn(id: id, approved: input) }
            }
        } message: { _ in Text(vm.checks.result?.reasons(zh) ?? "") }
    }
}

/// Switch between the photo library, culling and a single-photo darkroom.
public struct MainWorkspaceView: View {
    @Bindable var vm: EditorViewModel
    @AppStorage("studioAppearance") private var appearance: StudioAppearance = .system
    @State private var isDropTargeted = false

    private struct ImportSnapshot: Equatable {
        let vision: Bool
        let entries: [FavoritePhotoEntry]
        let revision: Int
    }

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        let imports = ImportSnapshot(vision: vm.batchImport.enableVisionRefinement, entries: vm.favoriteLibrary.entries, revision: vm.library.revision)
        ZStack(alignment: .top) {
            if vm.showBatchImport {
                BatchImportWorkspaceView(vm: vm)
            } else if viewingProject {
                darkroom
            } else {
                WelcomeView(vm: vm, isDropTargeted: isDropTargeted)
            }

            if vm.isOpening {
                ProgressView(zh ? "正在打开照片…" : "Opening photo…")
                    .controlSize(.small)
                    .padding(16)
                    .background(StudioStyle.panel, in: RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.08))
            } else if let error = vm.errorMessage {
                bannerView(text: error, isError: true) { vm.errorMessage = nil }
                    .padding(.top, 14)
            } else if let status = vm.statusMessage {
                bannerView(text: status, isError: false) { vm.statusMessage = nil }
                    .padding(.top, 14)
            } else if !vm.showBatchImport, let mounted = vm.sdMonitor.lastMountedVolume {
                sdCardMountedBanner(volume: mounted)
                    .padding(.top, 14)
            }
        }
        .task(id: vm.reviewInput) {
            if let session = vm.probeSession {
                await vm.checks.refresh(vm.reviewInput, session: session)
            }
        }
        .modifier(ProposalConfirmation(vm: vm))
        .onChange(of: appearance, initial: true) { _, choice in
            NSApp.appearance = choice.nativeAppearance
        }
        // Keep classifying when the user starts editing or finishes a review.
        .task(id: imports, priority: .utility) {
            guard imports.vision else {
                vm.library.updateClassification(.init())
                return
            }
            await vm.favoriteLibrary.sceneIndex.update(imports.entries) { snapshot in
                guard !Task.isCancelled, vm.batchImport.enableVisionRefinement else { return }
                vm.library.updateClassification(snapshot)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            vm.handleDroppedURLs(urls)
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
        .toolbar { studioToolbar }
        .toolbarBackground(StudioStyle.panel, for: .windowToolbar)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .toolbar(removing: .title)
        .sheet(isPresented: $vm.showDeletionSheet) {
            LibraryDeletionSheet(vm: vm) { vm.library.finishReview() }
        }
        .sheet(isPresented: $vm.showExifEditor) {
            if let project = vm.inspect { ExifEditorSheet(vm: vm, project: project).studioSheet().id(project.projectPath) }
        }
        .sheet(item: $vm.cropEditor) { editor in
            CropEditorSheet(vm: vm, editor: editor).studioSheet()
        }
        #if !LUMASWAY_LOCAL_ADVISOR_ONLY
        .sheet(isPresented: $vm.showSettingsSheet, onDismiss: { vm.showingConnectionChoices = false }) {
            if vm.showingConnectionChoices {
                AgentConnectionOptions(vm: vm).studioSheet()
            } else {
                AiSettingsSheet(vm: vm).studioSheet()
            }
        }
        #endif
        .sheet(isPresented: $vm.showExportSheet) {
            ExportSheet(vm: vm).studioSheet()
        }
        .sheet(isPresented: $vm.showLicensesSheet) {
            LicensesSheet(vm: vm).studioSheet()
        }
        .symbolRenderingMode(.monochrome)
        .tint(StudioStyle.tint)
    }

    private var zh: Bool { vm.language == .zhCN }
    private var viewingProject: Bool { vm.hasProject && !vm.showBatchImport && !vm.showHome }

    private var darkroom: some View {
        GeometryReader { geometry in
            HSplitView {
                if vm.library.visible.count > 1, let current = vm.library.editingID,
                   vm.library.visible.contains(where: { $0.id == current }) {
                    LibraryFilmstrip(vm: vm, current: current)
                        .frame(width: 64)
                        .disabled(vm.windowAgent.locked)
                }
                VStack(spacing: 0) {
                    WindowAgentBanner(vm: vm)
                    GeometryReader { size in
                        let horizontal = size.size.width >= 700
                        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                        layout {
                            if let ref = vm.studioReference {
                                StudioReferenceView(vm: vm, reference: ref, sideBySide: horizontal)
                                    .frame(width: horizontal ? (size.size.width - 1) / 2 : nil,
                                           height: horizontal ? nil : size.size.height * 0.45)
                                Divider()
                            }
                            CanvasView(vm: vm)
                        }
                    }
                    if let turn = vm.activeTurn {
                        Divider()
                        ProposalBar(vm: vm, turn: turn).disabled(vm.windowAgent.locked)
                    }
                }
                .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
                if vm.inspectorVisible {
                    InspectorSidebarView(vm: vm)
                        .disabled(vm.windowAgent.locked)
                        .frame(minWidth: geometry.size.width < 1100 ? 326 : 354, idealWidth: 360, maxWidth: 412, maxHeight: .infinity)
                }
            }
        }
        .disabled(vm.editingAgentPrompt)
        .overlay {
            if vm.editingAgentPrompt {
                AgentPromptEditor(vm: vm)
            }
        }
        .onDisappear { vm.editingAgentPrompt = false; vm.windowAgent.stop(vm) }
        .modifier(StudioShortcutScope())
    }

    @ToolbarContentBuilder
    private var studioToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            if vm.showBatchImport {
                Button(vm.hasProject && !vm.showHome ? vm.strings.backToDarkroom : vm.strings.backToHome,
                       systemImage: "chevron.left") { vm.showBatchImport = false }
            } else if viewingProject {
                Button(vm.strings.backToHome, systemImage: "chevron.left") { vm.showLibrary() }
                    .help(vm.strings.backToHome)
                openMenu
            } else {
                Button(zh ? "显示或隐藏侧栏" : "Toggle Sidebar", systemImage: "sidebar.left") {
                    vm.library.sidebarVisible.toggle()
                }
                .help(zh ? "显示或隐藏侧栏  ⌃⌘S" : "Toggle Sidebar  ⌃⌘S")
                if vm.hasProject && vm.library.selected == nil {
                    Button(vm.strings.backToDarkroom, systemImage: "arrow.uturn.forward") { vm.showHome = false }
                        .help(vm.strings.backToDarkroom)
                        .disabled(vm.isImporting)
                }
                Text(vm.library.collection.title(vm.language))
                    .font(.headline).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 170, alignment: .leading).fixedSize(horizontal: true, vertical: false)
            }
            if vm.showBatchImport {
                Button(vm.strings.importedPhotos, systemImage: StudioStyle.importedPhotosSymbol) {
                    vm.showLibrary(imported: true)
                }
                .labelStyle(.titleAndIcon)
                .help(vm.strings.viewImports + "  ⇧⌘L")
                .disabled(vm.isImporting || vm.isOpening)
            }
        }

        ToolbarItem(placement: .principal) {
            if viewingProject, let project = vm.inspect {
                let url = URL(fileURLWithPath: project.originalPath)
                HStack(spacing: 8) {
                    if project.readOnly { Image(systemName: "lock.fill") }
                    Text(verbatim: url.lastPathComponent)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: 194)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(sourceLabel(project, url: url))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))
                }
                .fixedSize()
                .help("\(project.decoder) · \(project.width) × \(project.height) · Rev \(project.currentRevision)")
            } else if vm.showBatchImport {
                Text(vm.strings.batchImport).font(.headline)
            } else if vm.library.isPreviewing, let index = vm.library.visible.firstIndex(where: { $0.id == vm.library.selection }) {
                Text("\(index + 1) / \(vm.library.visible.count)").monospacedDigit()
            } else {
                LibraryZoomControls(vm: vm)
            }
        }

        ToolbarItemGroup(placement: .primaryAction) {
            if viewingProject {
                Button(vm.strings.undo, systemImage: "arrow.uturn.backward") { vm.undo() }
                    .disabled(!vm.canAdjust || vm.inspect?.canUndo != true)
                    .help(vm.strings.undo + "  ⌘Z")
                Button(vm.strings.redo, systemImage: "arrow.uturn.forward") { vm.redo() }
                    .disabled(!vm.canAdjust || vm.inspect?.canRedo != true)
                    .help(vm.strings.redo + "  ⇧⌘Z")
                Button(zh ? "切换调整面板" : "Toggle Inspector", systemImage: "sidebar.right") {
                    vm.toggleInspector()
                }
                .foregroundStyle(vm.inspectorVisible ? StudioStyle.tint : .primary)
                .help(zh ? "调整面板  ⌥⌘I" : "Inspector  ⌥⌘I")
            } else if !vm.showBatchImport {
                if vm.library.isPreviewing {
                    Button("\(vm.strings.pickedPhotos)  \(vm.favoriteLibrary.pickedPaths.count)",
                           systemImage: StudioStyle.pickedPhotosSymbol) { vm.showPicks() }
                        .labelStyle(.titleAndIcon)
                        .help(zh ? "查看准备精修的照片" : "View photos picked for editing")
                        .disabled(vm.isImporting || vm.isOpening)
                } else {
                    Button(vm.strings.reviewPhotos, systemImage: "rectangle.stack") { vm.reviewPhotos() }
                        .labelStyle(.titleAndIcon)
                        .help(zh ? "逐张查看当前筛选的照片，按 P 切换已选，按 Delete 切换待删除  ⇧⌘I" :
                                "Review the current selection. Press P to toggle picks and Delete to toggle deletion marks  ⇧⌘I")
                        .disabled(!vm.canReviewPhotos)
                }
                openMenu.disabled(vm.isImporting)
            }
            Menu {
                Picker(vm.strings.appearance, selection: $appearance) {
                    ForEach(StudioAppearance.allCases, id: \.self) { choice in
                        Label(choice.title(vm.language), systemImage: choice.symbol).tag(choice)
                    }
                }.pickerStyle(.inline)
                Divider()
                Picker(zh ? "语言" : "Language", selection: $vm.language) {
                    ForEach(AppLanguage.allCases) { lang in Label(lang.shortLabel, systemImage: "globe").tag(lang) }
                }.pickerStyle(.inline)
                Divider()
                #if !LUMASWAY_LOCAL_ADVISOR_ONLY
                Button(vm.strings.aiSettings, systemImage: StudioStyle.modelSymbol) { vm.showSettingsSheet = true }
                #endif
                Button(vm.strings.aboutLicenses, systemImage: "doc.text") { vm.showLicensesSheet = true }
            } label: {
                Label(zh ? "外观、语言与设置" : "Appearance, Language & Settings", systemImage: "ellipsis.circle")
            }
            .help(zh ? "外观、语言与设置" : "Appearance, Language & Settings")
        }
        if !vm.showBatchImport {
            ToolbarItem(placement: .primaryAction) {
                primaryAction
                    .labelStyle(.titleAndIcon)
                    .liquidGlassProminentButton(tint: StudioStyle.tint)
            }
        }
    }

    @ViewBuilder
    private var primaryAction: some View {
        if viewingProject {
            Button(vm.strings.exportPhoto, systemImage: "square.and.arrow.up") { vm.requestExport() }
                .disabled(!vm.canRequestExport)
                .help(vm.strings.exportPhoto + "  ⌘E")
        } else if vm.library.presentation == .preview && vm.deletion.markedPaths.isEmpty {
            Button(vm.strings.reviewPhotos, systemImage: "rectangle.stack") { vm.reviewPhotos() }
                .help(zh ? "对比同组照片并查看推荐  ⇧⌘I" : "Compare photos and see recommendations  ⇧⌘I")
                .disabled(!vm.canReviewPhotos)
        } else if vm.library.isPreviewing || !vm.deletion.markedPaths.isEmpty {
            Button(finishTitle, systemImage: "checkmark") { vm.finishReview() }
                .disabled(vm.isImporting || vm.isOpening)
        } else {
            Button(vm.strings.importPhotos, systemImage: "square.and.arrow.down") { vm.importPhotos() }
                .disabled(vm.isImporting || vm.isOpening)
        }
    }

    private var finishTitle: String {
        let count = vm.deletion.markedPaths.count
        if count == 0 { return zh ? "完成选片" : "Finish Review" }
        return zh ? "完成选片 · 待删除 \(count)…" : "Finish Review · \(count) Marked…"
    }

    private var openMenu: some View {
        Menu {
            if vm.library.isPreviewing || !vm.deletion.markedPaths.isEmpty {
                Button(vm.strings.importPhotos, systemImage: "square.and.arrow.down") { vm.importPhotos() }
            }
            Button(vm.strings.openPhoto, systemImage: "photo.badge.plus") { vm.openPhotoPanel() }
            Button(vm.strings.openProject, systemImage: "folder") { vm.openProjectPanel() }
            Button(vm.strings.batchImport, systemImage: "sdcard") { vm.openBatchImport() }
            Button(vm.strings.loadDemo, systemImage: "photo") { vm.loadBuiltInDemo() }
            if viewingProject {
                Divider()
                Button(vm.strings.reviewPhotos, systemImage: "rectangle.stack") { vm.reviewPhotos() }
                    .disabled(!vm.canReviewPhotos)
                Button(vm.strings.importedPhotos, systemImage: StudioStyle.importedPhotosSymbol) {
                    vm.showLibrary(imported: true)
                }
                Button(vm.strings.pickedPhotos, systemImage: StudioStyle.pickedPhotosSymbol) { vm.showPicks() }
            }
            if !vm.recentProjects.items.isEmpty {
                Divider()
                ForEach(vm.recentProjects.items) { item in
                    Button(item.photoName, systemImage: "clock") { vm.openExistingProject(at: item.url) }
                }
            }
        } label: {
            Label(zh ? "打开" : "Open", systemImage: "folder")
                .labelStyle(.titleAndIcon)
        }
        .help(zh ? "打开照片或项目" : "Open a photo or project")
    }

    private func sourceLabel(_ project: ProjectInspect, url: URL) -> String {
        if project.isRaw { return "RAW" }
        if project.classification == "embeddedPreview" { return zh ? "内嵌预览" : "Embedded Preview" }
        return url.pathExtension.isEmpty ? project.classification.uppercased() : url.pathExtension.uppercased()
    }

    private func bannerView(text: String, isError: Bool, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(.primary)
            Text(text)
                .font(.system(size: 12))
                .lineLimit(2)
            if !isError, let file = vm.exportedFile {
                Button(zh ? "在访达中显示" : "Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                    onDismiss()
                }
                .controlSize(.small)
                .help(file.lastPathComponent)
                .accessibilityIdentifier("export.reveal")
            }
            Button(vm.strings.close, systemImage: "xmark") { onDismiss() }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(StudioStyle.panel, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(isError ? 0.42 : 0.14), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    }

    private func sdCardMountedBanner(volume: RemovableMediaVolume) -> some View {
        let zh = vm.language == .zhCN
        return HStack(spacing: 10) {
            Image(systemName: volume.hasDCIM ? "sdcard.fill" : "externaldrive.fill")
                .foregroundStyle(StudioStyle.tint)
            Text(
                zh
                    ? "已检测到新插入存储卡：\(volume.name)"
                    : "SD Card Mounted: \(volume.name)"
            )
            .font(.system(size: 12, weight: .medium))
            Button(vm.strings.batchImport, systemImage: "sdcard") {
                vm.sdMonitor.lastMountedVolume = nil
                vm.openBatchImport(volume: volume)
            }
            .buttonStyle(.borderedProminent)
            .tint(StudioStyle.tint)
            .controlSize(.mini)
            Button(vm.strings.close, systemImage: "xmark") {
                vm.sdMonitor.lastMountedVolume = nil
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(StudioStyle.panel, in: Capsule())
        .overlay(Capsule().stroke(StudioStyle.tint.opacity(0.42), lineWidth: 0.9))
        .shadow(color: .black.opacity(0.32), radius: 12, y: 4)
    }
}

/// The draft controls travel with the photograph, even when both panels are closed.
private struct ProposalBar: View {
    @Bindable var vm: EditorViewModel
    let turn: AgentTurn
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                summary.frame(minWidth: 136)
                strength.frame(width: 168)
                buttons
            }
            VStack(spacing: 7) {
                summary
                HStack(spacing: 10) {
                    strength
                    buttons
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(StudioStyle.panel)
    }

    private var summary: some View {
        Button {
            vm.showAgentStudio = true
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "list.bullet.rectangle").foregroundStyle(StudioStyle.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(zh ? "候选方案 · \(turn.enabledOperationIds.count) 项调整" : "Preview · \(turn.enabledOperationIds.count) edits")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(turn.plan.summary ?? turn.summary).font(.body.weight(.medium)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(zh ? "查看和选择调整项" : "Review and select adjustments")
    }

    private var strength: some View {
        ProposalStrength(vm: vm, turn: turn)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            SaveLookButton(vm: vm, turn: turn).labelStyle(.iconOnly)
            Button(vm.strings.discardChanges, systemImage: "xmark") { vm.discardTurn(id: turn.id) }
            if vm.canRestorePinnedLook {
                Button(zh ? "用 A" : "Use A") { vm.restorePinnedLook() }
                    .help(zh ? "取回 A 的风格和强度，仅作预览" : "Restore A’s look and strength as a preview")
            }
            let comparing = vm.comparisonPin != nil && vm.showSplitCompare
            Button(comparing ? (zh ? "应用 B" : "Apply B") : (zh ? "应用" : "Apply"),
                   systemImage: "checkmark") { vm.applyTurn(id: turn.id) }
                .buttonStyle(.borderedProminent)
                .disabled(turn.enabledOperationIds.isEmpty || vm.inspect?.readOnly != false)
        }
        .fixedSize()
    }
}

struct ProposalStrength: View {
    let vm: EditorViewModel
    let turn: AgentTurn

    var body: some View {
        HStack(spacing: 6) {
            Slider(value: Binding(get: { turn.strength }, set: {
                vm.updateTurnStrength(turnId: turn.id, strength: ($0 * 100).rounded() / 100)
            }), in: 0...1)
            .accessibilityLabel(vm.strings.strengthLabel)
            .controlSize(.small)
            .help(vm.strings.strengthLabel)
            Text("\(Int((turn.strength * 100).rounded()))%")
                .font(.callout.monospacedDigit())
                .frame(width: 40, alignment: .trailing)
        }
    }
}
