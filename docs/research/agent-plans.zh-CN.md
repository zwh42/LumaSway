# 哪些个人套餐可以在弄影 Agent 中使用

[English](agent-plans.md) · 2026-12-18 · [设置步骤](../guides/ai-providers-and-subscriptions.zh-CN.md) · [端点和模型清单](../../knowledge/provider-catalog.json)

按产品和区域分别判断。官方允许兼容第三方 AI 工具或交互式智能体时，提供用户自带密钥的原生入口。若只允许开发工具、指定客户端或特定类型的智能体，暂不接入。协议兼容仅能证明请求格式可用。下表是对公开规则的适用性判断，未获厂商对弄影的单独认证，具体账号、地区、客户端和模型仍须符合服务商要求。

## Mac 和 iPhone 的 10 个配置

| 产品与依据 | 适用范围及限制 | 默认模型与输入 |
| --- | --- | --- |
| MiniMax M Plan [中国区](https://platform.minimax.cn/docs/m-plan/faq) / [国际区](https://platform.minimax.io/docs/m-plan/faq) | 明确允许兼容的 AI 工具。个人交互使用，选择[对应区域](https://platform.minimax.cn/docs/m-plan/other-tools)的订阅密钥。与普通 API 共用地址，凭据分开保存。旧套餐须核对当前权益，额度用完可能消耗积分包。 | [MiniMax-M4](https://platform.minimax.io/docs/guides/text-models-matrix)，可传预览 |
| Kimi Code [中国区](https://www.kimi.com/help/kimi-code/community-guidelines) / [国际区](https://www.kimi.com/en/help/kimi-code/community-guidelines) | 允许个人交互式使用兼容 Agent 框架。使用 [Kimi Code 密钥](https://www.kimi.com/help/kimi-code/membership-guide)，不可批量运行、提供商业服务或伪造客户端。平台可能拒绝未识别的客户端。 | [k3](https://www.kimi.com/ai-models/kimi-k3)，需开通该模型，可传预览 |
| 火山方舟 [Coding Plan](https://docs.volcengine.com/docs/ark/coding-plan-personal-ai-other-tools?lang=zh) / [Agent Plan](https://docs.volcengine.com/docs/ark/agent-plan-personal-other-tools?lang=zh) | 只在支持的编程或智能体工具中使用，禁止通用 API 和应用后端。[使用限制](https://docs.volcengine.com/docs/ark/coding-plan-personal-plan-overview?lang=zh)。前者使用方舟 Key 与套餐专属路径，后者使用[专属 Key](https://docs.volcengine.com/docs/ark/iam-api-key-best-practices?lang=en)。 | doubao-seed-2.1-lite，可传预览 |
| [腾讯云 TokenHub 通用 Token Plan 个人版](https://cloud.tencent.com/document/product/1823/130060) | 面向智能体和编程工具，按[第三方工具配置](https://cloud.tencent.com/document/product/1823/130119)使用个人专属密钥。仅交互使用。此配置不覆盖 Hy 系列。 | tc-code-latest，仅文字与统计 |
| [百度千帆 Token Plan 个人版](https://cloud.baidu.com/product/codingplan.html) | [百度云文章](https://cloud.baidu.com/article/12518684)说明兼容智能体限交互使用，禁止脚本或后端。[个人版路径](https://cloud.baidu.com/theme/S/3044105-6)与企业版分开。文章不能替代订单条款，使用前核对控制台权益。 | glm-5.3，仅文字与统计 |
| 阶跃星辰 [Step Plan](https://platform.stepfun.com/docs/zh/step-plan/overview) | [接入说明](https://platform.stepfun.com/docs/zh/step-plan/integrations/reasoning-api)支持各类 Agent 工具和专属推理 API。[协议](https://platform.stepfun.com/docs/zh/agreement/step-plan)限订阅账号本人使用，禁止转借和绕过限额。使用本人 Step API Key。 | [step-3.7-flash](https://platform.stepfun.com/docs/zh/guides/models/step-3.7-flash)，可传预览 |
| [OpenCode Go](https://opencode.ai/docs/console/api/inference/) | 允许其他客户端使用 Go。使用开通 Go 的工作区密钥，每次独立提案按[会话规则](https://opencode.ai/docs/console/harnesses/)分配随机标识。若要避免超额使用余额，在[控制台](https://opencode.ai/docs/console/go)关闭 Use balance。 | [kimi-k3](https://opencode.ai/inference/go/openai/v1/models)，可传预览 |

## 暂不开放的产品

| 产品 | 原因 |
| --- | --- |
| [智谱 GLM Coding Plan](https://docs.bigmodel.cn/cn/coding-plan/faq) 与 [Z.AI](https://docs.z.ai/devpack/usage-policy) | 限官方支持的指定工具和产品环境。自建应用应使用普通 API。 |
| 百炼 [中国区](https://help.aliyun.com/zh/model-studio/more-tools) 与 [国际区](https://www.alibabacloud.com/help/en/model-studio/more-tools) 的 Coding Plan、Token Plan | 限 AI 编程工具或 OpenClaw 类型 Agent。没有查到对独立修图客户端的授权。 |
| [小米 MiMo Token Plan](https://mimo.mi.com/docs/zh-CN/tokenplan/Token%20Plan/subscription) | 限编程工具，禁止明显非编程的 API 后端等场景。 |
| [腾讯旧 Coding Plan](https://cloud.tencent.com/document/product/1823/130103) 与 [百度旧 Coding Plan](https://cloud.baidu.com/news/notice_e839687d-1cf7-4a5b-afbd-ea2f7bcd325d) | 前者限编程，后者已发布下线公告。新套餐使用独立配置。 |

其他[订阅登录与外部宿主](agent-integrations.zh-CN.md)沿用原规则。不会导入第三方登录态，也不自动迁移旧配置。若服务商拒绝请求，核对账号、地区及适用范围，或另行选择有权使用的普通 API。弄影不会伪装客户端或自动改用按量计费线路。

## 弄影的使用边界

仅支持在前台主动请求一次调色方案。禁止把套餐作为后台、脚本、批量任务或 MCP 推理服务。设置页不发起模型发现或连通性探测。默认发送文字与统计，预览须单独授权，只对上表核实的默认模型开放。腾讯和百度暂未确认该路径和模型组合的图片输入。模型仅建议可校验的修图动作，原片保留，本地渲染，禁止生图。

本次核对仅查看公开资料与公开模型列表，使用离线替身验证请求。未用真实订阅测试授权、额度或扣费。更新产品时同步核查区域、密钥类型、用途、地址、模型输入及计费规则。
