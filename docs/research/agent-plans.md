# Personal plans for LumaSway Agent

[简体中文](agent-plans.zh-CN.md) · 2026-12-18 · [Setup](../guides/ai-providers-and-subscriptions.md) · [Endpoint and model catalog](../../knowledge/provider-catalog.json)

We reviewed each product and region separately. A personal key can be used where published guidance permits compatible third-party AI tools or interactive agents. Products restricted to coding tools, specific clients or particular agent types stay unavailable. Protocol compatibility alone establishes only the request format. This assessment of public guidance carries no vendor certification of LumaSway. Account, region, client and model restrictions still apply.

## Ten profiles on Mac and iPhone

| Product and sources | Scope and limitations | Default model and input |
| --- | --- | --- |
| MiniMax M Plan [China](https://platform.minimax.cn/docs/m-plan/faq) / [global](https://platform.minimax.io/docs/m-plan/faq) | Compatible AI tools are expressly supported for personal interactive use. Use a [regional subscription key](https://platform.minimax.io/docs/m-plan/other-tools). The platform API shares the address but stores a separate credential. Check older entitlements. Purchased credits may be used after quota runs out. | [MiniMax-M4](https://platform.minimax.io/docs/guides/text-models-matrix), previews |
| Kimi Code [China](https://www.kimi.com/help/kimi-code/community-guidelines) / [global](https://www.kimi.com/en/help/kimi-code/community-guidelines) | Personal interactive use in compatible agent frameworks. Use a [Kimi Code key](https://www.kimi.com/help/kimi-code/membership-guide). Bulk work, commercial services and client impersonation are excluded. Unrecognized clients may be refused. | [k3](https://www.kimi.com/ai-models/kimi-k3), previews with model access |
| Volcengine Ark [Coding Plan](https://docs.volcengine.com/docs/ark/coding-plan-personal-ai-other-tools?lang=zh) / [Agent Plan](https://docs.volcengine.com/docs/ark/agent-plan-personal-other-tools?lang=zh) | Supported coding or agent tools only. [Limits](https://docs.volcengine.com/docs/ark/coding-plan-personal-plan-overview?lang=zh) exclude general API and backend use. The former takes an Ark API key on a plan path. The latter requires a [dedicated key](https://docs.volcengine.com/docs/ark/iam-api-key-best-practices?lang=en). | doubao-seed-2.1-lite, previews |
| [Tencent TokenHub general personal Token Plan](https://cloud.tencent.com/document/product/1823/130060) | For agents and coding tools. Use the personal plan key according to [client setup](https://cloud.tencent.com/document/product/1823/130119). Interactive use only. This profile excludes Hy plans. | tc-code-latest, text and statistics |
| [Baidu Qianfan personal Token Plan](https://cloud.baidu.com/product/codingplan.html) | A [Baidu Cloud article](https://cloud.baidu.com/article/12518684) describes interactive agents and excludes scripts or backends. Use the [personal route](https://cloud.baidu.com/theme/S/3044105-6). Check the console and your contract before use. | glm-5.3, text and statistics |
| StepFun [Step Plan](https://platform.stepfun.com/docs/zh/step-plan/overview) | The [integration guide](https://platform.stepfun.com/docs/zh/step-plan/integrations/reasoning-api) covers agent tools and a dedicated inference API. [Terms](https://platform.stepfun.com/docs/zh/agreement/step-plan) require subscriber use and prohibit lending and quota evasion. Use your own Step API key. | [step-3.7-flash](https://platform.stepfun.com/docs/zh/guides/models/step-3.7-flash), previews |
| [OpenCode Go](https://opencode.ai/docs/console/api/inference/) | Other clients can use Go with a subscribed workspace key. Each independent proposal gets a random [session ID](https://opencode.ai/docs/console/harnesses/). Disable Use balance in [Console](https://opencode.ai/docs/console/go) to avoid overage charges. | [kimi-k3](https://opencode.ai/inference/go/openai/v1/models), previews |

## Products kept unavailable

| Product | Reason |
| --- | --- |
| [GLM Coding Plan](https://docs.bigmodel.cn/cn/coding-plan/faq) and [Z.AI](https://docs.z.ai/devpack/usage-policy) | Restricted to designated products or tools. Standard API service is appropriate for custom applications. |
| Alibaba Cloud Coding Plan and Token Plan in [China](https://help.aliyun.com/zh/model-studio/more-tools) and [internationally](https://www.alibabacloud.com/help/en/model-studio/more-tools) | Limited to AI coding tools or OpenClaw-style agents. We found no authorization covering a standalone photo editor. |
| [Xiaomi MiMo Token Plan](https://mimo.mi.com/docs/zh-CN/tokenplan/Token%20Plan/subscription) | Restricted to coding tools. Clearly unrelated uses such as custom backends are excluded. |
| Legacy [Tencent Coding Plan](https://cloud.tencent.com/document/product/1823/130103) and [Baidu Coding Plan](https://cloud.baidu.com/news/notice_e839687d-1cf7-4a5b-afbd-ea2f7bcd325d) | Tencent restricts the old product to coding. Baidu announced retirement. New products have separate profiles. |

Existing rules for [subscription sign-in and external hosts](agent-integrations.md) still apply. No imported sessions or automatic migration of old profiles. If the provider refuses a request, verify eligibility or separately select an authorized API. LumaSway uses its own client identity and never switches automatically to a metered endpoint.

## Application limits

Request one proposal in the foreground. Background jobs, scripts, batch requests and MCP inference are excluded. Settings skip probes and model discovery. The default is text and statistics. Only the listed vision defaults accept separately approved previews. We could not confirm image input for the Tencent or Baidu route and model pairs. Models suggest verifiable adjustments. LumaSway keeps the original, renders locally and blocks generation.

We consulted public sources and model lists, then checked requests with local fixtures. No live subscription, quota or billing tests. Review region, credentials, permitted uses, endpoint, input types and billing with each product update.
