import Darwin
import Foundation
import ImageIO
import Network

struct ReceivedCameraPhoto: Identifiable, Sendable {
    let id: UUID
    let file: URL
    let thumbnail: CGImage?
    var name: String { file.lastPathComponent }
    var format: String { ["jpg", "jpeg"].contains(file.pathExtension.lowercased()) ? "JPEG" : "RAW" }
}

struct CameraTransferAddress: Sendable {
    let host: String
    let port: UInt16
    let password: String
    static let username = "camera"

    static var wifiIPv4: String? {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let interfaces else { return nil }
        defer { freeifaddrs(interfaces) }
        for entry in sequence(first: interfaces, next: { $0.pointee.ifa_next }) {
            let interface = entry.pointee
            guard String(cString: interface.ifa_name) == "en0",
                  let address = interface.ifa_addr, address.pointee.sa_family == AF_INET else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer,
                              socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            return String(decoding: buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
        return nil
    }
}

/// A receive-only, passive FTP session. Mutable state and file writes belong to the network queue.
final class CameraPhotoReceiver: @unchecked Sendable {
    enum Event: Sendable {
        case listening(CameraTransferAddress)
        case connected(Bool)
        case transferring(Bool)
        case received(ReceivedCameraPhoto)
        case failed
    }

    private static let extensions: Set<String> = [
        "jpg", "jpeg", "arw", "cr2", "cr3", "nef", "nrw", "raf", "dng", "orf", "rw2", "pef", "srw", "3fr", "iiq"
    ]
    private static let maxFileBytes = 256 * 1024 * 1024
    private static let maxSessionBytes = 2 * 1024 * 1024 * 1024
    private static let maxPhotos = 100

    private let queue = DispatchQueue(label: "com.lumasway.camera-receiver", qos: .userInitiated)
    private let folder: URL
    private let host: String
    private let port: NWEndpoint.Port
    private let password = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)).lowercased()
    private let notify: @Sendable (Event) -> Void
    private var listener: NWListener?
    private var control: NWConnection?
    private var passive: NWListener?
    private var dataConnection: NWConnection?
    private var upload: Upload?
    private var timer: DispatchSourceTimer?
    private var lastActivity = ContinuousClock.now
    private var commands = Data()
    private var acceptedUser = false
    private var authenticated = false
    private var failedLogins = 0
    private var totalBytes = 0
    private var photoCount = 0

    private struct Upload {
        let id: UUID
        let file: URL
        let writer: FileHandle
        var bytes = 0
    }

    init(folder: URL, host: String, port: NWEndpoint.Port = .any,
         notify: @escaping @Sendable (Event) -> Void) {
        self.folder = folder
        self.host = host
        self.port = port
        self.notify = notify
    }

