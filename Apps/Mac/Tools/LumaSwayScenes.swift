import Foundation

/// Private newline-delimited JSON protocol with the packaged Rust CLI.
/// Paths never appear in the process arguments or replies.
@main
enum LumaSwayScenes {
    private struct Request: Decodable {
        let primary: String
        let companion: String?
    }

    static func main() {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        do {
            while let line = readLine() {
                let request = try decoder.decode(Request.self, from: Data(line.utf8))
                let labels = LibrarySceneAnalyzer.analyze(
                    primary: URL(fileURLWithPath: request.primary),
                    companion: request.companion.map { URL(fileURLWithPath: $0) }
                )
                var reply = try encoder.encode(labels)
                reply.append(0x0A)
                try FileHandle.standardOutput.write(contentsOf: reply)
            }
        } catch {
            exit(1)
        }
    }
}
