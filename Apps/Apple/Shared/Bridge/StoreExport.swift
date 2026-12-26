import Foundation

/// The save panel grants the destination file, not its parent directory.
/// Render completely before replacing a previously exported image.
enum StoreExport {
    static func allows(_ output: URL, project: URL, originals: [URL]) -> Bool {
        guard output.isFileURL else { return false }
        // Foundation won't resolve symlinks in a path whose final file does
        // not exist yet. Resolve the existing parent separately for new exports.
        let target = output.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(output.lastPathComponent, isDirectory: false)
            .resolvingSymlinksInPath().standardizedFileURL
        let root = project.resolvingSymlinksInPath().standardizedFileURL.path
        guard target.path != root, !target.path.hasPrefix(root + "/") else { return false }
        let id = try? target.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        for original in originals {
            if original.resolvingSymlinksInPath().standardizedFileURL.path == target.path { return false }
            if let id, let sourceID = try? original.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
               id.isEqual(sourceID) { return false }
        }
        return true
    }

    static func write(to output: URL, render: (URL) throws -> ExportReport) throws -> ExportReport {
        let manager = FileManager.default
        let working = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                      appropriateFor: output, create: true)
        defer { try? manager.removeItem(at: working) }
        let staged = working.appendingPathComponent(output.lastPathComponent, isDirectory: false)
        let result = try render(staged)
        if manager.fileExists(atPath: output.path) {
            _ = try manager.replaceItemAt(output, withItemAt: staged)
        } else {
            try manager.moveItem(at: staged, to: output)
        }
        return ExportReport(outPath: output.path, format: result.format, width: result.width, height: result.height,
                            colorSpace: result.colorSpace, bytesWritten: result.bytesWritten)
    }
}
