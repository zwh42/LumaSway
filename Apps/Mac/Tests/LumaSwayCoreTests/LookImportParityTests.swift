import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
@testable import LumaSwayCore
import Testing
import UniformTypeIdentifiers

private let repoRoot: URL = {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { root.deleteLastPathComponent() }
    return root
}()
private let cli = repoRoot.appending(path: "target/release/lumasway")

private struct CommandResponse<Result: Decodable>: Decodable {
    let result: Result
}

private func runCLI<T: Decodable>(_ result: T.Type, _ args: String...) throws -> T {
    let process = Process()
    let output = Pipe()
    process.executableURL = cli
    process.arguments = ["--json"] + args
    process.standardOutput = output
    try process.run()
    let bytes = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    try #require(process.terminationStatus == 0, "\(String(decoding: bytes, as: UTF8.self))")
    return try JSONDecoder().decode(CommandResponse<T>.self, from: bytes).result
}

private func writeCoverageMap(at file: URL) throws {
    // 4:5 like rainy-street.jpg. The outer columns are completely black and white.
    let pixels = Data(Array(repeating: [UInt8(0), 0, 255, 255], count: 5).flatMap { $0 })
    let provider = try #require(CGDataProvider(data: pixels as CFData))
    let image = try #require(CGImage(
        width: 4, height: 5, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: provider,
        decode: nil, shouldInterpolate: false, intent: .defaultIntent
    ))
    let writer = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(writer, image, nil)
    try #require(CGImageDestinationFinalize(writer))
}

private func digest(_ file: URL) throws -> String {
    SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
}

