@testable import LumaSwayCore
import Testing

@Test func presetGalleryCombinesSearchCategoryAndFavoritesInCatalogOrder() throws {
    let presets = try RustSession.loadSchema().presets
    var filter = PresetGalleryFilter(query: "   ")
    #expect(filter.matches(in: presets, favorites: []) == presets)

    filter.query = "  pOrTrA   胶片 "
    let matches = filter.matches(in: presets, favorites: [])
    #expect(matches.contains { $0.id == "kodak-portra-400" })

    filter.category = "monochrome"
    #expect(filter.matches(in: presets, favorites: []).isEmpty)
    filter.category = "film"
    filter.favoritesOnly = true
    #expect(filter.matches(in: presets, favorites: ["missing-id"]).isEmpty)
    let selected = filter.matches(in: presets, favorites: ["kodak-portra-400", "leica-classic-mono"])
    #expect(selected.map(\.id) == ["kodak-portra-400"])

    filter = PresetGalleryFilter(favoritesOnly: true)
    let saved = filter.matches(in: presets, favorites: ["leica-classic-mono", "kodak-portra-400"])
    #expect(saved.map(\.id) == ["kodak-portra-400", "leica-classic-mono"])
}

@Test func presetGalleryShortTitlesRemainDistinctAndSearchable() throws {
    let presets = try RustSession.loadSchema().presets
    for language in AppLanguage.allCases {
        let labels = presets.map { $0.galleryName(language) }
        #expect(Set(labels).count == presets.count)
    }
    let chrome = try #require(presets.first { $0.id == "fuji-classic-chrome" })
    #expect(chrome.galleryName(.zhCN) == "经典纪实")
    for keyword in ["经典纪实", "Classic Chrome", chrome.name.zhCn] {
        #expect(PresetGalleryFilter(query: keyword).matches(in: presets, favorites: []).contains(chrome))
    }
}

@Test func filmstripCodesSurviveFilteringAndFavoritePersistence() throws {
    let presets = try RustSession.loadSchema().presets
    let codes = FilmstripLook.codes(in: presets)
    #expect(codes.count == presets.count)
    #expect(Set(codes.values).count == presets.count)
    #expect(codes["ins-oat"] == "A01")
    #expect(codes["leiter-umbrella"] == "B01")
    let filter = PresetGalleryFilter(query: "b01 红伞", favoritesOnly: true)
    let data = LookFavorites.toggling("leiter-umbrella", in: .init())
    #expect(filter.matches(in: presets, favorites: LookFavorites.ids(data)).map(\.id) == ["leiter-umbrella"])
    #expect(LookFavorites.ids(LookFavorites.toggling("leiter-umbrella", in: data)).isEmpty)
    #expect(LookFavorites.ids(.init([1, 2])).isEmpty)
}
