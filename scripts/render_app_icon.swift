// Run from the repository root on macOS. Pass --check to compare without writing.
import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let artwork = root.appendingPathComponent("assets/brand/slide")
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
          image.width == image.height, image.width >= 1024,
          [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
    else { throw IconError.invalidArtwork(url.path) }
    return image
}

func color(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

// One vector silhouette serves Finder list sizes and the luminance template
// that iOS tints. Coordinates refer to the 1254-pixel artwork, top left first.
func drawReduction(in c: CGContext, face: CGRect, monochrome: Bool) {
    let unit = 1254 / face.width
    let tiny = face.width < 20
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: face.minX, y: face.maxY)
    c.scaleBy(x: 1 / unit, y: -1 / unit)
    func gradient(_ colors: [Int], from start: CGPoint, to end: CGPoint) {
        let g = CGGradient(colorsSpace: space, colors: colors.map(color) as CFArray, locations: nil)!
        c.drawLinearGradient(g, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    func rounded(_ rect: CGRect, radius: CGFloat, fill: Int) {
        c.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        c.setFillColor(color(fill))
        c.fillPath()
    }

    gradient(monochrome ? [0x484848, 0x202020, 0x131313] : [0x45536b, 0x172335, 0x080f1d],
             from: .zero, to: CGPoint(x: 1070, y: 1190))
    // At 16/32 px the dash and the break before the picture each get a full row.
    let mark = monochrome ? CGRect(x: 89, y: 205, width: 254, height: 40)
        : CGRect(x: (tiny ? 1 : 2) * unit, y: (tiny ? 1 : 4) * unit,
                 width: (tiny ? 3 : 5) * unit, height: unit)
    rounded(mark, radius: mark.height / 2, fill: monochrome ? 0xc5c5c5 : 0xff6038)
    let window = monochrome ? CGRect(x: 55, y: 286, width: 1142, height: 674)
        : CGRect(x: unit, y: (tiny ? 3 : 6) * unit, width: 1254 - 2 * unit,
                 height: (tiny ? 6 : 14) * unit)
    let mask = CGPath(roundedRect: window, cornerWidth: 115, cornerHeight: 115, transform: nil)

    // Composite the sky and silhouettes before applying the window mask.
    // Separate antialiased clips would leave a bright sky seam under the ridge.
    c.saveGState()
    c.addPath(mask)
    c.clip()
    c.beginTransparencyLayer(auxiliaryInfo: nil)
    gradient(monochrome ? [0x444444, 0x848484, 0xbfbfbf] : [0x051935, 0x5074a2, 0xe2cebc],
             from: CGPoint(x: 0, y: 286), to: CGPoint(x: 0, y: 778))
    let radius: CGFloat = tiny ? 202 : 184
    c.setFillColor(color(monochrome ? 0xffffff : 0xfff3dc))
    c.fillEllipse(in: CGRect(x: 622 - radius, y: 629 - radius, width: radius * 2, height: radius * 2))

    // Mist on the distant ridge separates it from the near slope even without hue.
    c.saveGState()
    c.move(to: CGPoint(x: 445, y: 786))
    c.addCurve(to: CGPoint(x: 664, y: 737), control1: CGPoint(x: 528, y: 766),
               control2: CGPoint(x: 563, y: 763))
    c.addCurve(to: CGPoint(x: 812, y: 732), control1: CGPoint(x: 709, y: 733),
               control2: CGPoint(x: 728, y: 764))
    c.addCurve(to: CGPoint(x: 1051, y: 650), control1: CGPoint(x: 915, y: 688),
               control2: CGPoint(x: 929, y: 710))
    c.addCurve(to: CGPoint(x: 1214, y: 695), control1: CGPoint(x: 1077, y: 645),
               control2: CGPoint(x: 1135, y: 680))
    c.addLine(to: CGPoint(x: 1214, y: 985))
    c.addLine(to: CGPoint(x: 445, y: 985))
    c.closePath()
    c.clip()
    gradient(monochrome ? [0x494949, 0x989898] : [0x244268, 0xa5bbd9],
             from: CGPoint(x: 0, y: 650), to: CGPoint(x: 0, y: 947))
    c.restoreGState()
    c.move(to: CGPoint(x: 32, y: 705))
    c.addCurve(to: CGPoint(x: 182, y: 655), control1: CGPoint(x: 90, y: 695),
               control2: CGPoint(x: 151, y: 654))
    c.addCurve(to: CGPoint(x: 334, y: 717), control1: CGPoint(x: 207, y: 654),
               control2: CGPoint(x: 268, y: 704))
    c.addCurve(to: CGPoint(x: 760, y: 851), control1: CGPoint(x: 431, y: 737),
               control2: CGPoint(x: 545, y: 802))
    c.addCurve(to: CGPoint(x: 1214, y: 932), control1: CGPoint(x: 917, y: 884),
               control2: CGPoint(x: 1080, y: 913))
    c.addLine(to: CGPoint(x: 1214, y: 985))
    c.addLine(to: CGPoint(x: 32, y: 985))
    c.closePath()
    c.setFillColor(color(monochrome ? 0x090909 : 0x041328))
    c.fillPath()
    c.endTransparencyLayer()
    c.restoreGState()
    if monochrome {
        c.addPath(mask)
        c.setStrokeColor(color(0x636363))
        c.setLineWidth(8)
        c.strokePath()
        for y in [1048, 1088, 1128] {
            rounded(CGRect(x: 983, y: y, width: 174, height: 11), radius: 5.5, fill: 0x090909)
        }
    }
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

func render(_ source: CGImage?, size: Int, mac: Bool = false) throws -> Data {
    let format: CGImageAlphaInfo = mac ? .premultipliedLast : .noneSkipLast
    guard let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: 0, space: space, bitmapInfo: format.rawValue)
    else { throw IconError.cannotRender(size) }
    c.interpolationQuality = .none
    let scale = CGFloat(size) / 1024
    let inset: CGFloat = mac ? round(scale * 100) : 0
    let face = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: inset, dy: inset)
    let radius = face.width * (186 / 824)
    if mac {
        let mask = CGPath(roundedRect: face, cornerWidth: radius, cornerHeight: radius, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 20 * scale,
                    color: CGColor(gray: 0, alpha: 0.26))
        c.addPath(mask)
        c.setFillColor(color(0x29292a))
        c.fillPath()
        c.restoreGState()
        c.addPath(mask)
        c.clip()
    }
    if let source, size > 32 {
        c.draw(try resample(source, side: Int(face.width)), in: face)
    } else {
        drawReduction(in: c, face: face, monochrome: source == nil)
    }
    if mac {
        let w = max(0.6, 3.6 * scale)
        let edge = face.insetBy(dx: w / 2, dy: w / 2)
        c.addPath(CGPath(roundedRect: edge, cornerWidth: radius - w / 2, cornerHeight: radius - w / 2, transform: nil))
        c.setStrokeColor(CGColor(gray: 1, alpha: size <= 64 ? 0.24 : 0.16))
        c.setLineWidth(w)
        c.strokePath()
    }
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
            let data = try render(source, size: points * density, mac: true)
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
    let primary = try source("Dusk.png")
    let night = try source("DuskDark.png")
    let (icns, brand) = try macIcons(source: primary)
    let outputs: [(URL, Data)] = [
        (root.appendingPathComponent("Apps/Mac/Resources/AppIcon.icns"), icns),
        (root.appendingPathComponent("assets/brand/lumasway-icon.png"), brand),
        (mobile.appendingPathComponent("AppIcon.png"), try render(primary, size: 1024)),
        (mobile.appendingPathComponent("AppIconDark.png"), try render(night, size: 1024)),
        (mobile.appendingPathComponent("AppIconTinted.png"), try render(nil, size: 1024)),
        (root.appendingPathComponent("Apps/iOS/Release/site/favicon.png"), try render(primary, size: 64)),
        (root.appendingPathComponent("docs/guides/assets/studio/icon-128.png"), try render(primary, size: 128, mac: true))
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
