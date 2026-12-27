import Foundation

extension ProjectInspect {
    /// Keep the contact sheet steady as thumbnails arrive. Extreme aspect ratios are fitted inside the tile.
    var galleryAspect: CGFloat {
        let canvas = outputSize(maxEdge: 0)
        return min(1.85, max(0.65, canvas.width / max(1, canvas.height)))
    }
}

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

struct PresetGalleryFilter: Equatable {
    var query = ""
    var category = "all"
    var favoritesOnly = false

    func matches(in presets: [SmartPreset], favorites: Set<String>) -> [SmartPreset] {
        let words = query.split(whereSeparator: \.isWhitespace)
        let codes = words.isEmpty ? [:] : FilmstripLook.codes(in: presets)
        return presets.filter { preset in
            guard category == "all" || preset.category == category,
                  !favoritesOnly || favorites.contains(preset.id) else { return false }
            guard !words.isEmpty else { return true }
            let terms = [codes[preset.id] ?? "", preset.galleryName(.zhCN), preset.galleryName(.en),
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

/// Compute series codes from the full catalog before searching or filtering. IDs and recipe names stay shared with the engine.
struct FilmstripLook: Identifiable {
    let preset: SmartPreset
    let code: String?
    var id: String { preset.id }

    static func codes(in presets: [SmartPreset]) -> [String: String] {
        var result: [String: String] = [:]
        for look in ordered(presets) { result[look.id] = look.code }
        return result
    }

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


enum LookFavorites {
    static let key = "studioFavoritePresetIDs"

    static func ids(_ data: Data) -> Set<String> {
        (try? JSONDecoder().decode(Set<String>.self, from: data)) ?? []
    }

    static func toggling(_ id: String, in data: Data) -> Data {
        var updated = ids(data)
        if !updated.insert(id).inserted { updated.remove(id) }
        return (try? JSONEncoder().encode(updated.sorted())) ?? data
    }
}

extension EditRecipe {
    /// Align the ungraded side of a wipe. A pinned frame must match the same projection.
    var comparisonGeometry: EditRecipe {
        var base = EditRecipe.neutral
        base.geometryCrop = geometryCrop
        base.geometryRotate90 = geometryRotate90
        base.geometryFlipH = geometryFlipH
        base.geometryFlipV = geometryFlipV
        base.geometryStraighten = geometryStraighten
        base.frame = frame
        base.optics = optics
        base.optics.vignette = 0
        return base
    }
}
