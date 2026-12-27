import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import LumaSwayCore

private func writeReviewSample(_ url: URL, white: Bool = false, red: Bool = false, orientation: Int = 1) throws {
    let color: [UInt8] = white ? [255, 255, 255] : red ? [255, 0, 0] : [0, 128, 255]
    let pixels = Data(Array(repeating: color, count: 16 * 16).flatMap { $0 })
    let provider = try #require(CGDataProvider(data: pixels as CFData))
    let image = try #require(CGImage(
        width: 16, height: 16, bitsPerComponent: 8, bitsPerPixel: 24, bytesPerRow: 48,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: [], provider: provider, decode: nil,
        shouldInterpolate: false, intent: .defaultIntent
    ))
    let type = (url.pathExtension == "png" ? UTType.png : UTType.jpeg).identifier
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
    try #require(CGImageDestinationFinalize(destination))
}

@Test func libraryHistogramTracksThreeChannelsAndRejectsReusedPaths() async throws {
    let fm = FileManager.default
    let file = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png").standardizedFileURL
    defer { try? fm.removeItem(at: file) }

    try writeReviewSample(file)
    let original = try ReviewSource(url: file, files: [LibraryDeletion.File(file.path)])
    let color = try #require(await original.histogram())
    #expect(color.red.count == 64 && color.green.count == 64 && color.blue.count == 64)
    #expect(color.red.first == 1 && color.blue.last == 1)
    #expect(color.green[30...34].max() == 1)
    #expect(color.highlightClipPct == 0 && color.shadowClipPct == 0)
    #expect(await original.metadata()?.cameraFocusPoint == nil)

    try fm.removeItem(at: file)
    try writeReviewSample(file, white: true)
    #expect(await original.histogram() == nil)
    #expect(await original.metadata() == nil)
    let white = try #require(await ReviewSource(url: file).histogram())
    #expect(white.highlightClipPct == 100 && white.shadowClipPct == 0)
    try Data("bad image".utf8).write(to: file, options: .atomic)
    #expect(await ReviewSource(url: file).histogram() == nil)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["LUMASWAY_RAW_CORPUS"] != nil))
func libraryReviewReadsRealAFAndChecksCompanionOrientation() async throws {
    let corpus = try #require(ProcessInfo.processInfo.environment["LUMASWAY_RAW_CORPUS"])
    let source = URL(fileURLWithPath: corpus).appendingPathComponent("arw-sony-a7c2-aps-c.arw")
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: folder) }
    let raw = folder.appendingPathComponent("01.ARW")
    let preview = folder.appendingPathComponent("01.JPG")
    try fm.copyItem(at: source, to: raw)
    let camera = try #require(await ReviewSource(url: raw).metadata())
    #expect(camera.cameraFocusPoint == CGPoint(x: 0.5, y: 0.5))
    let histogram = try #require(await ReviewSource(url: raw).histogram())
    #expect(histogram.red != histogram.green && histogram.blue != histogram.green)
    let differentOrientation = camera.orientation == 6 ? 1 : 6
    try writeReviewSample(preview, white: true, orientation: differentOrientation)
    let photo = try LibraryPhoto(
        id: raw.path, primaryURL: raw, previewURL: preview, displayName: "01", isRaw: true,
        isRawJpegPair: true, imported: nil, projectURL: nil, isEdited: false, isAvailable: true,
        folderURL: folder, sourceFiles: [LibraryDeletion.File(raw.path), LibraryDeletion.File(preview.path)]
    )
    let pair = try #require(await ReviewSource.capture(of: photo).metadata())
    #expect(pair.orientation == UInt16(differentOrientation))
    #expect(pair.cameraFocusPoint == nil)
    #expect(await ReviewSource.preview(of: photo).histogram()?.highlightClipPct == 100)
}

@Test func displayLumaDoesNotMistakeASaturatedRedChannelForWhite() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("red.png")
    try writeReviewSample(file, red: true)
    let session = try RustSession.create(inputURL: file, projectDir: root.appendingPathComponent("red.photoproj"))
    let frame = try session.renderFrame(recipe: .neutral, includeStats: true)
    let stats = try #require(frame.stats)
    #expect(PreviewChannel.red.samples(stats).last == 1)
    #expect(PreviewChannel.luma.samples(stats).last == 0)
    #expect(stats.highlightClipRatio == 0 && stats.shadowClipRatio == 0)
}
