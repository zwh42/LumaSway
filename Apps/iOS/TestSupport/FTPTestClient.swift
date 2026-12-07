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

    init(host: String = "127.0.0.1", port: UInt16, timeout: Int = 10) throws {
        var address = in_addr()
        guard inet_pton(AF_INET, host, &address) == 1 else { throw Failure.invalidAddress }
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure.socket }
        Self.configureIO(descriptor, timeout: timeout)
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

    private init(accepted descriptor: Int32, host: String) {
        self.descriptor = descriptor
        self.host = host
        Self.configureIO(descriptor)
    }

    private static func configureIO(_ descriptor: Int32, timeout seconds: Int = 10) {
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        var suppressSIGPIPE: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &suppressSIGPIPE, socklen_t(MemoryLayout<Int32>.size))
    }

    deinit { Darwin.close(descriptor) }

    func send(_ command: String) throws {
        try sendBytes(Data((command + "\r\n").utf8))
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
            try sendBytes(bytes)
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

    func storeActive(_ file: URL, name: String, extended: Bool) throws {
        try withActivePort(extended: extended, acceptConnections: true) { listener in
            try send("STOR \(name)")
            try expect("150")
            var readiness = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
            guard poll(&readiness, 1, 10_000) == 1 else { throw Failure.socket }
            let accepted = accept(listener, nil, nil)
            guard accepted >= 0 else { throw Failure.socket }
            let data = FTPTestClient(accepted: accepted, host: host)
            try data.sendFile(file)
            data.finishSending()
            try expect("226")
        }
    }

    func expectUnavailableActiveUpload(name: String) throws {
        try withActivePort(extended: false, acceptConnections: false) { _ in
            try send("STOR \(name)")
            try expect("150")
            try expect("425")
        }
    }

    private func withActivePort(extended: Bool, acceptConnections: Bool, perform: (Int32) throws -> Void) throws {
        var local = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        guard withUnsafeMutablePointer(to: &local, { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }) == 0 else { throw Failure.socket }
        local.sin_port = 0
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        guard listener >= 0 else { throw Failure.socket }
        defer { Darwin.close(listener) }
        try withUnsafeMutablePointer(to: &local) { pointer in
            try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                guard bind(listener, address, length) == 0,
                      getsockname(listener, address, &length) == 0 else { throw Failure.socket }
            }
        }
        if acceptConnections, listen(listener, 1) != 0 { throw Failure.socket }
        let port = UInt16(bigEndian: local.sin_port)
        var addressBuffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &local.sin_addr, &addressBuffer, socklen_t(INET_ADDRSTRLEN)) != nil else {
            throw Failure.invalidAddress
        }
        let address = String(decoding: addressBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let fields = address.replacingOccurrences(of: ".", with: ",")
        try send(extended ? "EPRT |1|\(address)|\(port)|" : "PORT \(fields),\(port / 256),\(port % 256)")
        try expect("200")
        try perform(listener)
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

    func sendBytes(_ data: Data) throws {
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
