import CryptoKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit

enum ProjectTransferError: Error {
    case needsPortableCopy
    case invalidPackage
    case checksumMismatch
    case rawDecoderUnavailable
    case embeddedPreviewUnavailable

    func message(in language: AppLanguage) -> String {
        switch self {
        case .needsPortableCopy:
            language.text("Choose a portable project that includes its original photo.",
                          "请选择包含原片的可携带项目。")
        case .invalidPackage:
            language.text("The project package is incomplete or uses an unsupported format.",
                          "项目包不完整或使用了不受支持的格式。")
        case .checksumMismatch:
            language.text("A photo, LUT, or mask in the project failed its integrity check.",
                          "项目中的原片、LUT 或蒙版未通过完整性校验。")
        case .rawDecoderUnavailable:
            language.text("This iOS version can’t decode the project’s RAW original. Open the project on a device that supports this RAW format.",
                          "当前 iOS 版本无法解码这个项目的 RAW 原片。请在支持该 RAW 格式的设备上打开项目。")
        case .embeddedPreviewUnavailable:
            language.text("This RAW file has no readable camera preview.", "这份 RAW 原片没有可读取的相机内嵌预览。")
        }
    }
}

enum PortableProject {
    static let supportedVersions: ClosedRange<UInt32> = 1...3
    static let contentType = UTType(exportedAs: "com.lumasway.photoproj", conformingTo: .package)
    static let stagingRoot: URL = {
        let root = URL.temporaryDirectory.appending(path: "LumaSway Project Copies", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: root)
        return root
    }()

    static func isProjectURL(_ url: URL) -> Bool {
        url.isFileURL && url.pathExtension.caseInsensitiveCompare("photoproj") == .orderedSame
    }

    private struct Manifest: Decodable {
        let formatVersion: UInt32
        let portable: Bool
        let originalPath: String
        let originalSha256: String
        let currentRevision: UInt64
        let recipe: EditRecipe
        let undoStack: [UInt64]
        let redoStack: [EditRecipe]
        let luts: [LutRecord]
        let masks: [MaskRecord]?
    }

    private struct Inventory {
        let luts: Set<String>
        let masks: Set<String>

        init(_ manifest: Manifest) throws {
            let maskRecords = manifest.masks ?? []
            luts = Set(manifest.luts.map(\.sha256))
            masks = Set(maskRecords.map(\.sha256))
            guard luts.count == manifest.luts.count, masks.count == maskRecords.count else {
                throw ProjectTransferError.invalidPackage
            }
        }

        func validate(_ recipe: EditRecipe) throws {
            if let lut = recipe.lookLut, !luts.contains(lut.sha256) {
                throw ProjectTransferError.invalidPackage
            }
            if let mask = recipe.lookMask, !masks.contains(mask.sha256) {
                throw ProjectTransferError.invalidPackage
            }
        }
    }

    static func copy(from source: URL, to destination: URL) throws {
        try Task.checkCancellation()
        let files = FileManager.default
        try requireDirectory(source)
        let manifestURL = try requireFile(source.appending(path: "manifest.json"))
        let manifestBytes = try Data(contentsOf: manifestURL)
        let manifest = try JSONDecoder().decode(Manifest.self, from: manifestBytes)
        guard manifest.portable else { throw ProjectTransferError.needsPortableCopy }
        guard supportedVersions.contains(manifest.formatVersion), manifest.undoStack.allSatisfy({ $0 < manifest.currentRevision }) else {
            throw ProjectTransferError.invalidPackage
        }
        let assets = source.appending(path: "assets")
        let original = try originalFile(in: source, relativePath: manifest.originalPath)
        let inventory = try Inventory(manifest)
        try inventory.validate(manifest.recipe)
        for recipe in manifest.redoStack { try inventory.validate(recipe) }

        try files.createDirectory(at: destination, withIntermediateDirectories: true)
        let destinationAssets = destination.appending(path: "assets")
        let destinationOriginals = destinationAssets.appending(path: "original")
        try files.createDirectory(at: destinationOriginals, withIntermediateDirectories: true)
        try copyVerifiedFile(from: original, to: destinationOriginals.appending(path: original.lastPathComponent),
                             digest: manifest.originalSha256)
        try copyAssets(manifest.luts.map { ($0.sha256, $0.relativePath) }, folder: "luts",
                       extensions: LookFile.lut.extensions, from: assets, to: destinationAssets)
        try copyAssets((manifest.masks ?? []).map { ($0.sha256, $0.relativePath) }, folder: "masks",
                       extensions: ["png"], from: assets, to: destinationAssets)
        try copyHistory(from: source.appending(path: "history"), to: destination.appending(path: "history"),
                        manifest: manifest, inventory: inventory)
        try Task.checkCancellation()
        try manifestBytes.write(to: destination.appending(path: "manifest.json"))
    }

