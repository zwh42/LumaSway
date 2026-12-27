import Darwin
import SwiftUI

/// One local connection per command. Only a user gesture can create a listener.
/// Cap frame length, idle time and lifetime. No photo bytes or file paths leave the editor.
final class WindowChannel {
    let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    private let listener: DispatchSourceRead
    private let path: String
    init(handle: @escaping @MainActor @Sendable (Data, String) -> Data) throws {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".lumasway/windows")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var statInfo = stat()
        guard lstat(folder.path, &statInfo) == 0, statInfo.st_uid == getuid(),
              (statInfo.st_mode & S_IFMT) == S_IFDIR, statInfo.st_mode & 0o077 == 0 else {
            throw CocoaError(.fileWriteNoPermission)
        }
        // Only a routing prefix is visible in the directory. Require the full code per command.
        path = folder.appending(path: String(id.prefix(8))).path
        var address = sockaddr_un()
        let bytes = path.utf8CString
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw CocoaError(.fileWriteInvalidFileName) }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes.map { UInt8(bitPattern: $0) }) }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let bound = withUnsafePointer(to: &address) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 4) == 0,
              fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
            close(fd)
            if bound == 0 { unlink(path) }
            throw CocoaError(.fileWriteUnknown)
        }
        let queue = DispatchQueue(label: "com.lumasway.agent.window", qos: .userInitiated)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        listener = source
        let token = id
        source.setEventHandler {
            let peer = accept(fd, nil, nil)
            guard peer >= 0 else { return }
            defer { close(peer) }
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(peer, &uid, &gid) == 0, uid == getuid() else { return }
            var one: Int32 = 1
            var timeout = timeval(tv_sec: 3, tv_usec: 0)
            _ = fcntl(peer, F_SETFL, 0)
            setsockopt(peer, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(peer, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(peer, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            var payload = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while payload.count <= 65536 {
                let n = Darwin.read(peer, &buffer, buffer.count)
                if n < 0 { return }
                if n == 0 { break }
                payload.append(contentsOf: buffer.prefix(n))
            }
            guard !payload.isEmpty, payload.count <= 65536 else { return }
            let request = payload
            let reply = DispatchQueue.main.sync { handle(request, token) }
            reply.withUnsafeBytes { raw in
                var offset = 0
                while offset < raw.count, let address = raw.baseAddress {
                    let count = Darwin.write(peer, address.advanced(by: offset), raw.count - offset)
                    guard count > 0 else { return }
                    offset += count
                }
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
    }
    deinit { listener.cancel(); unlink(path) }
}

@MainActor @Observable final class WindowAgent {
    private var channel: WindowChannel?
    private var expiry: Task<Void, Never>?
    private var project = ""
    private var revision: UInt64 = 0
    private var stagedID: String?
    private var control = false
    var id: String? { channel?.id }
    var locked: Bool { id != nil && control }
    var applying: ReviewInput?
    var turn: String? { stagedID }

    func start(_ vm: EditorViewModel, control: Bool) throws {
        guard vm.canAdjust, !vm.isGeneratingAI, let info = vm.inspect, channel == nil else { return }
        self.control = control
        project = info.projectPath
        revision = info.currentRevision
        channel = try WindowChannel { [weak self, weak vm] data, token in
            guard let self, let vm, token == self.id else { return Self.failure("revoked") }
            return self.handle(data, vm)
        }
        expiry = Task { [weak self, weak vm] in
            try? await Task.sleep(for: .seconds(600))
            if !Task.isCancelled, let vm { self?.stop(vm) }
        }
    }

    func stop(_ vm: EditorViewModel, keepPreview: Bool = false) {
        channel = nil; expiry?.cancel(); expiry = nil; applying = nil
        if !keepPreview, let stagedID, stagedID == vm.activeTurnId { vm.discardTurn(id: stagedID) }
        stagedID = nil
    }

    private static func failure(_ reason: String) -> Data { Data("{\"error\":\"\(reason)\"}".utf8) }

    private struct Command: Decodable {
        let session: String
        let action: String
        let assetId: String?
        let baseRevision: UInt64?
        let strength: Double?
    }

    private func handle(_ data: Data, _ vm: EditorViewModel) -> Data {
        guard let cmd = try? JSONDecoder().decode(Command.self, from: data), cmd.session == id else { return Self.failure("invalid_request") }
        let ok = Data(#"{"ok":true}"#.utf8)
        if cmd.action == "stop" { stop(vm); return ok }
        guard vm.isEditing, !vm.isGeneratingAI, !vm.isExporting, let info = vm.inspect,
              project == info.projectPath, revision == info.currentRevision, !info.readOnly,
              let session = vm.probeSession, stagedID == vm.activeTurnId else {
            stop(vm); return Self.failure("stale_session")
        }
        if cmd.action == "state" {
            return (try? JSONSerialization.data(withJSONObject: ["assetId": info.assetId, "baseRevision": revision,
                "classification": info.classification, "staged": stagedID != nil, "control": control])) ?? Self.failure("unavailable")
        }
        guard cmd.assetId == info.assetId, cmd.baseRevision == revision,
              applying == nil, vm.checks.pending == nil, !vm.showExportSheet else { return Self.failure("wrong_revision_or_busy") }
        do {
            if cmd.action == "stage" {
                let proposal = try ExternalAgentBridge.readProposal(String(decoding: data, as: UTF8.self),
                                                                     controls: vm.controls, language: vm.language)
                guard !proposal.operations.contains(where: { $0.controlId == "metadata.exif" }) else { return Self.failure("unsupported") }
                let level = cmd.strength ?? 1
                guard level > 0 && level <= 1 else { return Self.failure("invalid_strength") }
                let plan = EditPlanPayload(schemaVersion: 1, assetId: info.assetId, baseRevision: revision,
                    requestId: vm.nextRequestId(prefix: "window"), summary: proposal.summary,
                    intentUnderstanding: nil, operations: proposal.operations)
                _ = try session.previewPlan(plan, strength: level)
                vm.stageWindowPlan(plan, strength: level)
                stagedID = plan.requestId
                if !control { stop(vm, keepPreview: true) }
                return ok
            }
            guard control, let stagedID, let input = vm.reviewInput else { return Self.failure("no_preview") }
            switch cmd.action {
            case "review": return try JSONEncoder().encode(session.review(input))
            case "strength":
                guard let level = cmd.strength, level > 0, level <= 1 else { return Self.failure("invalid_strength") }
                vm.updateTurnStrength(turnId: stagedID, strength: level)
            case "apply":
                applying = input
                return Data(#"{"pendingUserApproval":true}"#.utf8)
            case "discard":
                vm.discardTurn(id: stagedID)
                self.stagedID = nil
            default: return Self.failure("unsupported")
            }
            return ok
        } catch { return Self.failure("invalid_or_stale_proposal") }
    }
}

struct WindowAgentButton: View {
    let vm: EditorViewModel
    @State private var confirming = false
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        Button(zh ? "窗口协作" : "Window session", systemImage: "rectangle.connected.to.line.below") {
            confirming = true
        }
        .labelStyle(.iconOnly)
        .help(zh ? "允许本地 Agent 投递或调整方案" : "Allow a local agent to stage or adjust a proposal")
        .disabled(!vm.canAdjust || vm.windowAgent.id != nil)
        .confirmationDialog(zh ? "允许本机 Agent 访问当前照片？" : "Allow a local agent on this photo?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button(zh ? "只接收一次预览" : "Accept one proposal") { start(false) }
            Button(zh ? "允许控制候选 · 10 分钟" : "Control previews for 10 minutes") { start(true) }
            Button(zh ? "取消" : "Cancel", role: .cancel) {}
        } message: {
            Text(zh ? "本机进程可读取照片标识、版本和输入类型。控制模式还可读取复测数据、调整候选和请求应用。请只向可信工具提供会话码。应用必须由你确认。" :
                "Local clients can read the asset ID, revision and type. Control also allows measurement, preview edits and requests to apply. Share the code only with trusted tools. You confirm all writes.")
        }
    }
    private func start(_ control: Bool) {
        do { try vm.windowAgent.start(vm, control: control) } catch { vm.errorMessage = error.localizedDescription }
    }
}

struct WindowAgentBanner: View {
    let vm: EditorViewModel
    private var zh: Bool { vm.language == .zhCN }
    @State private var copied = false
    var body: some View {
        if let id = vm.windowAgent.id {
            HStack {
                Text(vm.windowAgent.locked ? (zh ? "外部 Agent 正在控制候选" : "External agent controls previews")
                     : (zh ? "等待本机方案" : "Waiting for proposal")).font(.headline)
                Spacer()
                Button(copied ? (zh ? "已复制" : "Copied") : (zh ? "复制会话码" : "Copy code")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(id, forType: .string)
                    copied = true
                }
                Button(zh ? "停止" : "Stop") { vm.windowAgent.stop(vm) }
                if vm.activeTurn != nil {
                    Button(zh ? "接手预览" : "Keep preview") { vm.windowAgent.stop(vm, keepPreview: true) }
                }
            }
            .padding(10).background(StudioStyle.panel)
            .alert(zh ? "外部 Agent 请求应用当前候选" : "Agent requests applying the preview",
                   isPresented: Binding(get: { vm.windowAgent.applying != nil }, set: { if !$0 { vm.windowAgent.applying = nil } }),
                   presenting: vm.windowAgent.applying) { input in
                Button(zh ? "拒绝" : "Deny", role: .cancel) {}
                Button(zh ? "应用" : "Apply") {
                    guard vm.windowAgent.id == id, vm.reviewInput == input, let turn = vm.activeTurn else { return }
                    vm.windowAgent.stop(vm, keepPreview: true)
                    vm.applyTurn(id: turn.id)
                }
            }
        }
    }
}
