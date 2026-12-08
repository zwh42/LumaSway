# AI 订阅、Coding Plan 与网页登录接入指南（持续维护核心能力）

[English](ai-providers-and-subscriptions.md) · [返回首页](../../README.zh-CN.md) · [唯一配置真相源](../../knowledge/provider-catalog.json) · [校验脚本](../../scripts/verify_provider_catalog.py)

**目录版本** `2026.12.07` · **复核周期** 每 30 天 · **适用范围** `lumasway` CLI、macOS App、Rust 内核（`lumasway-ai`）与跨平台 FFI

本指南说明弄影（LumaSway）如何接入主流大模型厂商的网页版订阅（OAuth / 设备码）、官方 Coding Plan 套餐、开放平台 API、本机离线模型，以及外部 Agent（MCP）。此能力是弄影长期重点维护项，所有厂商端点、OAuth 参数与合规状态统一收口到 [knowledge/provider-catalog.json](../../knowledge/provider-catalog.json)。

---

## 1. 行业参考实现深度调研（OpenCode、Kimi Code、ZCode、pi、oh-my-pi、omo）

弄影的订阅与套餐架构基于对六个主流开源 Agent 工具的横向调研设计：

| 参考项目 | 认证与凭据落盘机制 | 覆盖的订阅与套餐模式 | 弄影吸收的设计 |
| :--- | :--- | :--- | :--- |
| **OpenCode** | 集中式 `auth.json` + `opencode auth login/list/logout`，动态模型发现 | ChatGPT Codex OAuth、GitHub Copilot 设备流、Z.AI Coding Plan、OpenRouter；已依 Anthropic 政策移除 Claude 个人订阅 OAuth | 统一 `auth.json` 凭据存储、`lumasway auth login/status/logout`、严格尊重 Anthropic 禁止第三方消费级 OAuth 的政策边界 |
| **Kimi Code**（`@moonshot-ai/kimi-code`） | RFC 8628 设备码登录（`auth.kimi.com/api/oauth/device_authorization`），持久化 `X-Msh-Device-Id` 与编码代理 `User-Agent` | Kimi Code 中国区（`api.kimi.com/coding/v1`）与国际区（`api.kimi.ai/coding/v1`），支持 OAuth 或专用 Key | 完整实现设备码轮询、自动刷新、`X-Msh-*` 设备头与专用 Key 双入口，并在目录中透明披露客户端头策略 |
| **ZCode**（智谱 / Z.AI） | 第一方客户端浏览器登录；第三方工具通过独立 Coding Plan Key 接入专用端点 | BigModel 中国区（`/api/coding/paas/v4`）与 Z.AI 国际区（`/api/coding/paas/v4` 及 `/api/anthropic`），与按量计费 Key 严格隔离 | 明确拆分 `glm-coding` / `zai-coding` 与开放平台 `glm`，避免扣错按量余额 |
| **pi**（`badlogic/pi-mono` / `pi-ai`） | `packages/ai/src/utils/oauth` 统一封装 PKCE、设备流与无头手动粘贴回调 URL，落盘私有 `auth.json` | OpenAI Codex、GitHub Copilot、Anthropic API、OpenRouter、多协议路由 | 拆分 `OAuthPkceBrowser` 与 `OAuthDeviceCode`，支持 `--manual` 粘贴回调 URL 适配 SSH 与远程终端 |
| **oh-my-pi**（`omp`） | `/login` 与 `/logout` 管理 60+ 服务商 OAuth 与 Coding Plan，配合 `oh-my-subscriptions` 防超额计费 | ChatGPT Plus/Pro、GitHub Copilot、Kimi Code、Qwen OAuth、MiniMax/百炼 Coding Plan、本地 Ollama | 在单源配置中统一记录协议、认证方式、默认模型与政策状态，提供零发图连接探测（`provider test`） |
| **oh-my-opencode**（`omo`） | 按订阅来源做角色路由与优先级排序（原生订阅 > Copilot > 聚合套餐 > Z.AI Coding Plan） | ChatGPT Codex、GitHub Copilot、Z.AI Coding Plan、Antigravity / Gemini 插件体系 | 把消费级受限订阅明确引导至外部 Agent（`lumasway mcp` + `skills/lumasway/SKILL.md`），不硬编码违约令牌转嫁 |

