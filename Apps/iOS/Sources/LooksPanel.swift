import SwiftUI
import UniformTypeIdentifiers

private struct LookShortcut: View {
    let title: String
    let symbol: String
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).frame(width: 16)
            Text(title)
        }
        .font((textSize.isAccessibilitySize ? Font.caption2 : .caption).weight(.semibold))
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, textSize.isAccessibilitySize ? 5 : 9)
        .contentShape(Rectangle())
    }
}

struct LookImportButton: View {
    let model: EditorModel
    let language: AppLanguage
    let kind: LookFile
    @State private var picking = false
    @State private var importSummary: String?

    private var title: String {
        switch kind {
        case .preset: language.text("Import look", "导入风格")
        case .lut: language.text("Import LUT", "导入 LUT")
        case .mask: language.text("Import mask", "导入蒙版")
        }
    }

    private var formats: String {
        switch kind {
        case .preset: "RRPreset · XMP · PP3\nACV · DCP"
        case .lut: "CUBE · 3DL · CSP · Hald PNG"
        case .mask: "PNG · TIFF"
        }
    }

    private var fileTypes: [UTType] {
        kind.extensions.compactMap { UTType(filenameExtension: $0) }
    }

    var body: some View {
        Button { picking = true } label: {
            if kind == .preset {
                LookShortcut(title: language.text("Import", "导入"), symbol: "plus")
            } else {
                VStack(spacing: 5) {
                    Label(title, systemImage: "plus").font(.subheadline.weight(.medium))
                    Text(formats).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
            }
        }
        .accessibilityLabel(title)
        .accessibilityHint(formats)
        .accessibilityIdentifier("import.\(String(describing: kind))")
        .alert(language.text("Import looks", "导入风格"), isPresented: Binding(
            get: { importSummary != nil }, set: { if !$0 { importSummary = nil } }
        )) { Button(language.text("Done", "完成")) { importSummary = nil } }
            message: { Text(importSummary ?? "") }
        .fileImporter(isPresented: $picking, allowedContentTypes: fileTypes,
                      allowsMultipleSelection: kind == .preset) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task {
                    if kind == .preset && urls.count > 1 {
                        importSummary = await model.importPresets(urls, language: language)
                        return
                    }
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
    let splitPinned: Bool
    let restore: (() -> Void)?
    let canRestore: Bool
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .footnote) private var tileWidth: CGFloat = 76
    @ScaledMetric(relativeTo: .footnote) private var tileHeight: CGFloat = 62
    @ScaledMetric(relativeTo: .caption) private var codeHeight: CGFloat = 17
    @ScaledMetric(relativeTo: .footnote) private var previewControlsHeight: CGFloat = 104

    // LazyHStack measures the first item. The two shortcuts are shorter than the
    // thumbnail and label at larger text sizes, so reserve room for both.
    private var thumbnailHeight: CGFloat { min(82, tileHeight) }
    private var stripHeight: CGFloat { max(94, ceil(thumbnailHeight + codeHeight) + 9) }
    @AppStorage(LookFavorites.key) private var favoriteData = Data()
    @State private var comparing = false
    @State private var recipe: InspectedLook?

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

    var body: some View {
        ScrollView {
            panel
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: min(maximumHeight, stripHeight + 16 + (selected == nil ? 0 : min(166, previewControlsHeight))))
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 6) {
            let favorites = LookFavorites.ids(favoriteData)
            let looks = FilmstripLook.ordered(model.galleryPresets)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 9) {
                        VStack(spacing: 0) {
                            LookImportButton(model: model, language: language, kind: .preset)
                            Divider().padding(.horizontal, 8)
                            Button { comparing = true } label: {
                                LookShortcut(title: language.text("Compare", "对照"), symbol: "square.stack")
                            }
                            .accessibilityLabel(language.text("Compare looks", "风格对照"))
                            .accessibilityIdentifier("look.compare")
                            .disabled(model.busy || model.info.readOnly)
                        }
                        .fixedSize(horizontal: true, vertical: true)
                        .buttonStyle(.plain)
                        .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 13))
                        .sheet(isPresented: $comparing) {
                            StyleReviewSheet(session: model.session, project: model.info, presets: model.schema.presets,
                                             language: language, initial: model.selectedPresetID) { preset, strength in
                                model.selectPreset(preset, name: preset.name.text(for: language))
                                model.presetStrength = strength
                            }
                        }
                        .id("look.import-actions")
                        ForEach(looks) { look in
                            LookTile(model: model, look: look, language: language, favorite: favorites.contains(look.id),
                                     width: min(138, tileWidth), height: thumbnailHeight)
                                .id(look.id)
                                .contextMenu {
                                    let favorite = favorites.contains(look.id)
                                    Button(favorite ? language.text("Unfavorite", "取消收藏") : language.text("Favorite", "收藏"),
                                           systemImage: favorite ? "heart.slash" : "heart") {
                                        favoriteData = LookFavorites.toggling(look.id, in: favoriteData)
                                    }
                                    if look.preset.category == "imported" {
                                        Button(language.text("Remove saved look", "移除已存风格"),
                                               systemImage: "trash", role: .destructive) {
                                            model.removeImportedPreset(look.preset)
                                            if favorite && !model.galleryPresets.contains(where: { $0.id == look.id }) {
                                                favoriteData = LookFavorites.toggling(look.id, in: favoriteData)
                                            }
                                        }
                                    }
                                }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: stripHeight)
                .scrollIndicators(.hidden)
                .accessibilityIdentifier("look.strip")
                .onChange(of: model.selectedPresetID, initial: true) { _, id in
                    if let id {
                        if id == looks.first?.id { proxy.scrollTo("look.import-actions", anchor: .leading) }
                        else { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            }
            if let selected {
                PreviewStrengthSlider(language: language, value: Binding(get: { model.presetStrength }, set: {
                    model.presetStrength = $0
                    model.comparison = .result
                }), label: language.text("Look strength", "风格强度"), identifier: "look.strength",
                    onEditingChanged: { model.interactive = $0 })
                let large = textSize.isAccessibilitySize
                HStack(spacing: large ? 2 : 8) {
                    Button {
                        model.interactive = false
                        model.presetDraft = nil
                        model.comparison = .result
                    } label: {
                        let cancel = language.text("Cancel", "取消")
                        Group {
                            if large { Image(systemName: "xmark").font(.system(size: 21, weight: .medium)) }
                            else { Text(cancel) }
                        }
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        .accessibilityLabel(cancel)
                    }
                    .accessibilityShowsLargeContentViewer {
                        Label(language.text("Cancel", "取消"), systemImage: "xmark")
                    }
                    Spacer(minLength: 0)
                    Button { recipe = selected } label: {
                        let skipped = selected.report?.skipped.count ?? 0
                        let title = skipped == 0 ? language.text("Recipe", "配方") : language.text("Skipped \(skipped)", "跳过 \(skipped) 项")
                        let symbol = skipped == 0 ? "list.bullet" : "exclamationmark.triangle"
                        ViewThatFits(in: .horizontal) {
                            if !large { Label(title, systemImage: symbol).fixedSize() }
                            Image(systemName: symbol).font(large ? .system(size: 21, weight: .medium) : .footnote.weight(.medium))
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .font(.footnote.weight(.medium))
                        .contentShape(Rectangle())
                        .accessibilityLabel(title)
                    }
                    .accessibilityShowsLargeContentViewer()
                    .accessibilityIdentifier("look.recipe")
                    Spacer(minLength: 0)
                    if let restore {
                        Button(action: restore) {
                            Text(language.text("Use A", "用 A"))
                                .lineLimit(1).minimumScaleFactor(0.78)
                                .frame(minWidth: large ? 86 : 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .disabled(!canRestore)
                        .accessibilityIdentifier("compare.restore")
                        .accessibilityHint(language.text("Restore A as a preview without saving.", "恢复为预览，不写入历史。"))
                        Spacer(minLength: 0)
                    }
                    let apply = splitPinned ? language.text("Apply B", "应用 B") : language.text("Apply look", "应用风格")
                    Button {
                        Task { await model.commitPreview() }
                    } label: {
                        Text(large && !splitPinned ? language.text("Apply", "应用") : apply)
                            .lineLimit(1).minimumScaleFactor(0.78)
                            .frame(minHeight: large ? 42 : 30)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(large ? .small : .regular)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    .accessibilityLabel(apply)
                    .accessibilityShowsLargeContentViewer()
                    .disabled(!model.canApplyPreview)
                    .accessibilityIdentifier("look.apply")
                }
                .buttonBorderShape(.capsule)
                .font(large ? .caption2.weight(.medium) : .body)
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
                if !report.skipped.isEmpty || !report.warnings.isEmpty { recipe = selected }
            }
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
                if let name = plan.summary { Text(name).font(.headline) }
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
    let look: FilmstripLook
    let language: AppLanguage
    let favorite: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    private var preset: SmartPreset { look.preset }
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let selected = model.selectedPresetID == preset.id
        Button { model.selectPreset(preset, name: preset.name.text(for: language)) } label: {
            VStack(spacing: 5) {
                LookThumbnail(model: model, preset: preset, selected: selected)
                    .frame(width: width, height: height)
                    .overlay(alignment: .topTrailing) {
                        if favorite {
                            Image(systemName: "heart.fill").font(.caption2).foregroundStyle(.white)
                                .padding(5).background(.black.opacity(0.55), in: Circle()).padding(5)
                        }
                    }
                Text(look.code ?? preset.name.text(for: language))
                    .font(.caption.weight(selected || contrast == .increased ? .bold : .medium).monospacedDigit())
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(Color.studioInk)
            }
            .frame(width: width)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(look.code ?? preset.name.text(for: language))
        .accessibilityHint(look.code == nil ? "" : preset.name.text(for: language))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("look.\(preset.id)")
    }
}
