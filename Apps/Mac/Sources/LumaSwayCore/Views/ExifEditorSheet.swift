import SwiftUI

struct ExifEditorSheet: View {
    let vm: EditorViewModel
    let project: ProjectInspect
    @Environment(\.dismiss) private var dismiss
    @State private var fields: [String: String] = [:]
    @State private var details: [String: String] = [:]
    @State private var expanded = false
    @State private var loaded = false
    @State private var readError = false
    @State private var failure: String?
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(vm.strings.photoInfo, systemImage: "info.circle").font(.headline)
            Text(verbatim: URL(fileURLWithPath: project.originalPath).lastPathComponent)
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 7) {
                    ForEach(ExifField.allCases, id: \.self) { field in
                        GridRow {
                            HStack(spacing: 7) {
                                StudioGlyph(name: field.symbol)
                                Text(field.label(vm.language))
                            }
                            TextField(field.label(vm.language), text: Binding(
                                get: { fields[field.rawValue, default: ""] },
                                set: { fields[field.rawValue] = $0 }
                            ), prompt: Text(prompt(for: field)))
                            .accessibilityLabel(field.label(vm.language))
                        }
                    }
                }
                .textFieldStyle(.roundedBorder)
                .disabled(!loaded || project.readOnly)
                .padding(2)
                if !details.isEmpty {
                    DisclosureGroup(isExpanded: $expanded) {
                        ForEach(details.keys.sorted(), id: \.self) { key in
                            LabeledContent(key, value: details[key] ?? "").textSelection(.enabled)
                        }
                    } label: {
                        Label(zh ? "原片标签（只读）" : "Original tags (read only)", systemImage: "tag")
                    }
                    .padding(.top, 10)
                }
            }
            if readError {
                Label(zh ? "无法读取原片标签，仍可手动填写。" : "Source tags could not be read. You can enter fields manually.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
            Label(failure ?? (zh ? "保存后，这些字段将写入导出照片。留空的字段会省略。" : "Saved fields are embedded in exported photos. Leave a field blank to omit it."),
                  systemImage: failure == nil ? "info.circle" : "exclamationmark.triangle")
                .font(.callout).foregroundStyle(failure == nil ? Color.secondary : .primary)
            Divider()
            HStack {
                if project.recipe.metadataExif != nil {
                    Button(zh ? "清除导出信息" : "Clear export metadata", systemImage: "eraser") { save([:]) }
                        .disabled(project.readOnly)
                }
                Spacer()
                Button(zh ? "取消" : "Cancel", systemImage: "xmark") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(zh ? "保存" : "Save", systemImage: "checkmark") { save(fields) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!loaded || project.readOnly)
            }
        }
        .padding(18)
        .tint(StudioStyle.tint)
        .frame(width: 520, height: min(600, (NSScreen.main?.visibleFrame.height ?? 800) - 80))
        .task {
            let url = project.portable
                ? URL(fileURLWithPath: project.projectPath).appendingPathComponent(project.originalPath)
                : URL(fileURLWithPath: project.originalPath)
            let original = await Task.detached { try? PhotoMetadata.read(from: url) }.value
            guard !Task.isCancelled else { return }
            fields = project.recipe.metadataExif ?? original?.fields ?? [:]
            details = original?.details ?? [:]
            readError = original == nil
            loaded = true
        }
    }

    private func prompt(for field: ExifField) -> String {
        switch field {
        case .dateTimeOriginal: return "YYYY:MM:DD HH:MM:SS"
        case .exposureTime: return "1/125"
        default: return ""
        }
    }

    private func save(_ values: [String: String]) {
        let cleaned = values.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.value.isEmpty }
        do {
            try vm.saveExif(cleaned, for: project)
            dismiss()
        } catch {
            failure = error.localizedDescription
            if let field = ExifField.allCases.first(where: { failure?.contains("invalid EXIF field \($0.rawValue)") == true }) {
                failure = zh ? "请检查「\(field.label(.zhCN))」的格式或长度。" : "Check the format or length of \(field.label(.en))."
            }
        }
    }
}

private extension ExifField {
    var symbol: String {
        switch self {
        case .artist: "person"
        case .copyright: "c.circle"
        case .description: "text.alignleft"
        case .dateTimeOriginal: "calendar"
        case .make: "building.2"
        case .model: "camera"
        case .lensModel: "camera.metering.center.weighted"
        case .iso: "sun.max"
        case .exposureTime: "timer"
        case .fNumber: "camera.aperture"
        case .focalLength: "ruler"
        }
    }
}