private func exerciseLookImport(compareCLI: Bool) throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appending(path: "LumaSway-looks-\(UUID())")
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    let original = root.appending(path: "街角.jpg")
    let preset = root.appending(path: "window.xmp")
    let cube = root.appending(path: "invert-red.cube")
    let mask = root.appending(path: "selection.png")
    let project = root.appending(path: "editor.photoproj")
    try files.copyItem(at: repoRoot.appending(path: "docs/planning/ios-prototype/rainy-street.jpg"), to: original)
    let before = try digest(original)
    let metadata = try RustSession.photoMetadata(at: original)
    #expect(metadata.focusPointNorm == nil && metadata.meteringMode == nil)
    #expect(metadata.width == 1120 && metadata.height == 1400)
    let session = try RustSession.create(inputURL: original, projectDir: project)
    let initial = try session.inspect(includeStats: false).project
    #expect(initial.originalSha256 == before)

    try Data("<invalid>".utf8).write(to: preset)
    try Data("LUT_1D_SIZE 2\n0 0 0\n".utf8).write(to: cube)
    #expect(throws: BridgeError.self) { try session.importPreset(at: preset) }
    #expect(throws: BridgeError.self) { try session.importLut(cubeURL: cube) }
    #expect(throws: BridgeError.self) { try session.importMask(at: original) }
    #expect(try session.inspect(includeStats: false).project == initial)

    let xmp = """
    <rdf:Description xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
        xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
        crs:Exposure2012="+0.5" crs:Contrast2012="12" crs:CameraProfile="Unsupported">
        <crs:MaskGroupBasedCorrections><rdf:Description crs:Exposure2012="-4"/></crs:MaskGroupBasedCorrections>
    </rdf:Description>
    """
    try Data(xmp.utf8).write(to: preset)
    try Data("LUT_1D_SIZE 2\n1 0 0\n0 1 1\n".utf8).write(to: cube)
    try writeCoverageMap(at: mask)

    let imported = try session.importPreset(at: preset)
    #expect(imported.format == "xmp")
    #expect(imported.skipped == ["CameraProfile", "MaskGroupBasedCorrections"])
    #expect(imported.operations.count == 2)
    let lut = try session.importLut(cubeURL: cube)
    let coverage = try session.importMask(at: mask)
    let plan = EditPlanPayload(
        schemaVersion: 1, assetId: initial.assetId, baseRevision: 0, requestId: "look-test",
        summary: "Masked look", intentUnderstanding: nil, operations: imported.operations + [
            EditOperationPayload(op: "set", id: "look.lut", value: .object([
                "sha256": .string(lut.sha256), "strength": .number(0.8)
            ])),
            EditOperationPayload(op: "set", id: "look.mask", value: .object([
                "sha256": .string(coverage.sha256), "inverted": .bool(false)
            ]))
        ]
    )
    let preview = try session.previewPlan(plan, strength: 0.75).recipe
    #expect(preview.lightExposure == 0.375 && preview.lightContrast == 9)
    #expect(preview.lookMask?.sha256 == coverage.sha256)
    #expect(try session.inspect(includeStats: false).project.currentRevision == 0)
    let image = try session.renderPreview(recipe: preview)
    let baseline = try session.renderOriginal()
    var noLUT = preview
    noLUT.lookLut = nil
    let toneOnly = try session.renderPreview(recipe: noLUT)
    let pixels = try #require(image.dataProvider?.data as Data?)
    let unedited = try #require(baseline.dataProvider?.data as Data?)
    let tone = try #require(toneOnly.dataProvider?.data as Data?)
    let quarter = image.bytesPerRow / 4
    let row = image.height / 2 * image.bytesPerRow
    let protected = row..<(row + quarter)
    let adjusted = (row + 3 * quarter)..<(row + 4 * quarter)
    #expect(pixels[protected] == unedited[protected])
    #expect(pixels[adjusted] != unedited[adjusted])
    #expect(pixels[adjusted] != tone[adjusted])
    #expect(try session.applyPlan(plan, strength: 0.75).recipe == preview)
    #expect(try session.undo().recipe == initial.recipe)
    #expect(try session.redo().recipe == preview)
    let reopened = try RustSession.open(projectDir: project)
    #expect(try reopened.inspect(includeStats: false).project.recipe == preview)
    let swiftOutput = root.appending(path: "editor.png")
    _ = try reopened.export(to: swiftOutput, format: "png", colorSpace: "srgb", quality: 92, maxEdge: 0)

    if compareCLI {
        struct Conversion: Decodable { let plan: EditPlanPayload; let skipped: [String] }
        let second = root.appending(path: "cli.photoproj").path
        let cliInitial = try runCLI(ProjectInspect.self, "project", "create", "--input", original.path, "--project", second)
        #expect(cliInitial.assetId == plan.assetId)
        let conversion = try runCLI(Conversion.self, "preset", "import", "--project", second, "--file", preset.path, "--dry-run")
        #expect(conversion.plan.operations == imported.operations && conversion.skipped == imported.skipped)
        #expect(try runCLI(LutRecord.self, "lut", "import", "--project", second, "--file", cube.path) == lut)
        #expect(try runCLI(MaskRecord.self, "mask", "import", "--project", second, "--file", mask.path) == coverage)
        let planURL = root.appending(path: "look.json")
        try JSONEncoder().encode(plan).write(to: planURL)
        let receipt = try runCLI(ApplyPlanResult.self, "recipe", "apply", "--project", second, "--plan", planURL.path, "--strength", "0.75")
        #expect(receipt.recipe == preview)
        let cliOutput = root.appending(path: "cli.png")
        _ = try runCLI(ExportReport.self, "export", "--project", second, "--out", cliOutput.path, "--format", "png")
        let swiftHash = try digest(swiftOutput)
        #expect(try digest(cliOutput) == swiftHash)
        print("Matched sRGB PNG SHA-256 \(swiftHash)")
    }
    #expect(try digest(original) == before)
}

