#if LUMASWAY_MAC_APP_STORE
import Foundation
@testable import LumaSwayCore
import Testing

@Test func storeFileAccessPersistsOnlySelectedPhotosAndFolders() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let folder = root.appendingPathComponent("shoot", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let photo = root.appendingPathComponent("selected.jpg")
    let inside = folder.appendingPathComponent("nested.jpg")
    let other = root.appendingPathComponent("other.jpg")
    for file in [photo, inside, other] { try Data("fixture".utf8).write(to: file) }
    let file = root.appendingPathComponent("private/Access.plist")
    await StoreFileAccess(file: file).remember([photo, folder])
    let reloaded = StoreFileAccess(file: file)
    await reloaded.restore([photo.path, inside.path, other.path])
    let saved = try PropertyListDecoder().decode([String: Data].self, from: Data(contentsOf: file))
    #expect(Set(saved.keys) == [photo.standardizedFileURL.path, folder.standardizedFileURL.path])
    #expect(try fm.contentsOfDirectory(atPath: folder.path) == ["nested.jpg"])
}

@Test func storeExportProtectsSourceAndProjectEvenThroughAliases() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let project = root.appendingPathComponent("edit.photoproj", isDirectory: true)
    try fm.createDirectory(at: project, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let input = root.appendingPathComponent("original.jpg")
    try Data("source".utf8).write(to: input)
    let alias = root.appendingPathComponent("link.jpg")
    let hardLink = root.appendingPathComponent("hard.jpg")
    let projectAlias = root.appendingPathComponent("project", isDirectory: true)
    try fm.createSymbolicLink(at: alias, withDestinationURL: input)
    try fm.linkItem(at: input, to: hardLink)
    try fm.createSymbolicLink(at: projectAlias, withDestinationURL: project)
    for output in [input, alias, hardLink, project, projectAlias.appendingPathComponent("manifest.json")] {
        #expect(!StoreExport.allows(output, project: project, originals: [input]))
    }
    #expect(StoreExport.allows(root.appendingPathComponent("edit.photoproj.jpg"), project: project, originals: [input]))
}

@Test func storeExportMatchesRustAndPreservesExistingFileOnFailure() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let source = root.appendingPathComponent("source.png")
    try RustSession.createDemoPhoto(at: source)
    let session = try RustSession.create(inputURL: source, projectDir: root.appendingPathComponent("edit.photoproj"))
    let output = root.appendingPathComponent("export.jpg")
    let direct = root.appendingPathComponent("direct.jpg")
    func render(_ url: URL) throws -> ExportReport {
        try session.export(to: url, format: "jpeg", colorSpace: "srgb", quality: 91, maxEdge: 240)
    }
    let report = try StoreExport.write(to: output, render: render)
    #expect(report.outPath == output.path)
    #expect(try render(direct).bytesWritten == report.bytesWritten)
    #expect(try Data(contentsOf: output) == Data(contentsOf: direct))
    let prior = Data("existing export".utf8)
    try prior.write(to: output)
    #expect(throws: CocoaError.self) {
        _ = try StoreExport.write(to: output) { staged in
            try Data("partial".utf8).write(to: staged)
            throw CocoaError(.fileWriteUnknown)
        }
    }
    #expect(try Data(contentsOf: output) == prior)
    _ = try StoreExport.write(to: output, render: render)
    #expect(try Data(contentsOf: output) == Data(contentsOf: direct))
}
#endif
