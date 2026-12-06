import SwiftUI
import UniformTypeIdentifiers

/// Main macOS window combining neutral darkroom canvas, progressive inspector, unified toolbar,
/// drag-and-drop import, and toast notifications.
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
                    CanvasView(vm: vm)
                        .frame(minWidth: 540, maxWidth: .infinity, maxHeight: .infinity)
                    InspectorSidebarView(vm: vm)
                        .frame(minWidth: 310, idealWidth: 332, maxWidth: 380, maxHeight: .infinity)
                }
            } else {
                welcomeEmptyState
            }

            if let error = vm.errorMessage {
                bannerView(text: error, isError: true) {
                    vm.errorMessage = nil
                }
                .padding(.top, 12)
            } else if let status = vm.statusMessage {
                bannerView(text: status, isError: false) {
                    vm.statusMessage = nil
                }
                .padding(.top, 12)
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

            ToolbarItem(placement: .principal) {
                Picker("Editor Mode", selection: $vm.mode) {
                    Text(vm.strings.basicMode).tag(EditorMode.basic)
                    Text(vm.strings.proMode).tag(EditorMode.pro)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)
                .disabled(!vm.hasProject)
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
                .tint(.orange)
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
        VStack(spacing: 22) {
            Spacer()

            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .fill(.white.opacity(0.04))
                    .stroke(
                        isDropTargeted ? Color.orange : Color.white.opacity(0.12),
                        style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1, dash: [8, 6])
                    )
                    .frame(width: 520, height: 320)

                VStack(spacing: 16) {
                    Image(systemName: "camera.aperture")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.orange)

                    Text(vm.strings.appTitle)
                        .font(.title.weight(.semibold))

                    Text(vm.strings.welcomeHeadline)
                        .font(.headline)
                        .foregroundStyle(.secondary)

                    Text(vm.strings.welcomeSubtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)

                    HStack(spacing: 12) {
                        Button(vm.strings.openPhoto, systemImage: "photo.badge.plus") {
                            vm.openPhotoPanel()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.large)

                        Button(vm.strings.loadDemo, systemImage: "sparkles") {
                            vm.loadBuiltInDemo()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                    .padding(.top, 6)
                }
                .padding(32)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.08, green: 0.08, blue: 0.09))
    }

    private func bannerView(text: String, isError: Bool, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .red : .green)
            Text(text)
                .font(.caption)
                .lineLimit(2)
            Button("Dismiss", systemImage: "xmark") {
                onDismiss()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(isError ? Color.red.opacity(0.4) : Color.white.opacity(0.15), lineWidth: 0.8))
    }
}
