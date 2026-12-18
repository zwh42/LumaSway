# 弄影的 Agent 接入路线与订阅授权边界

[English](agent-integrations.md) · [现有接入指南](../guides/ai-providers-and-subscriptions.zh-CN.md) · [运行时服务商目录](../../knowledge/provider-catalog.json)

**公开资料复核于 2026-12-12。** 以下结论用于选择接入路线。发布状态以指南、目录和实测为准。本次只核查公开材料，未读取本机账户配置，未登录、消耗额度或发送照片。下文不代表厂商对弄影的授权，也不构成法律意见。

## 按摄影工作流选择接入点

摄影师在已有 Agent 里工作时，优先把弄影作为本地 MCP 工具。希望一直留在弄影界面时，单次调色请求优先选有明确使用权的视觉 API，连续多轮委托再考虑 ACP 或厂商运行时。两条路径都应先返回可检查的调色配方，由本地内核校验、预览，用户确认后写入能继续精修的历史版本。

| 工作流 | 谁发起及谁持有登录 | 可用能力 | 主要代价与建议 |
| --- | --- | --- | --- |
| 已有 Agent 调照片工具 | 外部 Agent 调用 `lumasway mcp`，Agent 持有自己的登录 | 选片、分析、学习和应用配方 | 接入成本低。远端模型可能收到工具结果，限制工具和返回字段 |
| 弄影直接请求模型 | 弄影持有用户专用 API 密钥或专为弄影签发的授权 | 可控制发出的描述、预览和返回格式 | 适合修前修后对比。核对模型视觉能力、数据政策和计费账户 |
| 未来由弄影通过 ACP 委托 Agent | 弄影作客户端，Agent 运行时负责自己的认证、工具循环和模型选择 | 多轮会话、进度、权限请求和取消 | 按版本、具体实现和厂商条款逐项验证。子进程可能有额外权限 |
| 厂商 SDK 或 CLI | SDK 或原版运行时按官方文档处理凭据 | 深度会话、审批、工具或批处理视具体产品而定 | 单一厂商体验好，维护和授权成本各异。逐项验证无人值守用途 |
| CC Switch 辅助配置 | 用户在 CC Switch 管理连接、MCP 同步或本地路由 | 多个工具共用服务配置 | 优先只同步 MCP 声明。路由涉及新增的数据接收方及可能的上游切换 |

## ACP、MCP 与 CC Switch 如何配合

**当前谁调用谁。** [`lumasway acp`](../../crates/lumasway-cli/src/acp.rs) 作为 ACP v1 stdio Agent 运行，只离线解析粘贴的 RGB 栅格图像调色教程文字，不接收图片、不操作项目、不调用工具，也不登录服务商。弄影作 ACP 客户端启动其他 Agent 属于后续设计。[MCP](../../crates/lumasway-cli/src/mcp.rs) 推荐从 `lumasway mcp --catalog-only` 开始，只公开 `list_controls`、`list_presets`、`parse_tutorial`。完整的 `lumasway mcp` 可读写项目，仅用于可信工作区。

