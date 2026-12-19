# iPhone 自带 API Key 调色

[English](ios-byok.md) · 2026-12-19 · [服务商目录](../../knowledge/provider-catalog.json)

**中国大陆店面 · 开发候选版**　打开 **Agent → 接入国内模型 · BYOK**，选深度求索、火山方舟、阿里云百炼、智谱或 Kimi 的中国站。仅接受对应开放平台的普通 API 密钥，地址和模型固定。默认每次输入，也可关闭「仅本次使用」以保存到这台 iPhone。服务商可能另行计费。选择 **摄影参数建议** 会填入可修改的曝光、影调与白平衡需求。每次发送和重试都需确认。先在本机查看调整前后的数值和效果，点 **方案步骤** 可逐项调整，再决定应用或放弃。

默认只发指令与编辑摘要，包含画面统计、诊断和主动附带的方案。智谱和 Kimi 可在设置中开启「允许附加照片预览」，再为本次请求手动附图。确认页显示接收方、模型、指令和图片数。当前照片加参考图合计最多三张，每张 JPEG 长边最多 1024 像素并移除 EXIF 与 GPS。图像内容本身仍可能暴露身份或位置。仅在内存中保留最近 30 次成功请求的元数据，可在 **安全与隐私** 查看和清空。切换地区会中止待发请求，不沿用另一地区的配置或密钥。

### 历史构建与其他店面

**商店版 0.1.1（17）** 提供 14 个固定端点，含同一平台的不同区域。DeepSeek、智谱 GLM、Z.AI、OpenRouter、Kimi（国内和国际）、MiniMax（国内和国际）、硅基流动（国内和国际）、Groq、火山方舟、腾讯混元和百度千帆。外部服务限年满 18 岁且有权在所在地区使用相应服务的用户。未提供任意地址转发。下面的 24 项是开发目录，非本次上架清单。

**2026 年 12 月 19 日送审的 0.1.2（18）** 新增 Hugging Face、Vercel AI Gateway 和 OpenCode Console，AppStoreBYOK 含 17 个开放平台配置，另有 10 个[个人交互套餐](agent-plans.zh-CN.md)。Hugging Face 可用公开应用 Client ID 发起设备码登录。[登录与授权](../guides/ai-providers-and-subscriptions.zh-CN.md)

搜索「月之暗面 国际」「智谱」「guiji」或主机名。空格分隔的词可匹配不同字段。密钥只填入安全输入框，格式提示在本机生成。若切换服务商，需要重新确认端点和使用资格。查找模型后可按名称筛选。

在「Agent → 接入 API Key · BYOK」选择服务商，核对域名和密钥所属站点，填写普通 API 密钥，确认模型 ID 后保存。也可以点「查找模型」请求可用列表，查询不含照片。不同账号可用模型可能不同。千帆需填模型 ID，方舟可用推理接入点 ID，百炼业务空间专属域名可用自定义连接。MiniMax 中国站已改为 `api.minimax.cn`，请重新选择并配置，旧域名密钥不会自动转交。

