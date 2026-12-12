import Foundation
import ImageIO
import Vision

enum LibraryScene: String, Codable, CaseIterable, Sendable {
    case landscape, street, architecture, people, animals, plants, food, stillLife
}

/// Called off the main thread. Only collection membership leaves this analysis,
/// never face rectangles, identities or a copy of the photo.
enum LibrarySceneAnalyzer {
    nonisolated static func analyze(primary: URL, companion: URL?) -> [LibraryScene]? {
        if let companion, let scenes = analyze(url: companion) { return scenes }
        return analyze(url: primary)
    }

    /// `nil` means unavailable. A readable photo without a reliable match returns [].
    nonisolated static func analyze(url: URL) -> [LibraryScene]? {
        guard url.isFileURL, !Task.isCancelled else { return nil }
        return autoreleasepool {
            guard let image = thumbnail(url), !Task.isCancelled else { return nil }
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            let classifier = VNClassifyImageRequest()
            let faces = VNDetectFaceRectanglesRequest()
            // Keep scene matches if the separate face detector is unavailable.
            try? handler.perform([classifier])
            guard !Task.isCancelled else { return nil }
            try? handler.perform([faces])
            let hasFace = faces.results?.contains { $0.confidence >= 0.7 } ?? false
            guard classifier.results != nil || hasFace else { return nil }
            let labels = (classifier.results ?? []).lazy.map { ($0.identifier, $0.confidence) }
            return scenes(labels, hasFace: hasFace)
        }
    }

    private static func thumbnail(_ url: URL) -> CGImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else { return nil }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let settings: [CFString: Any] = [
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 768,
            kCGImageSourceShouldCacheImmediately: true
        ]
        // Prefer an embedded preview for camera files, but avoid classifying a
        // tiny EXIF thumbnail when ImageIO can downsample the original.
        let preview = CGImageSourceCreateThumbnailAtIndex(source, index, settings as CFDictionary)
        if let preview, max(preview.width, preview.height) >= 384 { return preview }
        var downsample = settings
        downsample[kCGImageSourceCreateThumbnailFromImageAlways] = true
        return CGImageSourceCreateThumbnailAtIndex(source, index, downsample as CFDictionary) ?? preview
    }

    /// Match complete Vision identifiers. Broad labels such as `outdoor`,
    /// `structure` and `sky` also occur in street scenes and close-ups.
    static func scenes(_ labels: some Sequence<(String, Float)>, hasFace: Bool) -> [LibraryScene] {
        var matches: Set<LibraryScene> = hasFace ? [.people] : []
        var foodScore: Float = 0
        var herbScore: Float = 0
        for (id, confidence) in labels where confidence >= 0.4 {
            switch id {
            case "beach", "canyon", "cliff", "desert", "forest", "glacier", "island", "lake",
                 "mountain", "ocean", "river", "sand_dune", "shore", "sunset_sunrise", "volcano",
                 "waterfall", "water_body", "aurora", "lightning", "night_sky":
                matches.insert(.landscape)
            case "hill" where confidence >= 0.6:
                matches.insert(.landscape)
            case "alley", "cityscape", "crosswalk", "sidewalk", "storefront", "street",
                 "street_sign", "streetcar", "traffic_light":
                matches.insert(.street)
            case "apartment", "arch", "balcony", "belltower", "bridge", "building", "castle",
                 "clock_tower", "dome", "house_single", "lighthouse", "monument", "ruins",
                 "skyscraper", "tower":
                matches.insert(.architecture)
            case "people", "adult", "child", "baby", "crowd", "teen":
                matches.insert(.people)
            case "animal", "bird", "cat", "dog", "insect", "mammal", "reptile":
                matches.insert(.animals)
            case "plant", "flower", "flower_arrangement", "dandelion", "foliage", "tree", "bouquet":
                matches.insert(.plants)
            case "food": foodScore = confidence
            case "herb": herbScore = confidence
            case "drink", "dessert", "coffee", "tea_drink", "fruit", "baked_goods":
                matches.insert(.food)
            case "book", "bottle", "camera", "candle", "clock", "cup", "figurine", "jewelry",
                 "mug", "musical_instrument", "tableware", "teapot", "toy", "vase", "watch":
                matches.insert(.stillLife)
            default: break
            }
        }
        // Vision propagates an herb's score up to food, even for wildflowers
        // such as dandelions. Require additional evidence for that collection.
        if foodScore > herbScore { matches.insert(.food) }
        return LibraryScene.allCases.filter(matches.contains)
    }
}
