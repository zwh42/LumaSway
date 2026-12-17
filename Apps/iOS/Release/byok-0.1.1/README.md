# 弄影 · LumaSway 0.1.1 (17)

iPhone · com.lumasway.ios · 2026-12-18 · [App Store Connect](https://appstoreconnect.apple.com/apps/6844073233/distribution/ios/version/inflight)

Apple received build 17 on 2026-12-17 at 16:43 UTC, replacing build 10. At submission, the version was waiting for review with automatic release after approval.

北京时间 2026 年 12 月 18 日 00:43，第 17 版替换第 10 版送审。提交时状态为 `WAITING_FOR_REVIEW`，发布方式为 `AFTER_APPROVAL`。[真机联网验证 / Live iPhone tests](../../../../docs/planning/ios-verification.md#iphone-glm-live)

## 已上传 / Uploaded

- [简中](zh-Hans.json) · [English](en-US.json) · [审核说明 / Review notes](notes.txt) · [三页 PDF 源文件 / Review attachment source](LumaSway-0.1.1-Agent.tex). Run `xelatex -no-shell-escape LumaSway-0.1.1-Agent.tex` on macOS. The references identify API documentation. They confer no commercial rights.
- [隐私政策](https://zwh42.github.io/LumaSway/privacy-zh-Hans.html) · [Privacy](https://zwh42.github.io/LumaSway/privacy-en.html) · [支持](https://zwh42.github.io/LumaSway/support-zh-Hans.html) · [Support](https://zwh42.github.io/LumaSway/support-en.html). Both languages distinguish private local editing from user-directed requests. No personal photo, key or reviewer credential is included.
- [Apple 加密说明 / Encryption](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/). Build 17 uses the iOS system TLS implementation. The release IPA passed distribution signature and provisioning checks.

## 核对清单 / Review checks

1. [Apple 5.1.2 and 5.2.2](https://developer.apple.com/app-store/review/guidelines/). 发送前列明接收方和内容，照片预览需单独选择。服务商文档和接口可达性不能代替服务商许可。Review permission per integration. Keep third-party credentials out of attachments. The tutorial exercises local parsing and rendering only.
2. [App Privacy](https://developer.apple.com/app-store/app-privacy-details/). 核对 App 级标签。开发者不接收调色请求，用户选定的端点可能将文字、照片预览和调色上下文与账户关联。需按实际合作关系与留存情况判断用户内容、照片、标识符和用途。Review retention and account linkage for user content, optional photos and identifiers. The web console shows Data Not Collected. The declaration is shared with Mac and was left unchanged.
3. [Gemini terms](https://ai.google.dev/gemini-api/terms) restrict consumer and likely under-18 use. [OpenAI key safety](https://help.openai.com/en/articles/5112595-best-practices-for-api-key-safety) advises against mobile key deployment. Check the [DeepSeek terms](https://cdn.deepseek.com/policies/en-US/deepseek-open-platform-terms-of-service.html), [OpenRouter PKCE](https://openrouter.ai/docs/guides/overview/auth/oauth) and [account eligibility](https://openrouter.ai/terms). 需逐项核对第三方应用接入、年龄、地域、密钥处理与数据留存限制，尤其是消费用途和未成年人可能使用的场景。参见[接入调研](../../../../docs/research/ios-byok.zh-CN.md)。
4. [China mainland](https://developer.apple.com/help/app-store-connect/manage-compliance-information/view-china-mainland-compliance-information/). 阿里云核实的 App 备案号为粤ICP备2025443587号-3A。StoreKit blocks external connections for mainland China and unresolved storefronts. Apple lists the safety and AIGC declarations as valid. The ICP number field remains unset. See the [filing record](../china.zh-CN.md).


## AppStoreBYOK 17 · 上架入口核查

本次仅展示 14 个固定端点，含不同站点。DeepSeek、智谱 GLM、Z.AI、OpenRouter、Kimi（国内和国际）、MiniMax（国内和国际）、硅基流动（国内和国际）、Groq、火山方舟、腾讯混元和百度千帆。不允许自定义目标、网页订阅令牌或 Coding Plan 凭据。服务商匹配只参考明确的密钥格式，不尝试远程验证。用户须自行确认授权、年龄和所在地使用资格。

The catalog identifies API services and hosts. A name in this table does not imply vendor endorsement or authorization for every user or region. [Apple review guidelines](https://developer.apple.com/app-store/review/guidelines/) apply. No provider SDK, shared key or app-operated AI relay is bundled. No account name, birth date or key is collected by the developer. Provider calls go directly to the endpoint selected by the user. The app retains only the eligibility confirmation in local configuration alongside the provider selection. The credential is saved separately in Keychain. Individual providers may process or retain requests.

- **第三方客户端 / Third-party integrations** — [OpenRouter](https://openrouter.ai/docs/guides/overview/auth/oauth), [SiliconFlow](https://docs.siliconflow.cn/docs/usercases/use-siliconcloud-in-chatika), [Groq](https://console.groq.com/docs/coding-with-groq/cline), [Ark](https://docs.volcengine.com/docs/ark/integrate-third-party-tools?lang=zh), [Hunyuan](https://cloud.tencent.com/document/product/1729/116755), [Qianfan](https://qianfan.cloud.baidu.com/qianfandev/topic/685679).
- **普通 API / Standard API** — [DeepSeek](https://cdn.deepseek.com/policies/en-US/deepseek-open-platform-terms-of-service.html), [GLM](https://docs.bigmodel.cn/cn/guide/develop/openai/introduction), [Z.AI](https://docs.z.ai/guides/overview/quick-start), [Kimi](https://platform.kimi.com/docs/get-api-key), [Kimi global](https://platform.kimi.ai/docs/get-your-api-key), [MiniMax](https://platform.minimax.io/docs/api-reference/text-openai-api). These are direct, user-authorized API configurations. They do not include a developer credential. Interface documentation is distinct from a vendor-specific approval letter.
- **暂缓 / Deferred** — Gemini, OpenAI, Anthropic, [Bailian](https://help.aliyun.com/zh/model-studio/get-api-key) (both regions), xAI, Mistral, Together, Fireworks, Cerebras and custom endpoints. Some have explicit use or key-safety restrictions. For others, acceptable third-party mobile use has not been established for this release. This is a release decision, not a claim that all such services prohibit BYOK.
