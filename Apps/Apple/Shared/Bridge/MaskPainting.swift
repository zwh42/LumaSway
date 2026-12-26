import CLumaSway
import Foundation

extension RustSession {
    static func paintMask(width: Int, height: Int, rgba: CFData?, gray: UnsafeMutablePointer<UInt8>,
                          mark: [String: Any]) throws -> Bool {
        var error: UnsafeMutablePointer<CChar>?
        let json = String(decoding: try JSONSerialization.data(withJSONObject: mark), as: UTF8.self)
        let response = withExtendedLifetime(rgba) {
            lumasway_paint_mask(UInt32(width), UInt32(height), rgba.flatMap { CFDataGetBytePtr($0) }, gray, json, &error)
        }
        defer {
            if let response { lumasway_string_free(response) }
            if let error { lumasway_string_free(error) }
        }
        return response != nil
    }
}
