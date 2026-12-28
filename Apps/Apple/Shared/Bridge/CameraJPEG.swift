import CLumaSway
import Foundation

/// The shared ingest parser only borrows the prefix. Keep offsets relative to the original file.
enum CameraJPEG {
    static let limit = 16 * 1024 * 1024

    static func range(in data: Data) -> Range<Int>? {
        let size = min(data.count, limit)
        let result = data.withUnsafeBytes { bytes in
            lumasway_ingest_embedded_jpeg_range(bytes.bindMemory(to: UInt8.self).baseAddress, size)
        }
        guard result.offset > 0, result.offset <= size, result.len > 0,
              result.len <= size - result.offset else { return nil }
        return result.offset..<(result.offset + result.len)
    }
}
