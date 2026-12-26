import SwiftUI

/// Map the stable contract IDs to the *live* recipe for both reading and editing.
/// Presets, Agent, history, and manual drags never need separate slider values.
@MainActor
enum ManualAdjustment {
    static let light = ["light.exposure", "light.contrast", "light.highlights", "light.shadows",
                        "light.whites", "light.blacks", "light.dehaze", "light.rolloff"]
    static let film = ["film.mono"] + HslBandKey.allCases.map { "film." + $0.rawValue }
    static let effects = ["film.bloom", "film.halation", "detail.clarity", "detail.texture", "effects.vignette", "effects.grain", "effects.fade"]
    static let repairFields = ["radius", "opacity", "x", "y", "sourceX", "sourceY"]
    static let detail = ["detail.sharpness", "detail.denoise", "detail.waveletDenoise", "detail.bandTexture"]
    static func color(raw: Bool) -> [String] {
        (raw ? ["wb.kelvin", "wb.tint"] : ["color.warmth", "color.tint"]) + ["color.vibrance", "color.saturation"]
    }

    static let paths: [String: WritableKeyPath<EditRecipe, Double>] = {
        var paths: [String: WritableKeyPath<EditRecipe, Double>] = [
            "light.exposure": \.lightExposure,
            "light.contrast": \.lightContrast,
            "light.highlights": \.lightHighlights,
            "light.shadows": \.lightShadows,
            "light.whites": \.lightWhites,
            "light.blacks": \.lightBlacks,
            "light.dehaze": \.lightDehaze,
            "light.rolloff": \.rolloffAmount,
            "color.warmth": \.colorWarmth,
            "color.tint": \.colorTint,
            "color.vibrance": \.colorVibrance,
            "color.saturation": \.colorSaturation,
            "detail.clarity": \.detailClarity,
            "detail.texture": \.detailTexture,
            "detail.sharpness": \.detailSharpness,
            "detail.waveletDenoise": \.waveletAmount,
            "detail.bandTexture": \.bandAmount,
            "detail.denoise": \.detailDenoise,
            "effects.vignette": \.effectsVignette,
            "film.bloom": \.filmSettings.bloom,
            "film.halation": \.filmSettings.halation,
            "film.mono": \.filmSettings.mono,
            "effects.grain": \.effectsGrain,
            "effects.fade": \.effectsFade,
            "grading.balance": \.grading.balance,
            "frame.style": \.framing.styleValue,
            "frame.inset": \.framing.inset,
            "frame.tone": \.framing.tone,
            "lens.distortion": \.optics.distortion,
            "lens.vignette": \.optics.vignette,
            "lens.horizontal": \.optics.horizontal,
            "lens.vertical": \.optics.vertical,
            "geometry.straighten": \.geometryStraighten
        ]
        for (index,band) in HslBandKey.allCases.enumerated() {
            paths["film." + band.rawValue] = \.filmSettings.bands[index]
            let prefix = "hsl.\(band.rawValue)"
            paths["\(prefix).hue"] = \.hsl[band].hue
            paths["\(prefix).sat"] = \.hsl[band].sat
            paths["\(prefix).lum"] = \.hsl[band].lum
        }
        for slot in 1...3 {
            let prefix = "repair.\(slot)."
            paths[prefix + "radius"] = \.[repair: slot].radius
            paths[prefix + "opacity"] = \.[repair: slot].opacity
            paths[prefix + "x"] = \.[repair: slot].x
            paths[prefix + "y"] = \.[repair: slot].y
            paths[prefix + "sourceX"] = \.[repair: slot].sourceX
            paths[prefix + "sourceY"] = \.[repair: slot].sourceY
        }
        for slot in PointColor.slots {
            let prefix = "point.\(slot)."
            paths[prefix + "red"] = \.[point: slot].red
            paths[prefix + "green"] = \.[point: slot].green
            paths[prefix + "blue"] = \.[point: slot].blue
            paths[prefix + "hueRange"] = \.[point: slot].hueRange
            paths[prefix + "chromaRange"] = \.[point: slot].chromaRange
            paths[prefix + "lightnessRange"] = \.[point: slot].lightnessRange
            paths[prefix + "hue"] = \.[point: slot].hue
            paths[prefix + "chroma"] = \.[point: slot].chroma
            paths[prefix + "lightness"] = \.[point: slot].lightness
        }
        for zone in GradingZone.allCases {
            let prefix = "grading.\(zone.rawValue)"
            paths["\(prefix).hue"] = \.grading[zone].hue
            paths["\(prefix).sat"] = \.grading[zone].sat
        }
        paths.merge(LocalAdjustmentLayer.paths, uniquingKeysWith: { current, _ in current })
        return paths
    }()

    static func binding(for id: String, recipe: Binding<EditRecipe>) -> Binding<Double>? {
        switch id {
        case "wb.kelvin": return recipe.wbKelvin.withFallback(5500)
        case "wb.tint": return recipe.wbTint.withFallback(0)
        case "look.lut":
            return Binding(get: { recipe.wrappedValue.lookLut?.strength ?? 0 },
                           set: { recipe.wrappedValue.lookLut?.strength = $0 })
        default:
            guard let path = paths[id] else { return nil }
            return recipe[dynamicMember: path]
        }
    }

