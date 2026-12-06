import SwiftUI

struct CameraImportSheet: View {
    static let stagingRoot: URL = {
        let root = URL.temporaryDirectory.appending(path: "LumaSway Camera Inbox", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: root)
        return root
    }()

    let language: AppLanguage
    let opener: ProjectOpener
    let onImport: @MainActor () async -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var staging = CameraImportSheet.stagingRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    @State private var receiver: CameraPhotoReceiver?
    @State private var eventTask: Task<Void, Never>?
    @State private var address: CameraTransferAddress?
    @State private var connected = false
    @State private var photos: [ReceivedCameraPhoto] = []
    @State private var selection: Set<UUID> = []
    @State private var transferring = false
    @State private var importing = false
    @State private var closing = false
    @State private var failedImports: Set<UUID> = []
    @State private var importedCount = 0
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                connectionSection
                if !photos.isEmpty || transferring || importedCount > 0 {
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
                if !selection.isEmpty || importing {
                    importButton
                }
            }
        }
        .interactiveDismissDisabled(importing || closing || receiver != nil || !photos.isEmpty)
        .onDisappear {
            guard !closing else { return }
            let currentReceiver = receiver
            let folder = staging
            eventTask?.cancel()
            Task {
                await currentReceiver?.stop()
                try? FileManager.default.removeItem(at: folder)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { endReceiving() }
        }
    }

    private func closeSheet() {
        closing = true
        eventTask?.cancel()
        Task {
            await receiver?.stop()
            try? FileManager.default.removeItem(at: staging)
            dismiss()
        }
    }

    private var connectionSection: some View {
        Section {
            if let address {
                Label(connected ? language.text("Camera connected", "相机已连接")
                      : language.text("Waiting for camera", "等待相机连接"),
                      systemImage: connected ? "checkmark.circle" : "wifi")
                    .foregroundStyle(connected ? Color.filmAccent : .secondary)
                connectionField(language.text("Host", "主机地址"), value: address.host, id: "host")
                connectionField(language.text("Port", "端口"), value: String(address.port), id: "port")
                connectionField(language.text("User", "用户名"), value: CameraTransferAddress.username, id: "user")
                connectionField(language.text("Password", "密码"), value: address.password, id: "password")
                DisclosureGroup(language.text("Settings on the camera", "相机端设置")) {
                    Text(language.text(
                        "Create a passive FTP server profile using the details above. Set Secure Protocol to Off and use the root folder. On Sony α7C II, enable FTP Function, choose RAW, JPEG, or both, then use FTP Transfer and press Fn to pick individual photos.",
                        "用上面的信息添加 FTP 服务器，启用被动模式，关闭安全协议，目标目录设为根目录。Sony α7C II 开启 FTP 功能，设置发送 RAW、JPEG 或两者，再进入「FTP 传输」，按 Fn 逐张选择。"
                    ))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                Button(language.text("Stop receiving", "停止接收"), action: endReceiving)
            } else if receiver != nil {
                ProgressView(language.text("Starting receiver…", "正在开启接收…"))
            } else {
                Button(action: beginReceiving) {
                    Label(language.text("Start Wi-Fi receiver", "开启 Wi‑Fi 接收"), systemImage: "wifi")
                }
                .accessibilityIdentifier("camera.start")
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text(language.text("Wi-Fi transfer", "Wi‑Fi 传输"))
        } footer: {
            Text(language.text(
                "Connect the iPhone and an FTP-capable camera to the same trusted Wi-Fi network. FTP is unencrypted. Keep this screen open while sending.",
                "把 iPhone 和支持 FTP 的相机连到同一个可信 Wi‑Fi。FTP 传输未加密，发送时请保持此页面打开。"
            ))
        }
    }

    private func connectionField(_ title: String, value: String, id: String) -> some View {
        LabeledContent(title, value: value)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(value)
            .accessibilityIdentifier("camera.connection.\(id)")
    }

    private var photoSection: some View {
        Section {
            if transferring {
                ProgressView(language.text("Receiving photo…", "正在接收照片…"))
            }
            ForEach(photos) { photo in
                Button {
                    if selection.contains(photo.id) { selection.remove(photo.id) } else { selection.insert(photo.id) }
                } label: {
                    HStack(spacing: 12) {
                        Group {
                            if let thumbnail = photo.thumbnail {
                                Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
                            } else {
                                Color.filmPanel.overlay(Image(systemName: "photo").foregroundStyle(.secondary))
                            }
                        }
                        .frame(width: 54, height: 44)
                        .clipShape(.rect(cornerRadius: 6))
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(photo.name).lineLimit(1)
                            Text(failedImports.contains(photo.id)
                                 ? language.text("Import failed", "导入失败") : photo.format)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: selection.contains(photo.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selection.contains(photo.id) ? Color.filmAccent : .secondary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(photo.name)
                .accessibilityValue(failedImports.contains(photo.id)
                                    ? language.text("Import failed", "导入失败") : photo.format)
                .accessibilityIdentifier("camera.receipt")
                .accessibilityAddTraits(selection.contains(photo.id) ? .isSelected : [])
                .disabled(importing)
            }
            if importedCount > 0 {
                Text(language.text("\(importedCount) added to Recent Projects", "已添加 \(importedCount) 张到最近项目"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("camera.imported-count")
            }
        } header: {
            Text(language.text("Received photos", "已接收照片"))
        }
    }

    private var importButton: some View {
        Button {
            importing = true
            let queued = photos.filter { selection.contains($0.id) }
            Task { await importPhotos(queued) }
        } label: {
            HStack {
                if importing { ProgressView().tint(Color.filmCanvas) }
                Text(importing ? language.text("Importing…", "正在导入…")
                     : language.text("Import selected (\(selection.count))", "导入所选（\(selection.count)）"))
            }
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .foregroundStyle(Color.filmCanvas)
        .disabled(importing)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
        .accessibilityIdentifier("camera.import-selected")
    }

    private func beginReceiving() {
        #if targetEnvironment(simulator)
        let useLoopback = ProcessInfo.processInfo.arguments.contains("-camera-import-test-loopback")
        #else
        let useLoopback = false
        #endif
        guard let host = useLoopback ? "127.0.0.1" : CameraTransferAddress.wifiIPv4 else {
            message = language.text("Connect this iPhone to Wi-Fi and try again.", "请先将 iPhone 连到 Wi‑Fi，再试一次。")
            return
        }
        message = nil
        let (stream, continuation) = AsyncStream.makeStream(of: CameraPhotoReceiver.Event.self)
        let receiver = CameraPhotoReceiver(folder: staging, host: host, port: useLoopback ? .any : 21210) {
            continuation.yield($0)
        }
        self.receiver = receiver
        eventTask = Task {
            for await event in stream {
                guard !Task.isCancelled else { break }
                switch event {
                case .listening(let value): address = value
                case .connected(let active): connected = active
                case .transferring(let active): transferring = active
                case .received(let photo): photos.append(photo)
                case .failed:
                    message = language.text("Couldn’t start Wi-Fi receiving. Check your connection and try again.",
                                            "无法开启 Wi‑Fi 接收。请检查网络后重试。")
                    endReceiving()
                }
            }
        }
        receiver.start()
    }

    private func endReceiving() {
        guard let active = receiver else { return }
        address = nil
        connected = false
        transferring = false
        eventTask?.cancel()
        eventTask = nil
        Task {
            await active.stop()
            if receiver === active { receiver = nil }
        }
    }

    private func importPhotos(_ queued: [ReceivedCameraPhoto]) async {
        defer { importing = false }
        var imported: Set<UUID> = []
        for photo in queued {
            do {
                _ = try await opener.importFile(photo.file, scoped: false)
                imported.insert(photo.id)
                failedImports.remove(photo.id)
                try? FileManager.default.removeItem(at: photo.file.deletingLastPathComponent())
            } catch {
                failedImports.insert(photo.id)
            }
        }
        if !imported.isEmpty {
            selection.subtract(imported)
            photos.removeAll { imported.contains($0.id) }
            importedCount += imported.count
            await onImport()
        }
    }
}
