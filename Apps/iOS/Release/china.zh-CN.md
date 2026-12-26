# 中国大陆上架与阿里云核对表

**2026-12-20 · 送审与发布分开核对。** 0.1.3（20）已在售。0.1.4（22）已送审，回读为 `WAITING_FOR_REVIEW`，审核通过后自动发布。沿用相同的店面限制和隐私政策。CHN 回读为可售。审核备注已说明尚缺服务商授权和具体 API 版本的备案覆盖证明。未修改销售地区和后台声明。 [0.1.2（18）](byok-0.1.2/README.md) 按原送审配置关闭大陆 Agent。0.1.3 起，AppStoreBYOK 采用[国内固定模型与逐次确认](../../../docs/research/ios-byok.zh-CN.md)。若继续使用纯本机配置，请选 AppStore，并核对对应包内政策与站点。

- 提交含国区 Agent 的版本前，按实际功能复核大陆可售地区、App 备案回读、生成式 AI 与安全评估声明、属地登记和公示、输出标识、五个平台的授权与具体模型可用范围。不得沿用旧包的停用说明。
- 使用大陆店面真机逐家验证鉴权、计费提示、数据流、断网和错误恢复。核对普通 API 与套餐隔离，智谱和 Kimi 另测无图、当前预览和参考图。切换店面时检查凭据、授权、未发送附件及历史。
- 提供可复现的审核路径及测试凭据管理办法。核对包内双语政策、支持站与隐私披露，发布前重新生成商品页截图。仓库和审核截图中不得出现可用密钥。

**2026-12-16 · 备案回读。** 阿里云的「弄影」IOS 平台记录显示 App 备案号为粤ICP备2025443587号-3A。已写入 0.1.1（9）及支持站，发布证书与 0.1.0（5）一致。App Store Connect 的 CHN 仍返回 ICP_NUMBER_MISSING 和 CANNOT_SELL。Apple 网页「App 合规」显示安全评估和人工智能生成或合成内容两项均有效，是否在中国大陆提供 AIGC 选为「否」。ICP 栏仍显示「设置」。待提交匹配的 App 备案号并核对 Apple 的验证结果。App 内的号码不会同步到 Apple。未改动销售地区。

