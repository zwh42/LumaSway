import SwiftUI
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import LumaSwayCore

private func makeEXIFPhoto(_ url: URL, camera: String, lens: String, orientation: Int = 1) throws -> LibraryPhoto {
    let bitmap = try #require(CGContext(data: nil, width: 32, height: 16, bitsPerComponent: 8,
                                        bytesPerRow: 128, space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let image = try #require(bitmap.makeImage())
    let output = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
    let props: [CFString: Any] = [
        kCGImagePropertyOrientation: orientation,
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: camera],
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifLensModel: lens, kCGImagePropertyExifFNumber: 2.8,
            kCGImagePropertyExifFocalLength: 35, kCGImagePropertyExifISOSpeedRatings: [200],
            kCGImagePropertyExifDateTimeOriginal: "2025:03:02 10:22:33", kCGImagePropertyExifExposureTime: 0.01
        ] as [CFString: Any]
    ]
    CGImageDestinationAddImage(output, image, props as CFDictionary)
    try #require(CGImageDestinationFinalize(output))
    return LibraryPhoto(id: url.path, primaryURL: url, previewURL: url, displayName: url.lastPathComponent,
                        isRaw: false, isRawJpegPair: false, imported: nil, projectURL: nil,
                        isEdited: false, isAvailable: true, folderURL: url.deletingLastPathComponent(),
                        sourceFiles: [try LibraryDeletion.File(url.path, checkParents: false)])
}

@Test @MainActor func libraryEXIFFiltersShareRustMetadataAndReconcileSelections() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let a = try makeEXIFPhoto(root.appendingPathComponent("a.jpg"), camera: "Alpha", lens: "Prime", orientation: 6)
    let b = try makeEXIFPhoto(root.appendingPathComponent("b.jpg"), camera: "Alpha", lens: "Zoom")
    let c = try makeEXIFPhoto(root.appendingPathComponent("c.jpg"), camera: "Beta", lens: "Prime")
    let browser = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json")))
    browser.replace(with: [a, b, c])
    #expect(browser.exifRequest == nil)
    browser.exifExpanded = true
    await browser.indexEXIF()
    #expect(browser.exifCounts[.camera] == ["Alpha": 2, "Beta": 1])
    #expect(browser.exifCounts[.orientation] == ["Landscape": 2, "Portrait": 1])
    #expect(browser.exifCounts[.date] == ["2025-03-02": 3])
    #expect(browser.exifCounts[.iso] == ["ISO 200": 3])
    #expect(browser.exifCounts[.focalLength] == ["35 mm": 3])
    #expect(browser.exifCounts[.aperture] == ["f/2.8": 3])
    #expect(browser.exifCounts[.shutter]?.count == 1)
    browser.selectAll()
    browser.toggleEXIF(.camera, value: "Alpha")
    browser.toggleEXIF(.lens, value: "Prime")
    #expect(browser.selectedIDs == [a.id])
    #expect(browser.visible == [a])
    #expect(browser.exifCounts[.camera] == ["Alpha": 1, "Beta": 1])
    #expect(browser.exifCounts[.lens] == ["Zoom": 1, "Prime": 1])
    browser.toggleEXIF(.camera, value: "Beta")
    #expect(browser.visible == [a, c])
    browser.query = "beta"
    #expect(browser.visible == [c])
    browser.toggleEXIF(.camera, value: "Beta")
    #expect(browser.visible.isEmpty && browser.selectedIDs.isEmpty)
    browser.clearEXIF()
    #expect(browser.visible == [c])
    browser.query = "Alpha Prime 35mm ISO200 f/2.8"
    #expect(browser.visible == [a])
    browser.query = "竖幅"
    #expect(browser.visible == [a])
    browser.clearFilters()
    #expect(browser.visible == [a, b, c])
    let replaced = try makeEXIFPhoto(a.primaryURL, camera: "Gamma", lens: "Prime")
    browser.replace(with: [replaced, b, c])
    await browser.indexEXIF()
    #expect(browser.exifCounts[.camera] == ["Alpha": 1, "Beta": 1, "Gamma": 1])
}

@Test func libraryEXIFDoesNotInventCaptureDatesForFilesWithoutEXIF() throws {
    let json = #"{"timeSource":"file-mtime","captureTimeIso":"2026-12-12T00:00:00"}"#
    let record = LibraryEXIF(try JSONDecoder().decode(IngestPhotoMetadata.self, from: Data(json.utf8)))
    #expect(record.values.isEmpty)
    var counts = LibraryEXIF.Counts()
    #expect(!LibraryEXIF.matches(record, selections: [.date: ["2026-12-12"]], counts: &counts))
    #expect(LibraryEXIF.matches(nil, selections: [:], counts: &counts))
    #expect(!LibraryEXIF.matches(nil, selections: [.camera: ["Alpha"]], counts: &counts))
}

@Test @MainActor func libraryEXIFSearchCombinesSceneUpdatesAndCameraNames() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    var photo = try makeEXIFPhoto(root.appendingPathComponent("frame.jpg"), camera: "Alpha", lens: "Prime")
    let entry = FavoritePhotoEntry(id: photo.id, primaryPath: photo.id, companionPath: nil,
                                   displayName: photo.displayName, isRaw: false, isRawJpegPair: false,
                                   totalBytes: 1, sourceFolder: root.path, groupLabel: nil, captureTimeIso: nil,
                                   telemetrySummary: "", rating: 0, colorLabel: .none, addedAtIso: "")
    photo.imported = entry
    let browser = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json")))
    browser.replace(with: [photo])
    browser.query = "街景 35mm"
    await browser.indexEXIF()
    #expect(browser.visible.isEmpty)
    browser.updateClassification(.init(topics: [photo.id: [.scene(.street), .scene(.architecture)]]))
    #expect(browser.visible == [photo])
    for terms in ["street ISO200", "街拍 prime", "Buildings Alpha", "建筑 街景", "建筑物 frame.jpg"] {
        browser.query = terms
        #expect(browser.visible == [photo])
    }
    browser.query = "风景 35mm"
    #expect(browser.visible.isEmpty)
    browser.updateClassification(.init(topics: [photo.id: [.scene(.landscape)]]))
    #expect(browser.visible == [photo])
    browser.updateClassification(.init())
    #expect(browser.visible.isEmpty)
}

@Test @MainActor func libraryEXIFFiltersFitNarrowSidebarInBothLanguages() {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let browser = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json")))
    browser.exifExpanded = true
    for language in AppLanguage.allCases {
        browser.toggleEXIF(.lens, value: "Prime")
        let view = NSHostingView(rootView: LibraryEXIFFilters(library: browser, language: language).frame(width: 220))
        let original = view.fittingSize
        browser.toggleEXIF(.lens, value: "Long lens with a very long name 24-120mm ƒ/2.8 G II")
        #expect(view.fittingSize == original)
        #expect(original.width == 220 && original.height > 40)
        browser.clearEXIF()
    }
}
