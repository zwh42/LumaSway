import Foundation
import CoreImage

// A single, local pipe. No source metadata, credentials or temporary pixel files.
@main
enum Decode {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 4, let edge = Int(args[3]), (1...16384).contains(edge) else { exit(2) }
        let url = URL(fileURLWithPath: args[1])
        let image: CIImage?
        let kind: UInt32
        switch args[2] {
        case "apple-imageio":
            image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true])
            kind = 0
        case "auto", "apple-raw":
            if let raw = ApplePhotoSource.decodeRaw(url) {
                image = raw
                kind = 1
            } else if args[2] == "auto" {
                image = ApplePhotoSource.decodeEmbeddedPreview(url, maxEdge: edge)
                kind = 2
            } else { exit(3) }
        case "apple-embedded-preview":
            image = ApplePhotoSource.decodeEmbeddedPreview(url, maxEdge: edge)
            kind = 2
        default: exit(2)
        }
        guard let image else { exit(3) }
        let job = try ApplePhotoSource.LinearRenderJob(image: image)
        let width = Int(job.bounds.width), height = Int(job.bounds.height)
        guard width <= 150_000_000 / height else { exit(3) }
        var pixels = Data(count: job.rowBytes * height)
        pixels.withUnsafeMutableBytes { job.render(into: $0.baseAddress!) }
        let header: [UInt32] = [0x3141534c, UInt32(width), UInt32(height), kind]
        try header.withUnsafeBytes { try FileHandle.standardOutput.write(contentsOf: Data($0)) }
        try FileHandle.standardOutput.write(contentsOf: pixels)
    }
}
