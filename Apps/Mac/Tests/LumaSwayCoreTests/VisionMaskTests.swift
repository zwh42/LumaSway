import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
@testable import LumaSwayCore
import Testing

private func testBuffer(format: OSType) throws -> CVPixelBuffer {
    var result: CVPixelBuffer?
    try #require(CVPixelBufferCreate(nil, 4, 5, format, nil, &result) == kCVReturnSuccess)
    let image = try #require(result)
    try #require(CVPixelBufferLockBaseAddress(image, []) == kCVReturnSuccess)
    defer { CVPixelBufferUnlockBaseAddress(image, []) }
    let bytes = try #require(CVPixelBufferGetBaseAddress(image))
    let row = CVPixelBufferGetBytesPerRow(image)
    for y in 0..<5 {
        for x in 0..<4 {
            let weight: Float = y < 2 ? (x < 2 ? 1 : 0.5) : 0
            if format == kCVPixelFormatType_OneComponent8 {
                bytes.storeBytes(of: UInt8((weight * 255).rounded()), toByteOffset: y * row + x, as: UInt8.self)
            } else {
                bytes.storeBytes(of: weight, toByteOffset: y * row + 4 * x, as: Float.self)
            }
        }
    }
    return image
}

@Test func visionMaskPreservesUncroppedOrientationWithPaddedRows() throws {
    for type in [kCVPixelFormatType_OneComponent8, kCVPixelFormatType_OneComponent32Float] {
        let buffer = try testBuffer(format: type)
        let mask = try VisionMask.coverage(buffer, width: 40, height: 50)
        let bytes = try #require(mask.dataProvider?.data as Data?)
        #expect(mask.bitsPerPixel == 8)
        #expect(bytes[0] == 255)
        #expect(abs(Int(bytes[39]) - 128) <= 1)
        #expect(bytes[49 * mask.bytesPerRow] == 0)
        let png = try VisionMask.png(mask)
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let loaded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(loaded.width == 40 && loaded.height == 50 && loaded.bitsPerPixel == 8)
    }
}

@Test func visionMaskImportKeepsExposureAndIsReversible() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    var repo = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { repo.deleteLastPathComponent() }
    let original = repo.appending(path: "docs/planning/ios-prototype/rainy-street.jpg")
    let project = root.appending(path: "test.photoproj")
    let session = try RustSession.create(inputURL: original, projectDir: project)
    let initial = try session.inspect(includeStats: false).project
    func apply(revision: UInt64, id: String, value: JSONValue) throws -> EditRecipe {
        let plan = EditPlanPayload(schemaVersion: 1, assetId: initial.assetId, baseRevision: revision,
            requestId: UUID().uuidString, summary: id, intentUnderstanding: nil,
            operations: [.init(op: "set", id: id, value: value)])
        return try session.applyPlan(plan).recipe
    }
    let before = try apply(revision: 0, id: "light.exposure", value: .number(0.5))
    let buffer = try testBuffer(format: kCVPixelFormatType_OneComponent8)
    let image = try VisionMask.coverage(buffer, width: 40, height: 50)
    let png = try VisionMask.png(image)
    #expect(try session.inspect(includeStats: false).project.masks.isEmpty)
    let file = root.appending(path: "Subject mask.png")
    try png.write(to: file)
    let imported = try session.importMask(at: file)
    let after = try apply(revision: 1, id: "look.mask", value: .object([
        "sha256": .string(imported.sha256), "inverted": .bool(false)
    ]))
    #expect(after.lightExposure == before.lightExposure)
    #expect(after.lookMask?.sha256 == imported.sha256)
    #expect(try session.undo().recipe == before)
    #expect(try session.redo().recipe == after)
    try FileManager.default.removeItem(at: file)
    let reopened = try RustSession.open(projectDir: project)
    #expect(try reopened.inspect(includeStats: false).project.recipe == after)
    _ = try reopened.renderPreview(recipe: after)
}

@Test func visionMaskBrushFitsPortraitAndLandscapeAndRejectsMargins() throws {
    let size = CGSize(width: 300, height: 300)
    var portrait = MaskBrush(try MaskBrush.blank(width: 100, height: 200))
    #expect(portrait.fitted(in: size) == CGRect(x: 75, y: 0, width: 150, height: 300))
    try portrait.draw([CGPoint(x: 10, y: 15), CGPoint(x: 90, y: 15)], diameter: 18, erase: false, in: size)
    #expect(!portrait.canUndo)
    let dot = CGPoint(x: 90, y: 15)
    try portrait.draw([dot, dot], diameter: 18, erase: false, in: size)
    let bytes = try #require(portrait.image.dataProvider?.data as Data?)
    #expect(bytes[10 * portrait.image.bytesPerRow + 10] == 255)
    #expect(bytes[190 * portrait.image.bytesPerRow + 10] == 0)
    #expect(bytes[10 * portrait.image.bytesPerRow + 18] == 0)
    var landscape = MaskBrush(try MaskBrush.blank(width: 200, height: 100))
    #expect(landscape.fitted(in: size) == CGRect(x: 0, y: 75, width: 300, height: 150))
    try landscape.draw([CGPoint(x: 30, y: 90), CGPoint(x: 330, y: 90)], diameter: 15, erase: false, in: size)
    let line = try #require(landscape.image.dataProvider?.data as Data?)
    #expect(line[10 * landscape.image.bytesPerRow + 199] == 255)
    #expect(line[90 * landscape.image.bytesPerRow + 199] == 0)
}

