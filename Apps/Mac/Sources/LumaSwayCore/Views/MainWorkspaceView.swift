import SwiftUI
import UniformTypeIdentifiers

/// 3-Zone Zen × Pixelmator Pro macOS Studio Workspace:
/// Left: Dedicated AI Colorist Agent Studio (toggleable ⌘L)
/// Center: Full-bleed Neutral Darkroom Canvas
/// Right: Progressive Basic / Pro (58 controls) / 16-Style Presets Inspector.
public struct MainWorkspaceView: View {
    @Bindable var vm: EditorViewModel
    @State private var isDropTargeted = false

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if vm.hasProject {
                HSplitView {
                    if vm.showAgentStudio {
                        AgentStudioView(vm: vm)
                            .frame(minWidth: 330, idealWidth: 372, maxWidth: 460, maxHeight: .infinity)
                    }

                    CanvasView(vm: vm)
                        .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)

                    InspectorSidebarView(vm: vm)
                        .frame(minWidth: 312, idealWidth: 336, maxWidth: 400, maxHeight: .infinity)
                }
            } else {
                welcomeEmptyState
            }

            if let error = vm.errorMessage {
                bannerView(text: error, isError: true) { vm.errorMessage = nil }
                    .padding(.top, 14)
            } else if let status = vm.statusMessage {
                bannerView(text: status, isError: false) { vm.statusMessage = nil }
                    .padding(.top, 14)
            }
        }
        .preferredColorScheme(.dark)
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
                Button(vm.strings.agentPanelToggle, systemImage: "sidebar.left") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        vm.showAgentStudio.toggle()
                    }
                }
                .foregroundStyle(vm.showAgentStudio ? Color(red: 0.96, green: 0.68, blue: 0.28) : .primary)
                .disabled(!vm.hasProject)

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

            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Language", selection: $vm.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.shortLabel).tag(lang)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 96)

                Button(vm.strings.aiSettings, systemImage: "key.horizontal") {
                    vm.showSettingsSheet = true
                }

                Button(vm.strings.exportPhoto, systemImage: "square.and.arrow.up") {
                    vm.showExportSheet = true
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.95, green: 0.62, blue: 0.22))
                .disabled(!vm.hasProject)
            }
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

    private var welcomeEmptyState: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.082, blue: 0.095),
                    Color(red: 0.055, green: 0.056, blue: 0.064)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                VStack(spacing: 18) {
                    ZStack {
                        Circle()
                            .fill(Color(red: 0.96, green: 0.65, blue: 0.25).opacity(0.14))
                            .frame(width: 82, height: 82)
                        Image(systemName: "camera.aperture")
                            .font(.system(size: 38, weight: .light))
                            .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.28))
                    }

                    VStack(spacing: 8) {
                        Text(vm.strings.appTitle)
                            .font(.system(size: 28, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)

                        Text(vm.strings.welcomeHeadline)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.68))

                        Text(vm.strings.welcomeSubtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.48))
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .frame(maxWidth: 460)
                    }

                    HStack(spacing: 12) {
                        Button(vm.strings.openPhoto, systemImage: "photo.badge.plus") {
                            vm.openPhotoPanel()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.95, green: 0.62, blue: 0.22))
                        .controlSize(.large)

                        Button(vm.strings.loadDemo, systemImage: "sparkles") {
                            vm.loadBuiltInDemo()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 44)
                .padding(.vertical, 40)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 26))
                .overlay(
                    RoundedRectangle(cornerRadius: 26).stroke(
                        isDropTargeted
                            ? Color(red: 0.96, green: 0.68, blue: 0.28)
                            : Color.white.opacity(0.09),
                        lineWidth: isDropTargeted ? 2 : 0.8
                    )
                )
                .shadow(color: .black.opacity(0.45), radius: 30, y: 14)
            }
        }
    }

    private func bannerView(text: String, isError: Bool, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .red : .green)
            Text(text)
                .font(.system(size: 12))
                .lineLimit(2)
            Button("Dismiss", systemImage: "xmark") { onDismiss() }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.6))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(isError ? Color.red.opacity(0.45) : Color.white.opacity(0.14), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    }
}
