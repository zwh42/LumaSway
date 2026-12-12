import SwiftUI

/// A revision is inspected independently of the active draft and undo stack.
struct RevisionHistoryView: View {
    let vm: EditorViewModel
    @State private var selection: RevisionRecord?
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 4) {
            Text(zh ? "点按版本查看当时的照片。" : "Click a revision to preview the photo.")
                .font(.callout).foregroundStyle(.secondary)
                .padding(.bottom, 6)
            ForEach(vm.history.reversed()) { record in
                let current = record.revision == vm.inspect?.currentRevision
                Button { selection = record } label: {
                    HStack(spacing: 10) {
                        Text("#\(record.revision)").font(.callout.monospacedDigit().weight(.medium))
                            .foregroundStyle(current ? StudioStyle.tint : .secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title(record)).font(.body.weight(.medium))
                                .lineLimit(2).multilineTextAlignment(.leading)
                            Text(Date(timeIntervalSince1970: Double(record.timestampUnix)), format: .dateTime.month().day().hour().minute().second())
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 2)
                        Image(systemName: current ? "checkmark.circle.fill" : "eye")
                            .foregroundStyle(current ? StudioStyle.tint : .secondary)
                    }
                    .padding(10)
                    .background(current ? StudioStyle.tint.opacity(0.11) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(current ? .isSelected : [])
                .help(title(record))
            }
        }
        .sheet(item: $selection) { record in
            RevisionPreview(vm: vm, record: record, title: title(record)).studioSheet()
        }
    }

    private func title(_ record: RevisionRecord) -> String {
        switch record.kind {
        case "create": return zh ? "导入原片" : "Original import"
        case "undo": return vm.strings.undo
        case "redo": return vm.strings.redo
        default:
            if let preset = vm.presets.first(where: { record.requestId.hasPrefix("preset-\($0.id)-") }) {
                return preset.name.text(for: vm.language)
            }
            let summary = record.summary ?? record.kind
            if let spec = vm.controlSpec(for: summary) { return spec.label.text(for: vm.language) }
            if summary.hasPrefix("Reset "), let spec = vm.controlSpec(for: String(summary.dropFirst(6))) {
                return (zh ? "复原" : "Reset ") + spec.label.text(for: vm.language)
            }
            return summary
        }
    }
}

private struct RevisionPreview: View {
    let vm: EditorViewModel
    let record: RevisionRecord
    let title: String
    @Environment(\.dismiss) private var dismiss
    @State private var image: CGImage?
    @State private var unavailable = false

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("#\(record.revision)").monospacedDigit().foregroundStyle(.secondary)
                Text(title).font(.headline).lineLimit(1)
                Spacer()
                Button(vm.strings.close, systemImage: "xmark") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            ZStack {
                Color(white: 0.09)
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else if unavailable {
                    Text(vm.language == .zhCN ? "无法预览此版本" : "Preview unavailable").foregroundStyle(.white)
                } else { ProgressView().controlSize(.small) }
            }
            .frame(width: 526, height: 360)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(20)
        .task {
            let frame = await vm.comparisonPreview(geometry: record.recipe)
            guard !Task.isCancelled else { return }
            image = frame
            unavailable = frame == nil
        }
    }
}
