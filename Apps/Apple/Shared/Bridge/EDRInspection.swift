import CoreImage
import ImageIO
import Foundation

struct EDRFrame: Sendable {
    let image: CGImage
    let base: CGImage
    let peak: Float
    let revision: UInt64
}

/// Keep the full precision source local to this job. The resulting image owns
/// its own RGBA half-float pixels after the temporary TIFF has gone away.
actor EDRInspection {
    static let shared = EDRInspection()

    func render(session: RustSession, revision: UInt64,
                temporaryRoot: URL = FileManager.default.temporaryDirectory) throws -> EDRFrame {
        try Task.checkCancellation()
        let folder = temporaryRoot.appending(path: "LumaSway-EDR-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "frame.tif")
        guard try session.inspect(includeStats: false).project.currentRevision == revision
        else { throw HDRGainMap.Failure.changedRevision }
        _ = try session.export(to: file, format: "tiff32", colorSpace: "display-p3",
                               quality: 92, maxEdge: 1440, checkingCancellation: true)
        try Task.checkCancellation()
        guard try session.inspect(includeStats: false).project.currentRevision == revision
        else { throw HDRGainMap.Failure.changedRevision }
        guard let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3),
              let master = CIImage(contentsOf: file, options: [.colorSpace: space])
        else { throw HDRGainMap.Failure.invalidInput }
        let context = CIContext(options: [.workingFormat: CIFormat.RGBAf, .workingColorSpace: space,
                                          .cacheIntermediates: false])
        let peak = HDRGainMap.peak(master, context: context, space: space)
        guard peak.isFinite, peak > 1.01 else { throw HDRGainMap.Failure.noHeadroom }
        try Task.checkCancellation()
        guard let pixels = context.createCGImage(master, from: master.extent, format: .RGBAh,
                                                  colorSpace: space, deferred: false),
              let image = CGImageCreateCopyWithContentHeadroom(peak, pixels)
        else { throw HDRGainMap.Failure.invalidInput }
        try Task.checkCancellation()
        // Render the saved SDR output independently, rather than relying on
        // the system display mapping to approximate the SDR export.
        let sdr = folder.appending(path: "base.tif")
        _ = try session.export(to: sdr, format: "tiff16", colorSpace: "display-p3",
                               quality: 92, maxEdge: 1440, checkingCancellation: true)
        try Task.checkCancellation()
        guard try session.inspect(includeStats: false).project.currentRevision == revision
        else { throw HDRGainMap.Failure.changedRevision }
        guard let source = CGImageSourceCreateWithData(try Data(contentsOf: sdr) as CFData, nil),
              let base = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == base.width, image.height == base.height
        else { throw HDRGainMap.Failure.invalidInput }
        return EDRFrame(image: image, base: base, peak: peak, revision: revision)
    }
}