@Test func visionMaskBrushRefinesGrayCoverageAndRestoresHistory() throws {
    let buffer = try testBuffer(format: kCVPixelFormatType_OneComponent32Float)
    let initial = try VisionMask.coverage(buffer, width: 40, height: 50)
    let size = CGSize(width: 200, height: 250)
    var brush = MaskBrush(initial)
    let from = CGPoint(x: 30, y: 30), to = CGPoint(x: 30, y: 220)
    try brush.draw([from, to], diameter: 15, erase: false, in: size)
    let painted = try #require(brush.image.dataProvider?.data as Data?)
    #expect(painted[43 * brush.image.bytesPerRow + 6] == 255)
    #expect(painted[39] == 128)
    try brush.draw([from], diameter: 15, erase: true, in: size)
    let erased = try #require(brush.image.dataProvider?.data as Data?)
    #expect(erased[6 * brush.image.bytesPerRow + 6] == 0)
    brush.undo()
    #expect(brush.image.dataProvider?.data as Data? == painted)
    let png = try VisionMask.png(brush.image)
    #expect(!png.isEmpty)
    brush.reset()
    #expect(brush.image === initial)
    #expect(!brush.canUndo)
    #expect(brush.strokeCount == 0)
    let blank = try VisionMask.manual.generate(from: initial)
    let pixels = try #require(blank.dataProvider?.data as Data?)
    #expect(pixels.allSatisfy { $0 == 0 })
}

@Test func savedLookAndMaskRoundTripThroughNativeSession() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/planning/ios-prototype/rainy-street.jpg")
    let original = try Data(contentsOf: source)
    let project = root.appendingPathComponent("edit.photoproj")
    let session = try RustSession.create(inputURL: source, projectDir: project)
    let frame = try session.renderOriginal()
    var brush = MaskBrush(try VisionMask.manual.generate(from: frame))
    let size = CGSize(width: frame.width, height: frame.height)
    try brush.apply([CGPoint(x: 560, y: 700)], in: size, tool: .protect,
                    diameter: 10, feather: 0, tolerance: 0.25, source: frame)
    try brush.apply([CGPoint(x: 112, y: 140), CGPoint(x: 336, y: 280)], in: size, tool: .brush,
                    diameter: 112, feather: 0.8, tolerance: 0, source: frame)
    let mask = root.appendingPathComponent("native.png")
    try VisionMask.png(brush.image).write(to: mask)
    let record = try session.importMask(at: mask)
    let initial = try session.inspect(includeStats: false).project
    let plan = EditPlanPayload(schemaVersion: 1, assetId: initial.assetId, baseRevision: 0,
        requestId: UUID().uuidString, summary: "Look", intentUnderstanding: nil, operations: [
            .init(op: "set", id: "detail.waveletDenoise", value: .number(42)),
            .init(op: "set", id: "detail.bandTexture", value: .number(-20)),
            .init(op: "set", id: "effects.fade", value: .number(14)),
            .init(op: "set", id: "look.mask", value: .object(["sha256": .string(record.sha256), "inverted": .bool(false)]))
        ])
    let recipe = try session.applyPlan(plan).recipe
    #expect(recipe.detailBandTexture == -20)
    let current = try session.currentMask(width: frame.width, height: frame.height)
    #expect(current.dataProvider?.data as Data? == brush.image.dataProvider?.data as Data?)
    let cube = root.appendingPathComponent("native.cube")
    let baked = try session.exportCube(to: cube, size: 33, strength: 0.5)
    #expect(baked.included == ["effects.fade"])
    #expect(baked.skipped.count == 3)
    #expect(baked.roundTrip.maxDeltaE2000 < 0.001)
    let out = root.appendingPathComponent("native16.png")
    _ = try session.export(to: out, format: "png16", colorSpace: "display-p3", quality: 92, maxEdge: 0, verification: .strict)
    if let cli = ProcessInfo.processInfo.environment["LUMASWAY_TEST_CLI"] {
        func run(_ arguments: [String]) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: cli)
            process.arguments = arguments + ["--json"]
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
        }
        let painted = root.appendingPathComponent("paint.png")
        let request = root.appendingPathComponent("request.json")
        let job = """
        {"project":"\(project.path)","out":"\(painted.path)","marks":[
        {"tool":"sample","point":[0.5,0.5],"tolerance":0.25,"blend":"protect"},
        {"tool":"brush","points":[[0.1,0.1],[0.3,0.2]],"radius":0.05,"feather":0.8,"blend":"add"}]}
        """
        try Data(job.utf8).write(to: request)
        try run(["mask", "create", "--request", request.path])
        let cliMask = try session.importMask(at: painted)
        #expect(cliMask.sha256 == record.sha256)
        let cliCube = root.appendingPathComponent("cli.cube")
        try run(["lut", "export", "--project", project.path, "--out", cliCube.path, "--strength", "0.5"])
        #expect(try Data(contentsOf: cube) == Data(contentsOf: cliCube))
        let cliOutput = root.appendingPathComponent("cli.png")
        try run(["export", "--project", project.path, "--format", "png16", "--color-space", "display-p3",
                 "--out", cliOutput.path, "--verification", "strict"])
        #expect(try Data(contentsOf: out) == Data(contentsOf: cliOutput))
    }
    #expect(try session.undo().recipe == initial.recipe)
    #expect(try session.redo().recipe == recipe)
    #expect(try Data(contentsOf: source) == original)
}
