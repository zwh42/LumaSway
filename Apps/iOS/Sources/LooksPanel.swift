import SwiftUI
import UniformTypeIdentifiers

struct LookImportButton: View {
    let model: EditorModel
    let language: AppLanguage
    let kind: LookFile
    @State private var picking = false

    private var title: String {
        switch kind {
        case .preset: language.text("Import look", "导入风格")
        case .lut: language.text("Import LUT", "导入 LUT")
        case .mask: language.text("Import mask", "导入蒙版")
        }
    }

    private var formats: String {
        switch kind {
        case .preset: "XMP · ACV · PP3"
        case .lut: "CUBE · 3DL · CSP · Hald PNG"
        case .mask: "PNG · TIFF"
        }
    }

    private var fileTypes: [UTType] {
        kind.extensions.compactMap { UTType(filenameExtension: $0) }
    }

    var body: some View {
        Button { picking = true } label: {
            VStack(spacing: 5) {
                Label(title, systemImage: "plus").font(.subheadline.weight(.medium))
                Text(formats).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(minHeight: kind == .preset ? 62 : 44)
        }
        .accessibilityIdentifier("import.\(String(describing: kind))")
        .fileImporter(isPresented: $picking, allowedContentTypes: fileTypes) { result in
            switch result {
            case .success(let url):
                Task {
                    switch kind {
                    case .preset: await model.importPreset(url)
                    case .lut: await model.importLUT(url, language: language)
                    case .mask: await model.importMask(url, language: language)
                    }
                }
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { model.errorMessage = error.localizedDescription }
            }
        }
    }
}

struct LooksPanel: View {
    @Bindable var model: EditorModel
    let language: AppLanguage
    let maximumHeight: CGFloat
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var recipe: InspectedLook?
    @State private var category = "all"

    private struct InspectedLook: Identifiable {
        let description: String
        let sources: [StyleSource]
        let report: ImportedPreset?
        let plan: EditPlanPayload
        let strength: Double
        var id: String { plan.requestId }
    }

    private var selected: InspectedLook? {
        guard let plan = model.presetDraft else { return nil }
        guard let preset = model.galleryPresets.first(where: { $0.id == model.selectedPresetID }) else { return nil }
        return InspectedLook(description: preset.description.text(for: language), sources: preset.sources,
                             report: model.importedPreset,
                             plan: plan, strength: model.presetStrength)
    }

    private var categories: [String] {
        var items = ["all"]
        for preset in model.galleryPresets where !items.contains(preset.category) {
            items.append(preset.category)
        }
        return items
    }

    private var visible: [SmartPreset] {
        model.galleryPresets.filter { category == "all" || $0.category == category }
    }

