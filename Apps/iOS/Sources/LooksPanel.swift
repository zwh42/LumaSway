import SwiftUI
import UniformTypeIdentifiers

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
            VStack(spacing: 5) {
                Label(title, systemImage: "plus").font(.subheadline.weight(.medium))
                Text(formats).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(minHeight: kind == .preset ? 62 : 44)
        }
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

/// The phone strip has its own display order. IDs and recipe names stay shared with the engine.
struct FilmstripLook: Identifiable {
    let preset: SmartPreset
    let code: String?
    var id: String { preset.id }

    static func ordered(_ presets: [SmartPreset]) -> [FilmstripLook] {
        // Append new series and keep catalog order within each letter so existing codes stay stable.
        let series = ["ins", "photographers", "film", "cinematic", "japanese", "landscape",
                      "portrait", "travel", "street", "still-life", "night", "monochrome", "outdoors", "city-light"]
        var groups = Dictionary(grouping: presets, by: \.category)
        var looks = (groups.removeValue(forKey: "imported") ?? []).map { FilmstripLook(preset: $0, code: nil) }
        for (letter, category) in zip("ABCDEFGHIJKLMNOPQRSTUVWXYZ", series) {
            guard let group = groups.removeValue(forKey: category) else { continue }
            for (index, preset) in group.enumerated() {
                looks.append(FilmstripLook(preset: preset, code: String(letter) + String(format: "%02d", index + 1)))
            }
        }
        // Keep an unfamiliar catalog entry reachable even before it has a letter.
        for preset in presets where groups[preset.category] != nil {
            looks.append(FilmstripLook(preset: preset, code: nil))
        }
        return looks
    }
}

struct LooksPanel: View {
    @Bindable var model: EditorModel
    let language: AppLanguage
    let maximumHeight: CGFloat
    @ScaledMetric(relativeTo: .footnote) private var stripHeight: CGFloat = 118
    @ScaledMetric(relativeTo: .footnote) private var previewControlsHeight: CGFloat = 98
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
        .frame(maxHeight: min(maximumHeight, stripHeight + (selected == nil ? 0 : previewControlsHeight)))
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 9) {
                    LookImportButton(model: model, language: language, kind: .preset)
                        .buttonStyle(.bordered)
                    Button { comparing = true } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "rectangle.split.2x1").font(.title3)
                            Text(language.text("Compare", "风格对比")).font(.caption.weight(.medium))
                        }.frame(minHeight: 62)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("look.compare")
                    .disabled(model.busy || model.info.readOnly)
                    .sheet(isPresented: $comparing) {
                        StyleReviewSheet(session: model.session, project: model.info, presets: model.schema.presets,
                                         language: language, initial: model.selectedPresetID) { preset, strength in
                            model.selectPreset(preset, name: preset.name.text(for: language))
                            model.presetStrength = strength
                        }
                    }
                    ForEach(FilmstripLook.ordered(model.galleryPresets)) { look in
                        LookTile(model: model, look: look, language: language)
                            .contextMenu {
                                if look.preset.category == "imported" {
                                    Button(language.text("Remove saved look", "移除已存风格"),
                                           systemImage: "trash", role: .destructive) {
                                        model.removeImportedPreset(look.preset)
                                    }
                                }
                            }
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("look.strip")
            if let selected {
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
                        .frame(minWidth: 38, alignment: .trailing)
                }
                HStack {
                    Button(language.text("Cancel", "取消")) {
                        model.interactive = false
                        model.presetDraft = nil
                        model.comparison = .result
                    }
                    Spacer()
                    Button { recipe = selected } label: {
                        let skipped = selected.report?.skipped.count ?? 0
                        Label(skipped == 0 ? language.text("Recipe", "配方") : language.text("Skipped \(skipped)", "跳过 \(skipped) 项"),
                              systemImage: skipped == 0 ? "list.bullet" : "exclamationmark.triangle")
                            .font(.footnote.weight(.medium)).frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("look.recipe")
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
    private var preset: SmartPreset { look.preset }
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = 76
    @ScaledMetric(relativeTo: .footnote) private var height: CGFloat = 62
    @State private var thumbnail: CGImage?

    var body: some View {
        let selected = model.selectedPresetID == preset.id
        Button { model.selectPreset(preset, name: preset.name.text(for: language)) } label: {
            VStack(spacing: 5) {
                Color.studioSurface.overlay {
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
                    } else { Image(systemName: "photo").foregroundStyle(.secondary) }
                }
                .frame(width: width, height: min(110, height))
                .clipShape(.rect(cornerRadius: 7))
                .overlay { if selected { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.studioInk, lineWidth: 2) } }
                Text(look.code ?? preset.name.text(for: language)).font(.caption.weight(.medium).monospacedDigit())
                    .lineLimit(2).foregroundStyle(selected ? Color.studioInk : Color.primary)
            }
            .frame(width: width)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(look.code ?? preset.name.text(for: language))
        .accessibilityHint(look.code == nil ? "" : preset.name.text(for: language))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("look.\(preset.id)")
        .task(id: model.info.currentRevision, priority: .utility) {
            if let rendered = try? await model.lookThumbnail(preset), !Task.isCancelled {
                thumbnail = rendered
            }
        }
    }
}
