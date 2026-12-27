import SwiftUI

/// The gallery stores only favorite IDs on disk. Thumbnails belong to one saved revision.
public struct PresetsGalleryView: View {
    @Bindable var vm: EditorViewModel
    @AppStorage("studioPresetGrid") private var grid = true
    @AppStorage(LookFavorites.key) private var savedIDs = Data()

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    private var zh: Bool { vm.language == .zhCN }

    private func toggleFavorite(_ id: String) {
        savedIDs = LookFavorites.toggling(id, in: savedIDs)
    }

    public var body: some View {
        let saved = LookFavorites.ids(savedIDs)
        let presets = FilmstripLook.ordered(vm.galleryPresets).map(\.preset)
        let matches = vm.lookFilter.matches(in: presets, favorites: saved)
        return VStack(spacing: 0) {
            filters(presets, count: matches.count)
                .padding(.vertical, 12)
                .padding(.horizontal, 14)
            ScrollViewReader { scroll in
                ScrollView {
                    results(matches, codes: FilmstripLook.codes(in: presets), saved: saved)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 16)
                }
                .onChange(of: vm.lookFilter) {
                    if let id = matches.first?.id { scroll.scrollTo(id, anchor: .top) }
                }
                .onChange(of: vm.activeLookID, initial: true) { _, id in
                    if let id, matches.contains(where: { $0.id == id }) { scroll.scrollTo(id) }
                }
            }
        }
        .onChange(of: presets.map(\.id), initial: true) {
            let category = vm.lookFilter.category
            if category != "all", !presets.contains(where: { $0.category == category }) {
                vm.lookFilter.category = "all"
            }
        }
    }

    private func filters(_ presets: [SmartPreset], count: Int) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                searchField
                let favorites = zh ? "只看收藏" : "Favorites only"
                Button { vm.lookFilter.favoritesOnly.toggle() } label: {
                    Image(systemName: vm.lookFilter.favoritesOnly ? "heart.fill" : "heart")
                        .frame(width: 30, height: 30)
                        .foregroundStyle(vm.lookFilter.favoritesOnly ? StudioStyle.onTint : Color.primary)
                        .background(vm.lookFilter.favoritesOnly ? StudioStyle.tint : Color.primary.opacity(0.055),
                                    in: .rect(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(favorites)
                .accessibilityAddTraits(vm.lookFilter.favoritesOnly ? .isSelected : [])
                .help(favorites)
            }
            HStack(spacing: 6) {
                Menu {
                    Picker(zh ? "风格分类" : "Category", selection: $vm.lookFilter.category) {
                        Label(vm.strings.categoryLabel("all"), systemImage: "square.grid.2x2").tag("all")
                        ForEach(Set(presets.map(\.category)).sorted(), id: \.self) { category in
                            Label(vm.strings.categoryLabel(category), systemImage: categorySymbol(category)).tag(category)
                        }
                    }.pickerStyle(.inline)
                } label: {
                    HStack(spacing: 5) {
                        Text(vm.strings.categoryLabel(vm.lookFilter.category)).fontWeight(.medium)
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                    .lineLimit(1)
                    .frame(height: 26)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Text("\(count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityLabel(zh ? "\(count) 个预设" : "\(count) presets")
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    layoutButton(true, "square.grid.2x2", zh ? "预设网格" : "Preset grid")
                    layoutButton(false, "list.bullet", zh ? "预设列表" : "Preset list")
                }
                .padding(2)
                .background(.primary.opacity(0.06), in: .rect(cornerRadius: 7))
            }
        }
    }

    private func layoutButton(_ useGrid: Bool, _ symbol: String, _ title: String) -> some View {
        Button { grid = useGrid } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 30, height: 24)
                .foregroundStyle(grid == useGrid ? StudioStyle.onTint : Color.primary)
                .background(grid == useGrid ? StudioStyle.tint : .clear, in: .rect(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(grid == useGrid ? .isSelected : [])
    }

    @ViewBuilder private func results(_ matches: [SmartPreset], codes: [String: String], saved: Set<String>) -> some View {
        if matches.isEmpty {
            VStack(spacing: 8) {
                Text(vm.lookFilter.favoritesOnly && saved.isEmpty
                     ? (zh ? "点按预设上的爱心来收藏" : "Use the heart to save a preset")
                     : (zh ? "未找到匹配的预设" : "No matching presets"))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button(zh ? "显示全部预设" : "Show All Presets", systemImage: "square.grid.2x2") { vm.lookFilter = PresetGalleryFilter() }
                    .buttonStyle(.borderless)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else if let project = vm.inspect {
            PresetList(vm: vm, presets: matches, codes: codes, grid: grid, favorites: saved, toggleFavorite: toggleFavorite)
                .id(ThumbnailSource(path: project.projectPath, asset: project.assetId, revision: project.currentRevision))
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
            TextField(zh ? "搜索名称、编号或风格" : "Name, code or style", text: $vm.lookFilter.query)
                .textFieldStyle(.plain)
            if !vm.lookFilter.query.isEmpty {
                Button(zh ? "清除搜索" : "Clear search", systemImage: "xmark.circle.fill") {
                    vm.lookFilter.query = ""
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
    let codes: [String: String]
    let grid: Bool
    let favorites: Set<String>
    let toggleFavorite: (String) -> Void
    @State private var thumbnails: [String: PresetThumbnail] = [:]
    @State private var visibleIDs: Set<String> = []

    var body: some View {
        let selected = vm.activeLookID
        let visible = vm.canvas.isHiRes ? presets.filter { visibleIDs.contains($0.id) } : []
        // A jump to a distant look can expose a whole new grid. Resolve its checkmarked tile first.
        let requested = visible.filter { $0.id == selected } + visible.filter { $0.id != selected }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: grid ? 2 : 1),
                  alignment: .leading, spacing: grid ? 12 : 4) {
            ForEach(presets) { preset in
                PresetRow(vm: vm, preset: preset, code: codes[preset.id], grid: grid, thumbnail: thumbnails[preset.id],
                           selected: selected == preset.id, favorite: favorites.contains(preset.id),
                           toggleFavorite: { toggleFavorite(preset.id) })
                    .id(preset.id)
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
    let code: String?
    let grid: Bool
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
        Group {
            if grid {
                VStack(alignment: .leading, spacing: 5) {
                    previewButton(title) { preview }
                        .overlay(alignment: .topTrailing) {
                            favoriteButton.foregroundStyle(.white).background(.black.opacity(0.55), in: Circle())
                                .padding(5)
                        }
                    HStack(alignment: .top, spacing: 2) {
                        previewButton(title) {
                            VStack(alignment: .leading, spacing: 2) {
                                if let code {
                                    Text(code)
                                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Text(title).font(.system(size: 12, weight: selected ? .bold : .medium))
                                    .lineLimit(2).minimumScaleFactor(0.9)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                        }
                        .accessibilityHidden(true)
                        .focusable(false)
                        detailsButton(title)
                    }
                }
            } else {
                HStack(spacing: 5) {
                    previewButton(title) {
                        HStack(spacing: 10) {
                            preview
                            VStack(alignment: .leading, spacing: 3) {
                                Text(title)
                                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                                    .lineLimit(2)
                                if let code {
                                    Text(code).font(.caption.monospaced()).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    favoriteButton
                    detailsButton(title)
                }
                .padding(3)
                .background(.primary.opacity(selected ? 0.075 : hovered ? 0.04 : 0), in: .rect(cornerRadius: 7))
            }
        }
        .onHover { hovered = $0 }
        .contextMenu {
            Button(vm.strings.previewStyle, systemImage: "eye") { vm.stagePresetIntoAgent(preset) }
                .disabled(!allowsPreview)
            Button(saveLabel, systemImage: favorite ? "heart.slash" : "heart") { toggleFavorite() }
            Button(infoLabel, systemImage: "info.circle") { showingInfo = true }
            if selected, let turn = vm.activeTurn {
                Button(zh ? "重置强度" : "Reset Strength", systemImage: "arrow.counterclockwise") {
                    vm.updateTurnStrength(turnId: turn.id, strength: 1)
                }.disabled(turn.strength == 1)
            }
            Divider()
            if preset.category == "imported" {
                removeButton
            } else {
                Button(vm.strings.askAgentToAdapt, systemImage: "sparkles") { vm.askAgentToAdaptPreset(preset) }
                    .disabled(!allowsPreview)
            }
        }
    }

    private func previewButton<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        Button { vm.stagePresetIntoAgent(preset) } label: { content().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .disabled(!allowsPreview)
            .accessibilityLabel("\(vm.strings.previewStyle) · \(code ?? "") \(title)")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help("\(name)\n\(description)")
    }

    private var favoriteButton: some View {
        Button(action: toggleFavorite) {
            Image(systemName: favorite ? "heart.fill" : "heart")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(saveLabel)
        .accessibilityLabel("\(saveLabel) · \(name)")
    }

    private func detailsButton(_ title: String) -> some View {
        Button { showingInfo = true } label: {
            Image(systemName: "ellipsis")
                .frame(width: 24, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(infoLabel) · \(title)")
        .help(infoLabel)
        .popover(isPresented: $showingInfo) { details }
    }

    private var preview: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return Rectangle()
            .fill(.primary.opacity(0.07))
            .aspectRatio(grid ? vm.inspect?.galleryAspect ?? 1 : 1, contentMode: .fit)
            .frame(width: grid ? nil : 58, height: grid ? nil : 58)
            .overlay {
                switch thumbnail {
                case .rendered(let image):
                    Image(decorative: image, scale: 1).resizable()
                        .aspectRatio(contentMode: grid ? .fit : .fill)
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
            if selected, let turn = vm.activeTurn {
                Button(zh ? "重置强度" : "Reset Strength", systemImage: "arrow.counterclockwise") {
                    vm.updateTurnStrength(turnId: turn.id, strength: 1)
                }.disabled(turn.strength == 1)
            }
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
