import SwiftUI

struct LibraryEXIFFilters: View {
    @Bindable var library: LibraryBrowser
    let language: AppLanguage
    private var zh: Bool { language == .zhCN }

    var body: some View {
        let selectedCount = library.exifSelections.values.reduce(0) { $0 + $1.count }
        DisclosureGroup(isExpanded: $library.exifExpanded) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(LibraryEXIF.Field.allCases, id: \.self) { field in
                    let counts = library.exifCounts[field] ?? [:]
                    let selection = library.exifSelections[field] ?? []
                    if !counts.isEmpty || !selection.isEmpty {
                        choices(field, counts: counts, selected: selection)
                    }
                }
                if !library.exifLoading && library.exifCounts.isEmpty && selectedCount == 0 {
                    Text(zh ? "没有可筛选的拍摄信息" : "No camera information available")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if selectedCount > 0 {
                    Button(zh ? "清除拍摄条件" : "Clear Camera Filters") { library.clearEXIF() }
                        .buttonStyle(.borderless)
                }
            }.padding(.vertical, 6)
        } label: {
            HStack {
                Label(zh ? "拍摄信息筛选" : "Camera Filters", systemImage: "line.3.horizontal.decrease.circle")
                Spacer()
                if library.exifLoading {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel(zh ? "正在读取拍摄信息" : "Reading camera information")
                } else if selectedCount > 0 {
                    Text("\(selectedCount)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
    }

    private func choices(_ field: LibraryEXIF.Field, counts: [String: Int], selected: Set<String>) -> some View {
        let title = field.title(language)
        let values = selected.union(counts.keys).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let summary = selected.sorted().map { field.label($0, language) }.joined(separator: ", ")
        return Menu {
            ForEach(values, id: \.self) { value in
                Toggle(isOn: Binding(get: { selected.contains(value) }, set: { _ in
                    library.toggleEXIF(field, value: value)
                })) {
                    Text("\(field.label(value, language))  (\(counts[value, default: 0]))")
                }
            }
        } label: {
            HStack {
                Text(title)
                Spacer()
                Text(summary.isEmpty ? (zh ? "全部" : "All") : summary)
                    .foregroundStyle(summary.isEmpty ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
        .menuStyle(.borderlessButton)
        .help(summary.isEmpty ? title : "\(title) · \(summary)")
    }
}
