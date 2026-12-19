import SwiftUI

struct AgentPrivacyView: View {
    let configuration: ProviderConfiguration
    let language: AppLanguage
    let onRemove: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var permissionReset = false
    @State private var limits: OpenRouterLimits?
    @State private var confirmedAt: Date?
    @State private var checking = false
    @State private var message: String?
    @State private var confirmRemoval = false
    @State private var protection: KeyProtection?
    @State private var saved = false
    private let history = AgentActivity.shared
    private let keys = ProviderKeyStore()

    var body: some View {
        Form {
            Section {
                Label(language.text("On this iPhone only", "仅保存在此 iPhone"), systemImage: "lock.shield")
                if !configuration.isUnconfigured {
                    LabeledContent(language.text("Destination", "发送至"), value: configuration.host)
                    if configuration.usesOneTimeKey {
                        Text(language.text("One request only. No saved key is used.", "仅本次使用，不读取已保存的密钥。"))
                    } else if let protection {
                        LabeledContent(language.text("Saved protection", "已保存的保护方式"), value: protection.title(language))
                    } else if saved {
                        Text(language.text("Review key protection in Settings.", "请在设置中检查密钥保护方式。"))
                    } else { Text(language.text("No saved key", "未保存密钥")) }
                }
                Button(language.text("Lock now", "立即锁定"), systemImage: "lock") {
                    AgentAccess.lock()
                    limits = nil
                    message = language.text("The next key use requires authentication.", "下次使用已保存的密钥时需验证身份。")
                }
                .accessibilityIdentifier("security.lock")
            } footer: {
                Text(language.text("Saved keys do not sync through iCloud. Removing your passcode invalidates protected keys. Keep a recovery option with your provider.",
                                   "已保存的密钥不通过 iCloud 同步。移除锁屏密码会使受保护的密钥失效，请保留在服务商处重新获取密钥的方式。"))
            }
            Section(language.text("Agent permissions", "Agent 权限")) {
                Label(language.text("No tool can read the key", "工具无法读取密钥"), systemImage: "key.slash")
                if !permissionReset && AgentSendPermission.allows(configuration) {
                    Button(language.text("Ask again before sending", "下次发送前重新确认"), systemImage: "hand.raised") {
                        AgentSendPermission.reset()
                        onRemove()
                        permissionReset = true
                    }
                    .accessibilityIdentifier("security.resetConsent")
                } else {
                    Label(language.text("The next send requires approval", "下次发送前需确认"), systemImage: "hand.raised")
                }
                Label(language.text("Optional previews omit EXIF and GPS", "可选预览移除 EXIF 和 GPS"), systemImage: "photo")
                Text(ProviderConfiguration.region == .mainland
                     ? language.text("Review every send and retry. The selected mainland service receives the key for authentication and may charge for usage. Photos stay local unless you attach them.",
                                     "每次发送和重试都需确认。所选国内服务商会收到用于鉴权的密钥，可能按用量计费。未主动附加的照片留在本机。")
                     : language.text("The selected service receives your credential for authentication. A gateway can process your data. Verify its address before sending.",
                                   "所选服务会收到用于鉴权的凭据。网关也可能处理数据，请在发送前核对地址。"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if configuration.canAuthorizeOpenRouter && !configuration.usesOneTimeKey { openRouter }
            if let message { Text(message).font(.footnote) }
            Section {
                NavigationLink {
                    activity
                } label: {
                    Label(language.text("Recent activity", "最近请求"), systemImage: "clock")
                }
                .accessibilityIdentifier("security.history")
                Button(language.text("Delete all saved AI keys", "删除本机全部 AI 密钥"), role: .destructive) {
                    confirmRemoval = true
                }
                .accessibilityIdentifier("security.delete-all")
            } footer: {
                Text(language.text("Deleting a local key does not revoke it with the provider. Revoke it in your provider account if exposed.",
                                   "删除本机密钥不会撤销服务商端授权。若怀疑泄露，请前往服务商账户撤销密钥。"))
            }
        }
        .modifier(AgentPrivacyCover())
        .navigationTitle(language.text("Security & Privacy", "安全与隐私"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            saved = keys.contains(for: configuration)
            protection = try? keys.protection(for: configuration)
        }
        .onChange(of: phase) { _, phase in if phase == .background { limits = nil; checking = false } }
        .onDisappear { if checking { AgentAccess.lock(); checking = false } }
        .task(id: checking) {
            guard checking else { return }
            let grant = AgentAccess.generation
            defer { checking = false }
            do {
                let result = try await AgentConnection().limits(configuration, language: language, grant: grant)
                try AgentAccess.check(grant)
                limits = result
                confirmedAt = Date()
            } catch { if !Task.isCancelled { message = ProviderIssue.from(error, language: language).message } }
        }
        .confirmationDialog(language.text("Delete all AI keys from this iPhone?", "从这台 iPhone 删除所有 AI 密钥？"),
                            isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button(language.text("Delete all keys", "删除全部密钥"), role: .destructive) {
                do {
                    try keys.delete()
                    history.clear()
                    onRemove()
                    dismiss()
                } catch { message = ProviderIssue.from(error, language: language).message }
            }
        }
    }

    private var openRouter: some View {
        Section("OpenRouter") {
            if let limits {
                LabeledContent(language.text("Limit", "额度"), value: usd(limits.limit))
                LabeledContent(language.text("Remaining", "剩余"), value: usd(limits.limitRemaining))
                LabeledContent(language.text("Usage", "已用"), value: usd(limits.usage))
                if let reset = limits.limitReset {
                    LabeledContent(language.text("Resets", "重置周期"), value: language.text(reset, ["daily":"每日","weekly":"每周","monthly":"每月"][reset] ?? reset))
                }
                LabeledContent(language.text("Expiry", "到期时间"), value: limits.expiresAt ?? language.text("No expiry", "未设期限"))
                if limits.includeByokInLimit != true {
                    Text(language.text("Upstream BYOK usage may fall outside this limit.", "上游自带密钥的用量可能不计入此限额。"))
                }
                if let confirmedAt { Text(confirmedAt.formatted()).font(.caption).foregroundStyle(.secondary) }
            }
            Button(language.text("Check saved key limits", "查询已保存密钥的限额")) {
                message = nil
                limits = nil
                checking = true
            }
            .disabled(checking || protection == nil)
            .accessibilityIdentifier("security.limits")
            if checking { ProgressView() }
            Link(language.text("Manage keys at OpenRouter", "前往 OpenRouter 管理密钥"),
                 destination: URL(string: "https://openrouter.ai/settings/keys")!)
            Text(language.text("Checking sends the saved credential to OpenRouter, without a message or photo. Suggested limits are not verified limits.",
                               "查询时仅向 OpenRouter 提交已保存的鉴权凭据，不发送消息或照片。建议限额以授权后的实际查询为准。"))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func usd(_ value: Double?) -> String {
        value?.formatted(.currency(code: "USD").precision(.fractionLength(2...5))) ?? language.text("Not set", "未设置")
    }

    private var activity: some View {
        List {
            Section {
                ForEach(history.entries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.provider + " · " + title(entry.operation))
                        if let destination = entry.destination {
                            Text(destination).font(.caption)
                            Text(language.text("JPEG previews", "JPEG 预览数量") + " · " + String(entry.photos))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Text(entry.date.formatted() + (entry.tokens.map { " · \($0) tokens" } ?? ""))
                            .foregroundStyle(.secondary).font(.caption)
                    }
                }
                if history.entries.isEmpty { Text(language.text("No recent requests", "暂无最近请求")) }
                else { Button(language.text("Clear activity", "清空记录"), role: .destructive) { history.clear() } }
            } footer: {
                Text(language.text("Up to 30 successful requests in memory. No messages, photos or keys. Counts come from the provider and may differ from billing.",
                                   "仅在内存中保留最近 30 次成功请求，不含消息、照片或密钥。用量由服务商返回，以实际账单为准。"))
            }
        }
        .modifier(AgentPrivacyCover())
        .navigationTitle(language.text("Recent activity", "最近请求"))
    }

    private func title(_ operation: AgentActivity.Operation) -> String {
        switch operation {
        case .summary: language.text("Summary", "文字摘要")
        case .preview: language.text("Summary and preview", "摘要与预览")
        case .models: language.text("Find models", "查找模型")
        case .limits: language.text("Check limits", "查询限额")
        }
    }
}

/// Cover credentials and request summaries in app-switcher snapshots.
struct AgentPrivacyCover: ViewModifier {
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content.overlay {
            if phase != .active {
                ZStack {
                    Color(uiColor: .systemBackground).ignoresSafeArea()
                    Image(systemName: "lock.shield").font(.largeTitle)
                }
                .accessibilityHidden(true)
            }
        }
    }
}