    func start() {
        queue.async {
            do {
                try FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
                let listener = try self.makeListener(port: self.port)
                self.listener = listener
                listener.stateUpdateHandler = { [weak self, weak listener] state in
                    guard let self, let listener, self.listener === listener else { return }
                    switch state {
                    case .ready:
                        if let port = listener.port {
                            self.notify(.listening(.init(host: self.host, port: port.rawValue, password: self.password)))
                        }
                    case .waiting, .failed:
                        self.stopListening()
                        self.notify(.failed)
                    default: break
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in
                    guard let self, self.listener != nil, self.control == nil else { connection.cancel(); return }
                    self.acceptControl(connection)
                }
                listener.start(queue: self.queue)
            } catch {
                self.notify(.failed)
            }
        }
    }

    func stop() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                self.stopListening()
                continuation.resume()
            }
        }
    }

    private func makeListener(port: NWEndpoint.Port = .any) throws -> NWListener {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(host), port: port)
        return try NWListener(using: parameters)
    }

    private func stopListening() {
        listener?.cancel()
        listener = nil
        closeControl()
    }

    private func acceptControl(_ connection: NWConnection) {
        control = connection
        lastActivity = .now
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 5, repeating: 5)
        timer.setEventHandler { [weak self] in
            guard let self, self.lastActivity.duration(to: .now) > .seconds(self.authenticated ? 120 : 20) else { return }
            self.closeControl()
        }
        self.timer = timer
        timer.resume()
        connection.start(queue: queue)
        reply("220 LumaSway Camera Import")
        readControl(connection)
    }

    private func closeControl() {
        resetData()
        if authenticated { notify(.connected(false)) }
        control?.cancel()
        control = nil
        timer?.cancel()
        timer = nil
        commands = Data()
        acceptedUser = false
        authenticated = false
        failedLogins = 0
    }

    private func readControl(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, end, error in
            guard let self, self.control === connection else { return }
            if end || error != nil { self.closeControl(); return }
            if let data { self.commands.append(data) }
            guard self.commands.count <= 8192 else { self.closeControl(); return }
            while let newline = self.commands.firstIndex(of: 10), self.control === connection {
                let line = String(decoding: self.commands[..<newline], as: UTF8.self)
                self.commands.removeSubrange(...newline)
                self.handle(line.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            if self.control === connection { self.readControl(connection) }
        }
    }

    private func handle(_ line: String) {
        let parts = line.split(separator: " ", maxSplits: 1)
        guard let command = parts.first?.uppercased() else { return }
        let argument = parts.count == 2 ? String(parts[1]) : ""
        if authenticated { lastActivity = .now }
        switch command {
        case "USER":
            if authenticated || upload != nil { reply("503 Already signed in"); return }
            acceptedUser = argument == CameraTransferAddress.username
            reply("331 Password required")
        case "PASS":
            if authenticated { reply("503 Already signed in"); return }
            authenticated = acceptedUser && argument == password
            if authenticated {
                lastActivity = .now
                notify(.connected(true))
                reply("230 Signed in")
            } else {
                failedLogins += 1
                reply("530 Incorrect login", closeAfter: failedLogins >= 3)
            }
        case "QUIT": reply("221 Goodbye", closeAfter: true)
        case "FEAT": reply("211-Features\r\n EPSV\r\n UTF8\r\n211 End")
        case "SYST": reply("215 UNIX Type: L8")
        case "OPTS": reply(argument.uppercased() == "UTF8 ON" ? "200 UTF-8 enabled" : "501 Unsupported option")
        default:
            guard authenticated else { reply("530 Sign in first"); return }
            handleAuthenticated(command, argument: argument)
        }
    }

    private func handleAuthenticated(_ command: String, argument: String) {
        switch command {
        case "PWD", "XPWD": reply("257 \"/\"")
        case "TYPE": reply(argument.uppercased() == "I" ? "200 Binary mode" : "504 Use binary mode")
        case "MODE", "STRU": reply("200 OK")
        // Common camera clients create DCIM folders. They are virtual and never resolved on disk.
        case "CWD", "XCWD", "CDUP": reply("250 Directory accepted")
        case "MKD", "XMKD": reply("257 \"/\"")
        case "SIZE", "MDTM": reply("550 File does not exist")
        case "EPSV" where argument.uppercased() == "ALL": reply("200 EPSV enabled")
        case "PASV", "EPSV": openPassive(extended: command == "EPSV")
        case "STOR": beginUpload(argument)
        case "ABOR":
            resetData()
            reply("226 Transfer stopped")
        case "NOOP", "ALLO": reply("200 OK")
        default: reply("502 Unsupported command")
        }
    }

    private func openPassive(extended: Bool) {
        guard upload == nil else { reply("450 Transfer in progress"); return }
        resetData()
        do {
            let listener = try makeListener()
            passive = listener
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener, self.passive === listener else { return }
                if case .ready = state, let port = listener.port?.rawValue {
                    if extended {
                        self.reply("229 Entering Extended Passive Mode (|||\(port)|)")
                    } else {
                        let address = self.host.replacingOccurrences(of: ".", with: ",")
                        self.reply("227 Entering Passive Mode (\(address),\(port / 256),\(port % 256))")
                    }
                } else if case .failed = state {
                    self.resetData()
                    self.reply("425 Could not open data connection")
                }
            }
            listener.newConnectionHandler = { [weak self, weak listener] connection in
                guard let self, let listener, self.passive === listener, self.dataConnection == nil,
                      case .hostPort(let peer, _) = connection.endpoint,
                      case .hostPort(let controlPeer, _) = self.control?.endpoint,
                      peer == controlPeer else { connection.cancel(); return }
                self.dataConnection = connection
                self.passive = nil
                listener.cancel()
                connection.start(queue: self.queue)
                if self.upload != nil { self.readData(connection) }
            }
            listener.start(queue: queue)
        } catch {
            reply("425 Could not open data connection")
        }
    }

    private func beginUpload(_ path: String) {
        guard upload == nil else { reply("450 Transfer in progress"); return }
        guard passive != nil || dataConnection != nil else { reply("425 Open passive data connection first"); return }
        let name = path.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        let ext = (name as NSString).pathExtension.lowercased()
        guard !name.hasPrefix("."), name.utf8.count <= 240, !name.contains("\\"),
              name.rangeOfCharacter(from: .controlCharacters) == nil, Self.extensions.contains(ext) else {
            resetData()
            reply("553 Unsupported photo file")
            return
        }
        guard photoCount < Self.maxPhotos, totalBytes < Self.maxSessionBytes else {
            resetData()
            reply("452 Session storage limit reached")
            return
        }
        let id = UUID()
        let directory = folder.appending(path: id.uuidString, directoryHint: .isDirectory)
        let file = directory.appending(path: name, directoryHint: .notDirectory)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            guard FileManager.default.createFile(atPath: file.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            upload = Upload(id: id, file: file, writer: try FileHandle(forWritingTo: file))
            notify(.transferring(true))
            reply("150 Ready for photo")
            if let dataConnection { readData(dataConnection) }
        } catch {
            try? FileManager.default.removeItem(at: directory)
            resetData()
            reply("451 Could not create photo")
        }
    }

    private func readData(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, end, error in
            guard let self, self.dataConnection === connection, let upload = self.upload else { return }
            self.lastActivity = .now
            guard error == nil else { self.failUpload("426 Transfer interrupted"); return }
            if let data {
                let bytes = upload.bytes + data.count
                guard bytes <= Self.maxFileBytes, self.totalBytes + bytes <= Self.maxSessionBytes else {
                    self.failUpload("452 Photo exceeds session storage limit")
                    return
                }
                do {
                    try upload.writer.write(contentsOf: data)
                    self.upload?.bytes = bytes
                } catch {
                    self.failUpload("451 Could not write photo")
                    return
                }
            }
            if end { self.finishUpload() } else { self.readData(connection) }
        }
    }

    private func finishUpload() {
        guard let upload else { return }
        do { try upload.writer.close() } catch { failUpload("451 Could not finish photo"); return }
        guard upload.bytes > 0 else { failUpload("451 Empty photo"); return }
        let source = CGImageSourceCreateWithURL(upload.file as CFURL, [
            kCGImageSourceShouldCache: false
        ] as CFDictionary)
        let jpeg = ["jpg", "jpeg"].contains(upload.file.pathExtension.lowercased())
        if jpeg {
            guard let source, CGImageSourceGetType(source) == "public.jpeg" as CFString,
                  CGImageSourceGetStatus(source) == .statusComplete else {
                failUpload("553 Invalid or incomplete JPEG")
                return
            }
        }
        let thumbnail = source.flatMap {
            CGImageSourceCreateThumbnailAtIndex($0, 0, [
                kCGImageSourceThumbnailMaxPixelSize: 192,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceCreateThumbnailFromImageIfAbsent: jpeg
            ] as CFDictionary)
        }
        self.upload = nil
        totalBytes += upload.bytes
        photoCount += 1
        resetData()
        notify(.received(.init(id: upload.id, file: upload.file, thumbnail: thumbnail)))
        notify(.transferring(false))
        reply("226 Photo received")
    }

    private func failUpload(_ message: String) {
        resetData()
        reply(message)
    }

    private func resetData() {
        passive?.cancel()
        passive = nil
        dataConnection?.cancel()
        dataConnection = nil
        if let upload {
            try? upload.writer.close()
            try? FileManager.default.removeItem(at: upload.file.deletingLastPathComponent())
            self.upload = nil
            notify(.transferring(false))
        }
    }

    private func reply(_ message: String, closeAfter: Bool = false) {
        guard let connection = control else { return }
        connection.send(content: Data((message + "\r\n").utf8), completion: .contentProcessed { [weak self] error in
            guard let self, self.control === connection else { return }
            if closeAfter || error != nil { self.closeControl() }
        })
    }
}
