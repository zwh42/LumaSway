import SwiftUI

/// Right-side Zen × Pixelmator Pro Inspector hosting Basic, Pro (58 controls), and 16-Style Presets tabs.
public struct InspectorSidebarView: View {
    @Bindable var vm: EditorViewModel

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Zen pill tab switcher
            HStack(spacing: 4) {
                tabButton(.basic, title: vm.strings.basicMode)
                tabButton(.pro, title: vm.strings.proMode)
                tabButton(.presets, title: vm.strings.presetsMode)
                tabButton(.analysis, title: vm.strings.analysisMode)
            }
            .padding(4)
            .background(Color.black.opacity(0.30), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.07), lineWidth: 0.6))
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            Divider().overlay(Color.white.opacity(0.07))

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch vm.inspectorTab {
                    case .basic:
                        BasicPanelView(vm: vm)
                    case .pro:
                        ProPanelView(vm: vm)
                    case .presets:
                        PresetsGalleryView(vm: vm)
                    case .analysis:
                        AnalysisScopesView(vm: vm)
                    }
                }
                .padding(14)
            }
            .onChange(of: vm.inspectorTab) { _, newTab in
                if newTab == .analysis && vm.analysisEnvelope == nil {
                    vm.refreshAnalysis(includeScopes: true)
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            HStack {
                Button(vm.strings.resetAll, systemImage: "arrow.counterclockwise") {
                    vm.resetAllControls()
                }
                .font(.system(size: 11.5))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!vm.hasProject)

                Spacer()

                Button(vm.strings.aboutLicenses) {
                    vm.showLicensesSheet = true
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(Color(red: 0.105, green: 0.107, blue: 0.12))
    }

    private func tabButton(_ tab: InspectorTab, title: String) -> some View {
        let active = vm.inspectorTab == tab
        return Button(title) {
            vm.inspectorTab = tab
        }
        .font(.system(size: 12, weight: active ? .semibold : .medium))
        .foregroundStyle(active ? .black : .white.opacity(0.72))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(
            active ? Color(red: 0.96, green: 0.68, blue: 0.28) : Color.clear,
            in: Capsule()
        )
        .buttonStyle(.plain)
    }
}
