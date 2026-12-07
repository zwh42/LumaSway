import SwiftUI
import UniformTypeIdentifiers

/// Resizable photo workspace with a color-neutral canvas between two inspectors.
public struct MainWorkspaceView: View {
    @Bindable var vm: EditorViewModel
    @AppStorage("studioAppearance") private var appearance: StudioAppearance = .system
    @State private var isDropTargeted = false

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if vm.hasProject {
                GeometryReader { geometry in
                    let columnWidth = geometry.size.width * 0.25
                    let agentLimit = min(410, max(258, columnWidth))
                    let inspectorLimit = min(400, max(266, columnWidth))

                    HSplitView {
                        if vm.showAgentStudio {
                            AgentStudioView(vm: vm)
                                .frame(minWidth: 258, idealWidth: min(290, agentLimit),
                                       maxWidth: agentLimit, maxHeight: .infinity)
                        }
                        CanvasView(vm: vm)
                            .frame(minWidth: 316, maxWidth: .infinity, maxHeight: .infinity)
                        InspectorSidebarView(vm: vm)
                            .frame(minWidth: 266, idealWidth: min(294, inspectorLimit),
                                   maxWidth: inspectorLimit, maxHeight: .infinity)
                    }
                }
            } else {
                WelcomeView(vm: vm, isDropTargeted: isDropTargeted)
            }

            if let error = vm.errorMessage {
                bannerView(text: error, isError: true) { vm.errorMessage = nil }
                    .padding(.top, 14)
            } else if let status = vm.statusMessage {
                bannerView(text: status, isError: false) { vm.statusMessage = nil }
                    .padding(.top, 14)
            }
        }
        .onChange(of: appearance, initial: true) { _, choice in
            NSApp.appearance = choice.nativeAppearance
        }
        .tint(StudioStyle.tint)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard let item = providers.first else { return false }
            _ = item.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    vm.handleDroppedURL(url)
                }
            }
            return true
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                if vm.hasProject {
                    Button(vm.strings.agentPanelToggle, systemImage: "sidebar.left") {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            vm.showAgentStudio.toggle()
                        }
                    }
                    .foregroundStyle(vm.showAgentStudio ? StudioStyle.tint : .primary)

                    Button(vm.strings.openPhoto, systemImage: "photo.badge.plus") {
                        vm.openPhotoPanel()
                    }
                    Button(vm.strings.openProject, systemImage: "folder") {
                        vm.openProjectPanel()
                    }

                    Button(vm.strings.undo, systemImage: "arrow.uturn.backward") {
                        vm.undo()
                    }
                    .disabled(vm.inspect?.canUndo != true)

                    Button(vm.strings.redo, systemImage: "arrow.uturn.forward") {
                        vm.redo()
                    }
                    .disabled(vm.inspect?.canRedo != true)
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Picker(vm.strings.appearance, selection: $appearance) {
                        ForEach(StudioAppearance.allCases, id: \.self) { choice in
                            Text(choice.title(vm.language)).tag(choice)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label(vm.strings.appearance, systemImage: "circle.lefthalf.filled")
                }
                .accessibilityLabel(vm.strings.appearance)
                .help(vm.strings.appearance)

                Picker("Language", selection: $vm.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.shortLabel).tag(lang)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 96)

                Button(vm.strings.aiSettings, systemImage: StudioStyle.modelSymbol) {
                    vm.showSettingsSheet = true
                }
                .labelStyle(.titleAndIcon)
                .help(vm.strings.aiSettings)

                if vm.hasProject {
                    Button(vm.strings.exportPhoto, systemImage: "square.and.arrow.up") {
                        vm.showExportSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(StudioStyle.tint)
                }
            }
        }
        .sheet(isPresented: $vm.showExifEditor) {
            if let project = vm.inspect { ExifEditorSheet(vm: vm, project: project).id(project.projectPath) }
        }
        .sheet(item: $vm.cropEditor) { editor in
            CropEditorSheet(vm: vm, editor: editor)
        }
        .sheet(isPresented: $vm.showSettingsSheet) {
            AiSettingsSheet(vm: vm)
        }
        .sheet(isPresented: $vm.showExportSheet) {
            ExportSheet(vm: vm)
        }
        .sheet(isPresented: $vm.showLicensesSheet) {
            LicensesSheet(vm: vm)
        }
    }

    private func bannerView(text: String, isError: Bool, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .red : .green)
            Text(text)
                .font(.system(size: 12))
                .lineLimit(2)
            Button(vm.strings.close, systemImage: "xmark") { onDismiss() }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(isError ? Color.red.opacity(0.45) : Color.white.opacity(0.14), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    }
}
