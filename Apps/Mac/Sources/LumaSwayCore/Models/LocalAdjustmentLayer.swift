import Foundation

/// The scalar representation matches the Rust catalog, including discrete 0/1 controls.
public struct LocalAdjustmentLayer: Codable, Equatable, Sendable {
    public struct Mask: Codable, Equatable, Sendable {
        public var kind = 1.0
        public var x = 0.5
        public var y = 0.5
        public var radius = 0.3
        var stretch: Double?
        var scaleY: Double {
            get { stretch ?? 1 }
            set { stretch = newValue == 1 ? nil : newValue }
        }
        public var angle = 0.0
        public var center = 0.5
        public var feather = 0.5
        public var invert = 0.0
    }

    public var enabled = 0.0
    public var exposure = 0.0
    public var saturation = 0.0
    public var warmth = 0.0
    public var opacity = 1.0
    public var combine = 0.0
    public var a = Mask()
    public var b = Mask()

    static let slots = 1...3

    @MainActor static let paths: [String: WritableKeyPath<EditRecipe, Double>] = {
        var result: [String: WritableKeyPath<EditRecipe, Double>] = [:]
        for slot in slots {
            let prefix = "local.\(slot)."
            let layer: WritableKeyPath<EditRecipe, LocalAdjustmentLayer> = \EditRecipe[local: slot]
            result[prefix + "enabled"] = layer.appending(path: \.enabled)
            result[prefix + "exposure"] = layer.appending(path: \.exposure)
            result[prefix + "saturation"] = layer.appending(path: \.saturation)
            result[prefix + "warmth"] = layer.appending(path: \.warmth)
            result[prefix + "opacity"] = layer.appending(path: \.opacity)
            result[prefix + "combine"] = layer.appending(path: \.combine)
            let masks: [(String, WritableKeyPath<LocalAdjustmentLayer, Mask>)] = [("a.", \.a), ("b.", \.b)]
            for (name, key) in masks {
                let mask: WritableKeyPath<EditRecipe, Mask> = layer.appending(path: key)
                result[prefix + name + "kind"] = mask.appending(path: \.kind)
                result[prefix + name + "x"] = mask.appending(path: \.x)
                result[prefix + name + "y"] = mask.appending(path: \.y)
                result[prefix + name + "stretch"] = mask.appending(path: \.scaleY)
                result[prefix + name + "radius"] = mask.appending(path: \.radius)
                result[prefix + name + "angle"] = mask.appending(path: \.angle)
                result[prefix + name + "center"] = mask.appending(path: \.center)
                result[prefix + name + "feather"] = mask.appending(path: \.feather)
                result[prefix + name + "invert"] = mask.appending(path: \.invert)
            }
        }
        return result
    }()
}

extension EditRecipe {
    /// Rust computes coverage before local corrections and opacity. Keep the
    /// upstream image adjustments because hue and luminance masks sample them.
    func maskPreviewRecipe(slot: Int) -> EditRecipe {
        let layer = self[local: slot]
        var input = self
        input.localLayers = nil
        input[local: slot] = LocalAdjustmentLayer(combine: layer.combine, a: layer.a,
                                                 b: layer.combine == 0 ? .init() : layer.b)
        return input
    }

    /// The default array is omitted in legacy and neutral recipes. Use one-based contract slots.
    subscript(local slot: Int) -> LocalAdjustmentLayer {
        get {
            guard let localLayers, localLayers.indices.contains(slot - 1) else { return .init() }
            return localLayers[slot - 1]
        }
        set {
            guard LocalAdjustmentLayer.slots.contains(slot) else { return }
            var layers = LocalAdjustmentLayer.slots.map { self[local: $0] }
            layers[slot - 1] = newValue
            localLayers = layers.allSatisfy { $0 == .init() } ? nil : layers
        }
    }
}

enum MaskStart: CaseIterable {
    case linear, radial, rectangle, luminance, hue, brightSky, facade, airshow, sports

    func label(_ zh: Bool) -> String {
        switch self {
        case .linear: zh ? "线性" : "Linear"
        case .radial: zh ? "径向" : "Radial"
        case .rectangle: zh ? "矩形" : "Rectangle"
        case .luminance: zh ? "亮度范围" : "Luminance"
        case .hue: zh ? "色相范围" : "Hue"
        case .brightSky: zh ? "风光 · 上方亮部" : "Landscape · bright sky"
        case .facade: zh ? "建筑 · 竖向立面" : "Architecture · facade"
        case .airshow: zh ? "航展 · 横向椭圆" : "Airshow · wide ellipse"
        case .sports: zh ? "体育 · 竖向椭圆" : "Sports · tall ellipse"
        }
    }

    var layer: LocalAdjustmentLayer {
        var result = LocalAdjustmentLayer()
        result.enabled = 1
        switch self {
        case .linear: result.a.kind = 0; result.a.angle = -90
        case .radial: break
        case .rectangle: result.a.kind = 4; result.a.feather = 0.1
        case .luminance: result.a.kind = 2
        case .hue: result.a.kind = 3; result.a.radius = 0.08
        case .brightSky:
            result.a.kind = 0
            result.a.angle = -90
            result.a.y = 0.45
            result.combine = 3
            result.b.kind = 2
            result.b.center = 0.8
            result.b.radius = 0.5
        case .facade:
            result.a.kind = 4
            result.a.radius = 0.21
            result.a.scaleY = 1.9
            result.a.feather = 0.1
        case .airshow:
            result.a.radius = 0.27
            result.a.scaleY = 0.38
        case .sports:
            result.a.radius = 0.16
            result.a.scaleY = 1.8
        }
        return result
    }
}

extension LocalAdjustmentLayer {
    /// Complement of the combined coverage, before layer opacity.
    var invertedSelection: Self {
        var result = self
        result.a.invert = 1 - a.invert
        switch combine {
        case 1, 3:
            result.combine = combine == 1 ? 3 : 1
            result.b.invert = 1 - b.invert
        case 2: result.combine = 1
        default: break
        }
        return result
    }
}