未接入时可选择文字示例，接入密钥后再编辑和发送。旧版顾问设置不会触发请求。Apple 提供 [Foundation Models 运行时检测](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models)，受机型、系统设置、地区、语言和模型就绪情况限制。[设备要求](https://support.apple.com/zh-cn/127035)不含本轮测试的 iPhone 12。本版未接入 Apple 模型。外部模型每次发送均需用户确认，参见 [App Review 5.1.2](https://developer.apple.com/app-store/review/guidelines/)。

## 可以向用户承诺什么

- [OpenRouter](https://openrouter.ai/docs/guides/overview/auth/oauth) 明确提供第三方授权流程，弄影支持浏览器 PKCE 和手填密钥。[硅基流动](https://docs.siliconflow.cn/docs/usercases/use-siliconcloud-in-chatika)、[Kimi](https://platform.kimi.com/blog/posts/kimi-api-quick-start-guide) 和 [火山方舟](https://docs.volcengine.com/docs/ark/integrate-third-party-tools?lang=zh) 有第三方工具示例。聚合服务可能转发给模型提供者，应核对实际路由和留存设置。
- 表中链接是厂商 API、接入或政策资料。目录中的 `official` 表示官方接口来源。公开协议文档只说明技术路径，不能证明厂商授权弄影、每个账号都可用或已完成真机付费调用。使用前还需核对服务条款、客户类型、地区、模型许可和费用。没有统一的全球授权清单。
- 仅使用本人有权在此客户端使用的 API 凭据。不接收网页订阅、Cookie、未授权套餐密钥 或其他客户端令牌。[DeepSeek 条款第 2.4 条](https://cdn.deepseek.com/policies/zh-CN/deepseek-open-platform-terms-of-service.html) 禁止共享或在客户端代码暴露密钥。[OpenAI 安全建议](https://help.openai.com/en/articles/5112595-best-practices-for-api-key-safety) 建议经后端调用，避免在手机应用部署密钥。[Gemini](https://ai.google.dev/gemini-api/docs/api-key) 也有客户端安全要求。GPT、Gemini 和 Claude 保留为受条件约束的接口配置，上架前需单独评估，避免宣传为消费订阅登录或厂商推荐的手机直连方式。

## 固定端点和官方资料

| 服务与资料 | CLI 配置 | API 地址 | 使用提示 |
| --- | --- | --- | --- |
| [DeepSeek（开放平台）](https://api-docs.deepseek.com/quick_start/pricing/) | `deepseek` | `https://api.deepseek.com` | DeepSeek 官方开放平台。为兼容 Flash 和 V4 Pro，此配置仅发送摘要。 |
| [智谱 GLM（开放平台）](https://docs.bigmodel.cn/cn/guide/develop/openai/introduction) | `glm` | `https://open.bigmodel.cn/api/paas/v4` | 智谱 BigModel 官方开放平台按量计费 API，默认使用多模态视觉模型 `glm-4.6v`。 |
| [OpenRouter](https://openrouter.ai/docs/guides/overview/auth/oauth) | `openrouter` | `https://openrouter.ai/api/v1` | 可用官方 PKCE 或个人 API 密钥。请求可能转交其他模型服务商。发送照片或私人文字前，请核对路由、数据留存与训练设置。 |
| [Kimi / 月之暗面（开放平台 · 中国区）](https://platform.kimi.com/docs/get-api-key) | `kimi` | `https://api.moonshot.cn/v1` | 月之暗面中国区官方开放平台 API（`api.moonshot.cn/v1`）；在旧版 `moonshot-v1` / `kimi-k2.5` 退役后默认使用 `kimi-k3.1-pro`。 |
| [MiniMax（中国站）](https://platform.minimax.cn/docs/api-reference/text-openai-api) | `minimax` | `https://api.minimax.cn/v1` | MiniMax 中国区官方开放平台 OpenAI 兼容 API（`api.minimax.cn/v1`）。 |
| [Kimi / 月之暗面（开放平台 · 国际区）](https://platform.kimi.ai/docs/get-your-api-key) | `kimi-global` | `https://api.moonshot.ai/v1` | 月之暗面国际区官方开放平台 API（`api.moonshot.ai/v1`）。 |
| [OpenAI（开放平台 API）](https://developers.openai.com/api/docs/supported-countries) | `openai` | `https://api.openai.com/v1` | 仅限在受支持的国家和地区使用 OpenAI 开放平台 API 密钥。发送数据前请确认账号与地区资格。弄影不提供 ChatGPT 订阅登录。 |
| [Anthropic Claude（控制台 API）](https://www.anthropic.com/legal/commercial-terms) | `anthropic` | `https://api.anthropic.com` | 请仅在受支持地区按 Anthropic 商业条款使用控制台 API 密钥。此接口不适用于个人消费用途，不接受 Claude 订阅凭据或令牌。 |
| [Google Gemini（AI Studio API）](https://ai.google.dev/gemini-api/terms) | `gemini` | `https://generativelanguage.googleapis.com/v1beta/openai` | 仅供年满 18 岁的开发者在支持地区用于专业或商业用途。不得用于面向未成年人或未成年人很可能访问的应用。面向欧洲经济区、英国或瑞士用户须用付费服务。免费层的输入和输出可能经人工审核并用于改进产品，请勿提交含个人、敏感或机密信息的照片或文字。 |
| [硅基流动 SiliconFlow（多模型聚合）](https://docs.siliconflow.cn/) | `siliconflow` | `https://api.siliconflow.cn/v1` | 通过聚合平台发送照片前，请核对所选模型的使用条款、服务商路由及数据留存政策。 |
| [Groq（高速推理 API）](https://console.groq.com/docs/your-data) | `groq` | `https://api.groq.com/openai/v1` | 请使用获授权的 GroqCloud API 密钥。发送照片前，请核对组织的数据留存设置，并确认获准将数据传往美国。 |
| [xAI Grok（开放平台 API）](https://docs.x.ai/docs/overview) | `xai` | `https://api.x.ai/v1` | xAI 官方 OpenAI 兼容 API，默认使用多模态 `grok-4.7`（替代已下线的 `grok-2-vision-latest`）。 |
| [Z.AI GLM（国际站）](https://docs.z.ai/guides/overview/quick-start) | `zai` | `https://api.z.ai/api/paas/v4` | 使用该端点对应的普通 API 密钥。请核对账号可用的模型 ID 和使用权限。 |
| [MiniMax（国际站）](https://platform.minimax.io/docs/api-reference/text-openai-api) | `minimax-global` | `https://api.minimax.io/v1` | 使用该端点对应的普通 API 密钥。请核对账号可用的模型 ID 和使用权限。 |
| [硅基流动（国际站）](https://docs.siliconflow.com/en/userguide/quickstart) | `siliconflow-global` | `https://api.siliconflow.com/v1` | 使用该端点对应的普通 API 密钥。请核对账号可用的模型 ID 和使用权限。 |
| [阿里云百炼 · 千问（北京）](https://help.aliyun.com/zh/model-studio/compatibility-of-openai-with-dashscope) | `bailian` | `https://dashscope.aliyuncs.com/compatible-mode/v1` | 密钥须匹配地域。使用业务空间专属域名时，请选自定义 Chat Completions 连接。 |
| [阿里云百炼 · 千问（新加坡）](https://help.aliyun.com/zh/model-studio/compatibility-of-openai-with-dashscope) | `bailian-sg` | `https://dashscope-intl.aliyuncs.com/compatible-mode/v1` | 密钥须匹配地域。使用业务空间专属域名时，请选自定义 Chat Completions 连接。 |
| [火山方舟 · 豆包](https://docs.volcengine.com/docs/ark/integrate-third-party-tools?lang=zh) | `volcengine` | `https://ark.cn-beijing.volces.com/api/v3` | 使用方舟普通 API 密钥与已开通的模型或推理接入点 ID。Agent Plan 不适用。 |
| [腾讯混元](https://cloud.tencent.com/document/product/1729/116755) | `hunyuan` | `https://api.hunyuan.cloud.tencent.com/v1` | 使用该端点对应的普通 API 密钥。请核对账号可用的模型 ID 和使用权限。 |
| [百度千帆 · 文心](https://cloud.baidu.com/doc/qianfan-api/s/vmwbl43ut) | `qianfan` | `https://qianfan.baidubce.com/v2` | 请填写已开通的模型 ID 和千帆 v2 API Key。不支持 AK/SK。 |
| [Mistral AI](https://docs.mistral.ai/resources/migration-guides) | `mistral` | `https://api.mistral.ai/v1` | 使用该端点对应的普通 API 密钥。请核对账号可用的模型 ID 和使用权限。 |
| [Together AI](https://docs.together.ai/docs/openai-api-compatibility) | `together` | `https://api.together.ai/v1` | 使用该端点对应的普通 API 密钥。请核对账号可用的模型 ID 和使用权限。 |
| [Fireworks AI](https://docs.fireworks.ai/getting-started/quickstart) | `fireworks` | `https://api.fireworks.ai/inference/v1` | 使用该端点对应的普通 API 密钥。请核对账号可用的模型 ID 和使用权限。 |
| [Cerebras 推理平台](https://inference-docs.cerebras.ai/introduction) | `cerebras` | `https://api.cerebras.ai/v1` | 使用该端点对应的普通 API 密钥。请核对账号可用的模型 ID 和使用权限。 |

## 发送与发行边界

密钥按配置和端点保存在设备钥匙串，解锁后可用，不同步。请求由设备发往所选端点。使用保存的密钥首次发送时确认接收方及数据范围，成功后记住授权，可在安全与隐私中重置。仅支持视觉的配置可主动附加去元数据的预览。DeepSeek 预设只送摘要和文字。服务商返回候选配方，本地内核校验和渲染。模拟器替身覆盖两种协议，公开地址的无密钥 HTTP 检查只验证网络可达性。[验收记录](../planning/ios-verification.md)

- [苹果审核指南](https://developer.apple.com/app-store/review/guidelines/) 3.1.1、5.1.2(i) 和 5.2.2 涉及功能解锁、第三方 AI 数据共享及服务授权。保留完整离线编辑，不卖密钥或额度，不引导购买。发送前明确征得许可，提审时备妥授权依据、可测试路径、隐私披露和审核说明。BYOK 没有自动豁免。
- [苹果中国大陆合规声明](https://developer.apple.com/help/app-store-connect/manage-compliance-information/view-china-mainland-compliance-information/) 要求在当地上架的应用填写声明，按实际提供、停用或屏蔽情况作答。参见[暂行办法](https://www.cac.gov.cn/2023-07/13/c_1690898327029107.htm)与[网信办公告](https://www.cac.gov.cn/2026-11/20/c_1796918603542950.htm)。直接调用已备案模型也涉及属地登记和上线公示，应核对具体适用性。
- 含中国大陆的首发继续使用 `AppStore` 本机版。`AppStoreBYOK` 是单独的候选构建。真机按 [StoreKit 商店](https://developer.apple.com/documentation/storekit/storefront) 判断，本次候选源码在中国大陆限定五个固定模型，未知时停用，进入前台、商店变化及连接前复核。商店表示账号地区，无法证明物理位置，也不替代备案。两种配置不能作为同一 App Store 版本按地区自动分发不同二进制。
