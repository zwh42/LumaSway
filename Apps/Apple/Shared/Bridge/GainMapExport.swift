import Foundation

extension RustSession {
    /// An app export is staged by the save panel workflow before publication.
    /// The App Store build uses this in-process path without executing helpers.
    func exportGainMap(to output: URL, format: String, colorSpace: String,
                       quality: UInt8, maxEdge: UInt32) throws -> ExportReport {
        let fm = FileManager.default
        let info = try inspect(includeStats: false).project
        guard StoreExport.allows(output, project: URL(fileURLWithPath: info.projectPath),
                                 originals: [URL(fileURLWithPath: info.originalPath)])
        else { throw HDRGainMap.Failure.invalidInput }
        let temp = fm.temporaryDirectory.appending(path: "LumaSway-HDR-\(UUID())", directoryHint: .isDirectory)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: temp) }
        let base = temp.appending(path: "base.tif")
        let master = temp.appending(path: "master.tif")
        let report = try export(to: base, format: "tiff16", colorSpace: colorSpace,
                                quality: quality, maxEdge: maxEdge, checkingCancellation: true)
        _ = try export(to: master, format: "tiff32", colorSpace: colorSpace,
                       quality: quality, maxEdge: maxEdge, checkingCancellation: true)
        let current = try inspect(includeStats: false).project
        guard current.currentRevision == info.currentRevision, current.recipe == info.recipe
        else { throw HDRGainMap.Failure.changedRevision }
        let data = try HDRGainMap.encode(base: base, master: master, format: format,
                                        colorSpace: colorSpace, quality: quality)
        try Task.checkCancellation()
        try data.write(to: output, options: .withoutOverwriting)
        return ExportReport(outPath: output.path, format: format, width: report.width,
                            height: report.height, colorSpace: colorSpace, bytesWritten: UInt64(data.count))
    }
}
