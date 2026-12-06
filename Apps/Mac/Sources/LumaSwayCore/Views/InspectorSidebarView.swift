import SwiftUI

/// Right-side progressive-disclosure inspector hosting Basic Mode and Pro Mode.
public struct InspectorSidebarView: View {
    @Bindable var vm: EditorViewModel

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if vm.mode == .basic {
                        BasicPanelView(vm: vm)
                    } else {
                        ProPanelView(vm: vm)
                    }
                }
                .padding(14)
            }

            Divider().opacity(0.25)

            HStack {
                Button(vm.strings.resetAll, systemImage: "arrow.counterclockwise") {
                    vm.resetAllControls()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!vm.hasProject)

                Spacer()

                Button(vm.strings.aboutLicenses) {
                    vm.showLicensesSheet = true
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(width: 332)
        .background(Color(red: 0.11, green: 0.11, blue: 0.125))
    }
}
