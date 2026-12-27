import CoreGraphics

/// One full preview retained only for the current editing session. Never persist it or use it for export.
struct ComparisonPin {
    struct Look {
        let id: String
        let name: String
        let code: String?
        let plan: EditPlanPayload
        let strength: Double
        let enabled: Set<String>

        var amount: String { "\(Int((strength * 100).rounded()))%" }
        var badge: String { code.map { "\($0)  \(amount)" } ?? amount }
        var description: String { "\(name), \(amount)" }
    }

    let image: CGImage
    let projectPath: String
    let geometry: EditRecipe
    let look: Look?
    var code: String? { look?.code }

    init(image: CGImage, projectPath: String, recipe: EditRecipe, look: Look? = nil) {
        self.image = image
        self.projectPath = projectPath
        self.look = look
        self.geometry = recipe.comparisonGeometry
    }

    /// A frozen preview stays comparable across color edits. Re-previewing its plan requires the same baseline.
    func restorableLook(in project: ProjectInspect, recipe: EditRecipe) -> Look? {
        guard let look, !project.readOnly, matches(path: project.projectPath, recipe: recipe),
              look.plan.assetId == project.assetId, look.plan.baseRevision == project.currentRevision else { return nil }
        return look
    }

    func matches(path: String, recipe: EditRecipe) -> Bool {
        path == projectPath && geometry == recipe.comparisonGeometry
    }
}
