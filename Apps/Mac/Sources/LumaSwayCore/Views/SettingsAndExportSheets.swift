import SwiftUI

/// BYOK AI provider settings sheet storing keys securely in macOS Keychain.
public struct AiSettingsSheet: View {
    @Bindable var vm: EditorViewModel
    @State private var apiKeyDraft: String = ""

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(vm.strings.aiSettings)
                .font(.title3.weight(.semibold))

            Form {
                Picker(vm.strings.providerLabel, selection: $vm.selectedProviderId) {
                    ForEach(vm.providers) { p in
                        Text("\(p.displayName.text(for: vm.language)) (\(p.region))")
                            .tag(p.id)
                    }
                }
                .onChange(of: vm.selectedProviderId) {
                    apiKeyDraft = KeychainVault.loadKey(forProvider: vm.selectedProviderId)
                }

                if let active = vm.providers.first(where: { $0.id == vm.selectedProviderId }) {
                    TextField(
                        vm.strings.modelLabel,
                        text: $vm.customModelId,
                        prompt: Text(active.defaultModel.isEmpty ? "gpt-4.1-mini" : active.defaultModel)
                    )
                    TextField(
                        vm.strings.baseUrlLabel,
                        text: $vm.customBaseUrl,
                        prompt: Text(active.baseUrl)
                    )
                    if !active.offline {
                        SecureField(vm.strings.apiKeyLabel, text: $apiKeyDraft)
                    }
                }

                Toggle(vm.strings.aiSendPreviewToggle, isOn: $vm.aiSendPreview)
            }
            .formStyle(.grouped)

            Text(vm.strings.privacyNotice)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            HStack {
                Spacer()
                Button(vm.strings.done) {
                    if vm.selectedProviderId != "mock" {
                        KeychainVault.saveKey(apiKeyDraft, forProvider: vm.selectedProviderId)
                    }
                    vm.showSettingsSheet = false
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            apiKeyDraft = KeychainVault.loadKey(forProvider: vm.selectedProviderId)
        }
    }
}

/// Export configuration sheet supporting JPEG, PNG, 16-bit TIFF, WebP, sRGB, and Display P3.
public struct ExportSheet: View {
    @Bindable var vm: EditorViewModel
    @State private var format: String = "jpeg"
    @State private var colorSpace: String = "srgb"
    @State private var quality: Double = 92
    @State private var maxEdgeText: String = "0"

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(vm.strings.exportPhoto)
                .font(.title3.weight(.semibold))

            Form {
                Picker(vm.strings.exportFormat, selection: $format) {
                    Text("JPEG (8-bit)").tag("jpeg")
                    Text("PNG (Lossless)").tag("png")
                    Text("TIFF (16-bit)").tag("tiff16")
                    Text("WebP (Lossless)").tag("webp")
                }

                Picker(vm.strings.exportColorSpace, selection: $colorSpace) {
                    Text("sRGB").tag("srgb")
                    Text("Display P3").tag("display-p3")
                }

                if format == "jpeg" {
                    HStack {
                        Text(vm.strings.exportQuality)
                        Slider(value: $quality, in: 60...100, step: 1)
                        Text("\(Int(quality))")
                            .monospacedDigit()
                            .frame(width: 34)
                    }
                }

                TextField(vm.strings.exportMaxEdge, text: $maxEdgeText)
            }
            .formStyle(.grouped)

            HStack {
                Button(vm.strings.close, role: .cancel) {
                    vm.showExportSheet = false
                }
                Spacer()
                Button(vm.strings.saveAs, systemImage: "square.and.arrow.up") {
                    let edge = UInt32(maxEdgeText.trimmingCharacters(in: .whitespaces)) ?? 0
                    vm.exportPhoto(
                        format: format,
                        colorSpace: colorSpace,
                        quality: UInt8(quality),
                        maxEdge: edge
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

/// Offline Apache-2.0 and third-party attribution notices sheet.
public struct LicensesSheet: View {
    @Bindable var vm: EditorViewModel

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(vm.strings.aboutLicenses)
                    .font(.title3.weight(.semibold))
                Spacer()
                Button(vm.strings.close) {
                    vm.showLicensesSheet = false
                }
            }

            ScrollView {
                Text(vm.licenseNotices)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(20)
        .frame(width: 560, height: 420)
    }
}
