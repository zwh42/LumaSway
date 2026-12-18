#if !LUMASWAY_LOCAL_ADVISOR_ONLY
import SwiftUI

struct AgentConnectionNotice: View {
    @Bindable var vm: EditorViewModel
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        if let hint = vm.connectionHint {
            Button { vm.openConnectionChoices() } label: {
                HStack(spacing: 9) {
                    Image(systemName: "powerplug")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(hint == .untested
                             ? (zh ? "本机服务尚未验证" : "Local server not verified")
                             : (zh ? "尚未接入大模型" : "No model connected"))
                            .font(.callout.weight(.semibold))
                        Text(zh ? "本机模型、官方 API 或外部 Agent" : "Local models, APIs or external agents")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(zh ? "接入" : "Connect").font(.callout.weight(.medium))
                    Image(systemName: "chevron.right").font(.caption)
                }
                .padding(10)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14).padding(.bottom, 10)
            .disabled(vm.isGeneratingAI)
        }
    }
}

struct AgentConnectionOptions: View {
    @Bindable var vm: EditorViewModel
    @State private var route: Route = .model
    @State private var copied = false
    @State private var response = ""
    @State private var error: String?
    private var zh: Bool { vm.language == .zhCN }
    private enum Route { case model, mcp, acp, proposal }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                AgentRobotIcon(size: 22)
                Text(zh ? "接入 Agent" : "Connect Agent").font(StudioStyle.heading)
                Spacer()
                Button(zh ? "模型设置" : "Model settings", systemImage: "gearshape") {
                    vm.showingConnectionChoices = false
                }
            }
            Picker(zh ? "接入方式" : "Connection", selection: $route) {
                Text(zh ? "大模型" : "Models").tag(Route.model)
                Text("CC Switch / MCP").tag(Route.mcp)
                Text("ACP").tag(Route.acp)
                Text(zh ? "粘贴方案" : "Import proposal").tag(Route.proposal)
            }.labelsHidden().pickerStyle(.segmented)
            Group {
                switch route {
                case .model: modelChoices
                case .mcp, .acp: bridge
                case .proposal: proposal
                }
            }.frame(maxWidth: .infinity, minHeight: 252, alignment: .topLeading)
            if let error { Text(error).font(.callout).foregroundStyle(.secondary) }
            Divider()
            HStack {
                if route == .model {
                    Button(zh ? "使用离线顾问" : "Use offline advisor") {
                        vm.selectedProviderId = "mock"
                        vm.showSettingsSheet = false
                    }
                }
                Spacer()
                Button(vm.strings.close) { vm.showSettingsSheet = false }.keyboardShortcut(.cancelAction)
                if route == .proposal {
                    Button(zh ? "校验并预览" : "Validate and preview") {
                        Task {
                            do {
                                try await vm.learnPreset(.external(response))
                                vm.showSettingsSheet = false
                            } catch { self.error = error.localizedDescription }
                        }
                    }.keyboardShortcut(.defaultAction)
                        .disabled(!vm.canAdjust || vm.isGeneratingAI || response.isEmpty)
                }
            }
        }
        .padding(22).frame(width: 568)
        .disabled(vm.readingLook)
        .onChange(of: route) { copied = false; error = nil }
    }

    private var modelChoices: some View {
        VStack(alignment: .leading, spacing: 0) {
            option("cpu", zh ? "本机模型" : "Local model",
                   zh ? "通过 Ollama 或 LM Studio 连接本机服务" : "Connect to Ollama or LM Studio on this Mac", "ollama")
            Divider()
            option("key", zh ? "官方 API" : "Provider API",
                   zh ? "OpenAI、Anthropic、DeepSeek 等开放平台的专用密钥" : "Use an API key from OpenAI, Anthropic, DeepSeek or others", "openai")
            Divider()
            option("person.badge.key", zh ? "Agent 套餐" : "Agent plans",
                   zh ? "选择允许本人交互使用的套餐和区域，填入对应密钥" : "Choose a plan and region that allow personal interactive use", "minimax-plan")
            Divider()
            option("safari", zh ? "OpenRouter 网页授权" : "OpenRouter sign-in",
                   zh ? "在官方页面授权签发 API 密钥，按平台规则计费" : "Authorize an API key on OpenRouter. Provider charges may apply.", "openrouter")
            Divider()
            option("network", zh ? "自定义兼容服务" : "Compatible endpoint",
                   zh ? "仅使用可信、有权访问的 OpenAI 或 Anthropic 兼容接口" : "Use an authorized, trusted OpenAI or Anthropic-compatible API", "custom")
            Divider()
            Text(zh ? "未连接也可用修前修后和文字教程。第三方订阅请留在官方支持的客户端内使用。"
                    : "Before & After and Tutorial work offline. Use subscriptions in supported clients.")
                .font(.callout).foregroundStyle(.secondary).padding(.top, 12)
        }
    }

    private func option(_ symbol: String, _ title: String, _ subtitle: String, _ provider: String) -> some View {
        Button { vm.chooseModelProvider(provider) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title3).frame(width: 25)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.semibold))
                    Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }.padding(.vertical, 10).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var bridge: some View {
        let acp = route == .acp
        let config = (try? ExternalAgentBridge.configuration(acp: acp)) ?? ""
        return VStack(alignment: .leading, spacing: 10) {
            Text(acp ? (zh ? "把弄影用作离线 ACP Agent" : "Use LumaSway as an offline ACP agent")
                     : (zh ? "让外部 Agent 查询弄影预设" : "Give external agents access to the preset catalog"))
                .font(.headline)
            Text(acp
                 ? (zh ? "在支持自定义 Agent 的宿主中合并以下配置。仅支持 ACP v1 文字教程子集，按普通照片解析，需关闭附加 MCP 服务。"
                       : "Merge this entry into a compatible host. This ACP v1 subset accepts text lessons for raster photos only. Disable attached MCP servers.")
                 : (zh ? "复制到 CC Switch 的 MCP 管理或兼容客户端，按需启用。仅提供参数、预设和文字教程解析，不读照片或项目。"
                       : "Add this entry in CC Switch MCP management or a compatible host. It exposes controls, presets and tutorial parsing with no photo or project access."))
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(config).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.padding(10).frame(height: 134).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Button(copied ? (zh ? "已复制" : "Copied") : (zh ? "复制配置" : "Copy config"),
                       systemImage: copied ? "checkmark" : "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(config, forType: .string)
                }
                Spacer()
                Text(zh ? "配置中不含密钥或照片路径" : "No keys or photo paths in the configuration")
                    .foregroundStyle(.secondary).font(.caption)
            }
        }
    }

    private var proposal: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(zh ? "粘贴外部 Agent 返回的 JSON" : "Paste the JSON returned by your agent").font(.headline)
            Text(#"{"operations":[{"op":"set","id":"light.exposure","value":0.3}]}"#)
                .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            TextEditor(text: $response).font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden).padding(8).frame(height: 154)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel(zh ? "外部调色方案" : "External adjustments")
            Text(vm.canAdjust
                 ? (zh ? "支持设置和重置参数。请先导入 LUT 和蒙版，勿粘贴密钥或账号。" : "Set or reset controls. Import LUTs and masks first. Keep credentials out.")
                 : (zh ? "请先打开目标照片并完成当前预览。" : "Open a target photo and finish the current preview first."))
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

#endif
