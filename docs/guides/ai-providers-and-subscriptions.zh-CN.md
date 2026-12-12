# 弄影的模型、订阅与外部 Agent 接入指南

[English](ai-providers-and-subscriptions.md) · [返回首页](../../README.zh-CN.md) · [服务商目录](../../knowledge/provider-catalog.json) · [协议和授权调研](../research/agent-integrations.zh-CN.md)

**目录版本 `2026.12.12`**。适用于 Mac、iOS、`lumasway` CLI 和共享 Rust 内核。先决定由哪个应用持有账号，再决定是否向模型发送照片。

## 选择接入方式

在 [Mac 商店版](../../distribution/mac-app-store/README.md#zh)中，打开示例照片后按 ⌘L，试着输入「提亮阴影」。照片顾问通过本机规则和画面统计给出建议，无需密钥或联网。下文的 Mac 外部模型与 CLI 操作适用于直接下载版。

| 你想做什么 | 选择 | 数据去向 |
| --- | --- | --- |
| 离线试调、拆解两张照片或一段文字 | 内置顾问 `mock`、修前修后、文字教程 | 在弄影本机处理，无需登录或下载模型。 |
| 使用已安装的本机模型 | Ollama 或 LM Studio | 弄影请求本机回环服务。确认该模型和服务本身是否会转发到云端。 |
| 在弄影中直接向模型提问 | 独立的开放平台 API 密钥、OpenRouter 授权或有权使用的兼容端点 | 默认发送文字、调色配方与照片摘要。附图需要逐次主动选择。 |
| 继续在已有 Agent 里工作 | 从宿主启动受限 MCP 或 ACP，通过 Mac 粘贴方案预览 | 账号由宿主管理。弄影提供本地工具，宿主自行决定给模型的上下文。 |

**已有订阅或 Coding Plan。** 目录有 17 个可用配置，另列 15 条 `externalAgentOnly` 提示。旧版 5 个社区 OAuth 入口和 7 个 Coding Plan 入口已移出可用列表。弄影不再借用其他客户端身份登录、交换订阅凭据或将其作为通用推理服务。开放平台 API 需要单独授权，可能独立计费。只有当你的账号、产品、地区和任务均允许时，才在相应宿主里调用工具。安装了 CC Switch 或支持某种协议，本身不授予订阅使用权。[逐项调研与官方依据](../research/agent-integrations.zh-CN.md)

升级保留本地旧凭据，已停用的配置不能用来发起新请求。要删除以前保存在 CLI 凭据文件中的条目，使用 `lumasway auth logout --profile 旧配置ID --json`，将“旧配置ID”换成原来的标识。此命令只清除本地存储的对应项。系统钥匙串、环境变量和服务端授权需分别管理。

## 在 Mac 上开始

1. 在暗房按 **⌘L** 打开机器人图标的 Agent。看到「尚未接入大模型」或「本机服务尚未验证」时，点「接入」，或按 **⌘,** 打开「接入 AI 模型」并点「接入方式」。
2. 本机推理需先启动 [Ollama](https://docs.ollama.com/api/openai-compatibility) 或 [LM Studio](https://lmstudio.ai/docs/developer/openai-compat) 的兼容服务，并加载模型。检查模型 ID。远程推理请先确认服务商、区域和请求地址，再填写 API 密钥。只在专用字段输入密钥，省略 `Bearer` 前缀。
3. 「测试连接」和同步模型会向所选端点发送请求，不附照片。部分服务不提供模型列表，连接测试可能改发简短的文本请求，可能产生用量。可手填模型 ID。视觉标记优先取自服务商信息，也会按名称推断，请核对模型实际能力。
4. 输入目标，核对接收方和附图选项，再发送。返回后逐项检查、调整强度并预览。可点「存为预设」供以后复用，或点「应用」后在相应手动控件里继续调整。[预设、蒙版和拆解练习](portable-looks.zh-CN.md)

**OpenRouter** 支持直接填 Key 或通过浏览器授权。按 [OpenRouter 的 PKCE 流程](https://openrouter.ai/docs/guides/overview/auth/oauth)换得用户专属 API 密钥。Mac 浏览器登录和 CLI 使用本地回调，CLI 也支持手动粘贴回调结果。确认所选账户、模型和上游路由方，删除本地密钥后如需撤销授权，还要在服务端处理。

## iPhone 上的构建差异

- `AppStore` 使用本机画面顾问，关闭外部模型配置、授权和附图请求入口。照片编辑、[内置预设](../../knowledge/grading-styles.json)和本地分析无需密钥。
- `Debug` 和 `Release` 供开发验证。未配置服务时按提示进入设置或使用本机顾问。在「设置 → 服务商」里选择 API、本机服务或兼容地址，点「查找模型」或填入模型 ID。iPhone 上的 `127.0.0.1` 指向手机本身。OpenRouter 也可用浏览器一次性授权码流程，回到 App 验证并保存到设备钥匙串。重试时再次确认并按需重新附图。[iOS 运行说明](../../Apps/iOS/README.zh-CN.md)
- 发行前核对实际构建和地区要求，区分 App 内模型功能和开发测试能力。弄影不代售服务商额度，不用密钥输入区引导外部购买。[Apple 中国大陆合规信息](https://developer.apple.com/help/app-store-connect/manage-compliance-information/view-china-mainland-compliance-information/)

## 用 CC Switch、MCP 或 ACP 接入现有 Agent

**先用仅目录模式。** 在 Mac 的「接入方式 → CC Switch / MCP」里点「复制配置」，或在终端运行以下命令。使用安装包内的可执行文件可避免宿主找不到命令。

```sh
/Applications/LumaSway.app/Contents/Helpers/lumasway mcp --print-config
```

输出含 `mcpServers.lumasway`，只指定当前可执行文件的绝对路径和 `["mcp","--catalog-only"]` 参数。也可直接运行 `lumasway mcp --print-config`。不要附加密钥或复制整个环境变量表。在 [CC Switch](https://github.com/farion1231/cc-switch) 的 MCP 面板添加自定义服务，按表单要求填写命令和参数，仅同步给选定宿主。此操作由你在宿主侧完成，弄影不读取 CC Switch 的密钥库、不修改它的配置，也不替你运行其他 Agent。

[标准输入输出 MCP](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports) 进程由宿主启动。`--catalog-only` 只开放 `list_controls`、`list_presets` 和 `parse_tutorial`，使用内置目录与直接传入的中英文文字，无照片、项目、凭据读取工具。教程限 16 KiB UTF-8，`raw` 默认为 `false`，目标为 RAW 时可设为 `true`。可独立检查工具列表与返回值。

```sh
lumasway mcp --catalog-only <<'MCP'
{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}
{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"parse_tutorial","arguments":{"text":"曝光 +0.3，高光 -25","lang":"zh","raw":false}}}
MCP
```

**完整 MCP 仅用于可信环境。** 不带参数的 `lumasway mcp` 可以访问文件、检查照片、修改项目、复制和导出。把权限限定到获准目录和操作，审阅宿主的工具授权与数据外发策略。用 `apply_plan` 时先传 `dryRun:true` 核对差异，确认后再提交。此模式不能依赖 App 的预览开关保护文件，外部宿主可能把路径、参数或工具结果转交模型。[完整命令与工具](../../skills/lumasway/SKILL.md)

**ACP 只做文字拆解。** 在「接入方式 → ACP」复制配置，按宿主要求合并。在支持 [ACP v1 stdio](https://agentclientprotocol.com/protocol/v1/transports) 的宿主中，将本地可执行文件设为 `lumasway`，参数设为 `["acp"]`。依次协商 `initialize`、`session/new`（`cwd` 为绝对路径，`mcpServers` 为空数组）、`session/prompt`。只接受直接提供的中英文文字教程（最多 16 KiB），按已渲染 RGB 照片生成参数。此模式不访问会话目录和模型凭据，不调用外部工具，不接受图片、资源链接或文件输入。宿主可从 `session/update` 的文字内容取结果。

**把结果带回弄影。** 在 Mac 打开目标照片，处理完当前预览，在「接入方式 → 粘贴方案」粘贴含 `operations` 数组的纯 JSON。去掉 Markdown 代码围栏、协议外层和说明文字。限 64 KiB，只接受数值或点曲线的 `set` 操作，每个控件只出现一次。文件、LUT、蒙版、构图和元数据均不在接收范围。以下示例将曝光目标设为 +0.3 EV。

```json
{"operations":[{"op":"set","id":"light.exposure","value":0.3}]}
```

点「校验并预览」，检查参数，再选择应用或放弃。此流程不自动把照片发给外部 Agent，也不会自动提交项目。

## 可用的服务商配置

`lumasway provider list --json` 中的 `providers` 是当前构建的可用项，`savedProfiles` 是用户保存的连接，`advisories` 只供参考。所有端点和默认模型以[目录](../../knowledge/provider-catalog.json)为准，列出配置不代表你的账户已获准使用该模型。

| 配置 ID | 方式或 CLI 环境变量 |
| --- | --- |
| `mock` | 内置离线顾问 |
| `ollama`、`lmstudio` | 本机回环，默认端口分别为 11434 和 1234 |
| `openrouter` | PKCE 或 `OPENROUTER_API_KEY` |
| `openai`、`anthropic`、`gemini` | `OPENAI_API_KEY`、`ANTHROPIC_API_KEY`、`GEMINI_API_KEY` |
| `glm`、`deepseek`、`minimax` | `GLM_API_KEY`、`DEEPSEEK_API_KEY`、`MINIMAX_API_KEY` |
| `kimi`、`kimi-global` | `KIMI_API_KEY`、`MOONSHOT_GLOBAL_API_KEY` |
| `siliconflow`、`groq`、`xai` | `SILICONFLOW_API_KEY`、`GROQ_API_KEY`、`XAI_API_KEY` |
| `custom`、`custom-anthropic` | 连接专用密钥或指定环境变量名 |

选用远程服务前，核对[OpenAI API 支持地区](https://developers.openai.com/api/docs/supported-countries)或 [Anthropic 商业条款](https://www.anthropic.com/legal/commercial-terms)等适用条件。发送客户照片前，还要核查实际处理方如何使用和保留数据，可参考 [Groq 数据说明](https://console.groq.com/docs/your-data)和 [OpenRouter 路由与数据收集](https://openrouter.ai/docs/guides/privacy/data-collection)。

使用 Gemini API 前核对[附加条款](https://ai.google.dev/gemini-api/terms)。其中包括 18 岁及以上、支持地区、开发者专业或商业用途和未成年人访问限制。向欧洲经济区、瑞士或英国用户提供客户端时只能用付费服务。免费服务不要提交个人、敏感或机密信息。

## CLI 操作

先用已有的 `scene.photoproj` 本地试调。以下命令只查询本机状态、探测本机服务并生成候选和预览。输出文件请使用新名称。

```sh
lumasway provider list --json
lumasway auth status --json
lumasway provider local --json
lumasway ai plan --project scene.photoproj --profile mock \
  --prompt "保留高光细节" --out candidate.json --json
lumasway preview --project scene.photoproj --plan candidate.json --strength 0.7 --out trial.png --json
```

如已配置专用环境变量，可直接选用对应服务。若希望另存本地凭据，可在关闭命令追踪的终端通过标准输入写入，避免将密钥本身写进命令历史。以下例子从第二行起会访问服务商，需要独立 API 权限，可能产生费用。

```sh
printf '%s' "$OPENAI_API_KEY" | lumasway auth login --profile openai --api-key-stdin --json
lumasway provider models --profile openai --json
lumasway provider test --profile openai --json
lumasway ai plan --project scene.photoproj --profile openai \
  --input-mode summary --prompt "保留高光细节" --json
```

使用 OpenRouter 网页授权时，运行 `lumasway auth login --profile openrouter`。无法接收本地回调时可加 `--manual --no-browser`，只在发起登录的终端内粘贴授权结果。用 `lumasway auth logout --profile openrouter --json` 清除对应本地条目。

**自定义连接。** 用 `custom` 连接 OpenAI Chat Completions，用 `custom-anthropic` 连接 Anthropic Messages。核对补全后的 `/chat/completions` 或 `/v1/messages`。如需使用完整请求路径，可在末尾加 `#` 阻止补全。远程地址要求 HTTPS，HTTP 仅限回环地址。地址不要包含凭据、查询串或片段。内置服务端点固定，已停用的订阅路由不能作为自定义端点恢复。

下例使用示意地址和模型名，先替换成获准使用的实际值。`--credential-env` 只保存变量名，请为每个连接指定独立的变量。也可以改用 `--api-key-stdin` 保存连接专用密钥。

```sh
lumasway provider profile save --name work-gateway --provider custom \
  --base-url https://gateway.example.com/v1 --model example-model \
  --credential-env MY_GW_KEY --json
lumasway provider profile list --json
```

后续用 `--profile work-gateway` 选择它。改用另一端点时新建连接并单独配置密钥。兼容旧环境的未命名自定义连接需配对设置 `LUMASWAY_BASE_URL` 和 `LUMASWAY_API_KEY`。用 `lumasway provider profile delete --name work-gateway --json` 删除保存的连接及其专用密钥。

## 发送范围与凭据管理

- **文字摘要**包括你的请求、调色参数、直方图、亮度分位数、高光与暗部溢出比例及可用的色彩分析。模型还可能收到可用控件、风格信息和 LUT 的名称、标题与哈希。模型请求会排除配方内的导出 EXIF、蒙版引用和项目内部 LUT 路径。注意提示词、教程和 LUT 名称也可能包含个人信息。
- **图片**须逐次选择。CLI 需同时传入 `--input-mode preview --allow-media-to 配置名`，配置名与 `--profile` 一致。使用 `--reference` 时也要明确授权。启用后发送长边最多 1024 像素、移除 EXIF/GPS 的 JPEG 预览。人物、地点等画面内容仍然可识别。Agent 本机拆解的修前修后照片不随参数细化草稿发送。
- **请求与日志。** 请求发往所选服务，系统代理、网关、聚合商和实际推理方也可能参与处理。内置本机服务直接连接回环，省略鉴权头。CLI `--stream` 会将服务商输出写入标准错误流，`--json` 在标准输出返回完整结果，`--out` 可保存通过校验的操作计划。注意终端记录、流式文字和保存的方案是否包含私人信息。
- **密钥存放。** Mac 手填密钥按服务商和端点存入钥匙串，测试、查找模型和发送可复用会话副本。锁屏、睡眠、切换用户或退出应用会清理会话副本。本地临时签名更新后，系统可能再次要求登录密码。可用 `LUMASWAY_CODESIGN_IDENTITY` 指定稳定的[签名身份](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/)。iOS 钥匙串条目关闭 iCloud 同步。
- **本地凭据文件。** CLI 与 Mac 的浏览器登录使用 Rust 凭据存储，默认 `~/.config/lumasway/auth.json`，也可由 `LUMASWAY_AUTH_FILE` 或 `XDG_CONFIG_HOME` 指定位置。Unix 上按 `0600` 创建并原子替换。文件权限无法隔离同一用户下的其他程序。不要把凭据放入照片项目、诊断包、MCP 配置或聊天内容。

## 维护与验证

[目录](../../knowledge/provider-catalog.json)由 Rust 编译时嵌入。服务商配置、鉴权和请求协议分别维护。端点预览、连接命名、密钥检查、模型能力推断和用量显示保留在各自的接口中。模型报告的 Token 用量仅供参考。

每 30 天及厂商政策变更时复核官方文档、模型 ID、授权方式、端点和使用范围。更新 `catalogVersion`、`lastReviewed` 和已核查条目的 `lastVerified`。无法确认适用权限的服务保留为参考提示。同步更新两种语言的指南及验收记录。

```sh
python3 scripts/verify_provider_catalog.py
python3 scripts/verify_repo.py
cargo test --workspace
```

可另跑 `python3 scripts/verify_provider_catalog.py --check-live`，仅检查公开端点能否连接，不附带服务商密钥。应分别记录静态检查、回环替身、模拟器、真实账户及实际附图测试结果。连接成功或回环测试通过不能证明账户已获授权。[回环验证](../planning/ios-verification.md#loopback-credential-fixture) · [Mac 验收](../planning/macos-ui-verification.md)