@Test func nonuniform3DLReopensWithCLIReferencePixels() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appending(path: UUID().uuidString)
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    let file = root.appending(path: "Knots.3dl")
    var table = "0 64 1024\n"
    for r in 0..<3 {
        for g in 0..<3 {
            for b in 0..<3 { table += "\(b * 511) \(g * 511) \(r * 511)\n" }
        }
    }
    try table.write(to: file, atomically: true, encoding: .utf8)
    let source = repoRoot.appending(path: "docs/planning/ios-prototype/rainy-street.jpg")
    let project = root.appending(path: "test.photoproj")
    let session = try RustSession.create(inputURL: source, projectDir: project)
    let lut = try session.importLut(cubeURL: file)
    try files.removeItem(at: file)
    let info = try session.inspect(includeStats: false).project
    let plan = EditPlanPayload(
        schemaVersion: 1, assetId: info.assetId, baseRevision: 0, requestId: "knots",
        summary: "Knots", intentUnderstanding: nil, operations: [
            EditOperationPayload(op: "set", id: "look.lut", value: .object([
                "sha256": .string(lut.sha256), "strength": .number(0.5)
            ]))
        ])
    let preview = try session.previewPlan(plan, strength: 1).recipe
    _ = try session.renderPreview(recipe: preview)
    #expect(try session.applyPlan(plan, strength: 1).recipe == preview)
    #expect(try session.undo().recipe.lookLut == nil)
    #expect(try session.redo().recipe == preview)
    let reopened = try RustSession.open(projectDir: project)
    let png = root.appending(path: "mesh.png")
    _ = try reopened.export(to: png, format: "png", colorSpace: "srgb", quality: 92, maxEdge: 320)
    #expect(try digest(png) == "97f27e1c16b2b0448aac6d761160156d6a82517453b20fb3735c2c370fb694ba")
}

@Test func lookImportBridgeValidatesPreviewsAndRestoresAssets() throws {
    try exerciseLookImport(compareCLI: false)
}

@Test(.enabled(if: FileManager.default.isExecutableFile(atPath: cli.path)))
func lookImportCLIAndBridgeExportIdenticalPNG() throws {
    try exerciseLookImport(compareCLI: true)
}

// Use only the CC0 samples already downloaded from fixtures/raw-corpus.json.
private let rawSamples: [(file: URL, model: String, focusSource: String?)] = [
    ("arw-sony-a7c2-aps-c.arw", "ILCE-7CM2", "sony-focus-location"),
    ("nef-nikon-zf-lossless.nef", "NIKON Z f", "nikon-af-info-2"),
    ("raf-fuji-xt5-6122.raf", "X-T5", "fujifilm-focus-pixel"),
    ("dng-apple-iphone12pro-proraw.dng", "iPhone 12 Pro", nil)
].map { (repoRoot.appending(path: "target/ios-raw-corpus").appending(path: $0.0), $0.1, $0.2) }
    .filter { FileManager.default.isReadableFile(atPath: $0.0.path) }

@Test(.enabled(if: !rawSamples.isEmpty))
func lookImportCameraMetadataMatchesCC0Samples() throws {
    struct Capture: Decodable { let metadata: IngestPhotoMetadata }
    for sample in rawSamples {
        let metadata = try RustSession.photoMetadata(at: sample.file)
        #expect(metadata.cameraModel == sample.model)
        #expect(metadata.focusPointSource == sample.focusSource)
        #expect(metadata.meteringMode == 5)
        if sample.focusSource != nil {
            let point = try #require(metadata.focusPointNorm)
            #expect(point.count == 2 && point.allSatisfy { (0.49...0.51).contains($0) })
        } else {
            // The portrait DNG records a subject area. It is not an AF point.
            #expect(metadata.orientation == 6)
            #expect(metadata.focusPointNorm == nil)
            #expect(metadata.subjectPointNorm?.count == 2)
        }
        if FileManager.default.isExecutableFile(atPath: cli.path) {
            #expect(try runCLI(Capture.self, "photo-info", sample.file.path).metadata == metadata)
        }
    }
}

