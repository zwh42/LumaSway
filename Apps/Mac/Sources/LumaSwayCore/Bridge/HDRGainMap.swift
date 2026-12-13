import CoreImage
import Foundation
import ImageIO

/// Both inputs come from the Rust renderer. Never infer highlights from an SDR thumbnail.
enum HDRGainMap {
    enum Failure: Error { case invalidInput, noHeadroom, encoding, verification, changedRevision }

    static func peak(_ image: CIImage, context: CIContext, space: CGColorSpace) -> Float {
        let sample = image.applyingFilter("CIAreaMaximum", parameters: [
            kCIInputExtentKey: CIVector(cgRect: image.extent)
        ])
        var pixel = [Float](repeating: 0, count: 4)
        context.render(sample, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBAf, colorSpace: space)
        return pixel.prefix(3).max() ?? 0
    }

    static func encode(base: URL, master: URL, format: String, colorSpace: String, quality: UInt8) throws -> Data {
        let p3 = colorSpace == "display-p3"
        guard ["jpeg-hdr", "heic-hdr"].contains(format), p3 || colorSpace == "srgb",
              (1...100).contains(quality),
              let output = CGColorSpace(name: p3 ? CGColorSpace.displayP3 : CGColorSpace.sRGB),
              let linear = CGColorSpace(name: p3 ? CGColorSpace.extendedLinearDisplayP3 : CGColorSpace.extendedLinearSRGB),
              let sdr = CIImage(contentsOf: base, options: [.colorSpace: output]),
              let hdr = CIImage(contentsOf: master, options: [.colorSpace: linear]),
              sdr.extent == hdr.extent else { throw Failure.invalidInput }
        let context = CIContext(options: [.workingFormat: CIFormat.RGBAf, .workingColorSpace: linear, .cacheIntermediates: false])
        let headroom = peak(hdr, context: context, space: linear)
        guard headroom.isFinite, headroom > 1.01 else { throw Failure.noHeadroom }
        let options: [CIImageRepresentationOption: Any] = [
            .hdrImage: hdr, .hdrGainMapAsRGB: true,
            CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): Double(quality) / 100
        ]
        let data: Data?
        if format == "heic-hdr" {
            data = context.heifRepresentation(of: sdr, format: .RGBA8, colorSpace: output, options: options)
        } else {
            data = context.jpegRepresentation(of: sdr, colorSpace: output, options: options)
        }
        guard let data else { throw Failure.encoding }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              [kCGImageAuxiliaryDataTypeISOGainMap, kCGImageAuxiliaryDataTypeHDRGainMap].contains(where: {
                  CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, $0) != nil
              }),
              let decoded = CIImage(data: data, options: [.expandToHDR: true]),
              decoded.extent == hdr.extent, peak(decoded, context: context, space: linear) > 1.01
        else { throw Failure.verification }
        return data
    }
}
