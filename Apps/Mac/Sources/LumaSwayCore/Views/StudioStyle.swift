import SwiftUI

enum StudioStyle {
    // Pair the two inks so selected controls always reverse in the active appearance.
    static let tint = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : .black
    })
    static let onTint = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .black : .white
    })
    /// Opaque achromatic surfaces keep desktop colors out of the photo workspace.
    static let panel = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let level: CGFloat = dark ? 0.155 : 0.955
        return NSColor(srgbRed: level, green: level, blue: level, alpha: 1)
    })
    static let modelSymbol = "cpu"
    static let importedPhotosSymbol = "photo.on.rectangle.angled"
    static let pickedPhotosSymbol = "heart.fill"
    static let darkroomSymbol = "slider.horizontal.3"
    static let heading = Font.system(.title2, design: .serif).weight(.medium)
}

/// Keep primary actions readable in inactive windows and disabled states.
struct StudioActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 12).frame(minHeight: 26)
            .foregroundStyle(enabled ? StudioStyle.onTint : Color.secondary)
            .background(enabled ? StudioStyle.tint : Color.primary.opacity(0.06), in: .rect(cornerRadius: 7))
            .opacity(configuration.isPressed ? 0.72 : 1)
            .contentShape(.rect(cornerRadius: 7))
    }
}

/// Review and the library both lead to the same single-photo editor.
struct DarkroomButton: View {
    let language: AppLanguage
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                StudioGlyph(name: StudioStyle.darkroomSymbol, size: 15)
                Text(AppStrings(language).enterDarkroom).font(.system(size: 13, weight: .semibold))
            }
            .padding(.horizontal, 14)
            .frame(minWidth: 98, minHeight: 34)
            .fixedSize()
            .foregroundStyle(StudioStyle.onTint)
            .background(StudioStyle.tint, in: .rect(cornerRadius: 8))
            .contentShape(.rect(cornerRadius: 8))
        }
        .controlSize(.large)
        .buttonStyle(.plain)
        .help(language == .zhCN ? "在暗房中编辑这张照片" : "Edit this photo in the darkroom")
    }
}

/// The same parameter gets the same symbol across modes, languages and color bands.
enum AdjustmentIcon {
    static func symbol(for id: String) -> String {
        switch id {
        case "light.exposure": "plusminus.circle"
        case "light.contrast": "circle.lefthalf.filled"
        case "light.highlights": "sun.max"
        case "light.shadows": "moon"
        case "light.whites": "circle"
        case "light.blacks": "circle.fill"
        case "light.dehaze": "sun.haze"
        case "light.rolloff": "sun.min"
        case "wb.kelvin", "color.warmth": "thermometer.medium"
        case "wb.tint", "color.tint": "eyedropper"
        case "color.vibrance": "sparkles"
        case "color.saturation": "drop.halffull"
        case "detail.clarity": "viewfinder"
        case "detail.texture", "detail.bandTexture": "square.3.layers.3d"
        case "detail.sharpness": "triangle.lefthalf.filled"
        case "detail.denoise", "detail.waveletDenoise": "waveform"
        case "effects.vignette": "circle.dotted.and.circle"
        case _ where id.hasPrefix("repair."): "bandage"
        case "film.bloom": "sun.haze"
        case "film.halation": "sun.max"
        case _ where id.hasPrefix("film."): "circle.lefthalf.filled"
        case "effects.grain": "circle.grid.3x3"
        case "effects.fade": "square.on.square.dashed"
        case "grading.balance": "scale.3d"
        case "look.lut": "cube"
        case "look.mask": "square.on.circle"
        case _ where id.hasPrefix("point."):
            switch id.split(separator: ".").last {
            case "hue": "circle.hexagongrid"
            case "chroma": "drop.halffull"
            case "lightness": "sun.min"
            case "hueRange", "chromaRange", "lightnessRange": "scope"
            default: "eyedropper"
            }
        case _ where id.hasPrefix("local."):
            switch id.split(separator: ".").last {
            case "exposure": "plusminus.circle"
            case "warmth": "thermometer.medium"
            case "saturation": "drop.halffull"
            case "x": "arrow.left.and.right"
            case "y": "arrow.up.and.down"
            case "angle": "angle"
            case "radius": "circle.dotted"
            case "center": "scope"
            case "opacity": "circle.lefthalf.filled"
            case "feather": "circle.dotted.and.circle"
            default: "square.on.circle"
            }
        case "frame.style": "rectangle.inset.filled"
        case "frame.inset": "arrow.down.right.and.arrow.up.left"
        case "frame.tone": "circle.lefthalf.filled"
        case "lens.distortion": "camera.aperture"
        case "lens.vignette": "sun.max.circle"
        case "lens.horizontal": "arrow.left.and.right"
        case "lens.vertical": "arrow.up.and.down"
        case "geometry.straighten": "angle"
        case _ where id.hasSuffix(".hue"): "circle.hexagongrid"
        case _ where id.hasSuffix(".sat"): "drop.halffull"
        case _ where id.hasSuffix(".lum"): "sun.min"
        default: "slider.horizontal.3"
        }
    }
}

/// A fixed icon column keeps the text aligned even for narrow symbols.
struct StudioGlyph: View {
    let name: String
    var size: CGFloat = 13

    var body: some View {
        Image(systemName: name)
            .symbolRenderingMode(.monochrome)
            .font(.system(size: size, weight: .regular))
            .frame(width: 17, height: 17)
            .accessibilityHidden(true)
    }
}

extension View {
    func studioSheet() -> some View {
        background(StudioStyle.panel.ignoresSafeArea())
            .symbolRenderingMode(.monochrome)
            .tint(StudioStyle.tint)
    }
}