@Test(.enabled(if: FileManager.default.isExecutableFile(atPath: cli.path)))
@MainActor func extendedTIFFBridgeMatchesCLIAndPreservesRolloffHistory() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "LumaSway-float-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let project = root.appending(path: "float.photoproj")
    let source = repoRoot.appending(path: "docs/planning/ios-prototype/rainy-street.jpg")
    let session = try RustSession.create(inputURL: source, projectDir: project)
    let initial = try session.inspect(includeStats: false).project
    let plan = EditPlanPayload(
        schemaVersion: 1, assetId: initial.assetId, baseRevision: 0, requestId: "rolloff",
        summary: nil, intentUnderstanding: nil, operations: [
            EditOperationPayload(op: "set", id: "light.exposure", value: .number(3)),
            EditOperationPayload(op: "set", id: "light.rolloff", value: .number(60))
        ]
    )
    let applied = try session.applyPlan(plan, strength: 0.5)
    #expect(applied.recipe.rolloffAmount == 30)
    #expect(ManualAdjustment.isModified("light.rolloff", in: applied.recipe))
    #expect(try session.undo().recipe == initial.recipe)
    #expect(try session.redo().recipe == applied.recipe)
    let bridgeFile = root.appending(path: "bridge.tif")
    let cliFile = root.appending(path: "cli.tif")
    _ = try session.export(to: bridgeFile, format: "tiff32", colorSpace: "display-p3", quality: 92, maxEdge: 240)
    _ = try runCLI(ExportReport.self, "export", "--project", project.path, "--out", cliFile.path,
                   "--format", "tiff32", "--color-space", "display-p3", "--max-edge", "240")
    let bridgeHash = try digest(bridgeFile)
    #expect(try digest(cliFile) == bridgeHash)
    print("Matched linear Display P3 float TIFF SHA-256 \(bridgeHash)")
}

@Test(.enabled(if: FileManager.default.isExecutableFile(atPath: cli.path)))
func studioCompositeRecipeMatchesCLIAndMCPAfterReopen() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appending(path: "LumaSway-composite-\(UUID())")
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    let source = root.appending(path: "subject.jpg")
    try files.copyItem(at: repoRoot.appending(path: "docs/planning/ios-prototype/rainy-street.jpg"), to: source)
    let original = try digest(source)
    let project = root.appending(path: "studio.photoproj")
    let session = try RustSession.create(inputURL: source, projectDir: project)
    let initial = try session.inspect(includeStats: false).project
    let changes: [(String, Double)] = [
        ("light.rolloff", 30), ("light.exposure", 0.4), ("detail.texture", 8),
        ("point.1.red", 210), ("point.1.green", 90), ("point.1.blue", 20),
        ("point.1.hue", -15), ("point.1.chroma", 15), ("point.1.hueRange", 62),
        ("local.1.enabled", 1), ("local.1.exposure", -0.75), ("local.1.combine", 2),
        ("local.1.b.kind", 2), ("local.1.b.center", 0.3),
        ("local.2.enabled", 1), ("local.2.a.kind", 4), ("local.2.a.stretch", 1.6), ("local.2.a.angle", 12), ("local.2.warmth", 12),
        ("lens.vertical", 8), ("lens.distortion", 12), ("lens.vignette", 0.4),
        ("frame.style", 2), ("frame.inset", 5), ("frame.tone", 25)
    ]
    let plan = EditPlanPayload(
        schemaVersion: 1, assetId: initial.assetId, baseRevision: 0, requestId: "studio-composite",
        summary: nil, intentUnderstanding: nil,
        operations: changes.map { EditOperationPayload(op: "set", id: $0.0, value: .number($0.1)) }
    )
    let preview = try session.previewPlan(plan, strength: 1).recipe
    #expect(preview.pointColors?.first?.hue == -15)
    #expect(preview.localLayers?.first?.combine == 2)
    #expect(preview.lens?.vertical == 8)
    #expect(preview.frame == PhotoFrame(style: 2, inset: 5, tone: 25))
    #expect(preview.lightRolloff == 30)
    #expect(try session.applyPlan(plan).recipe == preview)
    #expect(try session.undo().recipe == initial.recipe)
    #expect(try session.redo().recipe == preview)
    let reopened = try RustSession.open(projectDir: project)
    #expect(try reopened.inspect(includeStats: false).project.recipe == preview)
    let mac = root.appending(path: "mac.png")
    _ = try reopened.export(to: mac, format: "png", colorSpace: "srgb", quality: 92, maxEdge: 0)
    let second = root.appending(path: "terminal.photoproj")
    let planURL = root.appending(path: "plan.json")
    try JSONEncoder().encode(plan).write(to: planURL)
    _ = try runCLI(ProjectInspect.self, "project", "create", "--input", source.path, "--project", second.path)
    let applied = try runCLI(ApplyPlanResult.self, "recipe", "apply", "--project", second.path, "--plan", planURL.path)
    #expect(applied.recipe == preview)
    let terminal = root.appending(path: "terminal.png")
    _ = try runCLI(ExportReport.self, "export", "--project", second.path, "--out", terminal.path, "--format", "png")
    let mcp = root.appending(path: "mcp.png")
    let process = Process()
    let input = Pipe(), output = Pipe()
    process.executableURL = cli
    process.arguments = ["mcp"]
    process.standardInput = input
    process.standardOutput = output
    let request: [String: Any] = [
        "jsonrpc": "2.0", "id": 1, "method": "tools/call",
        "params": ["name": "export_image", "arguments": ["project": second.path, "out": mcp.path, "format": "png"]]
    ]
    try process.run()
    try input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: request) + Data([10]))
    try input.fileHandleForWriting.close()
    let bytes = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    try #require(process.terminationStatus == 0 && files.fileExists(atPath: mcp.path), "\(String(decoding: bytes, as: UTF8.self))")
    let expected = try digest(mac)
    #expect(try digest(terminal) == expected)
    #expect(try digest(mcp) == expected)
    #expect(try digest(source) == original)
    print("Studio Mac / CLI / MCP PNG SHA-256 \(expected)")
}

