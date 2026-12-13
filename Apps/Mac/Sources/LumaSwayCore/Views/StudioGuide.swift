import SwiftUI

/// Search the same localized descriptions and control identifiers published by the engine.
public struct StudioGuide: View {
    @Bindable private var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var searching: Bool

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    private var zh: Bool { vm.language == .zhCN }

    static func results(_ controls: [ControlSpec], query: String, raw: Bool?) -> [ControlSpec] {
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let featured = ["local.1.enabled", "point.1.hue", "look.mask", "light.rolloff", "lens.vertical"]
        if terms.isEmpty {
            return featured.compactMap { id in controls.first { $0.id == id } }
        }
        return controls.filter { spec in
            guard ManualAdjustment.target(for: spec.id) != nil else { return false }
            if let raw, spec.applicability == (raw ? "rasterOnly" : "rawOnly") { return false }
            let fields = [spec.id, spec.label.en, spec.label.zhCn, spec.plainLabel.en,
                          spec.plainLabel.zhCn, spec.hint.en, spec.hint.zhCn]
            return terms.allSatisfy { term in fields.contains { $0.lowercased().contains(term) } }
        }
    }

    public var body: some View {
        let matches = Self.results(vm.controls, query: query, raw: vm.isEditing ? vm.inspect?.isRaw : nil)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(zh ? "查找暗房工具" : "Find Studio Tools").font(.title2.bold())
                Spacer()
                Button(zh ? "完成" : "Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            TextField(zh ? "搜索工具、用途或参数，例如「色相」或 lens.vertical" :
                        "Search by name, purpose or ID, such as hue or lens.vertical", text: $query)
                .textFieldStyle(.roundedBorder).focused($searching)
            if !vm.canAdjust {
                Text(zh ? "打开可编辑的照片并完成当前预览后，即可从这里跳转到工具。" :
                        "Open an editable photo and finish any pending preview to jump to controls.")
                    .foregroundStyle(.secondary).font(.callout)
            }
            if matches.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(matches) { control in
                            Divider()
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: AdjustmentIcon.symbol(for: control.id))
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(control.label.text(for: vm.language)).font(.headline)
                                    Text(control.hint.text(for: vm.language))
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(verbatim: control.id).font(.caption.monospaced())
                                        .foregroundStyle(.secondary).textSelection(.enabled)
                                }
                                Spacer()
                                if let target = ManualAdjustment.target(for: control.id) {
                                    Button(target.title(vm.language)) {
                                        vm.openManualControl(control.id)
                                        dismiss()
                                    }
                                    .disabled(!vm.canAdjust)
                                }
                            }
                            .padding(.vertical, 12)
                        }
                    }
                }
                .id(query)
            }
        }
        .padding(20)
        .frame(width: 560, height: 490)
        .tint(StudioStyle.tint)
        .onAppear { searching = true }
    }
}
