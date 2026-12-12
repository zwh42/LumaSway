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
