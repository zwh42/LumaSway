import SwiftUI

extension SmartPreset {
    /// Compact gallery labels only. Keep catalog names in plans, details and attribution.
    func galleryName(_ language: AppLanguage) -> String {
        guard category != "imported" else { return name.text(for: language) }
        let label: (String, String)
        switch id {
        case "kodak-portra-400": label = ("暖胶片", "Portra 400")
        case "cinestill-800t": label = ("钨丝夜景", "800T")
        case "fuji-classic-chrome": label = ("经典纪实", "Classic Chrome")
        case "fuji-classic-neg": label = ("复古负片", "Classic Neg")
        case "kodak-gold-200": label = ("暖阳", "Gold 200")
        case "teal-and-orange": label = ("青橙", "Teal & Orange")
        case "wong-kar-wai-hk": label = ("港风霓虹", "Hong Kong Neon")
        case "black-gold-night": label = ("黑金夜景", "Black & Gold")
        case "hamada-airy-jp": label = ("日系清透", "Airy Light")
        case "soft-portrait": label = ("柔光人像", "Soft Portrait")
        case "morandi-muted": label = ("莫兰迪", "Morandi")
        case "summer-anime-sky": label = ("夏日青空", "Summer Sky")
        case "nordic-moody-forest": label = ("冷调森林", "Nordic Forest")
        case "golden-hour-landscape": label = ("落日", "Golden Hour")
        case "moriyama-street-bw": label = ("颗粒黑白", "Grainy B&W")
        case "leica-classic-mono": label = ("银盐黑白", "Silver Mono")
        case "daylight-slide": label = ("日光反转", "Daylight Slide")
        case "instant-diary": label = ("拍立得", "Instant")
        case "street-red": label = ("一点红", "Street Red")
        case "pastel-postcard": label = ("明信片", "Postcard")
        case "rich-portrait": label = ("深肤人像", "Deep Skin")
        case "traffic-ribbons": label = ("车轨", "Light Trails")
        default: return name.text(for: language)
        }
        return language == .zhCN ? label.0 : label.1
    }
}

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
            let terms = [preset.galleryName(.zhCN), preset.galleryName(.en),
                         preset.name.zhCn, preset.name.en, preset.description.zhCn,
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
    @State private var comparing = false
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

            if let session = vm.lookToolsSession, let project = vm.inspect {
                Button(zh ? "风格对比" : "Compare looks", systemImage: "rectangle.split.2x1") { comparing = true }
                    .accessibilityIdentifier("look.compare")
                    .disabled(project.readOnly || vm.isGeneratingAI || vm.windowAgent.locked)
                    .sheet(isPresented: $comparing) {
                        StyleReviewSheet(session: session, project: project, presets: vm.presets,
                                         language: vm.language, initial: vm.activeTurn?.citations.first?.styleId) { preset, strength in
                            guard project.assetId == vm.inspect?.assetId, project.currentRevision == vm.inspect?.currentRevision else { return }
                            vm.stageComparedPreset(preset, strength: strength)
                        }
                    }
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
                PresetList(vm: vm, presets: matches, favorites: saved, toggleFavorite: toggleFavorite)
                    .id(ThumbnailSource(path: project.projectPath, asset: project.assetId, revision: project.currentRevision))
            }
        }
    }

    private func categorySymbol(_ category: String) -> String {
        switch category {
        case "imported": "tray.and.arrow.down"
        case "ins": "square.grid.3x3"
        case "outdoors": "mountain.2"
        case "city-light": "building.2"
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

private struct PresetList: View {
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
        LazyVStack(spacing: 3) {
            ForEach(presets) { preset in
                PresetRow(vm: vm, preset: preset, thumbnail: thumbnails[preset.id],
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
        // A new list identity drops the entire previous revision, including pending work.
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

private struct PresetRow: View {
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
        let title = preset.galleryName(vm.language)
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button { vm.stagePresetIntoAgent(preset) } label: {
                    HStack(spacing: 10) {
                        preview
                        Text(title)
                            .font(.system(size: 13, weight: selected ? .semibold : .medium))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if favorite {
                            Image(systemName: "heart.fill").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!allowsPreview)
                .accessibilityLabel("\(vm.strings.previewStyle) · \(title)")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help("\(name)\n\(description)")
                Button { showingInfo = true } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 28, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(infoLabel) · \(title)")
                .help(infoLabel)
                .popover(isPresented: $showingInfo) { details }
            }
            .padding(3)
            if selected, let turn = vm.activeTurn {
                VStack(spacing: 9) {
                    HStack {
                        Text(zh ? "强度" : "Strength")
                        ProposalStrength(vm: vm, turn: turn)
                    }
                    HStack(spacing: 24) {
                        Button(zh ? (favorite ? "取消收藏" : "收藏") : (favorite ? "Unfavorite" : "Favorite"),
                               systemImage: favorite ? "heart.fill" : "heart", action: toggleFavorite)
                        Button(zh ? "重置强度" : "Reset Strength", systemImage: "arrow.counterclockwise") {
                            vm.updateTurnStrength(turnId: turn.id, strength: 1)
                        }
                        .disabled(turn.strength == 1)
                    }
                    .buttonStyle(.plain)
                }
                .font(.callout)
                .padding(10)
            }
        }
        .background(.primary.opacity(selected ? 0.075 : hovered ? 0.04 : 0), in: RoundedRectangle(cornerRadius: 7))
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
            .frame(width: 58, height: 58)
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
            HStack {
                Text(name).font(.headline)
                Spacer()
                Button(saveLabel, systemImage: favorite ? "heart.fill" : "heart", action: toggleFavorite)
                    .labelStyle(.iconOnly).buttonStyle(.plain).help(saveLabel)
            }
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
