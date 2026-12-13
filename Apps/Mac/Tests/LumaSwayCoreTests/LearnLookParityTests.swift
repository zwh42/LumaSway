import Foundation
@testable import LumaSwayCore
import Testing

private let learningRoot: URL = {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { root.deleteLastPathComponent() }
    return root
}()

private struct LearningEnvelope<T: Decodable>: Decodable {
    let result: T
}

private struct LearningPlan: Decodable {
    let plan: EditPlanPayload
}

private func compareLearningCLI(_ look: LearnedLook, project: URL, initial: ProjectInspect,
                                command: [String] = ["preset", "learn"],
                                arguments: [String]) throws {
    let cli = learningRoot.appending(path: "target/release/lumasway")
    guard FileManager.default.isExecutableFile(atPath: cli.path) else {
        print("Skipping CLI comparison. Build target/release/lumasway to enable it.")
        return
    }
    let output = project.deletingLastPathComponent().appending(path: "learned.json")
    let process = Process()
    let pipe = Pipe()
    process.executableURL = cli
    process.arguments = ["--json"] + command + ["--project", project.path, "--out", output.path] + arguments
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    try #require(process.terminationStatus == 0, "\(String(decoding: data, as: UTF8.self))")
    let decoder = JSONDecoder()
    let result = try decoder.decode(LearningEnvelope<LearnedLook>.self, from: data).result
    #expect(result.operations == look.operations)
    #expect(result.summary == look.summary)
    #expect(result.warnings == look.warnings)
    // MAE is f32 in Rust. The JSON envelope can promote it to f64.
    #expect(result.errorBefore.map(Float.init) == look.errorBefore.map(Float.init))
    #expect(result.errorAfter.map(Float.init) == look.errorAfter.map(Float.init))
    let plan = try decoder.decode(LearningEnvelope<LearningPlan>.self, from: data).result.plan
    #expect(plan.assetId == initial.assetId)
    #expect(plan.baseRevision == initial.currentRevision)
    #expect(plan.operations == look.operations)
    #expect(plan.summary == look.summary)
    #expect(try decoder.decode(EditPlanPayload.self, from: Data(contentsOf: output)) == plan)
}

@Test func matchReferenceParity() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appending(path: "LumaSway-match-\(UUID())")
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    let before = root.appending(path: "source.png")
    let reference = learningRoot.appending(path: "docs/planning/ios-prototype/rainy-street.jpg")
    let project = root.appending(path: "editor.photoproj")
    try RustSession.createDemoPhoto(at: before)
    let session = try RustSession.create(inputURL: before, projectDir: project)
    let initial = try session.inspect(includeStats: false).project
    let identity = try session.matchLook(reference: before, mode: .full, protectSkin: false, language: .en)
    #expect(identity.operations.isEmpty)
    let look = try session.matchLook(reference: reference, mode: .full, protectSkin: true, language: .zhCN)
    #expect(!look.operations.isEmpty)
    let baseline = try #require(look.errorBefore)
    let fitted = try #require(look.errorAfter)
    #expect(fitted < baseline)
    try compareLearningCLI(look, project: project, initial: initial, command: ["match"],
                           arguments: ["--lang", "zh", "--reference", reference.path, "--mode", "full", "--protect-skin"])
    #expect(throws: BridgeError.self) {
        try session.matchLook(reference: reference, mode: .tone, strength: 2, protectSkin: false, language: .en)
    }
    #expect(try session.inspect(includeStats: false).project == initial)
}

