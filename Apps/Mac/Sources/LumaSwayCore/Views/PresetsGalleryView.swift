import SwiftUI

struct PresetGalleryFilter {
    var query = ""
    var category = "all"
    var favoritesOnly = false

    func matches(in presets: [SmartPreset], favorites: Set<String>) -> [SmartPreset] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return presets.filter { preset in
            guard category == "all" || preset.category == category,
                  !favoritesOnly || favorites.contains(preset.id) else { return false }
            guard !words.isEmpty else { return true }
            let terms = [preset.name.zhCn, preset.name.en, preset.description.zhCn,
                         preset.description.en, preset.category, AppStrings(.zhCN).categoryLabel(preset.category),
                         AppStrings(.en).categoryLabel(preset.category)] + preset.tags +
                         preset.sources.flatMap { [$0.author, $0.title, $0.url] }
            return words.allSatisfy { word in
                terms.contains { $0.localizedStandardContains(String(word)) }
            }
        }
    }
}

/// The gallery stores only favorite IDs on disk. Thumbnails belong to one saved revision.
public struct PresetsGalleryView: View {
    @Bindable var vm: EditorViewModel
    @State private var filter = PresetGalleryFilter()
    @AppStorage("studioFavoritePresetIDs") private var savedIDs = Data()

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    private var zh: Bool { vm.language == .zhCN }

    private var favorites: Set<String> {
        (try? JSONDecoder().decode(Set<String>.self, from: savedIDs)) ?? []
    }

    private func toggleFavorite(_ id: String) {
        var updated = favorites
        if !updated.insert(id).inserted { updated.remove(id) }
        if let data = try? JSONEncoder().encode(updated.sorted()) { savedIDs = data }
    }