    static func target(for id: String) -> InspectorTab? {
        if pointToggleSlot(id) != nil { return .color }
        if id.hasPrefix("local."), paths[id] != nil { return .pro }
        if film.contains(id) || (id.hasPrefix("repair.") && paths[id] != nil) { return .pro }
        if light.contains(id) || effects.contains(id) || detail.contains(id)
            || color(raw: true).contains(id) || color(raw: false).contains(id) { return .pro }
        if paths[id] != nil && (id.hasPrefix("point.") || id.hasPrefix("hsl.") || id.hasPrefix("grading.")) { return .color }
        if CurveChannel.allCases.contains(where: { $0.controlId == id }) { return .curves }
        switch id {
        case "frame.style", "frame.inset", "frame.tone": return .geometry
        case "lens.distortion", "lens.vignette", "lens.horizontal", "lens.vertical": return .geometry
        case "geometry.straighten", "geometry.rotate90", "geometry.flipH", "geometry.flipV", "geometry.crop": return .geometry
        case "look.lut", "look.mask": return .presets
        default: return nil // Export EXIF uses its own sheet.
        }
    }

    private static func pointToggleSlot(_ id: String) -> Int? {
        guard id.hasPrefix("point.") else { return nil }
        return PointColor.slots.first { id == "point.\($0).enabled" }
    }

    static func isModified(_ id: String, in recipe: EditRecipe) -> Bool {
        if let slot = pointToggleSlot(id) { return recipe[point: slot].enabled != 1 }
        if let path = paths[id] { return recipe[keyPath: path] != EditRecipe.neutral[keyPath: path] }
        if let channel = CurveChannel.allCases.first(where: { $0.controlId == id }) {
            return recipe[channel] != EditRecipe.neutral[channel]
        }
        switch id {
        case "wb.kelvin": return recipe.wbKelvin != nil
        case "wb.tint": return recipe.wbTint != nil
        case "look.lut": return recipe.lookLut != nil
        case "look.mask": return recipe.lookMask != nil
        case "geometry.rotate90": return recipe.geometryRotate90 != 0
        case "geometry.flipH": return recipe.geometryFlipH
        case "geometry.flipV": return recipe.geometryFlipV
        case "geometry.crop": return recipe.geometryCrop != .identity
        default: return false
        }
    }
}

extension EnvironmentValues {
    @Entry var revealedControl: String? = nil
}

/// All panels take their units, range, step and reset baseline from the same Rust schema.
struct ManualSlider: View {
    @Bindable var vm: EditorViewModel
    let id: String
    var shortTitle: String? = nil
    @Environment(\.revealedControl) private var revealed

    var body: some View {
        if let spec = vm.controlSpec(for: id), let lo = spec.min, let hi = spec.max,
           let value = ManualAdjustment.binding(for: id, recipe: $vm.draftRecipe) {
            let baseline: Double = if case let .number(number) = spec.defaultValue { number } else { 0 }
            let format = switch id {
            case "light.exposure", "lens.vignette": "%+.2f"
            case _ where id.hasPrefix("local.") && hi <= 3: lo < 0 ? "%+.2f" : "%.2f"
            case _ where id.hasPrefix("repair."): "%.3f"
            case "geometry.straighten": "%+.1f"
            case _ where id.hasPrefix("point.") && hi <= 1: "%.2f"
            default: lo < 0 ? "%+.0f" : "%.0f"
            }
            PrecisionSliderRow(
                title: shortTitle ?? spec.label.text(for: vm.language),
                controlID: id,
                hint: spec.hint.text(for: vm.language) + " " + vm.strings.resetControlHint,
                step: spec.step, value: value, range: lo...hi, defaultValue: baseline,
                explicitValue: id.hasPrefix("wb.") && ManualAdjustment.isModified(id, in: vm.draftRecipe),
                format: format, unit: spec.unit, language: vm.language,
                trackStyle: lo == 0 ? .fillFromStart : .tonal,
                onLiveChange: { vm.requestInteractiveRender() },
                onCommit: { vm.commitScalarChange(id: id, value: $0) },
                onReset: { vm.resetControl(id: id) }
            )
            .background {
                if revealed == id {
                    RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)).padding(-3)
                }
            }
            .accessibilityIdentifier(id)
            .id(id)
        }
    }
}

struct LUTStrengthSlider: View {
    @Bindable var vm: EditorViewModel

    var body: some View {
        if let active = vm.draftRecipe.lookLut,
           let value = ManualAdjustment.binding(for: "look.lut", recipe: $vm.draftRecipe) {
            PrecisionSliderRow(
                title: vm.strings.lutStrength, controlID: "look.lut",
                step: vm.controlSpec(for: "look.lut")?.step, value: value,
                range: 0...1, format: "%.2f", language: vm.language, trackStyle: .fillFromStart,
                onLiveChange: { vm.requestInteractiveRender() },
                onCommit: { vm.selectLut(sha256: active.sha256, strength: $0) },
                onReset: { vm.selectLut(sha256: active.sha256, strength: 0) }
            )
            .id(active.sha256)
        }
    }
}