    private static func copyAssets(_ records: [(String, String)], folder: String, extensions: [String],
                                   from source: URL, to destination: URL) throws {
        let input = source.appending(path: folder)
        let output = destination.appending(path: folder)
        if !records.isEmpty { try requireDirectory(input) }
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for (digest, path) in records {
            guard isDigest(digest),
                  let suffix = extensions.first(where: { path == "assets/\(folder)/\(digest).\($0)" }) else {
                throw ProjectTransferError.invalidPackage
            }
            let name = "\(digest).\(suffix)"
            try copyVerifiedFile(from: input.appending(path: name), to: output.appending(path: name), digest: digest)
        }
    }

    static func copyOriginal(from project: URL, relativePath: String, digest: String, into directory: URL) throws -> URL {
        try requireDirectory(project)
        let source = try originalFile(in: project, relativePath: relativePath)
        let destination = directory.appending(path: source.lastPathComponent)
        try copyVerifiedFile(from: source, to: destination, digest: digest)
        return destination
    }

    static func originalFile(in project: URL, relativePath: String) throws -> URL {
        let components = relativePath.components(separatedBy: "/")
        guard components.count == 3, components[0] == "assets", components[1] == "original",
              !components[2].isEmpty, components[2] != ".", components[2] != "..",
              !components[2].contains("\\"), !components[2].contains("\0") else {
            throw ProjectTransferError.invalidPackage
        }
        let assets = project.appending(path: "assets")
        let originals = assets.appending(path: "original")
        try requireDirectory(assets)
        try requireDirectory(originals)
        return try requireFile(originals.appending(path: components[2]))
    }

    private static func copyHistory(from source: URL, to destination: URL, manifest: Manifest,
                                    inventory: Inventory) throws {
        try requireDirectory(source)
        let files = FileManager.default
        try files.createDirectory(at: destination, withIntermediateDirectories: true)
        let decoder = JSONDecoder()
        for revision in 0...manifest.currentRevision {
            try Task.checkCancellation()
            let number = String(revision)
            let padding = String(repeating: "0", count: max(0, 6 - number.count))
            let name = "rev-\(padding)\(number).json"
            let validated = try requireFile(source.appending(path: name))
            let bytes = try Data(contentsOf: validated)
            let record = try decoder.decode(RevisionRecord.self, from: bytes)
            guard record.revision == revision,
                  record.parentRevision == (revision == 0 ? nil : revision - 1),
                  revision < manifest.currentRevision || record.recipe == manifest.recipe else {
                throw ProjectTransferError.invalidPackage
            }
            try inventory.validate(record.recipe)
            try bytes.write(to: destination.appending(path: name))
        }
    }

    private static func copyVerifiedFile(from source: URL, to destination: URL, digest: String) throws {
        guard isDigest(digest) else { throw ProjectTransferError.invalidPackage }
        try Task.checkCancellation()
        try FileManager.default.copyItem(at: requireFile(source), to: destination)
        let file = try FileHandle(forReadingFrom: requireFile(destination))
        defer { try? file.close() }
        var hash = SHA256()
        while let bytes = try file.read(upToCount: 1024 * 1024), !bytes.isEmpty {
            try Task.checkCancellation()
            hash.update(data: bytes)
        }
        let actual = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard actual == digest else { throw ProjectTransferError.checksumMismatch }
    }

    static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func requireDirectory(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw ProjectTransferError.invalidPackage
        }
    }

    private static func requireFile(_ url: URL) throws -> URL {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw ProjectTransferError.invalidPackage
        }
        return url
    }
}

struct FileCopyPicker: UIViewControllerRepresentable {
    let file: URL
    var onSaved: ((String) -> Void)?
    let onDismiss: () -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(picker: self) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let picker: FileCopyPicker

        init(picker: FileCopyPicker) { self.picker = picker }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let name = urls.first?.lastPathComponent { picker.onSaved?(name) }
            picker.onDismiss()
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { picker.onDismiss() }
    }
}
