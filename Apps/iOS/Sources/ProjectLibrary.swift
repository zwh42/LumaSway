import CoreGraphics
import CoreTransferable
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension AppLanguage {
    func text(_ english: String, _ chinese: String) -> String { self == .zhCN ? chinese : english }
}

struct MobileProject: Identifiable, Sendable {
    var id: URL { directory }
    let directory: URL
    let name: String
    let modified: Date
    let thumbnail: URL
}

struct OpenProject: Sendable {
    let project: MobileProject
    let session: RustSession
    let inspection: SessionInspectEnvelope
    let frame: CGImage
}

struct PickedPhoto: Transferable, Sendable {
    let file: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
            let copy = temporary.appending(path: received.file.lastPathComponent)
            do {
                try FileManager.default.copyItem(at: received.file, to: copy)
                return Self(file: copy)
            } catch {
                try? FileManager.default.removeItem(at: temporary)
                throw error
            }
        }
    }
}

struct ProjectLibrary: Sendable {
    let root: URL

    static var application: Self {
        let root = URL.applicationSupportDirectory.appending(path: "LumaSway")
        return Self(root: root)
    }

    private var projects: URL { root.appending(path: "Projects") }
    private var thumbnails: URL { root.appending(path: "Thumbnails") }

    func list() throws -> [MobileProject] {
        try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
        let directories = try FileManager.default.contentsOfDirectory(
            at: projects, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )
        return directories.filter { $0.pathExtension == "photoproj" }
            .compactMap { try? summary(for: $0) }
            .sorted { $0.modified > $1.modified }
    }

    func create(from source: URL, recordTiming: ImportTiming? = nil) throws -> OpenProject {
        try Task.checkCancellation()
        let directory = projects.appending(path: "\(UUID().uuidString).photoproj", directoryHint: .isDirectory)
        do {
            let session = try AppleImageDecoder.open(input: source, project: directory, importing: true,
                                                     recordTiming: recordTiming)
                ?? RustSession.create(inputURL: source, projectDir: directory, portable: true)
            try Task.checkCancellation()
            let previewStarted = ContinuousClock.now
            let opened = try open(directory: directory, session: session)
            recordTiming?("first-preview", previewStarted.duration(to: .now))
            try Task.checkCancellation()
            let thumbnailStarted = ContinuousClock.now
            try? updateThumbnail(for: opened.project, with: opened.frame)
            recordTiming?("thumbnail", thumbnailStarted.duration(to: .now))
            return opened
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    func discardImport(_ project: MobileProject) {
        try? FileManager.default.removeItem(at: project.directory)
        try? FileManager.default.removeItem(at: project.thumbnail)
    }

    func open(project: MobileProject) throws -> OpenProject {
        let directory = project.directory
        let manifest = try readManifest(in: directory)
        let session = try AppleImageDecoder.open(input: directory.appending(path: manifest.originalPath),
                                                 project: directory, importing: false, decoder: manifest.decoder)
            ?? RustSession.open(projectDir: directory)
        return try open(directory: directory, session: session)
    }

    private func open(directory: URL, session: RustSession) throws -> OpenProject {
        let inspection = try session.inspect()
        let frame = try session.renderPreview(recipe: inspection.project.recipe, maxEdge: 1200)
        return OpenProject(project: try summary(for: directory), session: session, inspection: inspection, frame: frame)
    }

    private struct Manifest: Decodable {
        let originalPath: String
        let decoder: String
    }

    private func readManifest(in directory: URL) throws -> Manifest {
        try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: directory.appending(path: "manifest.json")))
    }

    private func summary(for directory: URL) throws -> MobileProject {
        let manifest = directory.appending(path: "manifest.json")
        let name = try readManifest(in: directory).originalPath
        let time = try manifest.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
        return MobileProject(
            directory: directory, name: URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent,
            modified: time, thumbnail: thumbnails.appending(path: directory.deletingPathExtension().lastPathComponent + ".jpg")
        )
    }

    func updateThumbnail(for project: MobileProject, with frame: CGImage) throws {
        try FileManager.default.createDirectory(at: thumbnails, withIntermediateDirectories: true)
        let width = max(1, Int(Double(frame.width) * min(1, 360 / Double(max(frame.width, frame.height)))))
        let height = max(1, Int(Double(frame.height) * min(1, 360 / Double(max(frame.width, frame.height)))))
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
        context?.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context?.makeImage() else { return }
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        if CGImageDestinationFinalize(output) { try (data as Data).write(to: project.thumbnail, options: .atomic) }
    }
}

actor ProjectOpener {
    let library: ProjectLibrary

    init(library: ProjectLibrary) { self.library = library }

    func importFile(_ url: URL, scoped: Bool, recordTiming: ImportTiming? = nil) throws -> OpenProject {
        try Task.checkCancellation()
        let accessed = scoped && url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        return try library.create(from: url, recordTiming: recordTiming)
    }

    func resume(_ project: MobileProject) throws -> OpenProject {
        try Task.checkCancellation()
        return try library.open(project: project)
    }

    func discardImport(_ project: MobileProject) {
        library.discardImport(project)
    }
}
