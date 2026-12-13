import AppKit
import Testing
@testable import LumaSwayCore

private func proofFixture() throws -> CGImage {
    let row: [UInt8] = [
        0, 0, 0, 255, 255, 255, 255, 255, 255, 0, 0, 255,
        0, 255, 0, 255, 0, 0, 255, 255, 127, 127, 127, 255,
        220, 191, 160, 255, 255, 0, 255, 255, 0, 255, 0, 255
    ]
    let provider = try #require(CGDataProvider(data: Data(row + row) as CFData))
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    return try #require(CGImage(width: 9, height: 2, bitsPerComponent: 8, bitsPerPixel: 32,
                                bytesPerRow: row.count, space: space,
                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
}

private func channels(_ image: CGImage) throws -> [UInt8] {
    let data = try #require(image.dataProvider?.data) as Data
    return data.enumerated().compactMap { $0.offset % 4 == 3 ? nil : $0.element }
}

@Test func softProofSrgbIdentityAndDisabledBypass() async throws {
    let source = try proofFixture()
    let original = try channels(source)
    let engine = SoftProofRenderer()
    var settings = SoftProofSettings()
    let bypass = await engine.render(SoftProofRequest(image: source, settings: settings))
    #expect(bypass === source)
    settings.enabled = true
    settings.target = .srgb
    settings.gamutWarning = true
    let result = await engine.render(SoftProofRequest(image: source, settings: settings))
    let proof = try #require(result)
    #expect(proof === source)
    #expect(try channels(proof) == original)
}

@Test func softProofPrintProfileAndGamutOverlayLeaveSourceUnchanged() async throws {
    let source = try proofFixture()
    let original = try channels(source)
    let engine = SoftProofRenderer()
    let profile = try #require(NSColorSpace.genericCMYK.iccProfileData)
    var settings = SoftProofSettings(enabled: true, target: .custom)
    settings.custom = SoftProofSettings.Profile(name: "print.icc", data: profile)
    try #require(settings.custom != nil)
    for intent in [SoftProofSettings.Intent.relative, .perceptual, .absolute] {
        settings.intent = intent
        let result = await engine.render(SoftProofRequest(image: source, settings: settings))
        let proof = try #require(result)
        #expect(try channels(proof) != original)
    }
    settings.intent = .relative
    settings.gamutWarning = true
    let result = await engine.render(SoftProofRequest(image: source, settings: settings))
    let proof = try #require(result)
    let output = try channels(proof)
    for i in [3, 8, 12, 17] {
        #expect(Array(output[i*3 ..< i*3+3]) == [255, 0, 255])
    }
    #expect(Array(output[15..<18]) != [255, 0, 255])
    settings.intent = .perceptual
    let perceptual = await engine.render(SoftProofRequest(image: source, settings: settings))
    let alternative = try channels(#require(perceptual))
    #expect(Array(alternative[9..<12]) == [255, 0, 255])
    #expect(try channels(source) == original)
}

@Test func softProofRejectsInvalidOrMissingICC() async throws {
    #expect(SoftProofSettings.Profile(name: "bad.icc", data: Data(repeating: 0, count: 128)) == nil)
    let source = try proofFixture()
    let request = SoftProofRequest(image: source, settings: SoftProofSettings(enabled: true, target: .custom))
    let result = await SoftProofRenderer().render(request)
    #expect(result == nil)
}

@Test func softProofPreservesRustProjectAndExport() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appending(path: "LumaSway-proof-\(UUID())")
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let photo = root.appending(path: "source.png")
    try RustSession.createDemoPhoto(at: photo)
    let session = try RustSession.create(inputURL: photo, projectDir: root.appending(path: "test.photoproj"))
    let project = try session.inspect(includeStats: false).project
    let preview = try session.renderPreview(recipe: project.recipe, maxEdge: 160)
    let a = root.appending(path: "before.png"), b = root.appending(path: "after.png")
    _ = try session.export(to: a, format: "png", colorSpace: "srgb", quality: 92, maxEdge: 160)
    let request = SoftProofRequest(image: preview, settings: SoftProofSettings(enabled: true, gamutWarning: true))
    let result = await SoftProofRenderer().render(request)
    let proof = try #require(result)
    #expect(try channels(proof) != channels(preview))
    _ = try session.export(to: b, format: "png", colorSpace: "srgb", quality: 92, maxEdge: 160)
    #expect(try Data(contentsOf: a) == Data(contentsOf: b))
    #expect(try session.inspect(includeStats: false).project == project)
}