@Test(.enabled(if: FileManager.default.isExecutableFile(atPath: cli.path)))
@MainActor func lensCorrectionBridgeMatchesCLI() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "LumaSway-lens-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let project = root.appending(path: "corrected.photoproj")
    let source = repoRoot.appending(path: "docs/planning/ios-prototype/rainy-street.jpg")
    let session = try RustSession.create(inputURL: source, projectDir: project)
    let initial = try session.inspect(includeStats: false).project
    let preset = root.appending(path: "manual.xmp")
    let xmp = """
    <rdf:Description xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
        xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
        crs:LensManualDistortionAmount="20" crs:PerspectiveVertical="-10" crs:PerspectiveHorizontal="5"/>
    """
    try Data(xmp.utf8).write(to: preset)
    let imported = try session.importPreset(at: preset)
    let plan = EditPlanPayload(
        schemaVersion: 1, assetId: initial.assetId, baseRevision: 0, requestId: "lens",
        summary: nil, intentUnderstanding: nil, operations: imported.operations + [
            EditOperationPayload(op: "set", id: "lens.vignette", value: .number(0.5))
        ]
    )
    let applied = try session.applyPlan(plan, strength: 0.5)
    #expect(applied.recipe.optics == LensCorrections(vignette: 0.25, distortion: 10, horizontal: 2.5, vertical: -5))
    #expect(try session.undo().recipe == initial.recipe)
    #expect(try session.redo().recipe == applied.recipe)
    let bridgeFile = root.appending(path: "bridge.png")
    let cliFile = root.appending(path: "cli.png")
    _ = try session.export(to: bridgeFile, format: "png", colorSpace: "srgb", quality: 92, maxEdge: 240)
    _ = try runCLI(ExportReport.self, "export", "--project", project.path, "--out", cliFile.path,
                   "--format", "png", "--color-space", "srgb", "--max-edge", "240")
    let bridgeHash = try digest(bridgeFile)
    #expect(try digest(cliFile) == bridgeHash)
    print("Matched lens correction PNG SHA-256 \(bridgeHash)")
}