    private var categoryMenu: some View {
        let strings = AppStrings(language)
        return Menu {
            Picker(language.text("Category", "分类"), selection: $category) {
                ForEach(categories, id: \.self) { key in
                    Text(strings.categoryLabel(key)).tag(key)
                        .accessibilityIdentifier("look.category.\(key)")
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                if selected == nil { Text(strings.categoryLabel(category)) }
            }
            .font(.subheadline.weight(.medium)).frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(language.text("Category", "分类"))
        .accessibilityValue(strings.categoryLabel(category))
        .accessibilityIdentifier("look.category")
    }

    var body: some View {
        ScrollView {
            panel
        }
        .frame(maxHeight: selected == nil && !textSize.isAccessibilitySize ? min(166, maximumHeight) : maximumHeight)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                categoryMenu
                if let selected {
                    Text(selected.plan.summary ?? "").font(.headline).lineLimit(1)
                    Spacer()
                    Button { recipe = selected } label: {
                        let skipped = selected.report?.skipped.count ?? 0
                        Label(skipped == 0 ? language.text("Recipe", "配方") : language.text("Skipped \(skipped)", "跳过 \(skipped) 项"),
                              systemImage: skipped == 0 ? "list.bullet" : "exclamationmark.triangle")
                            .font(.footnote.weight(.medium)).frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("look.recipe")
                } else {
                    Spacer()
                    Text(language.text("\(visible.count) looks", "\(visible.count) 款风格"))
                        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 9) {
                    LookImportButton(model: model, language: language, kind: .preset)
                        .buttonStyle(.bordered)
                    ForEach(visible) { preset in
                        LookTile(model: model, preset: preset, language: language)
                            .contextMenu {
                                if preset.category == "imported" {
                                    Button(language.text("Remove from My Presets", "从我的预设移除"),
                                           systemImage: "trash", role: .destructive) {
                                        model.removeImportedPreset(preset)
                                    }
                                }
                            }
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .id(category)
            if selected != nil {
                HStack {
                    Text(language.text("Strength", "强度")).font(.footnote)
                    ParameterSlider(value: Binding(get: { model.presetStrength }, set: {
                        model.presetStrength = $0
                        model.comparison = .result
                    }), scale: .strength, label: language.text("Look strength", "风格强度"),
                       readout: model.presetStrength.formatted(.percent.precision(.fractionLength(0))),
                       onEditingChanged: { model.interactive = $0 })
                        .accessibilityIdentifier("look.strength")
                    Text(model.presetStrength.formatted(.percent.precision(.fractionLength(0))))
                        .font(.footnote.monospacedDigit()).foregroundStyle(Color.studioInk)
                }
                HStack {
                    Button(language.text("Cancel", "取消")) {
                        model.interactive = false
                        model.presetDraft = nil
                        model.comparison = .result
                    }
                    Spacer()
                    Button(language.text("Apply look", "应用风格")) { Task { await model.commitPreview() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.canApplyPreview)
                        .accessibilityIdentifier("look.apply")
                }
                .buttonBorderShape(.capsule)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .disabled(model.info.readOnly || model.busy)
        .sheet(item: $recipe) { item in
            LookRecipeView(model: model, description: item.description, sources: item.sources, report: item.report,
                           plan: item.plan, strength: item.strength, language: language)
        }
        .onChange(of: model.presetDraft?.requestId) {
            if let report = model.importedPreset {
                if category != "all" { category = "imported" }
                if !report.skipped.isEmpty || !report.warnings.isEmpty { recipe = selected }
            }
        }
        .onChange(of: categories) {
            if !categories.contains(category) { category = "all" }
        }
        .onChange(of: category) {
            guard let id = model.selectedPresetID, !visible.contains(where: { $0.id == id }) else { return }
            model.presetDraft = nil
            model.comparison = .result
        }
    }
}

private struct LookRecipeView: View {
    let model: EditorModel
    let description: String
    let sources: [StyleSource]
    let report: ImportedPreset?
    let plan: EditPlanPayload
    let strength: Double
    let language: AppLanguage
    @Environment(\.dismiss) private var dismiss
    @State private var changes: [RecipeChangePayload]?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                Text(description)
                if let report, !report.warnings.isEmpty {
                    Section(language.text("Conversion notes", "转换说明")) {
                        Text(report.warnings.joined(separator: "\n")).font(.footnote)
                    }
                }
                Section(language.text("Changes at current strength", "当前强度下的变化")) {
                    if let failure { Text(failure) }
                    else if let changes {
                        if changes.isEmpty { Text(language.text("No changes", "无变化")) }
                        ForEach(changes) { change in
                            let spec = model.schema.controls.first { $0.id == change.id }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(spec?.label.text(for: language) ?? change.id)
                                Text("\(display(change.before, spec: spec)) → \(display(change.after, spec: spec))")
                                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    } else { ProgressView() }
                }
                if !sources.isEmpty {
                    Section(language.text("References for this original recipe", "弄影原创配方的参考资料")) {
                        ForEach(sources) { source in
                            let title = "\(source.author) · \(source.title)"
                            if let url = URL(string: source.url), url.scheme == "https" {
                                Link(title, destination: url)
                            } else { Text(title) }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { PhotoBackdrop(image: model.displayFrame.image) }
            .navigationTitle(language.text("Look recipe", "风格配方")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(language.text("Close", "关闭")) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
        .task {
            do { changes = try await model.lookChanges(plan, strength: strength) }
            catch is CancellationError { }
            catch { failure = error.localizedDescription }
        }
    }

    private func display(_ value: JSONValue, spec: ControlSpec?) -> String {
        if case .number(let number) = value, let spec {
            return spec.formattedNumber(number)
        }
        if case .array(let points) = value {
            return points.map { point in
                guard case .array(let pair) = point else { return point.shortDisplay }
                let coordinates = pair.map { coordinate in
                    guard case .number(let number) = coordinate else { return coordinate.shortDisplay }
                    return number.formatted(.number.precision(.fractionLength(0...3)))
                }
                return "(" + coordinates.joined(separator: ", ") + ")"
            }.joined(separator: "  ")
        }
        switch spec?.unit {
        case "degrees": return value.shortDisplay + "°"
        case "percent": return value.shortDisplay + "%"
        case "EV", "K": return value.shortDisplay + " " + (spec?.unit ?? "")
        default: return value.shortDisplay
        }
    }
}

private struct LookTile: View {
    let model: EditorModel
    let preset: SmartPreset
    let language: AppLanguage
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = 98
    @ScaledMetric(relativeTo: .footnote) private var height: CGFloat = 62
    @State private var thumbnail: CGImage?

    var body: some View {
        let selected = model.selectedPresetID == preset.id
        Button { model.selectPreset(preset, name: preset.name.text(for: language)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Color.studioSurface.overlay {
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
                    } else { Image(systemName: "photo").foregroundStyle(.secondary) }
                }
                .frame(width: width, height: min(110, height))
                .clipShape(.rect(cornerRadius: 7))
                .overlay { if selected { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.studioInk, lineWidth: 2) } }
                Text(preset.name.text(for: language)).font(.caption.weight(.medium))
                    .lineLimit(2).foregroundStyle(selected ? Color.studioInk : Color.primary)
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.name.text(for: language))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("look.\(preset.id)")
        .task(id: model.info.currentRevision, priority: .utility) {
            if let rendered = try? await model.lookThumbnail(preset), !Task.isCancelled {
                thumbnail = rendered
            }
        }
    }
}
