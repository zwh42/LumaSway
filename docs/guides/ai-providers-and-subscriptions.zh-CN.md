# 弄影的模型、订阅与外部 Agent 接入指南

[候选复测与定向微调](proposal-review.zh-CN.md) · 在 Mac 和 iPhone 标记保护点，比较强度与前后读数，按需起草一次微调。

[English](ai-providers-and-subscriptions.md) · [返回首页](../../README.zh-CN.md) · [服务商目录](../../knowledge/provider-catalog.json) · [协议和授权调研](../research/agent-integrations.zh-CN.md)

**目录版本 `2026.12.19`**。适用于 Mac、iOS、`lumasway` CLI 和共享 Rust 内核。先决定由哪个应用持有账号，再决定是否向模型发送照片。

## 选择接入方式

在 [Mac 商店版](../../distribution/mac-app-store/README.md#zh)中，打开示例照片后按 ⌘L，试着输入「提亮阴影」。照片顾问通过本机规则和画面统计给出建议，无需密钥或联网。下文的 Mac 外部模型与 CLI 操作适用于直接下载版。

| 你想做什么 | 选择 | 数据去向 |
| --- | --- | --- |
| 离线试调、拆解两张照片或一段文字 | 内置顾问 `mock`、修前修后、文字教程 | 在弄影本机处理，无需登录或下载模型。 |
| 使用已安装的本机模型 | Ollama 或 LM Studio | 弄影请求本机回环服务。确认该模型和服务本身是否会转发到云端。 |
| 在弄影中直接向模型提问 | 独立的开放平台 API 密钥、OpenRouter 授权或有权使用的兼容端点 | 默认发送文字、调色配方与照片摘要。附图需要逐次主动选择。 |
| 继续在已有 Agent 里工作 | 从宿主启动受限 MCP 或 ACP，通过 Mac 粘贴方案预览 | 账号由宿主管理。弄影提供本地工具，宿主自行决定给模型的上下文。 |

**iPhone 首页接入**　支持外部模型且尚未配置时，点导入区下方的 **接入大模型** 直接选择服务商。按提示选择密钥使用方式，保存后打开照片，在 **Agent** 输入「提亮阴影，保留天空细节」。打开提示不会向服务商发送请求或照片。配置完成后提示自动隐藏。点 **×** 关闭后，重启也不会再提示，仍可从 **设置 → Agent 服务 → 服务商** 进入。可用服务取决于构建版本和商店地区。

## 本人交互使用的 Agent 套餐

目录共 42 个配置，其中 10 个仅限原生应用内交互。另有 15 条旧入口或外部宿主提示。请先核对[各家套餐用途、地区和额度](../research/agent-plans.zh-CN.md)。普通 API 可能独立计费，旧版凭据不自动迁移。

- Mac 直装版从图库选择 **更多 → 接入 AI 模型 → AI 服务商**，查找带「Agent 套餐」的项目。也可进入 **Agent → 接入 → 大模型 → Agent 套餐**，在服务商列表选择套餐和区域。已连接时可直接打开模型设置。
- iPhone 在符合条件的地区打开 **图库 → 设置 → Agent 服务 → 服务商**，也可进入 **Agent → 接入 API Key · BYOK → 服务商 → Agent 套餐 · 仅限交互使用**。也可搜索套餐名。可存入本机钥匙串，或每次发送前输入。
- iPhone Agent 在输入框上方显示等待秒数和最近返回的方案片段。超时后提示原因。若要继续，可选「延长至 120 秒并重试」，重新发送相同内容和先前附加的预览或参考图。取消后可编辑文字草稿。两次请求都可能消耗额度。密钥按次输入时重试需要重新填写。新请求恢复 60 秒。服务商或网关也可能提前超时。
- 例如选 MiniMax M Plan（中国区），填入对应订阅密钥并保留 MiniMax-M4。返回 Agent，输入「稍微提亮阴影，保留天空高光」，确认后发送。需要参考图时单独授权图片输入，再选成片或修前修后。仅调色，不生图。切换服务或模型需重新检查图片授权。

套餐不会在设置页发出探测请求，也不能用来批量处理。CLI 可用以下命令查看配置，禁止通过 CLI 登录、后台调用或经 MCP 代发。

```sh
lumasway provider list --json | jq '.result.providers[] | select(.interactiveAppOnly) | .id'
```

升级保留本地旧凭据，已停用的配置不能用来发起新请求。要删除以前保存在 CLI 凭据文件中的条目，使用 `lumasway auth logout --profile 旧配置ID --json`，将“旧配置ID”换成原来的标识。此命令只清除本地存储的对应项。系统钥匙串、环境变量和服务端授权需分别管理。

## 在 Mac 上开始

1. 在暗房按 **⌘L** 打开机器人图标的 Agent。看到「尚未接入大模型」或「本机服务尚未验证」时，点「接入」，或按 **⌘,** 打开「接入 AI 模型」并点「接入方式」。
2. 本机推理需先启动 [Ollama](https://docs.ollama.com/api/openai-compatibility) 或 [LM Studio](https://lmstudio.ai/docs/developer/openai-compat) 的兼容服务，并加载模型。检查模型 ID。远程推理请先确认服务商、区域和请求地址，再填写 API 密钥。只在专用字段输入密钥，省略 `Bearer` 前缀。
3. 「测试连接」和同步模型会向所选端点发送请求，不附照片。部分服务不提供模型列表，连接测试可能改发简短的文本请求，可能产生用量。可手填模型 ID。视觉标记优先取自服务商信息，也会按名称推断，请核对模型实际能力。
4. 输入目标，核对接收方和附图选项，再发送。返回后逐项检查、调整强度并预览。可点「存为预设」供以后复用，或点「应用」后在相应手动控件里继续调整。[预设、蒙版和拆解练习](portable-looks.zh-CN.md)

**OpenRouter** 支持直接填 Key 或通过浏览器授权。按 [OpenRouter 的 PKCE 流程](https://openrouter.ai/docs/guides/overview/auth/oauth)换得用户专属 API 密钥。Mac 浏览器登录和 CLI 使用本地回调，CLI 也支持手动粘贴回调结果。确认所选账户、模型和上游路由方，删除本地密钥后如需撤销授权，还要在服务端处理。

### 设备码、令牌和模型网关

**iPhone 0.1.2（18），2026 年 12 月 19 日送审。** iOS AppStoreBYOK 共 27 个固定配置，含 17 个开放平台配置与 10 个交互套餐。0.1.1 版有 14 个端点。地区限制不变。以下三个服务都可在未登录时点「查找模型」，查询固定端点的公开列表，不读取钥匙串，不附带令牌、对话或照片。使用模型生成方案仍需有效凭据，网关可能将请求转给上游服务商。

- **Hugging Face** 可直接填写只允许调用 Inference Providers 的细粒度令牌，或选择「通过设备码登录」。按[官方注册说明](https://huggingface.co/docs/hub/en/oauth)注册支持设备码的公开应用，启用 `inference-api` 权限。输入公开 Client ID，获取设备码。在 huggingface.co 核对应用名和权限，只输入你刚在弄影中发起的设备码。iPhone 返回应用后点「检查授权并保存登录」，Mac 自动轮询。授权成功后，应用将登录存入本机钥匙串。无需客户端密钥。
- **Vercel AI Gateway** 使用网关专用密钥。CLI 运行在获授权的部署环境中时，也支持通过 `VERCEL_OIDC_TOKEN` 传入当前项目的[短期身份令牌](https://vercel.com/docs/ai-gateway/authentication-and-byok)。不要把服务器的部署凭据导入手机。弄影不会自动签发或续期。
- **OpenCode Console** 使用独立 API 密钥和允许当前用途的[付费模型](https://opencode.ai/docs/console/models/)。不读取 OpenCode 本机凭据，也不使用其免费聊天模型。可搜索 OpenCode 或 Zen。

当前没有预置第三方 Client ID。发行方可在 iPhone 应用的 Info.plist 配置自己的公开 `LumaSwayHFClientID`，Mac 可用环境变量 `LUMASWAY_HF_CLIENT_ID` 预填。CLI 将这个环境变量设为公开应用 ID 后运行以下命令。使用共享终端时请保护屏幕上的短期设备码。

```sh
lumasway provider models --profile huggingface --json
lumasway auth login --profile huggingface --no-browser
lumasway auth status --profile huggingface --json
lumasway auth logout --profile huggingface --json
```

参考 [OMP 的服务商管理](https://github.com/can1357/oh-my-pi/blob/main/docs/providers.md) 和 [OpenCode 的授权方式](https://opencode.ai/docs/cli/providers/)。外部客户端的账号、令牌与订阅不会自动转入弄影。

### 关闭应用后如何保持登录

**手动输入 API Key** 时，保留默认的保存模式。iPhone 点「保存」，Mac 点「保存密钥」或「完成」。应用按服务商和端点将密钥存入本机钥匙串。再次打开时，设置会显示已保存状态，不会回填密钥明文。输入框留空可沿用原密钥，切换同一端点的模型也可复用。要替换密钥，输入新值并保存。需要移除时，点「删除已保存密钥」或 Mac 的「删除」。未保存就关闭设置的内容不会保留。

保存后，iPhone 和 Mac 会记住所选服务商、地址和模型。重开应用无需联系服务商，也不会自动发送照片。iPhone 上的面容 ID、触控 ID 或锁屏密码用于解锁本机凭据。选择「5 分钟内有效」可减少同一连接在前台的重复验证。进入后台即锁定。一次性密钥始终不保存。

Hugging Face 若同时签发刷新令牌和有效期，弄影在下次使用且距过期不足一分钟或已过期时，向[官方令牌端点](https://huggingface.co/.well-known/openid-configuration)提交原公开 Client ID 和刷新令牌。新刷新令牌替换旧令牌，服务未返回新值时沿用原值，遵循 [OAuth 2.0 第 6 节](https://www.rfc-editor.org/rfc/rfc6749#section-6)。临时断网时保留原登录，稍后重试。iPhone 和 Mac 将这些信息一起保存在钥匙串，CLI 使用独立的本机凭据文件。旧登录如果只有访问令牌，到期后需要重新授权。

OpenRouter 网页授权生成的密钥在有效期内复用，额度和有效期由服务商执行。Mac 的 OpenRouter 网页授权沿用 CLI 的本机凭据文件。若服务商撤销授权、密钥过期且无法续期，或设备保护变更导致凭据失效，需要重新接入。删除本机凭据后，如需撤销远端权限，请到服务商账户操作。

## iPhone 上的构建差异

商店配置 AppStoreBYOK 0.1.1（17）限定 14 个固定端点。仅面向符合服务条款和地区条件的成年用户。开发配置不共用这个发行白名单。 搜索「月之暗面 国际」「智谱」「guiji」或主机名。空格分隔的词可匹配不同字段。密钥只填入安全输入框，格式提示在本机生成。若切换服务商，需要重新确认端点和使用资格。查找模型后可按名称筛选。

iOS 的服务商请求和 OpenRouter 授权使用 Apple Security.framework 验证 TLS 连接。原生连接器初始化失败时 HTTPS 请求会失败，不回退到明文。Mac 与 CLI 继续使用原有的 Rust TLS 栈。

- `AppStore` 和未知商店地区均关闭外部 Agent 入口。手动编辑、[预设](../../knowledge/grading-styles.json)和本地学习风格无需密钥。iPhone 不再提供内置顾问。纯本机构建 `AppStore` 不包含 Face ID 用途说明。能保存服务商密钥的构建保留这一说明，供用户开启身份验证保护。
- 国区候选版通过目录的 `mainlandIosProfiles` 字段限定中国站普通 API。仅支持深度求索、火山方舟、阿里云百炼、智谱、Kimi 各一个固定模型，后两项可以主动附图。每次发送含重试都需确认。默认使用单次密钥，保存时按地区、平台、地址隔离。无自定义端点、查找模型、套餐或网页登录。详见[国区流程](../../Apps/iOS/README.zh-CN.md)。
- `Debug`、`Release` 和 `AppStoreBYOK` 在其他已支持店面提供 [Agent → 接入 API Key · BYOK](../research/ios-byok.zh-CN.md)。选择服务商和站点，填入该服务的密钥和模型，或使用 OpenRouter 授权。进入 Agent 时只检查配置和对应钥匙串条目。示例只填文字。使用已保存密钥首次确认并发送成功后，可直接点发送。更换密钥、接收端、模型或预览权限后重新确认。图片每次由你主动附加。点输入框下方的盾牌，在「安全与隐私」中重置授权。一次性密钥仍需逐次输入和确认。
- 发行前核对实际构建和地区要求，区分 App 内模型功能和开发测试能力。弄影不代售服务商额度，不用密钥输入区引导外部购买。[Apple 中国大陆合规信息](https://developer.apple.com/help/app-store-connect/manage-compliance-information/view-china-mainland-compliance-information/)

在允许外部服务的版本中，预览本地教程或参考图方案时，点工具栏的齿轮进入「Agent 设置」。此时面板把主按钮留给「应用方案」。查看和应用本地方案均无需接入服务。

### 在 iPhone 上保护服务商密钥

从 **设置 → 安全与隐私** 或已连接服务旁的盾牌进入。建议给每个服务商和端点单独创建专用密钥，仅开放所需权限，并在服务商处设置消费上限与有效期。手机不能保证账户总费用。请勿把密钥填入聊天、教程、模型 ID 或端点。格式检查只能识别部分误粘贴。

- **每次验证** 为默认方式。保存前须设置 iPhone 锁屏密码。读取时使用面容 ID、触控 ID 或锁屏密码验证。选择 **5 分钟内有效** 可在同一连接内复用认证，到期时间不会随请求顺延。锁屏、进入后台、切换服务商或点 **立即锁定** 都会结束会话。密钥保护与发送授权独立。取消可阻止待发送操作并丢弃迟到的结果，已发出的请求仍可能计费。
- **仅当前面容或指纹** 不允许改用锁屏密码，变更已录入的生物识别信息会使密钥失效。移除设备密码也会使受保护的密钥失效。请保留在服务商处重新获取密钥的方式。受保护的密钥不参与同步、备份或换机迁移。见 [Apple 钥匙串保护](https://support.apple.com/guide/security/keychain-data-protection-secb0694df1a/web)。
- **旧密钥** 需要手动升级。在原连接选择保护方式并点 **保存**，验证身份后转存并核对新条目。取消后可以重试，迁移不完整时禁止使用。遇到条目冲突，请先确认能在服务商处重新获取密钥，再删除旧记录。
- **仅本次使用** 模式下，手填模型 ID 并只保存连接，发送确认时再输入密钥。该凭据只绑定本次请求，不保存，也不回退到已存密钥。以前保存的密钥仍须单独删除。开发版本支持的百炼连接可填写可信后端签发的[临时密钥](https://help.aliyun.com/zh/model-studio/generate-temporary-api-key)，请核对地域。权限和有效期由签发方决定，普通密钥仅输入一次也不会自动失效。
- **OpenRouter** 网页授权建议总额 5 美元、有效期 30 天，用户可以修改。保存后点 **查询已保存密钥的限额**，用该密钥向官方服务[核实当前限额](https://openrouter.ai/docs/api/api-reference/api-keys/get-current-key)，并查看额度重置和上游自带密钥用量的计入范围。不会发送照片或对话，不自动轮询。CLI 使用自己的 OpenRouter 凭据执行 `lumasway provider openrouter-limits --json`，仅返回 `limit`、`limitRemaining`、`limitReset`、`expiresAt`、`usage` 和 `includeByokInLimit`。
- **最近请求** 在内存中保留最近 30 条成功查询和方案生成的服务商标识、用途、时间以及可用的 Token 数，可随时清空。**删除本机全部 AI 密钥** 只删除本机 Agent 的新旧凭据，不影响相机密码，也不会撤销服务商端密钥。如有泄露，请在签发方撤销、检查账单并换新。

模型没有读取密钥的工具。本机网络模块须短暂处理凭据并发给所选服务做身份验证，应用进程被攻破时仍可能泄露。服务商建议避免在客户端使用长期密钥时，请使用可信后端。参见 [OpenAI 密钥安全建议](https://help.openai.com/en/articles/5112595-best-practices-for-api-key-safety)。地区及上架版本的限制保持不变。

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

**把结果带回弄影。** 在 Mac 打开目标照片，处理完当前预览，在「接入方式 → 粘贴方案」粘贴含 `operations` 数组的纯 JSON。去掉 Markdown 代码围栏、协议外层和说明文字。限 64 KiB，每项控件只能出现一次。支持 `set` 和 `reset`，包括裁剪、翻转、点颜色、局部图层、修复、相框和导出 EXIF。LUT 和蒙版须先导入当前项目，粘贴 JSON 时用项目中的 SHA-256 引用。粘贴方案不会加载外部文件。以下示例将曝光目标设为 +0.3 EV。

```json
{"operations":[{"op":"set","id":"light.exposure","value":0.3}]}
```

点「校验并预览」，检查参数，再选择应用或放弃。此流程不自动把照片发给外部 Agent，也不会自动提交项目。

## 让 Agent 调用修图控件

在 Mac 或 iPhone 选择服务商，或使用 CLI 的 `ai plan`。模型按当前输入类型、已导入资源和参数锁定范围生成候选。JPEG 与内嵌预览使用相对色温，完整 RAW 使用开尔文。用 `lumasway schema --json` 或 MCP 的 `list_controls` 查看当前控件。离线顾问只覆盖内置规则能理解的指令。

- 局部提亮可以说「启用第 2 层径向蒙版，中心 (0.4, 0.6)，半径 0.25，局部曝光 +0.35 EV，全局曝光不变」。坐标以正向原片左上角为原点，裁切前归一化。修复时分别指出取样位置和需要修复的位置。
- 「给灯光增加轻微胶片光晕」对应暖色光晕 `film.halation`，在亮暗交界处产生暖色边缘。「只调高光柔光」对应 `film.bloom`，让高光向周围扩散。
- 试试「第 1 个点颜色选择 sRGB (180, 90, 45)，色度提高 10」。已有蒙版可说「反相第 1 张导入蒙版」。编号从 1 起，在本机解析。导出 EXIF 需在指令中明确写出 EXIF 和目标值。设置将替换整组导出字段，先核对再应用。
- 完整 MCP 的 `preview_plan` 接受 `project`、`plan`、新文件路径 `out`、可选 `strength`（0 到 1）与 `maxEdge`（1 到 8000，默认 1600）。预览为项目外的 PNG 或 JPEG。受限目录模式不读写项目。

[智谱实测与复测步骤](../planning/ios-verification.md#agent-control-coverage)

## 可用的服务商配置

`lumasway provider list --json` 中的 `providers` 是当前构建的可用项，`savedProfiles` 是用户保存的连接，`advisories` 只供参考。所有端点和默认模型以[目录](../../knowledge/provider-catalog.json)为准，列出配置不代表你的账户已获准使用该模型。

| 配置 ID | 方式或 CLI 环境变量 |
| --- | --- |
| `mock` | 内置离线顾问 |
| `ollama`、`lmstudio` | 本机回环，默认端口分别为 11434 和 1234 |
| `huggingface` | 设备码 OAuth 或 `HF_TOKEN` |
| `vercel` | `AI_GATEWAY_API_KEY` 或部署环境的 `VERCEL_OIDC_TOKEN` |
| `opencode` | `OPENCODE_API_KEY`，仅限允许的付费模型 |
| `openrouter` | PKCE 或 `OPENROUTER_API_KEY` |
| `openai`、`anthropic`、`gemini` | `OPENAI_API_KEY`、`ANTHROPIC_API_KEY`、`GEMINI_API_KEY` |
| `glm`、`deepseek`、`minimax` | `GLM_API_KEY`、`DEEPSEEK_API_KEY`、`MINIMAX_API_KEY` |
| `kimi`、`kimi-global` | `KIMI_API_KEY`、`MOONSHOT_GLOBAL_API_KEY` |
| `siliconflow`、`groq`、`xai` | `SILICONFLOW_API_KEY`、`GROQ_API_KEY`、`XAI_API_KEY` |
| `zai`、`minimax-global`、`siliconflow-global` | `ZAI_API_KEY`、`MINIMAX_GLOBAL_API_KEY`、`SILICONFLOW_GLOBAL_API_KEY` |
| `bailian`、`bailian-sg`、`volcengine` | `DASHSCOPE_API_KEY`、`DASHSCOPE_SG_API_KEY`、`ARK_API_KEY` |
| `hunyuan`、`qianfan`、`mistral` | `HUNYUAN_API_KEY`、`QIANFAN_API_KEY`、`MISTRAL_API_KEY` |
| `together`、`fireworks`、`cerebras` | `TOGETHER_API_KEY`、`FIREWORKS_API_KEY`、`CEREBRAS_API_KEY` |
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

## 修光影，留真景

AI 只提修图建议，不生成图片。比如「把天空调成傍晚的暖色」可以调整色温和高光。「给天空加一轮月亮」要求创造新内容，弄影会拒绝。单张或成对参考图只用于分析风格。常规裁切、原片取样修复和局部调色仍然可用。

Mac、iPhone 和 CLI 共用本地检查。识别出常见生图请求时，在请求模型之前停止。CLI 的 `lumasway ai plan --project scene.photoproj --prompt "生成一张猫的照片" --json` 返回 `ERR_POLICY_REFUSED`（退出码 8），不写方案。请改写为对现有照片的调整。

模型列表会过滤声明图片输出的模型。自定义服务的名称和声明不一定可靠，语言检查也无法覆盖所有表达。弄影只发送分析与修图规划请求，拒绝带图片输出的回复，只执行本地目录支持并通过校验的配方操作。预览和导出从当前项目原片渲染。这个承诺限定弄影自身的行为，无法鉴定导入文件的来源或核实第三方服务内部如何处理请求。

<a id="vision-reference"></a>

## 让 Agent 按参考图修图

先打开要修的照片，选择能在一次请求中接收多张图片的模型。Mac 按 ⌘L，在「参考成片」或「修前修后」中选择「视觉模型」。iPhone 在 Agent 中点「参考成片」或「修前修后」，默认在本机分析单张成片或修前修后图，无需连接服务。要使用视觉模型，先为当前端点和模型开启预览权限，在同一面板选择「视觉模型」并点「附加」。系统能确认图片输入能力，具体张数限制由服务商决定。发送失败可改用本机拆解。

- **一张成片**会连同当前照片的已应用版本发送。模型对照明暗层次、可比的颜色和质感，把可迁移的部分拆成可选动作。
- **一对修前、修后图**按“当前、修前、修后”的顺序发送。最好用同一构图。两张预览相同时停止。能可靠拟合时附上从中性参数起算的估计和误差。无法拟合时仍可用画面和统计做判断，模型会收到不确定性提示。
- 每张只发送移除元数据、长边最多 1024 像素的 JPEG，附上调色请求、配方和画面统计。点击发送即授权本次传图。候选的数值是当前照片上的目标值，保留构图。先逐项看理由和预览，再应用或放弃。仅看成片无法还原原始操作历史和局部蒙版。

**怎样读方向。** 箭头相对照片已应用的数值。例如高光从 −40 到 −20 显示“↑ 调高高光”。如果只有风格线索，Agent 可以只给“↓ 调低高光，让亮云显出层次，白色开始发灰时停手”这样的手调建议。手调建议不参与预览、应用或保存预设。只有建议时不会创建候选。CLI 的 `result.directions` 用 `increase` / `decrease` 表示方向，`previewed: false` 表示仅供手调。用 `--out` 保存的计划只包含可执行操作。若 `plan.operations` 为空，直接阅读建议即可。

以下两条命令各发送一次，使用前确认接收方和照片。第一条用单张成片，第二条用前后对照。

```sh
lumasway ai plan --project scene.photoproj --profile openai \
  --input-mode preview --allow-media-to openai --reference after.jpg \
  --prompt "匹配影调，保留自然肤色" --out single.json --json
lumasway ai plan --project scene.photoproj --profile openai \
  --input-mode preview --allow-media-to openai --reference-before before.jpg --reference after.jpg \
  --prompt "将修前到修后的调色变化适配到当前照片" --out pair.json --json
lumasway preview --project scene.photoproj --plan pair.json --strength 0.5 --out trial-pair.png --json
```

[调研与验收记录](../research/reference-agent.md)

## 发送范围与凭据管理

- **文字摘要**包括你的请求、调色参数、直方图、亮度分位数、高光与暗部溢出比例及可用的色彩分析。模型还可能收到局部参数、点颜色样值、可用控件、风格、LUT 哈希、蒙版编号和反相状态。已有导出 EXIF、蒙版哈希、资源文件名、标题和路径留在本机。你在提示词和教程里自行写入的信息会随请求发送。
- 在 **设置 → Agent 服务 → 允许附加照片预览** 中为当前端点和模型开启权限，默认关闭。点对话框的照片图标为当前消息附加预览，再点一次可取消附加。切换模型或端点后需重新开启。若开关不可用，可点「查找模型」核对图片输入能力，或继续使用文字摘要。
- 只有官方预设端点和目录中标明支持图片的默认模型完全匹配，或该端点为所选模型明确声明图片输入时，才允许附图。仅能输出图片、模型名称看似支持视觉，或模型能力未知，均不足以授权。查找模型不附照片。非目录确认的组合在发送前会再查一次模型列表，未通过则拦截整次附图请求。Mac 可同步模型，CLI 可通过服务商模型列表的 `declaredImageInput` 查看明确声明。一次性密钥模式不使用已存密钥查询列表。 [OpenRouter](https://openrouter.ai/blog/tutorials/send-image-to-llm/) · [Anthropic](https://platform.claude.com/docs/en/api/models/retrieve)
- **图片**须逐次选择。CLI 需同时传入 `--input-mode preview --allow-media-to 配置名`，配置名与 `--profile` 一致。使用 `--reference` 时也要明确授权。启用后发送长边最多 1024 像素、移除 EXIF/GPS 的 JPEG 预览。人物、地点等画面内容仍然可识别。Agent 本机拆解的修前修后照片不随参数细化草稿发送。
- **请求与日志。** 请求发往所选服务，系统代理、网关、聚合商和实际推理方也可能参与处理。内置本机服务直接连接回环，省略鉴权头。CLI `--stream` 会将服务商输出写入标准错误流，`--json` 在标准输出返回完整结果，`--out` 可保存通过校验的操作计划。注意终端记录、流式文字和保存的方案是否包含私人信息。
- **密钥存放。** Mac 手填密钥按服务商和端点存入钥匙串，测试、查找模型和发送可复用会话副本。锁屏、睡眠、切换用户或退出应用会清理会话副本。本地临时签名更新后，系统可能再次要求登录密码。可用 `LUMASWAY_CODESIGN_IDENTITY` 指定稳定的[签名身份](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/)。iOS 钥匙串条目关闭 iCloud 同步。
- **本地凭据文件。** CLI 与 Mac 的浏览器登录使用 Rust 凭据存储，默认 `~/.config/lumasway/auth.json`，也可由 `LUMASWAY_AUTH_FILE` 或 `XDG_CONFIG_HOME` 指定位置。Unix 上按 `0600` 创建并原子替换。文件权限无法隔离同一用户下的其他程序。不要把凭据放入照片项目、诊断包、MCP 配置或聊天内容。

## 维护与验证

[目录](../../knowledge/provider-catalog.json)由 Rust 编译时嵌入。服务商配置、鉴权和请求协议分别维护。端点预览、连接命名、密钥检查、模型能力推断和用量显示保留在各自的接口中。模型报告的 Token 用量仅供参考。

每 30 天及厂商政策变更时复核官方文档、模型 ID、授权方式、端点和使用范围。更新 `catalogVersion`、`lastReviewed` 和已核查条目的 `lastVerified`。无法确认适用权限的服务保留为参考提示。同步更新两种语言的指南及验收记录。

Apple 两端共用[钥匙串适配](../../Apps/Apple/Shared/Security/KeychainVault.swift)，iOS 的设备授权和地区判定仍由应用目标负责。[Rust 服务商桥接](../../crates/lumasway-ffi/src/providers.rs)在入口执行构建限制。新增平台需接入自己的凭据保管机制，禁止将凭据写入配方或便携项目。[分层与验证范围](../planning/platform-verification.md)

```sh
python3 scripts/verify_provider_catalog.py
python3 scripts/verify_repo.py
cargo test --workspace
```

可另跑 `python3 scripts/verify_provider_catalog.py --check-live`，仅检查公开端点能否连接，不附带服务商密钥。应分别记录静态检查、回环替身、模拟器、真实账户及实际附图测试结果。连接成功或回环测试通过不能证明账户已获授权。[回环验证](../planning/ios-verification.md#loopback-credential-fixture) · [Mac 验收](../planning/macos-ui-verification.md)
