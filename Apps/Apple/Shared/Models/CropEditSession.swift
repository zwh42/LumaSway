import CoreGraphics
import Foundation

struct CropEditSession: Identifiable {
    let id = UUID()
    let project: ProjectInspect
    let session: RustSession

    func sourceSize(for rotation: UInt16) -> CGSize {
        project.pixelSize(after: rotation)
    }

    func preview(recipe: EditRecipe) async throws -> CGImage {
        var fullFrame = recipe
        fullFrame.frame = nil
        fullFrame.geometryCrop = .identity
        return try await Task.detached(priority: .userInitiated) { [session, fullFrame] in
            try session.renderPreview(recipe: fullFrame)
        }.value
    }
}

extension ProjectInspect {
    func pixelSize(after rotation: UInt16) -> CGSize {
        let swap = rotation % 180 != 0
        return CGSize(width: Int(swap ? self.height : self.width), height: Int(swap ? self.width : self.height))
    }
}

extension EditRecipe {
    mutating func rotateCrop(clockwise: Bool) {
        geometryRotate90 = (geometryRotate90 + (clockwise ? 90 : 270)) % 360
        (geometryFlipH, geometryFlipV) = (geometryFlipV, geometryFlipH)
        let r = geometryCrop
        geometryCrop = CropRect(x: clockwise ? max(0, 1 - r.y - r.height) : r.y,
                                y: clockwise ? r.x : max(0, 1 - r.x - r.width),
                                width: r.height, height: r.width)
    }

    func cropOperations(from base: EditRecipe) -> [EditOperationPayload] {
        var ops: [EditOperationPayload] = []
        if geometryRotate90 != base.geometryRotate90 {
            ops.append(.init(op: "set", id: "geometry.rotate90", value: .number(Double(geometryRotate90))))
        }
        if geometryFlipH != base.geometryFlipH {
            ops.append(.init(op: "set", id: "geometry.flipH", value: .number(geometryFlipH ? 1 : 0)))
        }
        if geometryFlipV != base.geometryFlipV {
            ops.append(.init(op: "set", id: "geometry.flipV", value: .number(geometryFlipV ? 1 : 0)))
        }
        let r = geometryCrop, b = base.geometryCrop
        if max(abs(r.x - b.x), abs(r.y - b.y), abs(r.width - b.width), abs(r.height - b.height)) > 1e-10 {
            ops.append(.init(op: "set", id: "geometry.crop", value: .object([
                "x": .number(r.x), "y": .number(r.y), "width": .number(r.width), "height": .number(r.height)
            ])))
        }
        return ops
    }
}
