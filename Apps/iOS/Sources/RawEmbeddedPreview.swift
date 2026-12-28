import CoreImage
import Foundation
import ImageIO

/// Reads the camera's embedded JPEG without invoking the RAW decoder.
enum RawEmbeddedPreview {
    private static let rafSignature = Array("FUJIFILMCCD-RAW ".utf8)

    struct Frame: Sendable {
        let image: CGImage
        let orientation: CGImagePropertyOrientation
    }

    static func open(_ url: URL) -> CIImage? {
        guard let preview = thumbnail(url, maxEdge: 1600) else { return nil }
        return CIImage(cgImage: preview.image).oriented(preview.orientation)
    }

    static func thumbnail(_ url: URL, maxEdge: Int) -> Frame? {
        guard let bytes = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        let candidates: [Candidate]
        if url.pathExtension.lowercased() == "cr3" {
            candidates = canonPreviews(bytes)
        } else {
            candidates = (TIFFDocument(bytes)?.previews() ?? rafPreviews(bytes)).sorted { $0.range.count > $1.range.count }
        }
        for candidate in candidates {
            let encoded = bytes.subdata(in: candidate.range)
            guard let source = CGImageSourceCreateWithData(encoded as CFData, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxEdge
                  ] as CFDictionary) else { continue }
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let orientation = properties?[kCGImagePropertyOrientation] == nil
                ? CGImagePropertyOrientation(rawValue: UInt32(candidate.orientation)) ?? .up : .up
            return Frame(image: thumbnail, orientation: orientation)
        }
        return nil
    }

    static func hasTruncatedPayload(_ file: URL) -> Bool {
        guard let bytes = try? Data(contentsOf: file, options: .alwaysMapped) else { return false }
        return hasTruncatedPayload(in: bytes)
    }

    /// Only reports truncation that the container declares. No RAW pixels are decoded here.
    static func hasTruncatedPayload(in bytes: Data) -> Bool {
        if bytes.prefix(16).elementsEqual(rafSignature) {
            // JPEG preview, metadata, and CFA data offsets and sizes in the RAF header.
            for field in [84, 92, 100] {
                guard let offset: UInt32 = read(bytes, field, littleEndian: false),
                      let length: UInt32 = read(bytes, field + 4, littleEndian: false) else { return true }
                if length > 0, Int(offset) > bytes.count - Int(length) { return true }
            }
            return false
        }
        if bytes.dropFirst(4).prefix(8).elementsEqual("ftypcrx ".utf8) {
            var truncated = false
            _ = boxes(in: bytes, range: 0..<bytes.count, onTruncation: { truncated = true })
            return truncated
        }
        return TIFFDocument(bytes, allowOlympus: true)?.hasTruncatedPayload() ?? false
    }

    private struct Candidate {
        let range: Range<Int>
        let orientation: Int32

        init?(_ bytes: Data, start: Int, size: Int, orientation: Int32) {
            guard size >= 4, size <= 32 * 1024 * 1024, start <= bytes.count - size,
                  bytes[start] == 0xff, bytes[start + 1] == 0xd8 else { return nil }
            range = start..<(start + size)
            self.orientation = orientation
        }
    }

    private static func rafPreviews(_ bytes: Data) -> [Candidate] {
        // RAF stores the JPEG offset and byte count as big-endian values in the file header.
        guard bytes.prefix(16).elementsEqual(rafSignature),
              let start: UInt32 = read(bytes, 84, littleEndian: false),
              let size: UInt32 = read(bytes, 88, littleEndian: false),
              let preview = Candidate(bytes, start: Int(start), size: Int(size), orientation: 1) else { return [] }
        return [preview]
    }

    // Canon CR3 stores the JPEG in a PRVW box within a vendor UUID box.
    // Layout reference: https://github.com/lclevy/canon_cr3#prvw-preview
    private static func canonPreviews(_ bytes: Data) -> [Candidate] {
        let previewUUID: [UInt8] = [0xea, 0xf4, 0x2b, 0x5e, 0x1c, 0x98, 0x4b, 0x88,
                                    0xb9, 0xfb, 0xb7, 0xdc, 0x40, 0x6e, 0x4d, 0x16]
        let roots = boxes(in: bytes, range: 0..<bytes.count)
        let orientation = roots.first(where: { $0.type == "moov" })
            .flatMap { canonOrientation(bytes, movie: $0) } ?? 1
        // Only accept a second JPEG track inside a declared media box. A malformed
        // PRVW must not be reinterpreted as a valid raw image track.
        var choices: [Candidate] = []
        if let range = CameraJPEG.range(in: bytes),
           roots.contains(where: { $0.type == "mdat" && $0.body.lowerBound <= range.lowerBound && range.upperBound <= $0.body.upperBound }),
           let track = Candidate(bytes, start: range.lowerBound, size: range.count, orientation: orientation) {
            choices.append(track)
        }
        guard let preview = roots.first(where: { $0.type == "uuid" && bytes[$0.body].starts(with: previewUUID) }),
              preview.body.count >= 24 else { return choices }
        let records = boxes(in: bytes, range: (preview.body.lowerBound + 24)..<preview.body.upperBound)
        guard let record = records.first(where: { $0.type == "PRVW" }), record.body.count >= 16,
              let length: UInt32 = read(bytes, record.body.lowerBound + 12, littleEndian: false),
              Int(length) <= record.body.count - 16 else { return choices }
        guard let image = Candidate(bytes, start: record.body.lowerBound + 16, size: Int(length), orientation: orientation)
        else { return choices }
        choices.append(image)
        return choices
    }

    private static func canonOrientation(_ bytes: Data, movie: Box) -> Int32? {
        let metadataUUID: [UInt8] = [0x85, 0xc0, 0xb6, 0x87, 0x82, 0x0f, 0x11, 0xe0,
                                     0x81, 0x11, 0xf4, 0xce, 0x46, 0x2b, 0x6a, 0x48]
        guard let metadata = boxes(in: bytes, range: movie.body)
            .first(where: { $0.type == "uuid" && bytes[$0.body].starts(with: metadataUUID) }),
              let exif = boxes(in: bytes, range: (metadata.body.lowerBound + 16)..<metadata.body.upperBound)
                .first(where: { $0.type == "CMT1" }), exif.body.count <= 64 * 1024 else { return nil }
        return TIFFDocument(bytes.subdata(in: exif.body))?.rootOrientation()
    }

    private struct Box {
        let type: String
        let body: Range<Int>
    }

    private static func boxes(in bytes: Data, range: Range<Int>, onTruncation: () -> Void = {}) -> [Box] {
        var offset = range.lowerBound
        var items = [Box]()
        while range.upperBound - offset >= 8, items.count < 128 {
            guard let shortSize: UInt32 = read(bytes, offset, littleEndian: false) else { break }
            var size = Int(shortSize)
            var header = 8
            if size == 1 {
                guard range.upperBound - offset >= 16,
                      let longSize: UInt64 = read(bytes, offset + 8, littleEndian: false),
                      longSize <= UInt64(range.upperBound - offset) else { onTruncation(); break }
                size = Int(longSize)
                header = 16
            } else if size == 0 {
                size = range.upperBound - offset
            }
            guard size >= header else { break }
            guard size <= range.upperBound - offset else { onTruncation(); break }
            let type = String(decoding: bytes[(offset + 4)..<(offset + 8)], as: UTF8.self)
            items.append(Box(type: type, body: (offset + header)..<(offset + size)))
            offset += size
        }
        return items
    }

    private struct TIFFDocument {
        let bytes: Data
        let littleEndian: Bool
        let root: Int

        init?(_ bytes: Data, allowOlympus: Bool = false) {
            guard bytes.count >= 8 else { return nil }
            switch bytes.prefix(2) {
            case Data([0x49, 0x49]): littleEndian = true
            case Data([0x4d, 0x4d]): littleEndian = false
            default: return nil
            }
            self.bytes = bytes
            let magic: UInt16 = RawEmbeddedPreview.read(bytes, 2, littleEndian: littleEndian) ?? 0
            let olympus = allowOlympus && (magic == 0x4f52 || magic == 0x5352)
            guard magic == 42 || olympus,
                  let first: UInt32 = RawEmbeddedPreview.read(bytes, 4, littleEndian: littleEndian) else { return nil }
            root = Int(first)
        }

        func hasTruncatedPayload() -> Bool {
            var remaining = [root]
            var seen = Set<Int>()
            // TIFF strip, tile, and embedded JPEG offset/length pairs.
            let rangeTags: [(UInt16, UInt16)] = [(0x0111, 0x0117), (0x0144, 0x0145), (0x0201, 0x0202)]
            while let offset = remaining.popLast(), seen.count < 64 {
                guard offset >= 8, seen.insert(offset).inserted else { continue }
                guard let count: UInt16 = read(offset) else { return true }
                guard count <= 1024 else { continue }
                let end = offset + 2 + 12 * Int(count)
                guard let next: UInt32 = read(end) else { return true }
                if next != 0 { remaining.append(Int(next)) }
                var fields: [UInt16: Int] = [:]
                for field in stride(from: offset + 2, to: end, by: 12) {
                    guard let tag: UInt16 = read(field) else { continue }
                    if tag == 0x014a {
                        remaining.append(contentsOf: children(field))
                    } else if rangeTags.contains(where: { $0.0 == tag || $0.1 == tag }) {
                        fields[tag] = field
                    }
                }
                for (offsetTag, lengthTag) in rangeTags {
                    guard let offsets = fields[offsetTag], let lengths = fields[lengthTag] else { continue }
                    if hasTruncatedRanges(offsets: offsets, lengths: lengths) { return true }
                }
            }
            return false
        }

        private struct RangeField {
            let start: Int
            let width: Int
            let count: Int
        }

        private func rangeField(_ field: Int) -> RangeField? {
            guard let type: UInt16 = read(field + 2), type == 3 || type == 4,
                  let count: UInt32 = read(field + 4), (1...16_384).contains(count) else { return nil }
            let width = type == 3 ? 2 : 4
            if Int(count) * width <= 4 {
                return RangeField(start: field + 8, width: width, count: Int(count))
            }
            guard let offset: UInt32 = read(field + 8) else { return nil }
            return RangeField(start: Int(offset), width: width, count: Int(count))
        }

        private func rangeValue(_ field: RangeField, at index: Int) -> Int? {
            let offset = field.start + field.width * index
            return field.width == 2
                ? (read(offset) as UInt16?).map(Int.init)
                : (read(offset) as UInt32?).map(Int.init)
        }

        private func hasTruncatedRanges(offsets offsetField: Int, lengths lengthField: Int) -> Bool {
            guard let offsets = rangeField(offsetField), let lengths = rangeField(lengthField),
                  offsets.count == lengths.count else { return false }
            if offsets.start > bytes.count - offsets.width * offsets.count ||
                lengths.start > bytes.count - lengths.width * lengths.count { return true }
            for index in 0..<offsets.count {
                if let offset = rangeValue(offsets, at: index), let length = rangeValue(lengths, at: index),
                   length > 0, offset > bytes.count - length { return true }
            }
            return false
        }

        func previews() -> [Candidate] {
            var remaining = [root]
            var seen = Set<Int>()
            var results = [Candidate]()
            var rootOrientation = 1
            while let offset = remaining.popLast(), seen.count < 64 {
                guard offset >= 8, seen.insert(offset).inserted,
                      let count: UInt16 = read(offset), count <= 1024 else { continue }
                var jpegStart: Int?
                var jpegSize: Int?
                var orientation: Int?
                for index in 0..<Int(count) {
                    let field = offset + 2 + 12 * index
                    guard let tag: UInt16 = read(field) else { break }
                    switch tag {
                    case 0x0112: orientation = scalar(field)
                    case 0x014a: remaining.append(contentsOf: children(field))
                    case 0x0201: jpegStart = scalar(field)
                    case 0x0202: jpegSize = scalar(field)
                    default: break
                    }
                }
                if offset == root, let orientation, (1...8).contains(orientation) {
                    rootOrientation = orientation
                }
                if let next: UInt32 = read(offset + 2 + 12 * Int(count)), next != 0 {
                    remaining.append(Int(next))
                }
                guard let start = jpegStart, let size = jpegSize else { continue }
                let inherited = orientation.flatMap { (1...8).contains($0) ? $0 : nil } ?? rootOrientation
                if let candidate = Candidate(bytes, start: start, size: size, orientation: Int32(inherited)) {
                    results.append(candidate)
                }
            }
            return results
        }

        func rootOrientation() -> Int32? {
            guard root >= 8, let count: UInt16 = read(root), count <= 1024 else { return nil }
            for index in 0..<Int(count) {
                let field = root + 2 + 12 * index
                guard let tag: UInt16 = read(field) else { return nil }
                if tag == 0x0112, let orientation = scalar(field), (1...8).contains(orientation) {
                    return Int32(orientation)
                }
            }
            return nil
        }

        private func scalar(_ field: Int) -> Int? {
            guard let type: UInt16 = read(field + 2), let count: UInt32 = read(field + 4), count == 1 else { return nil }
            switch type {
            case 3: return (read(field + 8) as UInt16?).map(Int.init)
            case 4, 13: return (read(field + 8) as UInt32?).map(Int.init)
            default: return nil
            }
        }

        private func children(_ field: Int) -> [Int] {
            guard let type: UInt16 = read(field + 2), type == 4 || type == 13,
                  let count: UInt32 = read(field + 4), (1...64).contains(count),
                  let value: UInt32 = read(field + 8) else { return [] }
            if count == 1 { return [Int(value)] }
            return (0..<Int(count)).compactMap { index in
                (read(Int(value) + 4 * index) as UInt32?).map(Int.init)
            }
        }

        private func read<T: FixedWidthInteger>(_ offset: Int) -> T? {
            RawEmbeddedPreview.read(bytes, offset, littleEndian: littleEndian)
        }
    }

    private static func read<T: FixedWidthInteger>(_ data: Data, _ offset: Int, littleEndian: Bool) -> T? {
        guard offset >= 0, offset <= data.count - MemoryLayout<T>.size else { return nil }
        let value = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: T.self) }
        return littleEndian ? T(littleEndian: value) : T(bigEndian: value)
    }
}
