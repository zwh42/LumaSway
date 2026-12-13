import Foundation

/// The scalar representation matches the Rust catalog, including discrete 0/1 controls.
public struct LocalAdjustmentLayer: Codable, Equatable, Sendable {
    public struct Mask: Codable, Equatable, Sendable {
        public var kind = 1.0
        public var x = 0.5
        public var y = 0.5
        public var radius = 0.3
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
