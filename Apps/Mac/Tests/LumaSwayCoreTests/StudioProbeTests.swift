import Foundation
import Testing
@testable import LumaSwayCore

@Test func studioProbeFollowsCropFrameAndLens() throws {
    let size = CGSize(width: 1600, height: 1050)
    var r = EditRecipe.neutral
    r.optics.horizontal = 15
    r.optics.vertical = -12
    r.optics.distortion = 42
    r.geometryStraighten = -3.5
    r.geometryFlipH = true
    r.geometryCrop = .init(x: 0.1, y: 0.1, width: 0.75, height: 0.8)
    r.framing = PhotoFrame(style: 2, inset: 5, tone: 0)
    for rotation in [0,90,180,270] {
        r.geometryRotate90 = UInt16(rotation)
        let point = CGPoint(x: 0.4, y: 0.56)
        let display = try #require(r.projectedFocusPoint(point, sourceSize: size))
        let original = try #require(r.probeSource(at: display, size: size))
        #expect(abs(original.x-point.x) < 0.000001)
        #expect(abs(original.y-point.y) < 0.000001)
        #expect(r.probeSource(at: .zero, size: size) == nil)
    }
}

@Test func studioProbeAndQueueMatchCLI() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../..").standardizedFileURL
    let cli = root.appendingPathComponent("target/release/lumasway")
    let sample = root.appendingPathComponent("docs/planning/ios-prototype/rainy-street.jpg")
    let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }
    let file = tmp.appendingPathComponent("rain.jpg")
    try fm.copyItem(at: sample, to: file)
    let dir = tmp.appendingPathComponent("demo.photoproj")
    let session = try RustSession.create(inputURL: file, projectDir: dir)
    let initial = try session.inspect(includeStats: false).project
    let input = CanvasProbe.patch(CGPoint(x:0.34,y:0.32))
    let target = CanvasProbe(recipe: initial.recipe, probe: .init(mode: "target", region: input, axis: "sat", delta: -30))
    let result = try session.probe(target)
    let ops = try #require(result.operations)
    #expect(!ops.isEmpty)
    let cached = try session.probe(.init(recipe: initial.recipe, probe: target.probe, weights: result.weights))
    #expect(cached.operations == ops)
    let monitor = CanvasProbe(recipe: initial.recipe, probe: .init(mode: "monitor", regions: [input]))
    let reading = try #require(session.probe(monitor).samples?.first)
    func run(_ arguments: [String]) throws -> Data {
        let p = Process(), out = Pipe()
        p.executableURL = cli
        p.arguments = arguments + ["--json"]
        p.standardOutput = out
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        try #require(p.terminationStatus == 0)
        return data
    }
    struct Query: Encodable { let project: String; let probe: CanvasProbe.Options }
    struct Envelope: Decodable { let result: CanvasProbe.Result }
    if fm.isExecutableFile(atPath: cli.path) {
        for request in [monitor,target] {
            let path = tmp.appendingPathComponent("probe.json")
            try JSONEncoder().encode(Query(project:dir.path,probe:request.probe)).write(to: path)
            let data = try run(["probe","--request",path.path])
            let reply = try JSONDecoder().decode(Envelope.self,from:data).result
            if request.probe.mode == "monitor" {
                #expect(reply.samples?.first?.meanSrgb == reading.meanSrgb)
            } else { #expect(reply.operations == ops) }
        }
    }
    let snapshot = try RustSession.snapshot(.init(project:dir.path,action:"name",revision:0,name:"雨后"))
    #expect(snapshot.names["0"] == "雨后")
    let effects = ["film.bloom", "film.halation", "film.mono", "film.orange"].map {
        EditOperationPayload(op: "set", id: $0, value: .number(35))
    }
    let spot = [EditOperationPayload(op: "set", id: "repair.1.sourceX", value: .number(0.7)),
                EditOperationPayload(op: "set", id: "repair.1.opacity", value: .number(1))]
    let plan = EditPlanPayload(schemaVersion:1,assetId:initial.assetId,baseRevision:0,requestId:"target",
                               summary:nil,intentUnderstanding:nil,operations:ops + effects + spot)
    let applied = try session.applyPlan(plan,strength:1,dryRun:false)
    #expect(applied.committedRevision == 1)
    #expect(applied.recipe.filmSettings.bands[1] == 35)
    #expect(applied.recipe.filmSettings.mono == 35)
    #expect(initial.recipe.film == nil)
    #expect(initial.recipe.repairs == nil)
    #expect(applied.recipe[repair: 1].sourceX == 0.7)
    let after = try #require(session.probe(.init(recipe:applied.recipe,probe:monitor.probe)).samples?.first)
    #expect(after.chroma < reading.chroma)
    let full = try session.renderPreview(recipe: applied.recipe, maxEdge: 0)
    #expect(full.width == 1120 && full.height == 1400)
    let job = tmp.appendingPathComponent("batch")
    _ = try RustSession.exportJob(.init(action:"create",job:job.path,projects:[dir.path],format:"png",colorSpace:"srgb",maxEdge:512))
    let exact = tmp.appendingPathComponent("exact.png")
    if fm.isExecutableFile(atPath: cli.path) {
        _ = try run(["export","--project",dir.path,"--format","png","--out",exact.path,"--max-edge","512"])
    } else {
        _ = try session.export(to:exact,format:"png",colorSpace:"srgb",quality:92,maxEdge:512)
    }
    let restore = SnapshotRequest(project:dir.path,action:"restore",revision:0,baseRevision:1,requestId:"restore-test")
    #expect(try RustSession.snapshot(restore).committedRevision == 2)
    #expect(try RustSession.snapshot(restore).replayed == true)
    #expect(try session.inspect(includeStats:false).project.recipe == initial.recipe)
    let report = try RustSession.exportJob(.init(action:"run",job:job.path))
    #expect(report.rows.first?.status == "done")
    #expect(try Data(contentsOf: job.appendingPathComponent("0001.png")) == Data(contentsOf: exact))
    _ = try session.undo()
    #expect(try session.inspect(includeStats:false).project.recipe == applied.recipe)
    #expect(try Data(contentsOf:file) == Data(contentsOf:sample))
}

@Test func studioProbeViewportDrawsOnlyVisibleTiles() {
    let size = CGSize(width: 4100, height: 3072)
    let window = CGSize(width: 1024, height: 512)
    let view = PixelViewport(image: size, viewport: window, pan: CGSize(width: -5000, height: 5000))
    #expect(view.origin == CGPoint(x: -3076, y: 0))
    #expect(view.tiles.count == 3)
    #expect(view.tiles.last == CGRect(x: 4096, y: 0, width: 4, height: 512))
    let small = PixelViewport(image: CGSize(width: 256, height: 256), viewport: window, pan: .zero)
    #expect(small.tiles.count == 1)
    #expect(small.origin == CGPoint(x: 384, y: 128))
}