**MCP 管理可调用工具。** 以 [MCP 2026-07-28 的传输定义](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports)和[工具约定](https://modelcontextprotocol.io/specification/2026-07-28/server/tools)为设计参考。本地 stdio 连接由宿主拉起进程，无需为图片工具开放监听端口。完整模式下，按[弄影工具说明](../../skills/lumasway/SKILL.md)可让 `learn_preset` 读取两张本地参考图或教程文字，把方案传给 `apply_plan` 并先设置 `dryRun:true`。工具在本地运行，外部宿主仍可把参数、文件名及结果发给其模型。外部宿主的行为不受弄影直接发图开关全面约束。若未来另开 HTTP 服务，按 [MCP 授权规范](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization)验证接收方和作用域，拒收为别的资源签发的令牌，单独管理上游模型凭据。

**ACP 管理一次 Agent 会话。** 按 [v1 消息顺序](https://github.com/agentclientprotocol/agent-client-protocol/blob/main/docs/protocol/v1/overview.mdx)先 `initialize` 协商能力，必要时由 Agent 执行声明的认证方法，再发 `session/new` 和 `session/prompt`。处理 `session/update`、`session/request_permission` 与 `session/cancel`。按[会话设置](https://github.com/agentclientprotocol/agent-client-protocol/blob/main/docs/protocol/v1/session-setup.mdx)只交给它隔离目录和获准的 MCP 服务。不要默认开放终端、读写整个图库，或把协议声明的权限当成操作系统沙箱。以[协商后的版本](https://github.com/agentclientprotocol/agent-client-protocol/blob/main/docs/protocol/v2/initialization.mdx)解释消息，单独测试图片输入、MCP、拒绝权限和取消。没有图片能力时可仅发本地色彩差异摘要，并告知用户。

**适配器决定实际运行的程序。** [codex-acp](https://github.com/agentclientprotocol/codex-acp)启动 Codex App Server 并做协议转换。[claude-agent-acp](https://github.com/agentclientprotocol/claude-agent-acp)构建在 Claude Agent SDK 上。两者都属于社区接入示例，不能单凭 ACP 兼容性推断厂商批准了订阅用法。

**CC Switch 管理配置和可选路由。** [项目主页](https://github.com/farion1231/cc-switch)、[服务商配置](https://github.com/farion1231/cc-switch/blob/main/docs/user-manual/en/2-providers/2.1-add.md)及 [MCP 手册](https://github.com/farion1231/cc-switch/blob/main/docs/user-manual/en/3-extensions/3.1-mcp.md)记录了两种不同操作。可以只把弄影可执行文件的受信绝对路径和 `["mcp","--catalog-only"]` 参数同步给选中的宿主，不附任何密钥。按[文件清单](https://github.com/farion1231/cc-switch/blob/main/docs/user-manual/en/5-faq/5.1-config-files.md)，数据库、账户凭据和备份都属敏感数据，建议不扫描、不复制、不做跨应用自动登录。[故障切换](https://github.com/farion1231/cc-switch/blob/main/docs/user-manual/en/4-proxy/4.3-failover.md)仅适用于特定路由和服务商，官方账户不参加其队列。若用户自选本地网关，应明确显示网关身份和可能的上游。无法固定接收方时，建议只允许摘要。切换服务商需重新确认图片授权和费用。

## 厂商政策核对

| 路线 | 公开证据与适用边界 | 对弄影的建议 |
| --- | --- | --- |
| OpenAI · ChatGPT 计划 | [开源及本地应用授权](https://developers.openai.com/siwc/token-sharing-open-source)允许符合条件的用户单独授权计划用量。付费或远程托管产品按厂商流程申请。登录身份本身不授予推理权限 | 每个用户及工作区使用独立的应用注册，验证授权范围。不能从其他客户端的登录状态推断可用 |
| OpenAI · Codex | [App Server](https://developers.openai.com/codex/app-server/)面向交互、历史、审批和流式事件，[SDK](https://developers.openai.com/codex/sdk/)适合自动化。使用前述计划授权时另有 [App Server 专用配置](https://developers.openai.com/siwc/token-sharing-open-source/codex-app-server) | 外部 Codex 可作 MCP 宿主。嵌入式方案需明确登录所有者和工具权限。订阅授权与按量 API 分别展示 |
| Anthropic · Claude Code | [使用与认证规则](https://code.claude.com/docs/en/legal-and-compliance)允许在符合商业条款等条件时运行原版 Claude Code，需保留全部认证方式，由终端用户各自认证、直接结算，不能代付、转售、居间或暗示背书 | 优先让使用者自行从 [Claude Code 调用 MCP](https://code.claude.com/docs/en/mcp)。产品开发者使用 Agent SDK 时遵照官方指引选 Console API 密钥或受支持的云。禁止在弄影提供 Claude.ai 登录或收集、保存、转交其会话凭据 |
| Google · Antigravity | [附加条款第 6 条](https://antigravity.google/terms/)与 [FAQ](https://antigravity.google/docs/faq/)允许通过受支持接口运行未修改的原版程序，包括 ACP 界面、无头 CLI、子 Agent 和 MCP。禁止外取凭据、将运行时改作原始模型代理或多人共享个人权益 | 由官方程序执行完整任务。另有面向获准第三方应用的 Google AI Ultra 登录，未核实弄影具备资格。[Gemini CLI 官方公告](https://github.com/google-gemini/gemini-cli/discussions/28017)确认个人免费、Pro 和 Ultra 登录已于 2026-06-18 停止服务 |
| Google · Gemini API | [2026-03-23 生效的附加条款](https://ai.google.dev/gemini-api/terms)限制专业或商业用途、用户年龄及地区。向欧洲经济区、瑞士、英国用户提供 API 客户端只能使用付费服务。免费服务禁止提交个人、敏感或保密信息 | 面向公众发布前核查用途和受众。去掉 EXIF 仍可能看见人物、地址或客户资料。付费服务亦可能为安全与法定义务短期记录请求 |
| GitHub Copilot | [官方 SDK 认证指南](https://docs.github.com/en/copilot/how-tos/copilot-sdk/auth/authenticate)区分 CLI 已登录用户、自行注册的 OAuth 应用、组织授权自动化和自带密钥。具体运行时见 [SDK 仓库](https://github.com/microsoft/copilot-sdk) | 采用文档支持的 SDK 入口，按用户和组织策略核算。未见允许弄影借用其他客户端标识或内部令牌交换的证据 |
| OpenRouter | [官方 PKCE](https://openrouter.ai/docs/guides/overview/auth/oauth)最终换得绑定用户的 API 密钥，用其 OpenRouter 余额结算 | 明示长期密钥保管和撤销方式。模型路由方及实际推理方均纳入发图决策 |
| [交互套餐逐项复核](agent-plans.zh-CN.md) | [百炼中国区](https://help.aliyun.com/zh/model-studio/coding-plan)及[国际区](https://docs.modelstudio.console.alibabacloud.com/en/model-studio/coding-plan)限定编程工具用途，禁止自动脚本、自建应用后端和非交互批量调用。[Z.AI 国际版](https://docs.z.ai/devpack/usage-policy)限定官方支持的工具和产品 | 未核实弄影在这些套餐支持范围内。不要据端点兼容性向用户推荐批量修图。其他套餐、地区或组织合同须独立核验 |

### 直接使用 ChatGPT 计划时需验证的细节

1. 遵循[注册文档](https://developers.openai.com/siwc/token-sharing-open-source/sign-in)，使用真实应用名、稳定且区分安装环境的主机标识。浏览器回调使用 `127.0.0.1` 并在单次流程内保持完全一致。校验身份令牌、账户与工作区，确认返回的权限包含 `chatgpt.tokens.use.direct`。拒绝授权后停止。
2. 按[模型与推理文档](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference)，只向公共 Responses API 发送该授权的推理请求，不使用 ChatGPT 内部端点。使用授权账户可选模型，设置 `store:false` 和 `stream:true`。按[预览限制](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations)，HTTP 每次提供必要上下文。仅支持图片的模型才能接收图片，托管 MCP 和文件上传 API 不在此流程支持范围内。
3. 按[会话文档](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions)原子替换轮换后的凭据。退出时区分本地清除和远端撤销。远端撤销没有确认时提示用户检查账户连接。

## 密钥、照片与操作的威胁边界

以下为推荐设计与验收条件，需对各入口分别验证。

| 边界 | 建议控制与负面验证 |
| --- | --- |
| 浏览器或设备码 | 遵循 [RFC 8252](https://www.rfc-editor.org/rfc/rfc8252.html)、[RFC 9700](https://www.rfc-editor.org/rfc/rfc9700.html) 和 [RFC 8628](https://www.rfc-editor.org/rfc/rfc8628.html)。系统浏览器、PKCE S256、一次性 state，OIDC 校验 nonce 和令牌签名。设备码遵守轮询间隔、放慢指令及过期时间。测试错误回调、重放、取消与超时 |
| 本地存储与进程 | [Apple 钥匙串](https://developer.apple.com/documentation/security/keychain-services)按服务商、端点和账户隔离。文件权限 0600 仍允许同一用户进程读取。禁止在工程、日志、诊断包、命令参数或 MCP 配置中放密钥。检查子进程环境白名单、临时文件和崩溃日志，切换账户后旧凭据不可被再次发送 |
| 网络与计费 | 核对 TLS、端点和模型，拒绝跨来源重定向携带授权。回环服务也可能被同机其他进程接管。模拟凭据失效、限流、切换代理，确认不会静默改发另一家或改扣按量账户 |
| 内容与权限 | 将教程文字、EXIF、文件名和 Agent 输出视作不可信输入。默认只给所需统计摘要。修前图、修后图、当前片分别列明接收方及发送内容。拒绝后不发送图片，不能借文件读取或工具结果补发 |
| 版本与副作用 | 只接受结构化、范围合法的配方，显示各手动控件差异。模拟撤销、切片、取消、版本冲突和重复回包，确保旧响应无法覆盖新编辑。导出和批量写入另行授权 |

## 证据权重与未核实项

厂商条款优先，其次是厂商操作文档。GitHub 上的规范、项目代码与公告用于判断实现方式。2026-12-01 的 [Varun Mohan](https://x.com/_mohansolo/status/2127598572006744189) 和 [Rody Davis](https://x.com/rodydavis/status/2127624784678887672) 两条 X 链接来自[公开索引](https://antigravityban.com/reactions)，本次无法直接读取原帖。有关 Google 的判断采用官网第 6 条和 FAQ。[X 上关于 Claude SDK 计费的讨论摘要](https://x.com/i/trending/2066731200526651401)仅用作变化线索。账单变更本身不能证明第三方获准代管凭据。

公开资料无法核实个人或组织实时额度、具体协议授权、付费分发资格，或某台设备上外部 Agent 最终使用的模型。发布前用获准的测试账户和非敏感样片分开验证登录、纯文本、双图、权限拒绝、计费归属及撤销。厂商公告变化或每 30 天按接入指南复查。
