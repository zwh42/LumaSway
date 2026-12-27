import SwiftUI

/// A contact sheet for the same sequence as the filmstrip. Choosing a look only stages a preview.
struct LooksBrowser: View {
    let model: EditorModel
    let language: AppLanguage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(LookFavorites.key) private var favoriteData = Data()
    @Binding private var filter: PresetGalleryFilter
    @State private var query: String
    @FocusState private var searchFocused: Bool

    init(model: EditorModel, language: AppLanguage, filter: Binding<PresetGalleryFilter>) {
        self.model = model
        self.language = language
        _filter = filter
        _query = State(initialValue: filter.wrappedValue.query)
    }

    private var strings: AppStrings { AppStrings(language) }

    var body: some View {
        let catalog = model.galleryPresets
        let saved = LookFavorites.ids(favoriteData)
        let entries = FilmstripLook.ordered(catalog)
        let matching = Set(filter.matches(in: catalog, favorites: saved).map(\.id))
        let results = entries.filter { matching.contains($0.id) }
        NavigationStack {
            VStack(spacing: 0) {
                filters(entries, count: results.count)
                if results.isEmpty {
                    ContentUnavailableView {
                        Label(filter.favoritesOnly && saved.isEmpty
                              ? language.text("No favorites yet", "还没有收藏")
                              : language.text("No matching looks", "没有匹配的风格"),
                              systemImage: filter.favoritesOnly ? "heart" : "magnifyingglass")
                    } description: {
                        if filter.favoritesOnly && saved.isEmpty {
                            Text(language.text("Tap the heart on a look to save it here.", "点风格上的爱心，即可在这里找到它。"))
                        }
                    } actions: {
                        Button(language.text("Show all looks", "显示全部风格")) {
                            query = ""
                            filter = PresetGalleryFilter()
                        }
                    }
                } else {
                    sheet(results, saved: saved)
                }
            }
            .navigationTitle(language.text("Looks", "风格库"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: typeSize.isAccessibilitySize
                            ? language.text("Search", "搜索")
                            : language.text("Name or code", "名称或编号"))
            .searchFocused($searchFocused)
            // Let the search field own the live text. Rebuilding and scrolling the grid during
            // a burst of keystrokes can otherwise restore an earlier prefix in the search bar.
            .task(id: query) { [query] in
                guard query != filter.query else { return }
                if !query.isEmpty {
                    do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
                }
                guard !Task.isCancelled else { return }
                filter.query = query
            }
            .onDisappear { filter.query = query }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("Close", "关闭"), systemImage: "xmark") { dismiss() }
                }
            }
        }
        .tint(.studioInk)
    }

    private func filters(_ entries: [FilmstripLook], count: Int) -> some View {
        let category = strings.categoryLabel(filter.category)
        let compact = typeSize.isAccessibilitySize
        return HStack(spacing: 8) {
            Menu {
                Picker(language.text("Category", "风格分类"), selection: $filter.category) {
                    Text(strings.categoryLabel("all")).tag("all")
                    ForEach(Set(entries.map(\.preset.category)).sorted(), id: \.self) { key in
                        Text(strings.categoryLabel(key)).tag(key)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 6) {
                    Text(category)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .minimumScaleFactor(0.78)
                    Image(systemName: "chevron.down")
                        .font(.system(size: compact ? 17 : 12, weight: .semibold))
                }
                .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(category)
            .accessibilityIdentifier("look.browse.category")
            Text("\(count)").font(.subheadline.monospacedDigit()).foregroundStyle(Color.studioDetail)
                .fixedSize()
                .accessibilityLabel(language.text("\(count) looks", "\(count) 个风格"))
            Spacer(minLength: 0)
            Button { filter.favoritesOnly.toggle() } label: {
                let heart = filter.favoritesOnly ? "heart.fill" : "heart"
                ViewThatFits(in: .horizontal) {
                    if !compact {
                        Label(language.text("Favorites", "收藏"), systemImage: heart)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 13)
                            .fixedSize()
                    }
                    Image(systemName: heart).font(.system(size: compact ? 22 : 17, weight: .medium))
                        .frame(width: 44)
                }
                .foregroundStyle(filter.favoritesOnly ? Color(uiColor: .systemBackground) : Color.primary)
                .frame(minHeight: compact ? 44 : 34)
                .background(filter.favoritesOnly ? Color.studioInk : Color.studioSurface, in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(language.text("Favorites", "收藏"))
            .accessibilityIdentifier("look.browse.favorites")
            .accessibilityAddTraits(filter.favoritesOnly ? .isSelected : [])
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 6)
    }

    private func sheet(_ entries: [FilmstripLook], saved: Set<String>) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 240 : 154), spacing: 12)],
                          alignment: .leading, spacing: 18) {
                    ForEach(entries) { look in
                        tile(look, favorite: saved.contains(look.id)).id(look.id)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: filter) {
                if let id = entries.first?.id { proxy.scrollTo(id, anchor: .top) }
            }
            .onAppear {
                if let id = model.selectedPresetID, entries.contains(where: { $0.id == id }) {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }

    private func tile(_ look: FilmstripLook, favorite: Bool) -> some View {
        let selected = look.id == model.selectedPresetID
        let name = look.preset.galleryName(language)
        return VStack(alignment: .leading, spacing: 7) {
            Button {
                searchFocused = false
                model.selectPreset(look.preset, name: look.preset.name.text(for: language))
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    LookThumbnail(model: model, preset: look.preset, selected: selected, gallery: true)
                        .aspectRatio(model.info.galleryAspect, contentMode: .fit)
                    HStack(alignment: .firstTextBaseline, spacing: typeSize.isAccessibilitySize ? 16 : 6) {
                        if let code = look.code {
                            Text(code).font(.caption.monospaced().weight(.medium)).foregroundStyle(Color.studioDetail)
                                .fixedSize()
                        }
                        Text(name).font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.leading).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.busy || model.info.readOnly)
            .accessibilityLabel([look.code, name].compactMap { $0 }.joined(separator: " "))
            .accessibilityHint(language.text("Preview this look", "预览这个风格"))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("look.browse.\(look.id)")
        }
        .overlay(alignment: .topTrailing) {
            Button { favoriteData = LookFavorites.toggling(look.id, in: favoriteData) } label: {
                Image(systemName: favorite ? "heart.fill" : "heart")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(.black.opacity(0.55), in: Circle())
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel((favorite ? language.text("Unfavorite", "取消收藏") : language.text("Favorite", "收藏")) + " " + name)
            .accessibilityIdentifier("look.favorite.\(look.id)")
        }
    }
}

/// The thumbnail belongs to a particular project revision, never the staged preview.
struct LookThumbnail: View {
    let model: EditorModel
    let preset: SmartPreset
    let selected: Bool
    var gallery = false
    @State private var result: (source: Source, image: CGImage?)?
    private struct Source: Equatable {
        let asset: String
        let revision: UInt64
        let preset: String
    }

    var body: some View {
        let source = Source(asset: model.info.assetId, revision: model.info.currentRevision, preset: preset.id)
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        Color.studioSurface.overlay {
            if let result, result.source == source {
                if let image = result.image {
                    Image(decorative: image, scale: 1).resizable()
                        .aspectRatio(contentMode: gallery ? .fit : .fill)
                } else {
                    Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
                }
            } else {
                Image(systemName: "photo").foregroundStyle(.tertiary)
            }
        }
        .clipShape(shape)
        .overlay {
            if selected {
                shape.strokeBorder(.white, lineWidth: 4)
                shape.strokeBorder(Color.black, lineWidth: 2)
            }
        }
        .overlay(alignment: .topLeading) {
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20, weight: .medium)).foregroundStyle(.white, .black.opacity(0.72))
                    .padding(7)
            }
        }
        .accessibilityHidden(true)
        .onDisappear { if gallery { result = nil } }
        .task(id: source, priority: .utility) {
            // Avoid submitting a screenful of work on each step of a fast fling.
            do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
            let image = try? await model.lookThumbnail(preset, gallery: gallery)
            guard !Task.isCancelled else { return }
            result = (source, image)
        }
    }
}
