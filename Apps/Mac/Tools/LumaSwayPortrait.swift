import CoreGraphics
import Foundation

/// One request per process. Only oriented working pixels cross the pipe.
@main
enum LumaSwayPortrait {
    static func main() {
        let args = CommandLine.arguments
        guard args.count == 4, let w = Int(args[2]), let h = Int(args[3]),
              (1...1600).contains(w), (1...1600).contains(h),
              let kind = ["people": VisionMask.people, "face": .face, "subject": .subject][args[1]],
              let bytes = try? FileHandle.standardInput.read(upToCount: w * h * 4 + 1)
        else { exit(1) }
        var data = bytes
        while data.count < w * h * 4 {
            guard let more = try? FileHandle.standardInput.read(upToCount: w * h * 4 - data.count),
                  !more.isEmpty else { exit(1) }
            data.append(more)
        }
        guard data.count == w * h * 4, let provider = CGDataProvider(data: data as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                  space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              let result = try? kind.generate(from: image), result.bytesPerRow == w,
              let coverage = result.dataProvider?.data, CFDataGetLength(coverage) == w * h else { exit(1) }
        FileHandle.standardOutput.write(coverage as Data)
    }
}
