import SwiftUI

/// Direction-only hints have no checkbox, strength or value to commit.
struct ReferenceAdviceList: View {
    let directions: [ReferenceDirection]
    let controls: [ControlSpec]
    let language: AppLanguage

    var body: some View {
        let manual = directions.filter { !$0.previewed }
        if !manual.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(language == .zhCN ? "手调建议 · 不会自动应用" : "Manual suggestions · Not applied")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                ForEach(manual) { hint in
                    let name = controls.first { $0.id == hint.id }?.label.text(for: language) ?? hint.id
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hint.title(name, language: language)).font(.callout.weight(.medium))
                        Text(hint.reason).font(.footnote).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("reference.direction.\(hint.id)")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
