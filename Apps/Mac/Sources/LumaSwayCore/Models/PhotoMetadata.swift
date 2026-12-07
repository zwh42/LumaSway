import Foundation
import ImageIO

enum ExifField: String, CaseIterable {
    case artist, copyright, description, dateTimeOriginal, make, model, lensModel, iso, exposureTime, fNumber, focalLength

    func label(_ language: AppLanguage) -> String {
        let zh = language == .zhCN
        switch self {
        case .artist: return zh ? "作者" : "Artist"
        case .copyright: return zh ? "版权" : "Copyright"
        case .description: return zh ? "照片说明" : "Description"
        case .dateTimeOriginal: return zh ? "拍摄时间" : "Capture time"
        case .make: return zh ? "相机厂商" : "Camera make"
        case .model: return zh ? "相机型号" : "Camera model"
        case .lensModel: return zh ? "镜头型号" : "Lens model"
        case .iso: return "ISO"
        case .exposureTime: return zh ? "曝光时间（秒）" : "Exposure time (s)"
        case .fNumber: return zh ? "光圈（ƒ）" : "Aperture (ƒ)"
        case .focalLength: return zh ? "焦距（mm）" : "Focal length (mm)"
        }
    }
}

struct PhotoMetadata: Sendable {
    let fields: [String: String]
    let details: [String: String]

    static func read(from url: URL) throws -> Self {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let iso = (exif[kCGImagePropertyExifISOSpeed] as? NSNumber) ?? (exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first
        let values: [ExifField: Any?] = [
            .artist: tiff[kCGImagePropertyTIFFArtist], .copyright: tiff[kCGImagePropertyTIFFCopyright],
            .description: tiff[kCGImagePropertyTIFFImageDescription], .make: tiff[kCGImagePropertyTIFFMake],
            .model: tiff[kCGImagePropertyTIFFModel], .lensModel: exif[kCGImagePropertyExifLensModel],
            .dateTimeOriginal: exif[kCGImagePropertyExifDateTimeOriginal], .iso: iso,
            .exposureTime: exif[kCGImagePropertyExifExposureTime], .fNumber: exif[kCGImagePropertyExifFNumber],
            .focalLength: exif[kCGImagePropertyExifFocalLength]
        ]
        var fields: [String: String] = [:]
        for (field, value) in values {
            fields[field.rawValue] = display(value)
        }
        // ImageIO can expose attribution only through its metadata tags when IFD0 is sparse.
        if let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) {
            for (field, key) in [(ExifField.artist, kCGImagePropertyTIFFArtist),
                                 (.copyright, kCGImagePropertyTIFFCopyright), (.description, kCGImagePropertyTIFFImageDescription)]
                where fields[field.rawValue] == nil {
                if let tag = CGImageMetadataCopyTagMatchingImageProperty(metadata, kCGImagePropertyTIFFDictionary, key) {
                    fields[field.rawValue] = tagText(tag)
                }
            }
        }
        var details: [String: String] = [:]
        for (group, dictionary) in [("TIFF", tiff), ("EXIF", exif), ("GPS", props[kCGImagePropertyGPSDictionary] as? [CFString: Any] ?? [:])] {
            for (key, value) in dictionary {
                details["\(group) · \(key)"] = display(value)
            }
        }
        return Self(fields: fields, details: details)
    }

    private static func tagText(_ tag: CGImageMetadataTag) -> String? {
        let value = CGImageMetadataTagCopyValue(tag)
        if let text = value as? String { return text }
        guard let items = value as? [CGImageMetadataTag] else { return nil }
        let texts = items.compactMap { CGImageMetadataTagCopyValue($0) as? String }
        switch CGImageMetadataTagGetType(tag) {
        case .alternateText: return texts.first
        default: return texts.isEmpty ? nil : texts.joined(separator: ", ")
        }
    }

    private static func display(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        if let numbers = value as? [NSNumber], numbers.count <= 16 {
            return numbers.map(\.stringValue).joined(separator: ", ")
        }
        return nil
    }
}
