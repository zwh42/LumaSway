import CoreGraphics
import Foundation

/// Labels are valid only for the project and recipe that produced these pixels.
struct ExportProof {
    let project: ProjectInspect
    let recipe: EditRecipe
    let image: CGImage?
}

/// Magnification is relative to a fitted sRGB preview. It never requests full-resolution output.
struct ExportLoupe {
    static let scale: CGFloat = 3
    private(set) var magnified = false
    private var left = CGSize.zero
    private var right = CGSize.zero

    struct Fit {
        let bounds: CGSize
        let limit: CGSize

        init(image: CGSize, bounds: CGSize) {
            self.bounds = bounds
            let scale = min(bounds.width / max(1, image.width), bounds.height / max(1, image.height)) * ExportLoupe.scale
            limit = CGSize(width: max(0, (image.width * scale - bounds.width) / 2),
                           height: max(0, (image.height * scale - bounds.height) / 2))
        }

        func center(on point: CGPoint, proposed: Bool) -> Pan {
            Pan(proposed: proposed, fit: self,
                by: CGSize(width: (bounds.width / 2 - point.x) * ExportLoupe.scale,
                           height: (bounds.height / 2 - point.y) * ExportLoupe.scale))
        }
    }

    struct Pan {
        let proposed: Bool
        let fit: Fit
        let by: CGSize
    }

    static func hint(zh: Bool, linked: Bool) -> String {
        if linked {
            return zh ? "点按照片或按 Z 放大，拖动同步查看两张预览。"
                : "Click a detail or press Z to zoom. Drag either preview to pan both."
        }
        return zh ? "点按照片或按 Z 放大。构图不同，可分别拖动两张预览。"
            : "Click a detail or press Z to zoom. Framing differs, so drag each preview separately."
    }

    mutating func toggle() {
        magnified.toggle()
        left = .zero
        right = .zero
    }

    func offset(proposed: Bool) -> CGSize { proposed ? right : left }

    func panned(_ pan: Pan, linked: Bool) -> ExportLoupe {
        guard magnified else { return self }
        var next = self
        let current = offset(proposed: pan.proposed)
        let limit = pan.fit.limit
        let clamped = CGSize(width: min(limit.width, max(-limit.width, current.width + pan.by.width)),
                             height: min(limit.height, max(-limit.height, current.height + pan.by.height)))
        if linked || !pan.proposed { next.left = clamped }
        if linked || pan.proposed { next.right = clamped }
        return next
    }
}