private func checkPreset(_ look: LearnedLook, format: String, session: RustSession,
                         initial: ProjectInspect, directory: URL) throws {
    let plan = EditPlanPayload(
        schemaVersion: 1, assetId: initial.assetId, baseRevision: initial.currentRevision,
        requestId: "preview", summary: look.summary, intentUnderstanding: nil, operations: look.operations
    )
    var recipe = try session.previewPlan(plan, strength: 0.5).recipe
    let exposure = try #require(look.operations.first { $0.controlId == "light.exposure" })
    #expect(recipe.lightExposure != 0)
    #expect(exposure.value != .number(recipe.lightExposure))
    // Save a subset at preview strength. Other controls, per-photo values and text must stay out.
    recipe.metadataExif = ["artist": "private-author"]
    recipe.geometryRotate90 = 90
    recipe.lookMask = MaskRef(sha256: String(repeating: "a", count: 64), inverted: true)
    recipe.lookLut = LutRef(sha256: String(repeating: "b", count: 64), strength: 0.8)
    let excluded = ["metadata.exif", "geometry.rotate90", "look.lut", "look.mask"].map {
        EditOperationPayload(op: "reset", id: $0)
    }
    var selected = [EditOperationPayload(op: "set", id: exposure.controlId, value: exposure.value,
                                         reason: "private-prompt /private/before.jpg"), exposure]
    var expected = [EditOperationPayload(op: "set", id: "light.exposure", value: .number(recipe.lightExposure))]
    if format == "tutorial" {
        selected.append(try #require(look.operations.first { $0.controlId == "hsl.orange.sat" }))
        #expect(recipe.lightExposure == 0.15)
        expected.append(.init(op: "set", id: "hsl.orange.sat", value: .number(-6)))
    }
    let item = try LocalPreset(name: " Test look ", format: format, recipe: recipe,
                               operations: selected + excluded)
    #expect(throws: BridgeError.self) {
        try LocalPreset(name: "Empty", format: format, recipe: recipe, operations: excluded)
    }
    var library = LocalPresetLibrary(directory: directory)
    try library.save(item)
    try library.save(item)
    #expect(library.items.count == 1)
    let json = try String(contentsOf: directory.appending(path: item.id + ".json"), encoding: .utf8)
    for marker in ["private-", "before.jpg", String(repeating: "a", count: 64), String(repeating: "b", count: 64)] {
        #expect(!json.contains(marker))
    }
    let saved = try #require(LocalPresetLibrary(directory: directory).items.first)
    #expect(saved.name == "Test look")
    #expect(saved.adjustments.format == format)
    #expect(saved.adjustments.operations == expected)
    let controls = try RustSession.loadSchema().controls
    let preset = try #require(saved.preset(for: initial, controls: controls))
    #expect(preset.operations == saved.adjustments.operations)
    #expect(preset.description.zhCn.contains(format == "pair" ? "修前修后" : "文字教程"))
    #expect(preset.description.en.contains(format == "pair" ? "Before & After" : "Tutorial"))
}

@Test(arguments: ["pair", "tutorial"])
func learnLookParity(format: String) throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appending(path: "LumaSway-learning-\(UUID())")
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    let before = root.appending(path: "before.jpg")
    let project = root.appending(path: "editor.photoproj")
    try files.copyItem(at: learningRoot.appending(path: "docs/planning/ios-prototype/rainy-street.jpg"), to: before)
    let original = try Data(contentsOf: before)
    let session = try RustSession.create(inputURL: before, projectDir: project)
    let initial = try session.inspect(includeStats: false).project
    let look: LearnedLook
    if format == "pair" {
        let after = root.appending(path: "after.png")
        let reference = try RustSession.create(inputURL: before, projectDir: root.appending(path: "reference.photoproj"))
        let info = try reference.inspect(includeStats: false).project
        _ = try reference.applyPlan(EditPlanPayload(
            schemaVersion: 1, assetId: info.assetId, baseRevision: info.currentRevision,
            requestId: "reference", summary: "Reference", intentUnderstanding: nil, operations: [
                .init(op: "set", id: "light.exposure", value: .number(0.55)),
                .init(op: "set", id: "light.contrast", value: .number(14)),
                .init(op: "set", id: "hsl.orange.lum", value: .number(28))
            ]
        ))
        _ = try reference.export(to: after, format: "png", colorSpace: "srgb", quality: 92, maxEdge: 0)
        let edited = try Data(contentsOf: after)
        #expect(throws: BridgeError.self) { try session.learnLook(before: before, after: before, language: .zhCN) }
        look = try session.learnLook(before: before, after: after, language: .zhCN)
        let baseline = try #require(look.errorBefore)
        let fitted = try #require(look.errorAfter)
        #expect(fitted < baseline * 0.5)
        #expect(!look.warnings.isEmpty)
        try compareLearningCLI(look, project: project, initial: initial,
                               arguments: ["--lang", "zh", "--before", before.path, "--after", after.path])
        #expect(try Data(contentsOf: after) == edited)
    } else {
        let text = "曝光 +0.3 EV，高光 -25，HSL 橙色 饱和度-12, 蓝色明度 +16"
        #expect(throws: BridgeError.self) { try session.parseTutorial("Exposure +6", language: .en) }
        #expect(throws: BridgeError.self) { try session.parseTutorial("Exposure +1\0", language: .en) }
        look = try session.parseTutorial(text, language: .en)
        #expect(look.errorBefore == nil && look.errorAfter == nil)
        #expect(look.operations.map(\.controlId) == ["light.exposure", "light.highlights", "hsl.orange.sat", "hsl.blue.lum"])
        #expect(look.operations.map(\.value) == [.number(0.3), .number(-25), .number(-12), .number(16)])
        try compareLearningCLI(look, project: project, initial: initial, arguments: ["--lang", "en", "--text", text])
    }
    print("Learning \(format): \(look.summary) \(look.operations.map(\.controlId))")
    #expect(!look.summary.isEmpty)
    try checkPreset(look, format: format, session: session, initial: initial, directory: root.appending(path: "presets"))
    #expect(try session.inspect(includeStats: false).project == initial)
    #expect(try Data(contentsOf: before) == original)
}
