import CryptoKit
import Darwin
import Foundation
import ImageIO
import Network
import Security

struct ReceivedCameraPhoto: Identifiable, Sendable {
    struct Fingerprint: Hashable, Sendable {
        let name: String
        let digest: SHA256.Digest
    }

    struct StagedProject: Sendable {
        let directory: URL
        let original: URL
        let originalVersion: ProjectFileVersion

        static func prepare(file: URL, version: ProjectFileVersion, digest: SHA256.Digest) -> Self? {
            guard ProjectFileVersion(file) == version else { return nil }
            var size: (width: UInt32, height: UInt32) = (0, 0)
            if file.pathExtension.lowercased() == "arw" {
                guard let dimensions = AppleImageDecoder.rawDimensions(file) else { return nil }
                size = dimensions
            }
            let directory = file.deletingLastPathComponent().appending(path: "Project.photoproj", directoryHint: .isDirectory)
            do {
                try RustSession.stageCameraReceipt(project: directory, input: file, digest: Array(digest),
                                                 width: size.width, height: size.height)
                let original = directory.appending(path: "assets/original").appending(path: file.lastPathComponent)
                guard ProjectFileVersion(file) == version, let originalVersion = ProjectFileVersion(original) else {
                    throw ProjectTransferError.checksumMismatch
                }
                return Self(directory: directory, original: original, originalVersion: originalVersion)
            } catch {
                try? FileManager.default.removeItem(at: directory)
                return nil
            }
        }
    }

    let id: UUID
    let file: URL
    let thumbnail: RawEmbeddedPreview.Frame?
    // Only this receiver's private inbox original is eligible for digest reuse.
    let fileVersion: ProjectFileVersion?
    let preparation: Task<StagedProject?, Never>?
    let fingerprint: Fingerprint
    var name: String { file.lastPathComponent }
    var format: String { ["jpg", "jpeg"].contains(file.pathExtension.lowercased()) ? "JPEG" : "RAW" }

    func preview() -> RawEmbeddedPreview.Frame? {
        if format == "RAW", let embedded = RawEmbeddedPreview.thumbnail(file, maxEdge: file.pathExtension.lowercased() == "cr3" ? 3072 : 1600) {
            return embedded
        }
        let source = CGImageSourceCreateWithURL(file as CFURL, nil)
        if let source, let frame = Self.thumbnail(from: source, maxEdge: 1600, raster: format == "JPEG") {
            return frame
        }
        return thumbnail
    }

    fileprivate static func thumbnail(from source: CGImageSource, maxEdge: Int, raster: Bool) -> RawEmbeddedPreview.Frame? {
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceCreateThumbnailFromImageIfAbsent: raster,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary) else { return nil }
        return .init(image: image, orientation: .up)
    }
}

struct CameraTransferAddress: Sendable {
    let host: String
    let port: UInt16
    let password: String
    static let username = "camera"
    static let cameraPort: NWEndpoint.Port = 21210