    public var body: some View {
        let saved = favorites
        let presets = vm.galleryPresets
        let matches = filter.matches(in: presets, favorites: saved)
        VStack(alignment: .leading, spacing: 10) {
            searchField
                .onChange(of: presets.map(\.id)) {
                    if filter.category != "all", !presets.contains(where: { $0.category == filter.category }) {
                        filter.category = "all"
                    }
                }
            HStack(spacing: 8) {
                Picker(zh ? "风格分类" : "Category", selection: $filter.category) {
                    Label(vm.strings.categoryLabel("all"), systemImage: "square.grid.2x2").tag("all")
                    ForEach(Set(presets.map(\.category)).sorted(), id: \.self) { category in
                        Label(vm.strings.categoryLabel(category), systemImage: categorySymbol(category)).tag(category)
                    }
                }
                .labelsHidden()
                .fixedSize()

                Spacer(minLength: 0)
                Text(zh ? "\(matches.count) 个预设" : "\(matches.count) \(matches.count == 1 ? "preset" : "presets")")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                let favoriteFilter = zh ? "只看收藏的预设" : "Show favorite presets only"
                Toggle(isOn: $filter.favoritesOnly) {
                    Label(favoriteFilter, systemImage: filter.favoritesOnly ? "heart.fill" : "heart")
                        .labelStyle(.iconOnly)
                        .frame(width: 24, height: 24)
                }
                .toggleStyle(.button)
                .buttonStyle(.borderless)
                .foregroundStyle(filter.favoritesOnly ? StudioStyle.tint : .secondary)
                .help(favoriteFilter)
            }

            if matches.isEmpty {
                VStack(spacing: 8) {
                    Text(filter.favoritesOnly && saved.isEmpty
                         ? (zh ? "点按预设上的爱心来收藏" : "Use the heart to save a preset")
                         : (zh ? "未找到匹配的预设" : "No matching presets"))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(zh ? "显示全部预设" : "Show All Presets", systemImage: "square.grid.2x2") { filter = PresetGalleryFilter() }
                        .buttonStyle(.borderless)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else if let project = vm.inspect {
                PresetGrid(vm: vm, presets: matches, favorites: saved, toggleFavorite: toggleFavorite)
                    .id(ThumbnailSource(path: project.projectPath, asset: project.assetId, revision: project.currentRevision))
            }
        }
    }

    private func categorySymbol(_ category: String) -> String {
        switch category {
        case "imported": "tray.and.arrow.down"
        case "ins": "square.grid.3x3"
        case "photographers": "camera"
        case "film": "film"
        case "cinematic": "movieclapper"
        case "japanese": "person.crop.rectangle"
        case "landscape": "mountain.2"
        case "portrait": "person.crop.square"
        case "travel": "airplane"
        case "street": "building.2"
        case "still-life": "cup.and.saucer"
        case "night": "moon.stars"
        case "monochrome": "circle.lefthalf.filled"
        default: "camera.filters"
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(zh ? "搜索预设或风格" : "Search presets or styles", text: $filter.query)
                .textFieldStyle(.plain)
            if !filter.query.isEmpty {
                Button(zh ? "清除搜索" : "Clear search", systemImage: "xmark.circle.fill") {
                    filter.query = ""
                }
                .buttonStyle(.plain)
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .frame(height: 30)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ThumbnailSource: Hashable {
    let path: String
    let asset: String
    let revision: UInt64
}

private enum PresetThumbnail {
    case rendered(CGImage)
    case unavailable
}

private struct PresetGrid: View {
    let vm: EditorViewModel
    let presets: [SmartPreset]
    let favorites: Set<String>
    let toggleFavorite: (String) -> Void
    @State private var thumbnails: [String: PresetThumbnail] = [:]
    @State private var visibleIDs: Set<String> = []

    private var activePreset: String? {
        guard let id = vm.activeTurnId, id.hasPrefix("preset-") else { return nil }
        return vm.agentTurns.last(where: { $0.id == id })?.citations.first?.styleId
    }

    var body: some View {
        let selected = activePreset
        let requested = vm.canvas.isHiRes ? presets.filter { visibleIDs.contains($0.id) } : []
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 2),
                  spacing: 12) {
            ForEach(presets) { preset in
                PresetTile(vm: vm, preset: preset, thumbnail: thumbnails[preset.id],
                           selected: selected == preset.id, favorite: favorites.contains(preset.id),
                           toggleFavorite: { toggleFavorite(preset.id) })
                    .onScrollVisibilityChange(threshold: 0.01) { visible in
                        if visible { visibleIDs.insert(preset.id) }
                        else { visibleIDs.remove(preset.id) }
                    }
                    .onDisappear { visibleIDs.remove(preset.id) }
            }
        }
        // Coalesce changes during scrolling and submit at most one visible look at a time.
        // A new grid identity drops the entire previous revision, including pending work.
        .task(id: requested.map(\.id), priority: .utility) {
            guard !requested.isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
            for preset in requested where thumbnails[preset.id] == nil {
                guard !Task.isCancelled else { return }
                let image = await vm.presetThumbnail(for: preset)
                guard !Task.isCancelled else { return }
                thumbnails[preset.id] = image.map(PresetThumbnail.rendered) ?? .unavailable
            }
        }
    }
}

private struct PresetTile: View {
    let vm: EditorViewModel
    let preset: SmartPreset
    let thumbnail: PresetThumbnail?
    let selected: Bool
    let favorite: Bool
    let toggleFavorite: () -> Void
    @State private var showingInfo = false
    @State private var hovered = false

    private var zh: Bool { vm.language == .zhCN }
    private var allowsPreview: Bool { vm.inspect?.readOnly == false && !vm.isGeneratingAI }
    private var name: String { preset.name.text(for: vm.language) }
    private var description: String { preset.description.text(for: vm.language) }
    private var saveLabel: String {
        favorite ? (zh ? "取消收藏" : "Remove from Favorites") : (zh ? "收藏预设" : "Favorite Preset")
    }
    private var infoLabel: String { zh ? "预设详情与来源" : "Preset Details and Sources" }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button { vm.stagePresetIntoAgent(preset) } label: {
                preview
            }
            .buttonStyle(.plain)
            .disabled(!allowsPreview)
            .accessibilityLabel("\(vm.strings.previewStyle) · \(name)")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help("\(name)\n\(description)")
            .overlay(alignment: .topTrailing) {
                Button(action: toggleFavorite) {
                    Image(systemName: favorite ? "heart.fill" : "heart")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(.black.opacity(0.54), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(saveLabel) · \(name)")
                .help(saveLabel)
                .padding(5)
            }

            HStack(alignment: .top, spacing: 2) {
                Text(name)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2, reservesSpace: true)
                    .minimumScaleFactor(0.9)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(name)
                Button { showingInfo = true } label: {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(infoLabel) · \(name)")
                .help("\(infoLabel) · \(vm.strings.askAgentToAdapt)")
                .popover(isPresented: $showingInfo) { details }
            }
        }
        .onHover { hovered = $0 }
        .contextMenu {
            Button(vm.strings.previewStyle, systemImage: "eye") { vm.stagePresetIntoAgent(preset) }
                .disabled(!allowsPreview)
            Button(saveLabel, systemImage: favorite ? "heart.slash" : "heart") { toggleFavorite() }
            Button(infoLabel, systemImage: "info.circle") { showingInfo = true }
            Divider()
            if preset.category == "imported" {
                removeButton
            } else {
                Button(vm.strings.askAgentToAdapt, systemImage: "sparkles") { vm.askAgentToAdaptPreset(preset) }
                    .disabled(!allowsPreview)
            }
        }
    }

    private var preview: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return Rectangle()
            .fill(.primary.opacity(0.07))
            .aspectRatio(1.25, contentMode: .fit)
            .overlay {
                switch thumbnail {
                case .rendered(let image):
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                case .unavailable:
                    Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
                case nil:
                    ProgressView().controlSize(.small)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(selected ? StudioStyle.tint : Color.primary.opacity(hovered ? 0.42 : 0.12),
                                   lineWidth: selected ? 2.5 : 1)
            }
            .overlay(alignment: .topLeading) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white, .black.opacity(0.72))
                        .padding(8)
                }
            }
            .contentShape(shape)
    }

    private var removeButton: some View {
        Button(zh ? "从本机预设库移除" : "Remove from My Presets", systemImage: "minus.circle") {
            showingInfo = false
            vm.removeImportedPreset(preset)
            if favorite { toggleFavorite() }
        }
        .disabled(vm.activeTurn?.citations.first?.styleId == preset.id)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name).font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    Text(description).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Label(zh ? "调色参数" : "Adjustments", systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(preset.operations) { operation in
                        HStack {
                            Text(vm.controlSpec(for: operation.controlId)?.label.text(for: vm.language) ?? operation.controlId)
                            Spacer()
                            Text(operation.value?.shortDisplay ?? (zh ? "复原" : "Reset"))
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                }.padding(.trailing, 6)
            }
            .frame(maxHeight: 190)
            Divider()
            if preset.category == "imported" {
                removeButton
            } else {
                Label(zh ? "风格与技法参考" : "Style and technique references", systemImage: "book").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(preset.sources) { source in
                    let attribution = "\(source.author) · \(source.title)"
                    if let url = URL(string: source.url), ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
                        Link(destination: url) { Label(attribution, systemImage: "arrow.up.right") }
                            .foregroundStyle(.primary)
                    } else {
                        Text(attribution)
                    }
                }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                Divider()
                Button(vm.strings.askAgentToAdapt, systemImage: "sparkles") {
                    showingInfo = false
                    vm.askAgentToAdaptPreset(preset)
                }
                .disabled(!allowsPreview)
            }
        }
        .padding(16)
        .frame(width: 316, alignment: .leading)
    }
}
