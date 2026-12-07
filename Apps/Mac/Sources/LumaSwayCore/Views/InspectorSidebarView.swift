import SwiftUI

public struct InspectorSidebarView: View {
    @Bindable var vm: EditorViewModel

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "slider.horizontal.3").foregroundStyle(StudioStyle.tint)
                Text(vm.strings.basicSlidersTitle).font(StudioStyle.heading)
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 54)

            Picker(vm.strings.basicSlidersTitle, selection: $vm.inspectorTab) {
                Text(vm.strings.basicMode).tag(InspectorTab.basic)
                Text(vm.strings.proMode).tag(InspectorTab.pro)
                Text(vm.strings.presetsMode).tag(InspectorTab.presets)
                Text(vm.strings.analysisMode).tag(InspectorTab.analysis)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch vm.inspectorTab {
                    case .basic: BasicPanelView(vm: vm)
                    case .pro: ProPanelView(vm: vm)
                    case .presets: PresetsGalleryView(vm: vm)
                    case .analysis:
                        AnalysisScopesView(vm: vm)
                            .padding(8)
                            .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 12))
                            .environment(\.colorScheme, .dark)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .onChange(of: vm.inspectorTab) { _, tab in
                if tab == .analysis && vm.analysisEnvelope == nil {
                    vm.refreshAnalysis(includeScopes: true)
                }
            }
            Divider()
            HStack {
                Button(vm.strings.resetAll, systemImage: "arrow.counterclockwise") { vm.resetAllControls() }
                    .buttonStyle(.borderless)
                    .disabled(!vm.hasProject)
                Spacer()
                Button(vm.strings.aboutLicenses) { vm.showLicensesSheet = true }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            .padding(12)
        }
        .background(StudioSurface())
    }
}
