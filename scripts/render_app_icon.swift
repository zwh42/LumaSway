// Run from the repository root on macOS. Pass --check to compare without writing.
import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let artwork = root.appendingPathComponent("assets/brand/camera")
let mobile = root.appendingPathComponent("Apps/iOS/Resources/Assets.xcassets/AppIcon.appiconset")
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let fm = FileManager.default

enum IconError: Error {
    case invalidArtwork(String)
    case cannotRender(Int)
    case cannotEncode(String)
    case failedToPack(Int32)
    case outdatedResource(String)
}

func source(_ filename: String) throws -> CGImage {
    let url = artwork.appendingPathComponent(filename)
    guard let file = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(file, 0, nil),
          image.width == 1254, image.height == 1254,
          [.first, .last, .premultipliedFirst, .premultipliedLast].contains(image.alphaInfo)
    else { throw IconError.invalidArtwork(url.path) }
    return image
}

// Resample directly from the full-size artwork to the face's final pixel grid.
// Using the context's default reductions noticeably softened the 128 px rim.
func resample(_ image: CGImage, side: Int) throws -> CGImage {
    let format = vImage_CGImageFormat(bitsPerComponent: 8, bitsPerPixel: 32,
                                     colorSpace: Unmanaged.passUnretained(space),
                                     bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                     version: 0, decode: nil, renderingIntent: .defaultIntent)
    var pixels = try vImage_Buffer(cgImage: image, format: format)
    defer { pixels.free() }
    var result = try vImage_Buffer(width: side, height: side, bitsPerPixel: 32)
    defer { result.free() }
    let code = vImageScale_ARGB8888(&pixels, &result, nil, vImage_Flags(kvImageHighQualityResampling))
    guard code == kvImageNoError else { throw IconError.cannotRender(side) }
    return try result.createCGImage(format: format)
}

func png(_ image: CGImage) throws -> Data {
    let bytes = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
    else { throw IconError.cannotEncode("PNG") }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { throw IconError.cannotEncode("PNG") }
    return bytes as Data
}

enum Appearance {
    case mac, standard, dark, tinted
}

func render(_ source: CGImage, size: Int, appearance: Appearance = .standard) throws -> Data {
    let mac = appearance == .mac
    let tinted = appearance == .tinted
    let format: CGImageAlphaInfo = mac ? .premultipliedLast : (tinted ? .none : .noneSkipLast)
    let outputSpace = tinted ? CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)! : space
    guard let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: 0, space: outputSpace, bitmapInfo: format.rawValue)
    else { throw IconError.cannotRender(size) }

    // Both masters use the same off-centre glass bounds, in top-left image coordinates.
    // Fit that outline to the Dock grid. Let the iOS system mask cut just inside the rim.
    let glass = CGRect(x: 36, y: 63, width: 1172, height: 1144)
    let crop = mac ? glass : glass.insetBy(dx: 14, dy: 14)
    guard let image = source.cropping(to: crop) else { throw IconError.cannotRender(size) }
    let scale = CGFloat(size) / 1024
    let inset: CGFloat = mac ? round(scale * 100) : 0
    let canvas = CGRect(x: 0, y: 0, width: size, height: size)
    let face = canvas.insetBy(dx: inset, dy: inset)
    if mac {
        // Cast the shadow from the actual alpha edge, without a second rounded frame.
        c.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 20 * scale,
                    color: CGColor(gray: 0, alpha: 0.26))
    } else {
        let backing = appearance == .standard
            ? CGColor(srgbRed: 0.68, green: 0.82, blue: 0.93, alpha: 1)
            : CGColor(srgbRed: 0.03, green: 0.07, blue: 0.14, alpha: 1)
        c.setFillColor(backing)
        c.fill(canvas)
    }
    c.interpolationQuality = .none
    c.draw(try resample(image, side: Int(face.width)), in: face)
    guard let result = c.makeImage() else { throw IconError.cannotRender(size) }
    return try png(result)
}

// Build the complete iconset before replacing either product resource.
func macIcons(source: CGImage) throws -> (icns: Data, brand: Data) {
    let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let folder = scratch.appendingPathComponent("AppIcon.iconset")
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: scratch) }
    for points in [16, 32, 128, 256, 512] {
        for density in 1...2 {
            let data = try render(source, size: points * density, appearance: .mac)
            let name = "icon_\(points)x\(points)" + (density == 2 ? "@2x" : "") + ".png"
            try data.write(to: folder.appendingPathComponent(name))
        }
    }
    let packed = scratch.appendingPathComponent("AppIcon.icns")
    let utility = Process()
    utility.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    utility.arguments = ["-c", "icns", folder.path, "-o", packed.path]
    try utility.run()
    utility.waitUntilExit()
    guard utility.terminationStatus == 0 else { throw IconError.failedToPack(utility.terminationStatus) }
    return try (Data(contentsOf: packed), Data(contentsOf: folder.appendingPathComponent("icon_512x512@2x.png")))
}

func exportIcons(check: Bool) throws {
    let primary = try source("Camera.png")
    let night = try source("CameraDark.png")
    let (icns, brand) = try macIcons(source: primary)
    let outputs: [(URL, Data)] = [
        (root.appendingPathComponent("Apps/Mac/Resources/AppIcon.icns"), icns),
        (root.appendingPathComponent("assets/brand/lumasway-icon.png"), brand),
        (mobile.appendingPathComponent("AppIcon.png"), try render(primary, size: 1024)),
        (mobile.appendingPathComponent("AppIconDark.png"), try render(night, size: 1024, appearance: .dark)),
        (mobile.appendingPathComponent("AppIconTinted.png"), try render(night, size: 1024, appearance: .tinted)),
        (root.appendingPathComponent("Apps/iOS/Release/site/favicon.png"), try render(primary, size: 64)),
        (root.appendingPathComponent("docs/guides/assets/studio/icon-128.png"), try render(primary, size: 128, appearance: .mac))
    ]
    for (url, data) in outputs {
        if check {
            guard try Data(contentsOf: url) == data else { throw IconError.outdatedResource(url.path) }
        } else {
            try data.write(to: url, options: .atomic)
        }
    }
    print("\(check ? "Verified" : "Rendered") \(outputs.count) LumaSway icon resources.")
}

let arguments = CommandLine.arguments.dropFirst()
guard arguments.isEmpty || arguments.elementsEqual(["--check"]) else {
    FileHandle.standardError.write(Data("Usage: swift scripts/render_app_icon.swift [--check]\n".utf8))
    exit(64)
}
do {
    try exportIcons(check: !arguments.isEmpty)
} catch {
    FileHandle.standardError.write(Data("Icon export failed: \(error)\n".utf8))
    exit(1)
}
