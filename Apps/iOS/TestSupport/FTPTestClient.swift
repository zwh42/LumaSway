import Darwin
import Foundation

final class FTPTestClient {
    enum Failure: Error {
        case invalidAddress
        case socket
        case malformedReply(String)
    }

    private let descriptor: Int32
    private let host: String

    init(host: String = "127.0.0.1", port: UInt16) throws {
        var address = in_addr()
        guard inet_pton(AF_INET, host, &address) == 1 else { throw Failure.invalidAddress }
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure.socket }
        var timeout = timeval(tv_sec: 10, tv_usec: 0)
        var suppressSIGPIPE: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &suppressSIGPIPE, socklen_t(MemoryLayout<Int32>.size))
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_port = port.bigEndian
        target.sin_addr = address
        let result = withUnsafePointer(to: &target) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else {
            Darwin.close(descriptor)
            throw Failure.socket
        }
        self.descriptor = descriptor
        self.host = host
    }

    deinit { Darwin.close(descriptor) }

    func send(_ command: String) throws {
        try write(Data((command + "\r\n").utf8))
    }

    func signIn(username: String, password: String) throws {
        try send("USER \(username)")
        try expect("331")
        try send("PASS \(password)")
        try expect("230")
        try send("TYPE I")
        try expect("200")
    }

    func sendFile(_ source: URL) throws {
        let file = try FileHandle(forReadingFrom: source)
        defer { try? file.close() }
        while let bytes = try file.read(upToCount: 128 * 1024), !bytes.isEmpty {
            try write(bytes)
        }
    }

    func store(_ file: URL, name: String, extendedPassive: Bool) throws {
        let data = try dataChannel(extended: extendedPassive)
        try send("STOR \(name)")
        try expect("150")
        try data.sendFile(file)
        data.finishSending()
        try expect("226")
    }

    func finishSending() { shutdown(descriptor, SHUT_WR) }

    @discardableResult
    func expect(_ code: String) throws -> String {
        var line: [UInt8] = []
        while line.count < 1024 {
            var byte: UInt8 = 0
            guard read(descriptor, &byte, 1) == 1 else { throw Failure.socket }
            if byte == 10 { break }
            line.append(byte)
        }
        let reply = String(decoding: line, as: UTF8.self)
        guard reply.hasPrefix(code + " ") else { throw Failure.malformedReply(reply) }
        return reply
    }

    func dataChannel(extended: Bool) throws -> FTPTestClient {
        try send(extended ? "EPSV" : "PASV")
        let reply = try expect(extended ? "229" : "227")
        guard let start = reply.firstIndex(of: "("), let end = reply.firstIndex(of: ")") else {
            throw Failure.malformedReply(reply)
        }
        let fields = reply[reply.index(after: start)..<end]
        if extended, let port = fields.split(separator: "|").first.flatMap({ UInt16($0) }) {
            return try FTPTestClient(host: host, port: port)
        }
        let parts = fields.split(separator: ",").compactMap { UInt8($0) }
        guard parts.count == 6 else { throw Failure.malformedReply(reply) }
        return try FTPTestClient(host: host, port: UInt16(parts[4]) * 256 + UInt16(parts[5]))
    }

    private func write(_ data: Data) throws {
        try data.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let sent = Darwin.write(descriptor, base.advanced(by: offset), buffer.count - offset)
                guard sent > 0 else { throw Failure.socket }
                offset += sent
            }
        }
    }
}