弄影借鉴 oh-my-pi 将服务商目录、鉴权和线协议分层的设计，在自己的 Rust 内核里实现推理接入。桌面 App、移动 App 和 CLI 都直接使用该内核。 [oh-my-pi 服务商配置](https://upd.dev/can1357/oh-my-pi/src/branch/main/docs/providers.md)

### 为什么抽象成三条正交轴

如果把每家厂商写成独立分支，端点或头字段一变就会全局散落。弄影在 `crates/lumasway-ai` 中把所有服务商收敛为三条正交轴：

1. **线协议（`WireProtocol`）**：
   - `openAiChatCompletions`：`POST {baseUrl}/chat/completions`，兼容 OpenAI、Copilot、Kimi Code、GLM/Z.AI Coding Plan、百炼 Coding Plan、火山方舟 Coding Plan、Qwen OAuth、OpenRouter、Gemini、DeepSeek、Ollama。推理类模型（GPT-5/o3/o4、Kimi K3、DeepSeek-R1 等）自动省略自定义 `temperature`；若 `/models` 返回 404/405，连接测试自动回退到零发图文本 ping。
   - `openAiCodexResponses`：`POST {baseUrl}/responses`，发送 `instructions`、`input`、`store: false`、`stream: true`、客户端版本头及从 JWT 解析出的 `chatgpt-account-id`，解析 SSE 事件流（`response.output_text.delta` / `response.completed` / `response.incomplete`）。
   - `anthropicMessages`：`POST {baseUrl}/v1/messages`，附带 `anthropic-version: 2023-06-01` 与 `max_tokens: 4096`，按服务商目录区分 `x-api-key`（Anthropic 官方控制台）与 `Authorization: Bearer`（MiniMax Coding Plan 专用鉴权），并对新版 Claude 5 / MiniMax-M4 推理模型省略不支持的 `temperature` 参数。
2. **认证流程（`AuthMethod` + `TokenExchangeKind`）**：
   - `oauthPkceBrowser`：同时监听本地 IPv4（`127.0.0.1`）与 IPv6（`::1`）回环回调 + PKCE S256 + CSRF `state` 校验，支持 `--manual` 手动粘贴回调 URL（ChatGPT Codex、OpenRouter PKCE）。
   - `oauthDeviceCode`：RFC 8628 设备码授权，支持二次会话令牌换取（GitHub Copilot `/copilot_internal/v2/token` + `x-github-api-version`）、完整 Kimi Code 设备遥测头（`X-Msh-Platform: kimi_cli`、`X-Msh-Version`、`X-Msh-Device-*`）与设备流 PKCE + 动态 `resource_url`（Qwen OAuth）。
   - `apiKey` / `apiKeyOrDeviceCode` / `apiKeyOrPkceBrowser`：兼容系统钥匙串、环境变量与 `auth.json`。远程 HTTPS 请求自动遵循 `HTTPS_PROXY`/`HTTP_PROXY`/`NO_PROXY` 及 macOS 系统代理设置，本机回环始终直连。
3. **政策与合规分级（`PolicyStatus`）**：
   - `official`：厂商公开文档支持的官方 API、Coding Plan 专用端点或官方 PKCE 网页登录。
   - `communityOAuth`：与 OpenCode、Kimi Code、pi-mono、oh-my-pi 一致的社区 OAuth / 设备流订阅接入，随上游变化持续维护。
   - `externalAgentOnly`：厂商条款禁止第三方直接复用消费级 OAuth（如 Anthropic Claude Pro/Max、Google Gemini CLI / Antigravity），通过 `advisories` 引导使用官方 CLI + `lumasway mcp`。

---

## 2. 已内置的服务商、Coding Plan 与网页登录矩阵

下表与 [knowledge/provider-catalog.json](../../knowledge/provider-catalog.json) 保持单一真相源一致：

| Profile ID | 类别 | 登录 / 鉴权方式 | 线协议 | 端点 | 政策状态 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `mock` | 离线顾问 | 无需鉴权 | `offlineMock` | `offline://mock` | `official` |
| `chatgpt-codex` | 网页订阅 OAuth | 浏览器 PKCE（`localhost:1455` / 手动） | `openAiCodexResponses` | `https://chatgpt.com/backend-api/codex` | `communityOAuth` |
| `github-copilot` | 网页订阅 OAuth | GitHub 设备码 + Copilot 会话换取 | `openAiChatCompletions` | `https://api.githubcopilot.com` | `communityOAuth` |
| `kimi-code` | 网页订阅 / 套餐 | 设备码网页登录或 `KIMI_CODE_API_KEY` | `openAiChatCompletions` | `https://api.kimi.com/coding/v1` | `communityOAuth` |
| `kimi-code-global` | 网页订阅 / 套餐 | 设备码网页登录或 `KIMI_CODE_GLOBAL_API_KEY` | `openAiChatCompletions` | `https://api.kimi.ai/coding/v1` | `communityOAuth` |
| `qwen-oauth` | 网页订阅 OAuth | 设备码 + PKCE（自动切换 `resource_url`） | `openAiChatCompletions` | `https://portal.qwen.ai/v1` | `communityOAuth` |
| `openrouter` | 开放平台 / 网页登录 | 官方 PKCE 网页登录签发 Key，或手动 Key | `openAiChatCompletions` | `https://openrouter.ai/api/v1` | `official` |
| `glm-coding` | Coding Plan | `GLM_CODING_API_KEY`（中国区专用） | `openAiChatCompletions` | `https://open.bigmodel.cn/api/coding/paas/v4` | `official` |
| `zai-coding` | Coding Plan | `ZAI_CODING_API_KEY`（国际区专用） | `openAiChatCompletions` | `https://api.z.ai/api/coding/paas/v4` | `official` |
| `minimax-coding` | Coding Plan | `MINIMAX_CODING_API_KEY`（中国区，`Bearer`） | `anthropicMessages` | `https://api.minimaxi.com/anthropic` | `official` |
| `minimax-coding-global` | Coding Plan | `MINIMAX_CODING_GLOBAL_API_KEY`（国际区，`Bearer`） | `anthropicMessages` | `https://api.minimax.io/anthropic` | `official` |
| `bailian-coding` | Coding Plan | `BAILIAN_CODING_API_KEY`（`sk-sp-...`，默认 `qwen3.5-plus`） | `openAiChatCompletions` | `https://coding.dashscope.aliyuncs.com/v1` | `official` |
| `bailian-coding-global` | Coding Plan | `BAILIAN_CODING_GLOBAL_API_KEY`（新加坡，默认 `qwen3.5-plus`） | `openAiChatCompletions` | `https://coding-intl.dashscope.aliyuncs.com/v1` | `official` |
| `volcengine-coding` | Coding Plan | `ARK_CODING_API_KEY` / `VOLCENGINE_API_KEY`（默认 `ark-code-latest`） | `openAiChatCompletions` | `https://ark.cn-beijing.volces.com/api/coding/v3` | `official` |
| `anthropic` | 开放平台 API | `ANTHROPIC_API_KEY` | `anthropicMessages` | `https://api.anthropic.com` | `official` |
| `gemini` | 开放平台 API | `GEMINI_API_KEY` | `openAiChatCompletions` | `https://generativelanguage.googleapis.com/v1beta/openai` | `official` |
| `siliconflow` | 开放平台聚合 | `SILICONFLOW_API_KEY` | `openAiChatCompletions` | `https://api.siliconflow.cn/v1` | `official` |
| `groq` / `xai` | 开放平台 API | `GROQ_API_KEY` / `XAI_API_KEY` | `openAiChatCompletions` | `api.groq.com/openai/v1` / `api.x.ai/v1` | `official` |
| `glm` / `deepseek` / `minimax` / `kimi` / `kimi-global` / `openai` | 开放平台 API | 各厂商开放平台 Key（MiniMax 中国区 `api.minimaxi.com/v1`；Moonshot 国际区 `api.moonshot.ai/v1`） | `openAiChatCompletions` | 各厂商标准端点 | `official` |
| `ollama` / `lmstudio` | 本机离线 | 无需鉴权（自动回环探测） | `openAiChatCompletions` | `127.0.0.1:11434/v1` / `127.0.0.1:1234/v1` | `official` |
| `custom` / `custom-anthropic` | 自定义端点 | 连接专用 Key 或环境变量引用 | OpenAI / Anthropic | 用户指定 HTTPS 或本机 HTTP（末尾 `#` 原样直连） | `official` |

### 明确不伪造消费级 OAuth 的服务

- **Anthropic Claude Pro/Max 消费级订阅**：Anthropic 明确禁止第三方工具复用消费级 OAuth 令牌。请使用官方 Claude Code CLI 通过 `lumasway mcp` 与 [Agent Skill](../../skills/lumasway/SKILL.md) 驱动弄影，或在 `anthropic` 配置中使用控制台 API Key。
- **Google Gemini CLI / Antigravity 订阅**：绑定官方客户端配额。请直接从 Gemini CLI 或 Antigravity 调用 `lumasway mcp`，或在 `gemini` 配置中使用 Google AI Studio API Key。

---

## 3. 快速上手（CLI、macOS 与 iOS）

### 3.1 网页登录（浏览器 PKCE 或设备码）

```sh
# ChatGPT Plus/Pro（浏览器 PKCE 登录，自动监听 localhost:1455）
lumasway auth login --profile chatgpt-codex

# SSH 或端口被占用时改用手动粘贴回调 URL
lumasway auth login --profile chatgpt-codex --manual --no-browser

# GitHub Copilot 订阅（设备码登录，自动换取并刷新 Copilot 会话令牌）
lumasway auth login --profile github-copilot

# Kimi Code 订阅（设备码网页登录）
lumasway auth login --profile kimi-code

# OpenRouter 官方网页 PKCE 登录（自动签发并保存专属 API Key）
lumasway auth login --profile openrouter
```

### 3.2 Coding Plan 套餐密钥（绝不通过命令行参数传密钥）

```sh
# 通过标准输入安全写入本机 0600 权限凭据文件
printf '%s' "$GLM_CODING_API_KEY" | lumasway auth login --profile glm-coding --api-key-stdin --json
printf '%s' "$MINIMAX_CODING_API_KEY" | lumasway auth login --profile minimax-coding --api-key-stdin --json
printf '%s' "$BAILIAN_CODING_API_KEY" | lumasway auth login --profile bailian-coding --api-key-stdin --json

# 零发图连通性与鉴权测试
lumasway provider test --profile glm-coding --json

# 查看脱敏登录状态（永不输出密钥或令牌原文）
lumasway auth status --json

# 退出并清除本机存储的凭据
lumasway auth logout --profile glm-coding --json

# 同步服务商模型列表与视觉能力标记
lumasway provider models --profile siliconflow --json

# 自动探测本机运行中的 Ollama（11434）与 LM Studio（1234）
lumasway provider local --json

# 保存命名连接，只记录环境变量名
lumasway provider profile save \
  --name work-gateway \
  --provider custom \
  --base-url https://gateway.example.com/v1 \
  --model qwen2.5-vl-72b \
  --credential-env MY_GW_KEY --json
lumasway provider profile list --json
lumasway ai plan --project scene.photoproj --profile work-gateway --prompt "压暗高光天空" --json
```

命名连接使用保存的端点。如需连接另一个网关，请单独保存一套连接，并为该端点配置相应密钥。

---

## 3.5 主流 BYOK 应用调研与已落地改造

除 Coding Agent 生态外，本项目同步调研了八款代表性 BYOK 应用与 Apple App Store 审核实践，并已把关键工程模式落地到内核与界面：

| 参考 BYOK 应用 | 核心集成模式 | 弄影落地改造 |
| :--- | :--- | :--- |
| **Cherry Studio** | Base URL 实时请求路径预览、末尾 `#` 禁用自动补全路径、`/models` 一键同步、视觉能力标注、硅基流动聚合 | 实现 `resolve_request_url`（支持 `#` 原样直连与防重复 `/v1`）、macOS 设置页实时路径预览、拉取模型菜单与 `[Vision]/[Text]` 标记，新增 `siliconflow` 预设 |
| **Chatbox** | 跨端卡片式服务商管理、自动区分本机 Ollama / LM Studio、404 路径自检 | 新增 `lmstudio`（`127.0.0.1:1234/v1`）与 `discover_local_runtimes()` 800ms 本地回环探测 |
| **BoltAI / TypingMind / Zed** | 系统钥匙串隔离、多命名连接配置、每次请求透明展示 Token 消耗缓解“账单焦虑”、粘贴密钥前缀即时校验 | 新增 `ConnectionProfile`（`provider profile list/save/delete`）、三协议统一解析 `TokenUsage` 并在 Agent 卡片显示总 Token、新增 `inspect_api_key_mismatch_hint` 拦截 `Bearer ` / 换行 / 跨厂商前缀误贴 |
| **Cline / Continue** | 模型视觉能力启发式推断（模型名 + OpenRouter 元数据）、自定义兼容端点 | `extract_discovered_models` 优先读取服务商显式 `capabilities.vision` / `architecture.modality`，无元数据时回退保守视觉名称推断 |
| **Raycast BYOK** | 经自有服务端代理转发 BYOK（对比反例） | 弄影明确坚持 **100% 直连模型厂商（Zero-Proxy）**，不设立中间服务器中转用户的密钥与照片 |

### Apple App Store 审核（Guideline 3.1.1）BYOK 合规清单

针对 macOS / iOS 分发，弄影遵循以下审核实践以避免误判为绕过 IAP：
1. **离线核心完整可用**：导入、58 项参数精修、16 套风格预设、本地画面诊断与离线 `mock` 顾问无需任何密钥即可 100% 运行。
2. **中性客户端措辞**：密钥输入框附近仅使用「模型与密钥 / API 配置 / 自定义端点」等中性工具术语，不出现「升级 / 购买 / 解锁高级功能」引导。
3. **不在 App 内售卖额度或放外链支付**：弄影是纯本地客户端工具，不代售任何模型 Token 或订阅，审核备注中需明确说明客户端性质。

### 3.3 macOS App 图形界面

1. 点击 macOS 工具栏带芯片图标的 **接入 AI 模型**，或按 **⌘,**。编辑照片时，也可以点 AI 调色师输入区上方的当前服务商名称。
2. 在下拉列表中选择带有 `[网页订阅登录]`、`[Coding Plan 套餐]` 或 `[开放平台 API]` 标签的服务商。
3. 支持网页登录的服务商直接点击 **网页浏览器登录** 或 **获取网页设备登录码**；设备码模式下可直接复制授权码并打开授权页，面板自动轮询完成登录。
4. 点击 **测试连接** 进行零发图连通性探测。
5. 底部可展开 **厂商订阅政策与 MCP 建议** 查看受限订阅的官方接入方案。

保存 API Key 后，测试连接、拉取模型和连续生成方案共用该服务商与端点的会话密钥。打开设置仅检查是否存在钥匙串条目。锁屏、系统睡眠、切换 macOS 用户或退出弄影后，会话副本会清除，下次使用时由钥匙串重新授权读取。更换或删除密钥即时生效。

本机临时签名构建更新后，macOS 可能再次要求输入登录密码来读取旧条目。需要在多次构建间维持签名身份时，可将 `LUMASWAY_CODESIGN_IDENTITY` 设为同一个签名证书再构建。[Apple 代码签名身份说明](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/)

为 `lumasway ai plan` 加上 `--stream`，可在标准错误流查看服务商实时输出。`--json` 仍在标准输出生成一份完整方案，`--out` 可写入通过校验的配方。

### iOS Agent 设置

包含中国大陆的 iOS 首发使用 `AppStore` 构建配置，提供本机画面顾问，关闭服务商配置、授权和附图请求入口。`Debug` 和 `Release` 配置保留服务商支持，用于开发和验证。Apple 的每个 iOS 版本提交一个审核构建。向中国大陆提供适用的第三方模型服务，还须完成 AIGC 声明并提供备案及授权资料。 [Apple 选择审核构建](https://developer.apple.com/help/app-store-connect/manage-builds/choose-a-build-to-submit/) · [Apple 中国大陆合规](https://developer.apple.com/help/app-store-connect/manage-compliance-information/view-china-mainland-compliance-information)

在 **设置 → 服务商** 中搜索共享目录，选择开放 API、Coding Plan 或本机服务。有套餐专用端点与密钥时，选择对应的 Coding Plan。密钥按服务配置和端点保存在设备钥匙串。点 **查找模型** 会向该端点发起带鉴权的模型查询，查询不发送照片数据。服务商不提供模型列表时，可手填模型 ID。 [iOS 运行说明](../../Apps/iOS/README.zh-CN.md)

使用目录中的 OpenRouter 端点时，**通过 OpenRouter 授权** 会使用无需回调 URL 的浏览器 PKCE 流程。将一次性授权码粘贴回 App 并验证，然后点 **保存**，将换取的 API 密钥存入钥匙串。设备码登录参见上文 CLI 与 macOS 流程。 [OpenRouter PKCE 文档](https://openrouter.ai/docs/guides/overview/auth/oauth)

---

## 4. 安全与凭据存储边界

- **本地凭据文件**：默认位于 `~/.config/lumasway/auth.json`（可通过 `XDG_CONFIG_HOME` 或 `LUMASWAY_AUTH_FILE` 覆盖），在 Unix 平台强制 `0600` 权限，写入采用临时文件加原子重命名。
- **内置服务商**采用目录中的固定 API 端点，运行时先用该连接显式提供的 Key，再找该服务商的本机凭据，最后查目录指定的环境变量。中国区、国际区、Coding Plan 和开放平台各用独立的环境变量。OAuth 返回的动态推理端点须使用 HTTPS。
- **自定义连接**须显式配置端点。命名连接只使用连接专用的本机密钥或 `--credential-env` 指定的环境变量。CLI 将变量名写入连接配置，发起请求时读取变量值。旧的 `LUMASWAY_API_KEY` 可与 `LUMASWAY_BASE_URL` 成对用于未命名的自定义端点。请求错误只显示通用诊断，服务商原始错误正文不会进入输出。
- **本机服务**仅允许回环地址，模型列表、连接测试和推理均不附带鉴权头。macOS 和 iOS 按服务商与端点存放 Key。iOS 将这些钥匙串条目的 iCloud 同步设为关闭。macOS 发送或探测时优先复用当前解锁会话的密钥。升级后，macOS 旧版只按服务商保存的 Key 需要为相应端点重新输入一次。
- **零泄露保证**：`lumasway auth status`、`lumasway provider list`、`lumasway provider test`、`lumasway doctor` 与 `.photoproj` 工程包永不输出或写入明文密钥与令牌。
- **隐私发图门禁**：所有订阅与套餐通道复用同一隐私边界。默认仅发送直方图与色彩分析摘要；发送 1024px 去 EXIF/GPS 预览图必须显式开启 `--input-mode preview --allow-media-to <profile>`。
- 模型请求使用精简的控件目录、亮度分位数、16 档亮度直方图、亮暗部溢出比例和可用的色彩分析。导入的 LUT 条目包含名称与内容哈希。风格引用由本地引擎附到结果中，模型请求省略项目内部的 LUT 路径和配方中的导出 EXIF 字段。

---

## 5. 持续维护手册（重点长期事项）

大模型厂商的 Coding Plan 端点、默认模型、OAuth Client ID、请求头与服务条款会高频迭代。项目按以下规程持续维护此模块：

### 5.1 单一真相源原则

- 所有厂商元数据、OAuth URL、默认模型、请求头与政策说明只修改 [knowledge/provider-catalog.json](../../knowledge/provider-catalog.json)。
- 修改后，`crates/lumasway-ai` 在编译期自动嵌入最新目录；CLI、FFI 与 macOS/iOS 界面无需手写重复清单。

### 5.2 例行复核与变更流程（每 30 天或收到厂商变更通知时）

1. **跑静态与新鲜度检查**：
   ```sh
   python3 scripts/verify_provider_catalog.py
   ```
   任何 `lastVerified` 超过 30 天的条目都会输出告警。
2. **跑无密钥公网可达性探测（仅 TLS / HTTP 握手，不发送任何用户凭据）**：
   ```sh
   python3 scripts/verify_provider_catalog.py --check-live
   ```
3. **追踪上游参考实现变更**：核对 OpenCode、Kimi Code CLI、ZCode、pi-mono、oh-my-pi 与 oh-my-opencode 的最新 OAuth 端点、请求头与政策公告。
4. **更新目录与日期**：修改 [knowledge/provider-catalog.json](../../knowledge/provider-catalog.json) 中的 `catalogVersion`、`lastReviewed` 与对应条目的 `lastVerified`。
5. **条款收紧的响应规则**：若某厂商明确禁止第三方客户端使用消费级 OAuth，立即将该订阅条目迁入 `advisories`（`policyStatus: "externalAgentOnly"`），移除或停用违约 OAuth 参数，保留官方 API Key 与 `lumasway mcp` 外部 Agent 路径。
6. **回归验收**：
   ```sh
   cargo test --workspace
   python3 scripts/verify_repo.py
   ```
   同步更新本指南（中英文）与 [项目计划](../planning/project-plan.zh-CN.md) 对应验收记录。

macOS 回环凭据用例在解析请求头之前，将接入连接显式设为带读取超时的阻塞模式。用例核对命名连接仅发送所分配的凭据，本地发现请求不带鉴权头。 [验收记录](../planning/ios-verification.md#loopback-credential-fixture)