**2026-12-16 更新。** 含中国大陆的首发使用 `AppStore` 本机编辑版，不上架外部服务入口。[苹果要求](https://developer.apple.com/help/app-store-connect/manage-compliance-information/view-china-mainland-compliance-information/)按实际功能填写合规声明。以后若在当地开放外部模型，需要按[网信办公告](https://www.cac.gov.cn/2026-11/20/c_1796918603542950.htm)核对登记、公示和适用资质。`AppStoreBYOK` 的商店地区检查不等同于物理定位或完成备案。[端点和边界](../../../docs/research/ios-byok.zh-CN.md)

**2026-12-06 准备记录。** Pixort 已验证的路径是深圳 ECS、Nginx、公开 HTTPS、单独 App 备案及 Apple 后台回读。本地参考为 Pixort 的 `release/PUBLISH_STATUS.md`、`release/china/国区上架核对-2026-10-23.md` 和 `release/china/backend/README.md`。其现有 HTTPS 服务可访问。弄影的阿里云控制台登录和云端部署待继续。

## 运营方和接入

| 字段 | 拟填或取证位置 |
| --- | --- |
| App 名称 | 阿里云 App 草稿、iOS 简体中文图标名与 Apple 简体中文商品名均为 `弄影`。商店副标题为「照片调色与修图」。 |
| 平台与标识 | iOS，`com.lumasway.ios`，已注册。版本初稿 `0.1.0 (1)`。 |
| 服务说明 | 私人照片编辑、手动调整、非破坏性调色和本地渲染。可从系统照片、文件或同一 Wi‑Fi 上的相机导入，局域网接收的文件保存在 iPhone。首发不提供外部模型。无账号、社区或开发者照片上传服务。 |
| 备案主体与联系人 | 在阿里云对照已实名主体、经营类别、所在省份和联系人逐项核实。身份证明、短信验证码和签署文件留在正式系统。 |
| App 证书信息 | 用最终选定的 Apple 发布证书提取公钥和十六进制 SHA-1。核对签名团队、发布构建签名来源和有效期。 |
| 接入信息 | 确认独立域名或已备案域名下独立主机、DNS、接入主体、深圳 ECS 实例与备案资格。App 与网页从实际配置回填域名和用途。 |
| 新增服务 | 核实已有备案主体下新增 App 路径；有独立中国大陆公开网站时确认网站备案、公安备案适用性及展示，与单独的 App 备案分别核对。 |
| 政策与支持 | 中英文支持与隐私站，以及运营者名称和对外支持邮箱、地址、电话。验证站点在中国大陆网络的可达性和有效 TLS。 [Apple 技术支持网址要求](https://developer.apple.com/cn/help/app-store-connect/reference/app-information/platform-version-information) |
| 对外展示 | 获独立 App 备案号后，在 App 设置注入并链接工信部，Apple 的 Mainland China 填自己的号码，核对简体中文名称与备案匹配。 |

[工信部 App 备案通知](https://www.miit.gov.cn/zwgk/zcwj/wjfb/tz/art/2023/art_920db564162e4312916a01bed6540ad8.html) · [阿里云 App 备案说明](https://help.aliyun.com/zh/icp-filing/basic-icp-service/support/basics-about-icp-filling-for-apps) · [阿里云接入字段](https://help.aliyun.com/zh/icp-filing/basic-icp-service/user-guide/fill-in-the-access-information-of-website-app) · [iOS 发布证书字段](https://help.aliyun.com/zh/icp-filing/basic-icp-service/user-guide/fill-in-app-feature-information) · [Apple App 信息](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/)

用 [IPA 核验脚本](verify-ipa.py) 从拟提交的签名包生成 `china-app-features.json`。用其中的 Bundle ID 和证书 SHA‑1 字段填写特征信息，公钥和有效期见同目录的文件。脚本在提取前会确认签名证书确实在 App Store 描述文件的证书列表内。更换发布包后重新提取，提交前与 Apple 开发者后台的证书详情核对。 [阿里云 iOS 特征信息说明](https://help.aliyun.com/zh/icp-filing/basic-icp-service/user-guide/fill-in-app-feature-information)

## 外部 AI 与发布判断

1. 给接入商、监管和 Apple 的描述须与交付构建一致。可选外部服务生成文本解释和参数建议；设备根据参数渲染导出。核实 BYOK、自定义端点、面向中国大陆公众提供服务的性质，以及当地对网站服务和 App 备案的分类。
2. Apple 在中国大陆的 AI 合规项要求适用的应用提交经批准的模型或算法备案信息。第三方技术还涉及授权或使用协议。与实际提供方核对可用于本产品和中国大陆的备案号、授权、部署地、留存与训练用途。直接调用已备案模型时，核实应用或功能所需属地登记。自由接入外部端点不能据此推定免责。 [Apple 中国区 AI 声明与安全评估](https://developer.apple.com/help/app-store-connect/reference/app-information/app-and-compliance-information) · [网信办备案与直接调用登记公告](https://www.cac.gov.cn/2026-09/14/c_1791136833136332.htm) · [网信办新备案系统](https://www.cac.gov.cn/2026-11/09/c_1795978604463007.htm)
3. 当前界面为外部响应显示「AI 生成建议」。按实际提供的功能核实交互标识、文件导出和元数据标识的适用范围。App 没有内置公共分发，用户可经系统分享原照片调整后的导出文件，需确认这一数据流和整套功能是否要求独立安全评估。 [生成合成内容标识办法](https://www.cac.gov.cn/2025-03/14/c_1743654684782215.htm)
4. 逐项核实消息、图片及元数据的个人信息流向、数据提供方及境外接收方、必要性、留存和跨境要求，保存适用于实际提供方的审查证据。App 的逐次同意覆盖界面同意流程。若供中国大陆的外部方案暂不具备材料，则暂缓中国大陆可用性，或评审一个在可验证发布配置中仅提供本地顾问的版本。避免修改全球二进制后依赖无法核验的地区判断。
5. 用当前功能、运营主体和最终分发生效日，在 App Store Connect 核实国务院令第810号相关经营者信息字段和任何适用的证明请求。 [Apple 第810号令信息说明](https://developer.apple.com/cn/help/app-store-connect/manage-compliance-information/manage-information-for-state-council-decree-no-810/)

## 2026-12-07 接入记录

阿里云「有主体新增互联网信息服务」订单已核对深圳 ECS 及 `api.kachaapp.cn`，保存弄影图标、内容分类、iOS Bundle ID、发行证书 SHA-1 和公钥。下一步为负责人复用已有证件并完成人脸核验。阿里云将 App 后台域名与公开网站备案分别处理。该主机以独立路径提供[弄影相机导入支持接口](https://api.kachaapp.cn/lumasway/v1/support.json)。已通过公网 HTTPS 核对双语 JSON，并在 Nginx 重载前后逐字节核对 Pixort 接口响应。

App Store Connect 已将简体中文名称对齐为「弄影」，AIGC 和安全评估声明均回读为「有效」。还需弄影自己的 App 备案号和公开支持、隐私网址。

## 2026-12-08 初审与公开支持

阿里云订单已提交并显示初审「审核中」。运营方继续留意阿里云初审来电及后续工信部短信核验。商店已保存中英文支持、隐私网址并发布隐私标签。深圳 ECS 实测四个商店链接均通过 HTTPS，英文支持页经 IPv4 重试通过。获得弄影自己的 App 备案号后，再更新签名包、支持站和 App Store Connect。 [弄影支持站](https://beyondthisday.cc/lumasway/support/)

## 阿里云交付顺序

先通过已有授权的阿里云账号核实深圳实例、网站接入资格及备案主体。用 Workbench 或有可信主机密钥的 SSH 仅在独立目录预部署，用环回预览检查中文、英文、隐私和支持页。正式域名、备案与 TLS 条件满足后，启用独立 Nginx 虚拟主机，验证旧服务和新站点，再把合格的公开 URL 写入 Apple 后台。

[阿里云站点部署步骤](site/README.md) · [上架总指南](README.zh-CN.md)