@Test(.enabled(if: FileManager.default.isExecutableFile(atPath: cli.path)))
func seriesRoundTripAndLayoutMatchCLI() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let source = repoRoot.appending(path: "docs/planning/ios-prototype/rainy-street.jpg")
    let original = try digest(source)
    let ref = root.appending(path: "ref.photoproj")
    let target = root.appending(path: "target.photoproj")
    let studio = try RustSession.create(inputURL: source, projectDir: ref)
    let other = try RustSession.create(inputURL: source, projectDir: target)
    let inspect = try studio.inspect(includeStats: false).project
    let grade = EditPlanPayload(schemaVersion: 1, assetId: inspect.assetId, baseRevision: 0, requestId: "style",
                                summary: nil, intentUnderstanding: nil, operations: [
                                    .init(op: "set", id: "color.saturation", value: .number(-10)),
                                    .init(op: "set", id: "light.contrast", value: .number(15))])
    _ = try studio.applyPlan(grade)
    let mac = try studio.analyze(recipe: nil, includeScopes: false)
    let analysis = try runCLI(SessionAnalyzeEnvelope.self, "analyze", "--project", ref.path)
    #expect(mac.analysis.composition.colorLayout == analysis.analysis.composition.colorLayout)
    let request = SeriesRequest(reference: ref.path, targets: [target.path], batchId: "parity",
                                locks: ["light.contrast"], previews: true)
    let report = try RustSession.series(request)
    let entry = try #require(report.rows.first?.entry)
    let requestFile = root.appending(path: "plan.json")
    try JSONEncoder().encode(request).write(to: requestFile)
    let result = try runCLI(SeriesReport.self, "series", "--request", requestFile.path)
    #expect(entry == result.rows.first?.entry)
    #expect(report.rows.first?.afterJpeg == result.rows.first?.afterJpeg)
    #expect(try other.inspect(includeStats: false).project.currentRevision == 0)
    let journal = SeriesJournal(reference: ref.path, root: root)
    try journal.save([entry])
    let write = SeriesRequest(action: "apply", entries: try journal.read())
    #expect(throws: BridgeError.self) { try RustSession.series(write) }
    #expect(try RustSession.series(write, confirm: true).rows.first?.status == "applied")
    #expect(try RustSession.series(write, confirm: true).rows.first?.status == "replayed")
    let saved = try other.inspect(includeStats: false).project
    #expect(saved.currentRevision == 1 && saved.recipe.colorSaturation == -10 && saved.recipe.lightContrast == 0)
    let undo = SeriesRequest(action: "undo", entries: [entry])
    #expect(try RustSession.series(undo, confirm: true).rows.first?.status == "undone")
    #expect(try other.inspect(includeStats: false).project.recipe == inspect.recipe)
    #expect(try digest(source) == original)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["LUMASWAY_RAW_CORPUS"] != nil &&
               FileManager.default.isExecutableFile(atPath: cli.deletingLastPathComponent().appending(path: "lumasway-decode").path)))
func rawHelperMatchesNativeProjectAndPixels() throws {
    let folder = try #require(ProcessInfo.processInfo.environment["LUMASWAY_RAW_CORPUS"])
    let source = URL(fileURLWithPath: folder).appending(path: "arw-sony-a7c2-aps-c.arw")
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let project = root.appending(path: "raw.photoproj")
    let session = try #require(try MacAppleImageDecoder.createSessionIfNeeded(inputURL: source, projectDir: project))
    let initial = try session.inspect(includeStats: false).project
    let camera = try session.matchCamera(language: .en)
    let command = try runCLI(LearnedLook.self, "match", "--project", project.path, "--mode", "camera")
    #expect(camera.operations == command.operations)
    #expect(!camera.operations.isEmpty)
    #expect(try session.inspect(includeStats: false).project.currentRevision == 0)
    let edit = EditPlanPayload(schemaVersion: 1, assetId: initial.assetId, baseRevision: 0, requestId: "raw",
                                summary: nil, intentUnderstanding: nil, operations: [
                                    .init(op: "set", id: "light.exposure", value: .number(0.3))])
    _ = try session.applyPlan(edit)
    let current = try session.analyze(recipe: nil, includeScopes: false).analysis
    let analysis = try runCLI(SessionAnalyzeEnvelope.self, "analyze", "--project", project.path).analysis
    #expect(analysis.decoder == "apple-raw" && analysis.classification == "linearRaw")
    #expect(current.composition.colorLayout == analysis.composition.colorLayout)
    let mac = root.appending(path: "mac.png")
    let output = root.appending(path: "cli.png")
    _ = try session.export(to: mac, format: "png", colorSpace: "srgb", quality: 92, maxEdge: 512)
    _ = try runCLI(ExportReport.self, "export", "--project", project.path, "--out", output.path,
                   "--format", "png", "--color-space", "srgb", "--max-edge", "512")
    let hash = try digest(mac)
    #expect(try digest(output) == hash)
    print("Sony α7C II PNG SHA-256 \(hash)")
}

