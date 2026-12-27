import SwiftUI
import UIKit

@MainActor
struct CameraTransferScreenWake {
    private var previousSetting: Bool?

    mutating func setTransferActive(_ active: Bool) {
        let application = UIApplication.shared
        if active {
            guard previousSetting == nil else { return }
            previousSetting = application.isIdleTimerDisabled
            application.isIdleTimerDisabled = true
        } else if let previousSetting {
            application.isIdleTimerDisabled = previousSetting
            self.previousSetting = nil
        }
    }
}

struct CameraImportSheet: View {
    private struct ImportProgress {
        let total: Int
        var processed = 0
        var stopping = false
    }

    static let stagingRoot: URL = {
        let root = URL.temporaryDirectory.appending(path: "LumaSway Camera Inbox", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: root)
        return root
    }()

    let language: AppLanguage
    let opener: ProjectOpener
    let onImport: @MainActor ([MobileProject]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var staging = CameraImportSheet.stagingRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    @State private var receiver: CameraPhotoReceiver?
    @State private var eventTask: Task<Void, Never>?
    @State private var events: AsyncStream<CameraPhotoReceiver.Event>.Continuation?
    @State private var address: CameraTransferAddress?
    @State private var connected = false
    @State private var signInRejected = false
    @State private var password = CameraTransferPassword.generate()
    @State private var keepsPassword = false
    @State private var loadedPassword = false
    @State private var stopping = false
    @State private var photos: [ReceivedCameraPhoto] = []
    @State private var completed: Set<ReceivedCameraPhoto.Fingerprint> = []
    @State private var selection: Set<UUID> = []
    @State private var previewPhoto: ReceivedCameraPhoto?
    @State private var transfer: CameraPhotoReceiver.Transfer = .idle
    @State private var interruptedTransfers: [InterruptedTransfer] = []
    @State private var screenWake = CameraTransferScreenWake()
    @State private var importProgress: ImportProgress?
    @State private var importTask: Task<Void, Never>?
    @State private var closing = false
    @State private var failedImports: Set<UUID> = []
    @State private var importedCount = 0
    @State private var message: String?

    private struct InterruptedTransfer: Identifiable {
        let name: String
        let reason: CameraPhotoReceiver.FailureReason
        var id: String { name }
    }

    var body: some View {
        NavigationStack {
            List {
                connectionSection
                if !photos.isEmpty || (!importing && importedCount > 0) {
                    photoSection
                }
            }
            .navigationTitle(language.text("Camera import", "从相机导入"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Done", "完成"), action: closeSheet)
                        .disabled(importing || closing)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let importProgress {
                    importStatus(importProgress)
                } else if !selection.isEmpty {
                    importButton
                }
            }
        }
        .tint(.studioInk)
        .sheet(item: $previewPhoto) { photo in
            CameraPreviewSheet(photo: photo, language: language, selection: $selection)
        }
        .interactiveDismissDisabled(importing || closing || receiver != nil || !photos.isEmpty)
        .task {
            guard !loadedPassword else { return }
            loadSavedPassword()
        }
        .onDisappear {
            screenWake.setTransferActive(false)
            guard !closing else { return }
            let currentReceiver = receiver
            let currentImport = importTask
            let folder = staging
            eventTask?.cancel()
            currentImport?.cancel()
            Task {
                await currentReceiver?.stop(discardPending: true)
                await currentImport?.value
                try? FileManager.default.removeItem(at: folder)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                endReceiving()
                stopImporting()
            }
        }
        .onChange(of: shouldKeepScreenAwake) { _, active in
            screenWake.setTransferActive(active)
        }
    }

    private var importing: Bool { importProgress != nil }

    private var shouldKeepScreenAwake: Bool {
        guard scenePhase == .active, !stopping, !closing else { return false }
        if case .receiving = transfer { return true }
        return false
    }

    private func closeSheet() {
        closing = true
        screenWake.setTransferActive(false)
        eventTask?.cancel()
        Task {
            await receiver?.stop(discardPending: true)
            try? FileManager.default.removeItem(at: staging)
            dismiss()
        }
    }

    private var connectionSection: some View {
        Section {
            if stopping {
                ProgressView(language.text("Stopping receiver…", "正在停止接收…"))
            } else if let address {
                Label(connected ? language.text("Camera connected", "相机已连接")
                      : language.text("Waiting for camera", "等待相机连接"),
                      systemImage: connected ? "checkmark.circle" : "wifi")
                    .foregroundStyle(connected ? Color.studioInk : .secondary)
                if signInRejected {
                    Text(language.text("Check the username and password in the camera’s FTP settings.",
                                       "请检查相机 FTP 设置里的用户名和密码。"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("camera.sign-in-rejected")
                }
                transferStatus
                connectionField(language.text("Host", "主机地址"), value: address.host, id: "host")
                connectionField(language.text("Port", "端口"), value: String(address.port), id: "port")
                connectionField(language.text("User", "用户名"), value: CameraTransferAddress.username, id: "user")
                connectionField(language.text("Password", "密码"), value: address.password, id: "password")
                DisclosureGroup(language.text("Settings on the camera", "相机端设置")) {
                    Text(language.text(
                        "Create an FTP server profile using the details above. Use passive mode when available, turn Secure Protocol off, and use the root folder. On Sony α7C II, enable FTP Function, choose RAW, JPEG, or both, then use FTP Transfer and press Fn to pick individual photos.",
                        "用上面的信息添加 FTP 服务器。如有被动模式选项，优先开启。关闭安全协议，目标目录设为根目录。Sony α7C II 开启 FTP 功能，设置发送 RAW、JPEG 或两者，再进入「FTP 传输」，按 Fn 逐张选择。"
                    ))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                Button(language.text("Stop receiving", "停止接收"), action: endReceiving)
            } else if receiver != nil {
                ProgressView(language.text("Starting receiver…", "正在开启接收…"))
            } else {
                transferStatus
                Button(action: beginReceiving) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "wifi").accessibilityHidden(true)
                        Text(language.text("Start Wi-Fi receiver", "开启 Wi‑Fi 接收"))
                            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("camera.start")
                .disabled(!loadedPassword)
                Toggle(language.text("Reuse camera password", "沿用相机密码"), isOn: Binding(
                    get: { keepsPassword },
                    set: setKeepsPassword
                ))
                .accessibilityIdentifier("camera.reuse-password")
                .disabled(!loadedPassword)
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text(language.text("Wi-Fi transfer", "Wi‑Fi 传输"))
                .foregroundStyle(Color.studioDetail)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(language.text(
                    "Connect this iPhone and an FTP-capable camera or other device to the same trusted Wi-Fi network. FTP is unencrypted. Keep this screen open while sending.",
                    "将 iPhone 和支持 FTP 的相机或其他设备连到同一个可信 Wi‑Fi。FTP 传输未加密，发送时请保持此页面打开。"
                ))
                if keepsPassword, receiver == nil {
                    Text(language.text("The password stays on this iPhone. If the host address changes, update the camera.",
                                       "密码只保存在这部 iPhone 上。主机地址变化时，请更新相机设置。"))
                }
            }
            .foregroundStyle(Color.studioDetail)
        }
    }

    private func loadSavedPassword() {
        defer { loadedPassword = true }
        do {
            if let saved = try CameraTransferPassword.load() {
                password = saved
                keepsPassword = true
            }
        } catch {
            message = language.text("The saved camera password is unavailable. You can still use a temporary password.",
                                    "暂时无法读取已保存的相机密码，仍可使用临时密码。")
        }
    }

    private func setKeepsPassword(_ enabled: Bool) {
        do {
            if enabled {
                try CameraTransferPassword.save(password)
            } else {
                try CameraTransferPassword.forget()
                password = CameraTransferPassword.generate()
            }
            keepsPassword = enabled
            message = nil
        } catch {
            message = language.text("Couldn’t change the saved camera password. Try again while this iPhone is unlocked.",
                                    "无法更改已保存的相机密码，请在 iPhone 解锁后重试。")
        }
    }

    private func connectionField(_ title: String, value: String, id: String) -> some View {
        LabeledContent(title, value: value)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(value)
            .accessibilityIdentifier("camera.connection.\(id)")
    }

    @ViewBuilder
    private var transferStatus: some View {
        if case .receiving(let name, let bytes) = transfer {
            let title = language.text("Receiving photo…", "正在接收照片…")
            let received = bytes.formatted(.byteCount(style: .file).locale(Locale(identifier: language.rawValue)))
            ProgressView {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                    Text(verbatim: name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(verbatim: received).monospacedDigit()
                }
                .font(.footnote)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title) \(name)")
            .accessibilityValue(received)
            .accessibilityIdentifier("camera.transfer-progress")
        }
        if !interruptedTransfers.isEmpty {
            let needsLocalNetwork = interruptedTransfers.contains { $0.reason == .localNetworkAccess }
            VStack(alignment: .leading, spacing: 4) {
                Label(language.text("Photos to resend", "待重新发送的照片"), systemImage: "exclamationmark.circle")
                Text(address == nil
                     ? language.text("Start Wi-Fi receiving, then resend from the camera.", "开启 Wi‑Fi 接收后，请从相机重新发送。")
                     : language.text("Resend from the camera.", "请从相机重新发送。"))
                    .foregroundStyle(.secondary)
                ForEach(interruptedTransfers) { interrupted in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: interrupted.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if interrupted.reason == .notEnoughStorage {
                            Text(language.text("Free up iPhone storage before resending this photo.",
                                               "请先释放 iPhone 存储空间，再重新发送这张照片。"))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if needsLocalNetwork {
                    Text(language.text(
                        "Allow Local Network access in Settings before resending with active FTP. If your camera supports passive FTP, you can use that mode.",
                        "使用主动 FTP 重发前，请在系统设置中允许「本地网络」访问。如果相机支持被动 FTP，也可以切换后发送。"
                    ))
                    .foregroundStyle(.secondary)
                }
            }
            .font(.footnote)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("camera.transfer-interrupted")
            if needsLocalNetwork {
                Button(language.text("Open Settings", "打开系统设置")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .accessibilityIdentifier("camera.local-network-settings")
            }
        }
    }

    private func updateTransfer(_ update: CameraPhotoReceiver.Transfer) {
        switch update {
        case .interrupted(let name, let reason):
            let interrupted = InterruptedTransfer(name: name, reason: reason)
            if let index = interruptedTransfers.firstIndex(where: { $0.name == name }) {
                interruptedTransfers[index] = interrupted
            } else {
                interruptedTransfers.append(interrupted)
            }
            transfer = .idle
        case .completed(let name):
            interruptedTransfers.removeAll { $0.name == name }
            transfer = .idle
        case .idle, .receiving:
            transfer = update
        }
    }

    private var photoSection: some View {
        Section {
            ForEach(photos) { photo in
                HStack(spacing: 12) {
                    Button { previewPhoto = photo } label: {
                        Group {
                            if let thumbnail = photo.thumbnail {
                                Image(decorative: thumbnail.image, scale: 1, orientation: Image.Orientation(thumbnail.orientation))
                                    .resizable().scaledToFill()
                            } else {
                                Color.studioSurface.overlay(Image(systemName: "photo").foregroundStyle(.secondary))
                            }
                        }
                        .frame(width: 54, height: 44)
                        .clipShape(.rect(cornerRadius: 6))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(language.text("Preview \(photo.name)", "预览 \(photo.name)"))
                    .accessibilityIdentifier("camera.preview")

                    Button {
                        if selection.contains(photo.id) { selection.remove(photo.id) } else { selection.insert(photo.id) }
                    } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(photo.name).lineLimit(1).truncationMode(.middle)
                                Text(failedImports.contains(photo.id)
                                     ? language.text("Import failed", "导入失败") : photo.format)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: selection.contains(photo.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selection.contains(photo.id) ? Color.studioInk : .secondary)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(photo.name)
                    .accessibilityValue(failedImports.contains(photo.id)
                                        ? language.text("Import failed", "导入失败") : photo.format)
                    .accessibilityIdentifier("camera.receipt")
                    .accessibilityAddTraits(selection.contains(photo.id) ? .isSelected : [])
                }
                .disabled(importing)
            }
            if !importing && importedCount > 0 {
                Text(language.text("\(importedCount) added to Recent Projects", "已添加 \(importedCount) 张到最近项目"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("camera.imported-count")
            }
        } header: {
            HStack {
                Text(language.text("Received photos", "已接收照片"))
                Spacer()
                if photos.count > 1 {
                    let allSelected = selection.count == photos.count
                    Button {
                        selection = allSelected ? [] : Set(photos.map(\.id))
                    } label: {
                        Text(allSelected ? language.text("Clear selection", "清除选择") :
                                 language.text("Select all", "全选"))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .textCase(nil)
                    .disabled(importing)
                    .accessibilityIdentifier("camera.select-all")
                }
            }
        }
    }

    private var importButton: some View {
        Button(action: startImporting) {
            Text(language.text("Import selected (\(selection.count))", "导入所选（\(selection.count)）"))
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .foregroundStyle(Color.white)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
        .accessibilityIdentifier("camera.import-selected")
    }

    private func importStatus(_ progress: ImportProgress) -> some View {
        let index = min(progress.processed + 1, progress.total)
        let status = progress.stopping
            ? language.text("Stopping import…", "正在停止导入…")
            : language.text("Importing \(index) of \(progress.total)…", "正在导入第 \(index) 张，共 \(progress.total) 张…")
        return VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: Double(progress.processed), total: Double(progress.total)) {
                Text(status).font(.footnote)
            }
            .accessibilityLabel(status)
            .accessibilityValue(language.text("\(progress.processed) of \(progress.total)",
                                               "已处理 \(progress.processed) 张，共 \(progress.total) 张"))
            .accessibilityIdentifier("camera.import-progress")

            Button(language.text("Stop import", "停止导入"), action: stopImporting)
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .disabled(progress.stopping || progress.processed == progress.total)
                .accessibilityIdentifier("camera.stop-import")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func startImporting() {
        let queued = photos.filter { selection.contains($0.id) }
        guard !queued.isEmpty, !importing, !closing else { return }
        importProgress = ImportProgress(total: queued.count)
        importTask = Task {
            defer {
                importTask = nil
                importProgress = nil
            }
            await importPhotos(queued)
        }
    }

    private func stopImporting() {
        guard let importProgress, !importProgress.stopping,
              importProgress.processed < importProgress.total else { return }
        self.importProgress?.stopping = true
        importTask?.cancel()
    }

    private func beginReceiving() {
        #if targetEnvironment(simulator)
        let loopback = ProcessInfo.processInfo.arguments.contains("-camera-import-test-loopback")
        let host = loopback ? "127.0.0.1" : nil
        let port = loopback ? .any : CameraTransferAddress.cameraPort
        #else
        let host: String? = nil
        let port = CameraTransferAddress.cameraPort
        #endif
        message = nil
        signInRejected = false
        let (stream, continuation) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let receiver = CameraPhotoReceiver(folder: staging, host: host, port: port,
                                           password: password, completed: completed) {
            continuation.yield($0)
        }
        events = continuation
        self.receiver = receiver
        eventTask = Task {
            for await event in stream {
                guard !Task.isCancelled else { break }
                switch event {
                case .listening(let value): address = value
                case .connected(let active):
                    connected = active
                    if active { signInRejected = false }
                case .signInRejected: signInRejected = true
                case .transfer(let state): updateTransfer(state)
                case .received(let photo):
                    photos.append(photo)
                    completed.insert(photo.fingerprint)
                case .failed(let reason):
                    message = switch reason {
                    case .needsWiFi:
                        language.text("Join a Wi-Fi network with an IPv4 address, then try again.",
                                      "请连接可以取得 IPv4 地址的 Wi‑Fi，再试一次。")
                    case .wifiAddressChanged:
                        language.text("The Wi-Fi address changed or became unavailable. Start receiving again and check the host in your camera’s FTP settings.",
                                      "Wi‑Fi 地址已更改或暂不可用。请重新开启接收，并核对相机 FTP 设置中的主机地址。")
                    case .notEnoughStorage:
                        language.text("Free up iPhone storage, then start Wi-Fi receiving again.",
                                      "请释放 iPhone 存储空间，再开启 Wi‑Fi 接收。")
                    case .other, .localNetworkAccess:
                        language.text("Couldn’t start Wi-Fi receiving. Check your connection and try again.",
                                      "无法开启 Wi‑Fi 接收。请检查网络后重试。")
                    }
                    endReceiving()
                }
            }
        }
        receiver.start()
    }

    private func endReceiving() {
        guard let active = receiver, !stopping else { return }
        stopping = true
        screenWake.setTransferActive(false)
        let continuation = events
        let notifications = eventTask
        Task {
            await active.stop()
            continuation?.finish()
            await notifications?.value
            receiver = nil
            events = nil
            eventTask = nil
            address = nil
            connected = false
            signInRejected = false
            if case .receiving(let name, _) = transfer { updateTransfer(.interrupted(name: name)) }
            stopping = false
        }
    }

    private func importPhotos(_ queued: [ReceivedCameraPhoto]) async {
        var imported: [MobileProject] = []
        let sources = queued.map(LocalPhotoSource.camera)
        _ = await LocalPhotoBatch.run(sources, opener: opener, isCurrent: { !closing }) { processed, project in
            importProgress?.processed = processed
            let photo = queued[processed - 1]
            guard let project else {
                failedImports.insert(photo.id)
                return
            }
            imported.append(project)
            failedImports.remove(photo.id)
            selection.remove(photo.id)
            photos.removeAll { $0.id == photo.id }
            importedCount += 1
            try? FileManager.default.removeItem(at: photo.file.deletingLastPathComponent())
        }
        if !imported.isEmpty { onImport(imported) }
    }
}

private struct CameraPreviewSheet: View {
    let photo: ReceivedCameraPhoto
    let language: AppLanguage
    @Binding var selection: Set<UUID>

    @Environment(\.dismiss) private var dismiss
    @State private var preview: RawEmbeddedPreview.Frame?
    @State private var loading = true

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Group {
                    if let preview {
                        Image(preview.image, scale: 1, orientation: Image.Orientation(preview.orientation),
                              label: Text(verbatim: photo.name))
                            .resizable().scaledToFit()
                            .accessibilityIdentifier("camera.preview.image")
                    } else if loading {
                        ProgressView()
                    } else {
                        Text(language.text("Preview unavailable", "无法预览此文件"))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: 5) {
                    Text(photo.name).font(.subheadline).multilineTextAlignment(.center)
                        .lineLimit(2).truncationMode(.middle)
                    if photo.format == "RAW", preview != nil {
                        Text(language.text("Camera-embedded preview", "相机内嵌预览"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button {
                        if selection.contains(photo.id) { selection.remove(photo.id) } else { selection.insert(photo.id) }
                    } label: {
                        Text(selection.contains(photo.id) ? language.text("Deselect", "取消选中")
                             : language.text("Select for import", "选中以导入"))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.studioInk)
                    .foregroundStyle(Color.white)
                    .accessibilityIdentifier("camera.preview.select")
                }
            }
            .padding(16)
            .navigationTitle(language.text("Photo preview", "照片预览"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Close", "关闭")) { dismiss() }
                        .accessibilityIdentifier("camera.preview.close")
                }
            }
        }
        .task {
            let photo = photo
            let load = Task.detached(priority: .userInitiated) { photo.preview() }
            let frame = await withTaskCancellationHandler { await load.value } onCancel: { load.cancel() }
            guard !Task.isCancelled else { return }
            preview = frame
            loading = false
        }
    }
}
