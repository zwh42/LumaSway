import Foundation
import Testing
@testable import LumaSwayCore

@MainActor private func selectionBrowser() -> LibraryBrowser {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let browser = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: root.appendingPathComponent("library.json")))
    browser.replace(with: ["b.jpg", "a.jpg", "c.arw", "d.jpg", "e.jpg"].map { name in
        let url = root.appendingPathComponent(name)
        return LibraryPhoto(id: name, primaryURL: url, previewURL: url, displayName: name,
                            isRaw: name.hasSuffix(".arw"), isRawJpegPair: false, imported: nil,
                            projectURL: nil, isEdited: false, isAvailable: false, folderURL: root)
    })
    return browser
}

@Test @MainActor func gridSelectionKeepsItsAnchorWhileReversingTheRange() {
    let browser = selectionBrowser()
    browser.select("c.arw")
    browser.select("e.jpg", extending: true)
    #expect(browser.selectedPhotos.map(\.id) == ["c.arw", "d.jpg", "e.jpg"])
    browser.move(by: -1, extending: true)
    #expect(browser.selectedIDs == ["c.arw", "d.jpg"])
    browser.move(by: -2, extending: true)
    #expect(browser.selectedIDs == ["a.jpg", "c.arw"])
    browser.selectBoundary(last: false, extending: true)
    #expect(browser.selectedPhotos.map(\.id) == ["b.jpg", "a.jpg", "c.arw"])
    browser.selectBoundary(last: true)
    #expect(browser.selectedIDs == ["e.jpg"])
    browser.move(by: 1, extending: true)
    #expect(browser.selection == "e.jpg")
}

@Test @MainActor func gridSelectionCombinesDiscretePicksWithAnAdditiveRange() {
    let browser = selectionBrowser()
    browser.select("c.arw", toggling: true)
    #expect(browser.selectedIDs == ["b.jpg", "c.arw"])
    browser.select("e.jpg", extending: true, toggling: true)
    #expect(browser.selectedIDs == ["b.jpg", "c.arw", "d.jpg", "e.jpg"])
    browser.select("c.arw", toggling: true)
    browser.select("d.jpg", extending: true)
    #expect(browser.selectedIDs == ["d.jpg", "e.jpg"])
    browser.select("d.jpg", toggling: true)
    #expect(browser.selection == "e.jpg")
    browser.select("e.jpg", toggling: true)
    #expect(browser.selection == nil && browser.selectedPhotos.isEmpty)
    browser.move(by: -1)
    #expect(browser.selection == "e.jpg")
    browser.select("a.jpg", toggling: true)
    browser.selection = "a.jpg"
    #expect(browser.selectedIDs == ["a.jpg"])
}

@Test @MainActor func gridSelectionNeverIncludesHiddenRows() {
    let browser = selectionBrowser()
    browser.selectAll()
    #expect(browser.selectedPhotos == browser.visible)
    browser.choose(.type("JPEG"))
    #expect(browser.selectedIDs == ["b.jpg"])
    browser.select("c.arw", toggling: true)
    browser.invertSelection()
    #expect(browser.selectedPhotos.map(\.id) == ["a.jpg", "d.jpg", "e.jpg"])
    browser.query = ".jpg"
    #expect(browser.selectedIDs == ["a.jpg"])
    browser.query = "d."
    browser.selectAll()
    #expect(browser.selectedIDs == ["d.jpg"])
    browser.query = "nothing"
    browser.selectAll()
    browser.startReview()
    #expect(browser.selectedIDs.isEmpty && !browser.isPreviewing)
}

@Test @MainActor func gridSelectionSurvivesResortAndPrunesMissingFilesOnReload() {
    let browser = selectionBrowser()
    browser.select("a.jpg", toggling: true)
    browser.select("d.jpg", toggling: true)
    browser.alphabetical = true
    #expect(browser.selectedPhotos.map(\.id) == ["a.jpg", "b.jpg", "d.jpg"])
    browser.replace(with: browser.photos.filter { $0.id != "d.jpg" })
    #expect(browser.selectedIDs == ["a.jpg", "b.jpg"])
    #expect(browser.selection == "a.jpg")
    browser.move(by: 2, extending: true)
    #expect(browser.selectedIDs == ["a.jpg", "b.jpg", "c.arw"])
    browser.deselectAll()
    browser.alphabetical = false
    browser.replace(with: browser.photos)
    #expect(browser.selection == nil && browser.selectedIDs.isEmpty)
}

@Test @MainActor func gridSelectionRestrictsPreviewActionsToOnePhoto() {
    let browser = selectionBrowser()
    browser.select("c.arw", extending: true)
    browser.togglePreview()
    #expect(browser.isPreviewing && browser.selectedIDs == ["c.arw"])
    browser.selectAll()
    browser.deselectAll()
    browser.invertSelection()
    #expect(browser.selectedIDs == ["c.arw"])
    browser.move(by: 1, extending: true)
    #expect(browser.selectedIDs == ["d.jpg"])
    browser.exitPreview()
    browser.deselectAll()
    browser.startReview()
    #expect(browser.isPreviewing && browser.selectedIDs == ["b.jpg"])
}

@Test @MainActor func gridSelectionOnlySelectsVisiblePicksAndRemovesFormerMembers() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let storage = root.appendingPathComponent("library.json")
    let entries = ["one.jpg", "two.jpg", "three.jpg", "hidden.png"].map { name in
        let path = root.appendingPathComponent(name).path
        return FavoritePhotoEntry(id: path, primaryPath: path, companionPath: nil, displayName: name,
                                  isRaw: false, isRawJpegPair: false, totalBytes: 1, sourceFolder: root.path,
                                  groupLabel: nil, captureTimeIso: nil, telemetrySummary: "", rating: 0,
                                  colorLabel: .blue, addedAtIso: "")
    }
    try JSONEncoder().encode(entries).write(to: storage)
    let browser = LibraryBrowser(imports: FavoritePhotoLibrary(storageURL: storage))
    let photos = await PhotoLibraryIndex.load(imports: entries, recent: [], projectsRoot: root)
    browser.replace(with: photos)
    for index in [0, 2, 3] { try browser.togglePick(photos[index]) }
    browser.choose(.type("JPEG"))
    browser.selectPicks()
    #expect(browser.selectedIDs == [photos[0].id, photos[2].id])
    browser.choose(.picked)
    browser.selectAll()
    try browser.togglePick(photos[0])
    #expect(browser.selectedIDs == [photos[2].id, photos[3].id])
    #expect(browser.selection == photos[2].id)
    browser.choose(.type("JPEG"))
    try browser.togglePick(photos[2])
    browser.selectPicks()
    #expect(browser.selectedIDs.isEmpty && browser.selection == nil)
}

@Test func gridSelectionRemapsBothEndsWhenAProjectGainsAnImportedIdentity() {
    var selection = GridSelection()
    selection.primary = "source"
    selection.select("other", in: ["source", "other"], extending: true)
    selection.replaceID("source", with: "copy")
    selection.replaceID("other", with: "second")
    #expect(selection.ids == ["copy", "second"] && selection.primary == "second")
    selection.select("middle", in: ["copy", "middle", "second"], extending: true)
    #expect(selection.ids == ["copy", "middle"])
}