@MainActor @Test
func seriesPickerAcceptsBothPackagesAndFolders() {
    let picker = SeriesGradeSheet.projectPicker()
    #expect(picker.canChooseFiles && picker.canChooseDirectories)
    #expect(picker.allowsMultipleSelection)
}

@Test func photographyDraftSwitchRetainsNotes() throws {
    let skills = try RustSession.loadSchema().photoSkills
    #expect(Set(skills.map(\.id)).count == 6)
    for skill in skills {
        #expect(skill.reference.hasPrefix("https://github.com/"))
        for lang in AppLanguage.allCases {
            let draft = skill.inserting(into: "keep clouds", language: lang)
            #expect(skill.remainder(in: draft) == "keep clouds")
            #expect(skill.remainder(in: "edited " + draft) == nil)
            #expect(skill.remainder(in: skill.prompt.text(for: lang)) == "")
        }
    }
    let notes = "保留路灯的暖色"
    let first = skills[0].inserting(into: notes, language: .zhCN)
    let second = skills[1].inserting(into: try #require(skills[0].remainder(in: first)), language: .zhCN)
    #expect(second == skills[1].prompt.zhCn + "\n" + notes)
}

@Test(.enabled(if: FileManager.default.isExecutableFile(atPath: cli.path)))
func rapidRawPresetParity() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let source = repoRoot.appending(path: "docs/planning/ios-prototype/rainy-street.jpg")
    let original = try digest(source)
    let project = root.appending(path: "street.photoproj")
    let session = try RustSession.create(inputURL: source, projectDir: project)
    let rr = root.appending(path: "Street.rrpreset")
    try #"{"creator":"Test artist","presets":[{"preset":{"adjustments":{"exposure":0.6,"contrast":12}}}]}"#
        .write(to: rr, atomically: true, encoding: .utf8)
    var library = LocalPresetLibrary(directory: root.appending(path: "looks"))
    let batch = await PresetBatch.read([rr, rr, source], session: session)
    #expect(batch.failures.count == 1)
    _ = batch.save(to: &library, language: .en)
    let restored = LocalPresetLibrary(directory: library.directory)
    #expect(restored.items.count == 1)
    let saved = try #require(restored.items.first?.adjustments)
    #expect(saved.creator == "Test artist")
    let before = try session.inspect(includeStats: false).project
    #expect(before.currentRevision == 0)
    struct Conversion: Decodable { let plan: EditPlanPayload; let creator: String }
    let converted = try runCLI(Conversion.self, "preset", "import", "--file", rr.path,
                               "--project", project.path, "--strength", "0.5", "--dry-run")
    #expect(converted.plan.operations == saved.operations)
    #expect(converted.creator == saved.creator)
    let recipe = try session.previewPlan(converted.plan, strength: 0.5).recipe
    #expect(recipe.lightExposure == 0.3 && recipe.lightContrast == 6)
    #expect(try session.applyPlan(converted.plan, strength: 0.5).recipe == recipe)
    #expect(try session.undo().recipe == before.recipe)
    #expect(try digest(source) == original)
}

@Test func bundledFilmsUsePortableAssetsAndRejectCameraMatchingOnRaster() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let source = repoRoot.appending(path: "docs/planning/ios-prototype/rainy-street.jpg")
    let project = root.appending(path: "film.photoproj")
    let session = try RustSession.create(inputURL: source, projectDir: project)
    #expect(throws: BridgeError.self) { try session.matchCamera(language: .zhCN) }
    for film in FilmLook.allCases {
        let record = try session.importFilm(film)
        #expect(record.size == 64)
        #expect(try digest(project.appending(path: record.relativePath)) == record.sha256)
        if FileManager.default.isExecutableFile(atPath: cli.path) {
            let other = try runCLI(LutRecord.self, "lut", "import", "--builtin", film.rawValue, "--project", project.path)
            #expect(other == record)
        }
    }
    let info = try session.inspect(includeStats: false).project
    #expect(info.luts.count == 4 && info.currentRevision == 0)
}