    static func ipv4(on interfacesByPreference: [String]) -> String? {
        guard !interfacesByPreference.isEmpty else { return nil }
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let interfaces else { return nil }
        defer { freeifaddrs(interfaces) }
        var addresses: [String: String] = [:]
        for entry in sequence(first: interfaces, next: { $0.pointee.ifa_next }) {
            let interface = entry.pointee
            guard interface.ifa_flags & UInt32(IFF_UP) != 0,
                  let address = interface.ifa_addr, address.pointee.sa_family == AF_INET else { continue }
            let name = String(cString: interface.ifa_name)
            guard interfacesByPreference.contains(name), addresses[name] == nil else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer,
                              socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let host = String(decoding: buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if host != "0.0.0.0" { addresses[name] = host }
        }
        return interfacesByPreference.lazy.compactMap { addresses[$0] }.first
    }
}

enum CameraTransferPassword {
    private struct KeychainError: Error {
        let status: OSStatus
    }

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.lumasway.ios.camera-receiver",
            kSecAttrAccount as String: CameraTransferAddress.username,
            kSecAttrSynchronizable as String: false
        ]
    }

    static func generate() -> String {
        String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16)).lowercased()
    }

    static func load() throws -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        guard let bytes = item as? Data, let password = String(data: bytes, encoding: .utf8),
              !password.isEmpty else { throw KeychainError(status: errSecDecode) }
        return password
    }

    static func save(_ password: String) throws {
        let values: [String: Any] = [kSecValueData as String: Data(password.utf8)]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var attributes = query
            attributes[kSecValueData as String] = Data(password.utf8)
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(attributes as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    static func forget() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

/// A receive-only FTP session. Mutable state and file writes belong to the network queue.
final class CameraPhotoReceiver: @unchecked Sendable {
    typealias ObserveWiFi = @Sendable (
        DispatchQueue, @escaping @Sendable (String?) -> Void
    ) -> @Sendable () -> Void

    enum FailureReason: Equatable, Sendable {
        case other
        case notEnoughStorage
        case needsWiFi
        case wifiAddressChanged
        case localNetworkAccess

        init(_ error: Error) {
            let error = error as NSError
            let isDiskFull = error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC)
            let isFileWriteOutOfSpace = error.domain == NSCocoaErrorDomain &&
                error.code == CocoaError.fileWriteOutOfSpace.rawValue
            self = isDiskFull || isFileWriteOutOfSpace ? .notEnoughStorage : .other
        }
    }

    enum Transfer: Sendable {
        case idle
        case receiving(name: String, bytes: Int)
        case interrupted(name: String, reason: FailureReason = .other)
        case completed(name: String)
    }

    enum Event: Sendable {
        case listening(CameraTransferAddress)
        case connected(Bool)
        case signInRejected
        case transfer(Transfer)
        case received(ReceivedCameraPhoto)
        case failed(FailureReason)
    }

    private static let extensions: Set<String> = [
        "jpg", "jpeg", "arw", "cr2", "cr3", "nef", "nrw", "raf", "dng", "orf", "rw2", "pef", "srw", "3fr", "iiq"
    ]
    private static let maxFileBytes = 256 * 1024 * 1024
    private static let maxSessionBytes = 2 * 1024 * 1024 * 1024
    private static let maxPhotos = 100

    private let queue = DispatchQueue(label: "com.lumasway.camera-receiver", qos: .userInitiated)
    private let folder: URL
    private let fixedHost: String?
    private let observeWiFi: ObserveWiFi
    private let port: NWEndpoint.Port
    private let password: String
    private let writeChunk: @Sendable (FileHandle, Data) throws -> Void
    private let notify: @Sendable (Event) -> Void
    // Serialize image validation to bound decoder memory, independently of FTP and the selection list.
    private actor ProjectPreparer {
        func prepare(_ file: URL, version: ProjectFileVersion, digest: SHA256.Digest) -> ReceivedCameraPhoto.StagedProject? {
            guard !Task.isCancelled else { return nil }
            return autoreleasepool { ReceivedCameraPhoto.StagedProject.prepare(file: file, version: version, digest: digest) }
        }
    }
    private let preparer = ProjectPreparer()
    private var preparations: [Task<ReceivedCameraPhoto.StagedProject?, Never>] = []
    private var host: String?
    private var wifiObservationID: UUID?
    private var cancelWiFiObservation: (@Sendable () -> Void)?
    private var listener: NWListener?
    private var control: NWConnection?
    private var passive: NWListener?
    private var activeEndpoint: NWEndpoint?
    private var extendedPassiveOnly = false
    private var dataConnection: NWConnection?
    private var upload: Upload?
    private var timer: DispatchSourceTimer?
    private var progressTimer: DispatchSourceTimer?
    private var lastActivity = ContinuousClock.now
    private var commands = Data()
    private var acceptedUser = false
    private var authenticated = false
    private var declaredSize: Int?
    private var failedLogins = 0
    private var totalBytes = 0
    private var photoCount = 0
    private var completed: Set<ReceivedCameraPhoto.Fingerprint>

    private final class Upload {
        let id: UUID
        let file: URL
        let writer: FileHandle
        let declaredSize: Int?
        var digest = SHA256()
        var bytes = 0
        var reportedBytes = 0

        init(id: UUID, file: URL, writer: FileHandle, declaredSize: Int?) {
            self.id = id
            self.file = file
            self.writer = writer
            self.declaredSize = declaredSize
        }
    }

    init(folder: URL, host: String? = nil, port: NWEndpoint.Port = .any,
         password: String = CameraTransferPassword.generate(),
         completed: Set<ReceivedCameraPhoto.Fingerprint> = [],
         writeChunk: @escaping @Sendable (FileHandle, Data) throws -> Void = { try $0.write(contentsOf: $1) },
         observeWiFi: @escaping ObserveWiFi = CameraPhotoReceiver.monitorWiFi,
         notify: @escaping @Sendable (Event) -> Void) {
        self.folder = folder
        self.fixedHost = host
        self.observeWiFi = observeWiFi
        self.port = port
        self.password = password
        self.completed = completed
        self.writeChunk = writeChunk
        self.notify = notify
    }

    func start() {
        queue.async { [self] in
            guard self.listener == nil, self.wifiObservationID == nil else { return }
            do {
                try FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
                if let fixedHost = self.fixedHost {
                    try self.listen(on: fixedHost)
                } else {
                    let observationID = UUID()
                    self.wifiObservationID = observationID
                    self.cancelWiFiObservation = self.observeWiFi(self.queue) { [weak self] address in
                        guard let self, self.wifiObservationID == observationID else { return }
                        self.updateWiFi(address)
                    }
                }
            } catch {
                self.notify(.failed(FailureReason(error)))
            }
        }
    }

    private static func monitorWiFi(on queue: DispatchQueue, update: @escaping @Sendable (String?) -> Void)
        -> @Sendable () -> Void {
        let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
        monitor.pathUpdateHandler = { path in
            let names = path.availableInterfaces.filter { $0.type == .wifi }.map(\.name)
            let host = path.status == .satisfied ? CameraTransferAddress.ipv4(on: names) : nil
            update(host)
        }
        monitor.start(queue: queue)
        return { monitor.cancel() }
    }

    private func updateWiFi(_ address: String?) {
        if let host {
            guard host != address else { return }
            stopListening()
            notify(.failed(.wifiAddressChanged))
        } else {
            guard let address else {
                stopListening()
                notify(.failed(.needsWiFi))
                return
            }
            do { try listen(on: address) } catch {
                stopListening()
                notify(.failed(FailureReason(error)))
            }
        }
    }

    private func listen(on host: String) throws {
        let listener = try makeListener(host: host, port: port)
        self.host = host
        self.listener = listener
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, self.listener === listener else { return }
            switch state {
            case .ready:
                if let port = listener.port {
                    self.notify(.listening(.init(host: host, port: port.rawValue, password: self.password)))
                }
            case .waiting, .failed:
                self.stopListening()
                self.notify(.failed(.other))
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self, weak listener] connection in
            guard let self, let listener, self.listener === listener, self.control == nil else {
                connection.cancel()
                return
            }
            self.acceptControl(connection)
        }
        listener.start(queue: queue)
    }

    func stop(discardPending: Bool = false) async {
        let pending = await withCheckedContinuation { continuation in
            queue.async {
                self.stopListening()
                continuation.resume(returning: self.preparations)
            }
        }
        // The sheet may delete its inbox as soon as stop returns.
        if discardPending { for preparation in pending { preparation.cancel() } }
        for preparation in pending { _ = await preparation.value }
    }

    private func makeListener(host: String, port: NWEndpoint.Port = .any) throws -> NWListener {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(host), port: port)
        return try NWListener(using: parameters)
    }

    private func stopListening() {
        wifiObservationID = nil
        cancelWiFiObservation?()
        cancelWiFiObservation = nil
        listener?.cancel()
        listener = nil
        host = nil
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
        extendedPassiveOnly = false
        declaredSize = nil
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
                notify(.signInRejected)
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
        case "EPSV" where argument.uppercased() == "ALL":
            guard upload == nil else { reply("450 Transfer in progress"); return }
            resetData()
            extendedPassiveOnly = true
            reply("200 EPSV enabled")
        case "PASV", "PORT", "EPRT":
            guard !extendedPassiveOnly else { reply("501 Use EPSV for this session"); return }
            if command == "PASV" { openPassive(extended: false) }
            else { prepareActive(command, argument: argument) }
        case "EPSV": openPassive(extended: true)
        case "STOR": beginUpload(argument)
        case "ABOR":
            declaredSize = nil
            resetData()
            reply("226 Transfer stopped")
        case "ALLO": declareUploadSize(argument)
        case "NOOP": reply("200 OK")
        default: reply("502 Unsupported command")
        }
    }

    private func prepareActive(_ command: String, argument: String) {
        guard upload == nil else { reply("450 Transfer in progress"); return }
        resetData()
        let address: IPv4Address?
        let port: UInt16?
        if command == "PORT" {
            let fields = argument.split(separator: ",", omittingEmptySubsequences: false)
            let bytes = fields.compactMap { field -> UInt8? in
                guard field.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
                return UInt8(field)
            }
            guard fields.count == 6, bytes.count == 6 else { reply("501 Invalid data address"); return }
            address = IPv4Address(Data(bytes.prefix(4)))
            port = UInt16(bytes[4]) * 256 + UInt16(bytes[5])
        } else {
            guard let delimiter = argument.first, delimiter.asciiValue.map({ (33...126).contains($0) }) == true else {
                reply("501 Invalid data address")
                return
            }
            let fields = argument.split(separator: delimiter, omittingEmptySubsequences: false)
            guard fields.count == 5, fields[0].isEmpty, fields[4].isEmpty else {
                reply("501 Invalid data address")
                return
            }
            guard fields[1] == "1" else { reply("522 Network protocol not supported, use (1)"); return }
            address = IPv4Address(String(fields[2]))
            port = fields[3].utf8.allSatisfy({ (48...57).contains($0) }) ? UInt16(fields[3]) : nil
        }
        guard let address, let port else { reply("501 Invalid data address"); return }
        // Active FTP can connect only to the authenticated camera's own high port.
        guard case .hostPort(.ipv4(let peer), _) = control?.endpoint, address == peer,
              port >= 1024, let dataPort = NWEndpoint.Port(rawValue: port) else {
            reply("504 Data address must match the camera on a port above 1023")
            return
        }
        activeEndpoint = .hostPort(host: .ipv4(peer), port: dataPort)
        reply("200 Active data address accepted")
    }

    private func openActive(_ endpoint: NWEndpoint) {
        guard let host else { failUpload("425 Could not open data connection"); return }
        activeEndpoint = nil
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(host), port: .any)
        if fixedHost == nil { parameters.requiredInterfaceType = .wifi }
        let connection = NWConnection(to: endpoint, using: parameters)
        dataConnection = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection, self.dataConnection === connection else { return }
            switch state {
            case .ready:
                connection.stateUpdateHandler = nil
                self.readData(connection)
            case .failed:
                self.failUpload("425 Could not open data connection")
            case .waiting:
                // The first outbound LAN connection can wait while iOS requests permission.
                break
            default: break
            }
        }
        queue.asyncAfter(deadline: .now() + 10) { [weak self, weak connection] in
            guard let self, let connection, self.dataConnection === connection else { return }
            if case .ready = connection.state { return }
            let reason: FailureReason = connection.currentPath?.unsatisfiedReason == .localNetworkDenied
                ? .localNetworkAccess : .other
            self.failUpload("425 Could not open data connection", reason: reason)
        }
        connection.start(queue: queue)
    }

    private func declareUploadSize(_ argument: String) {
        guard upload == nil else { reply("450 Transfer in progress"); return }
        declaredSize = nil
        let fields = argument.split(separator: " ")
        guard let first = fields.first, let size = UInt64(first),
              fields.count == 1 || (fields.count == 3 && fields[1].uppercased() == "R" && UInt64(fields[2]) != nil) else {
            reply("501 Invalid allocation size")
            return
        }
        guard size <= UInt64(Self.maxFileBytes), size <= UInt64(Self.maxSessionBytes - totalBytes) else {
            reply("552 Photo exceeds session storage limit")
            return
        }
        if size > 0 { declaredSize = Int(size) }
        reply("200 Allocation accepted")
    }

    private func openPassive(extended: Bool) {
        guard upload == nil else { reply("450 Transfer in progress"); return }
        guard let host else { reply("425 Could not open data connection"); return }
        resetData()
        do {
            let listener = try makeListener(host: host)
            passive = listener
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener, self.passive === listener else { return }
                if case .ready = state, let port = listener.port?.rawValue {
                    if extended {
                        self.reply("229 Entering Extended Passive Mode (|||\(port)|)")
                    } else {
                        let address = host.replacingOccurrences(of: ".", with: ",")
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
        let declaredSize = self.declaredSize
        self.declaredSize = nil
        guard passive != nil || dataConnection != nil || activeEndpoint != nil else {
            reply("425 Open data connection first")
            return
        }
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
            try Data().write(to: file, options: .withoutOverwriting)
            upload = Upload(id: id, file: file, writer: try FileHandle(forWritingTo: file), declaredSize: declaredSize)
            notify(.transfer(.receiving(name: name, bytes: 0)))
            let progress = DispatchSource.makeTimerSource(queue: queue)
            progress.schedule(deadline: .now() + .milliseconds(250), repeating: .milliseconds(250))
            progress.setEventHandler { [weak self] in self?.publishProgress() }
            progressTimer = progress
            progress.resume()
            reply("150 Ready for photo")
            if let activeEndpoint { openActive(activeEndpoint) }
            else if let dataConnection { readData(dataConnection) }
        } catch {
            try? FileManager.default.removeItem(at: directory)
            resetData()
            let reason = FailureReason(error)
            notify(.transfer(.interrupted(name: name, reason: reason)))
            reply(reason == .notEnoughStorage ? "452 Not enough device storage" : "451 Could not create photo")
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
                if let declaredSize = upload.declaredSize, bytes > declaredSize {
                    self.failUpload("426 Photo exceeds declared length")
                    return
                }
                do {
                    try self.writeChunk(upload.writer, data)
                    upload.digest.update(data: data)
                    upload.bytes = bytes
                } catch {
                    self.failFileOperation(error, fallback: "451 Could not write photo")
                    return
                }
            }
            if end { self.finishUpload() } else { self.readData(connection) }
        }
    }

    private func publishProgress() {
        guard let upload, upload.bytes != upload.reportedBytes else { return }
        upload.reportedBytes = upload.bytes
        notify(.transfer(.receiving(name: upload.file.lastPathComponent, bytes: upload.bytes)))
    }

    private func finishUpload() {
        guard let upload else { return }
        guard upload.bytes > 0 else { failUpload("451 Empty photo"); return }
        if let declaredSize = upload.declaredSize, upload.bytes != declaredSize {
            failUpload("426 Photo ended before declared length")
            return
        }
        do { try upload.writer.close() } catch {
            failFileOperation(error, fallback: "451 Could not finish photo")
            return
        }
        publishProgress()
        let fingerprint = ReceivedCameraPhoto.Fingerprint(name: upload.file.lastPathComponent,
                                                          digest: upload.digest.finalize())
        if completed.contains(fingerprint) {
            do {
                try FileManager.default.removeItem(at: upload.file.deletingLastPathComponent())
            } catch {
                failUpload("451 Could not remove retransmitted photo")
                return
            }
            self.upload = nil
            resetData()
            notify(.transfer(.completed(name: fingerprint.name)))
            reply("226 Photo already received")
            return
        }
        let jpeg = ["jpg", "jpeg"].contains(upload.file.pathExtension.lowercased())
        if !jpeg, RawEmbeddedPreview.hasTruncatedPayload(upload.file) {
            failUpload("426 Incomplete RAW photo")
            return
        }
        let source = CGImageSourceCreateWithURL(upload.file as CFURL, [
            kCGImageSourceShouldCache: false
        ] as CFDictionary)
        if jpeg {
            guard let source, CGImageSourceGetType(source) == "public.jpeg" as CFString,
                  CGImageSourceGetStatus(source) == .statusComplete else {
                failUpload("553 Invalid or incomplete JPEG")
                return
            }
        }
        var thumbnail = source.flatMap { ReceivedCameraPhoto.thumbnail(from: $0, maxEdge: 192, raster: jpeg) }
        if thumbnail == nil, !jpeg {
            // Some iOS versions cannot expose the RAW container through ImageIO.
            thumbnail = RawEmbeddedPreview.thumbnail(upload.file, maxEdge: 192)
        }
        var preparation: Task<ReceivedCameraPhoto.StagedProject?, Never>?
        let version = ProjectFileVersion(upload.file)
        if let version, thumbnail != nil, jpeg || upload.file.pathExtension.lowercased() == "arw" {
            let task = Task(priority: .userInitiated) { [preparer, file = upload.file] in
                await preparer.prepare(file, version: version, digest: fingerprint.digest)
            }
            preparations.append(task)
            preparation = task
        }
        self.upload = nil
        completed.insert(fingerprint)
        totalBytes += upload.bytes
        photoCount += 1
        resetData()
        notify(.received(.init(id: upload.id, file: upload.file, thumbnail: thumbnail,
                               fileVersion: version, preparation: preparation, fingerprint: fingerprint)))
        notify(.transfer(.completed(name: fingerprint.name)))
        reply("226 Photo received")
    }

    private func failUpload(_ message: String, reason: FailureReason = .other) {
        resetData(reason: reason)
        reply(message)
    }

    private func failFileOperation(_ error: Error, fallback: String) {
        let reason = FailureReason(error)
        resetData(reason: reason)
        reply(reason == .notEnoughStorage ? "452 Not enough device storage" : fallback)
    }

    private func resetData(reason: FailureReason = .other) {
        progressTimer?.cancel()
        progressTimer = nil
        passive?.cancel()
        passive = nil
        activeEndpoint = nil
        dataConnection?.cancel()
        dataConnection = nil
        if let upload {
            try? upload.writer.close()
            try? FileManager.default.removeItem(at: upload.file.deletingLastPathComponent())
            self.upload = nil
            notify(.transfer(.interrupted(name: upload.file.lastPathComponent, reason: reason)))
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
