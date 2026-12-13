import Foundation

@main
struct LumaSwayHDR {
    static func main() {
        let args = CommandLine.arguments
        guard args.count == 7, let quality = UInt8(args[6]) else { exit(2) }
        do {
            let data = try HDRGainMap.encode(base: URL(fileURLWithPath: args[1]), master: URL(fileURLWithPath: args[2]),
                                             format: args[4], colorSpace: args[5], quality: quality)
            try data.write(to: URL(fileURLWithPath: args[3]), options: .withoutOverwriting)
        } catch {
            FileHandle.standardError.write(Data("HDR gain map failed (\(error))\n".utf8))
            exit(1)
        }
    }
}
