# 中国大陆上架与阿里云核对表

**2026-12-06 准备记录。** Pixort 已验证的路径是深圳 ECS、Nginx、公开 HTTPS、单独 App 备案及 Apple 后台回读。本地参考为 Pixort 的 `release/PUBLISH_STATUS.md`、`release/china/国区上架核对-2026-10-23.md` 和 `release/china/backend/README.md`。其现有 HTTPS 服务可访问。弄影的阿里云控制台登录和云端部署待继续。

## 运营方和接入

| 字段 | 拟填或取证位置 |
| --- | --- |
| App 名称 | 商品页候选 `弄影：照片调色与修图`。界面品牌为 `弄影`。提交备案前与接入商确认规范写法，确保备案和 Apple 中国区简体中文商品名一致。 |
| 平台与标识 | iOS，`com.lumasway.ios`，已注册。版本初稿 `0.1.0 (1)`。 |
| 服务说明 | 私人照片编辑、手动调整、非破坏性调色和本地渲染。可从系统照片、文件或同一 Wi‑Fi 上的相机导入，局域网接收的文件保存在 iPhone。内置顾问基于照片统计给出选项。外部模式由用户选端点，生成文字说明和结构化参数建议，应用前由用户预览确认。无账号、社区或开发者照片上传服务。 |
| 备案主体与联系人 | 在阿里云对照已实名主体、经营类别、所在省份和联系人逐项核实。身份证明、短信验证码和签署文件留在正式系统。 |
| App 证书信息 | 用最终选定的 Apple 发布证书提取公钥和十六进制 SHA-1。核对签名团队、发布构建签名来源和有效期。 |
| 接入信息 | 确认独立域名或已备案域名下独立主机、DNS、接入主体、深圳 ECS 实例与备案资格。App 与网页从实际配置回填域名和用途。 |
| 新增服务 | 核实已有备案主体下新增 App 路径；有独立中国大陆公开网站时确认网站备案、公安备案适用性及展示，与单独的 App 备案分别核对。 |
| 政策与支持 | 中英文支持与隐私站，以及运营者名称和对外支持邮箱、地址、电话。验证站点在中国大陆网络的可达性和有效 TLS。 [Apple 技术支持网址要求](https://developer.apple.com/cn/help/app-store-connect/reference/app-information/platform-version-information) |
| 对外展示 | 获独立 App 备案号后，在 App 设置注入并链接工信部，Apple 的 Mainland China 填自己的号码，核对简体中文名称与备案匹配。 |

[工信部 App 备案通知](https://www.miit.gov.cn/zwgk/zcwj/wjfb/tz/art/2023/art_920db564162e4312916a01bed6540ad8.html) · [阿里云 App 备案说明](https://help.aliyun.com/zh/icp-filing/basic-icp-service/support/basics-about-icp-filling-for-apps) · [阿里云接入字段](https://help.aliyun.com/zh/icp-filing/basic-icp-service/user-guide/fill-in-the-access-information-of-website-app) · [iOS 发布证书字段](https://help.aliyun.com/zh/icp-filing/basic-icp-service/user-guide/fill-in-app-feature-information) · [Apple App 信息](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/)

用 [IPA 核验脚本](verify-ipa.py) 从拟提交的签名包生成 `china-app-features.json`。用其中的 Bundle ID 和证书 SHA‑1 字段填写特征信息，公钥和有效期见同目录的文件。脚本在提取前会确认签名证书确实在 App Store 描述文件的证书列表内。更换发布包后重新提取，提交前与 Apple 开发者后台的证书详情核对。 [阿里云 iOS 特征信息说明](https://help.aliyun.com/zh/icp-filing/basic-icp-service/user-guide/fill-in-app-feature-information)

## 外部 AI 与发布判断

1. 给接入商、监管和 Apple 的描述须与交付构建一致。内置顾问基于规则与统计；可选外部服务生成文本解释和参数建议；设备根据参数渲染导出。核实 BYOK、自定义端点、面向中国大陆公众提供服务的性质，以及当地对网站服务和 App 备案的分类。
2. Apple 在中国大陆的 AI 合规项要求适用的应用提交经批准的模型或算法备案信息。第三方技术还涉及授权或使用协议。与实际提供方核对可用于本产品和中国大陆的备案号、授权、部署地、留存与训练用途。直接调用已备案模型时，核实应用或功能所需属地登记。自由接入外部端点不能据此推定免责。 [Apple 中国区 AI 声明与安全评估](https://developer.apple.com/help/app-store-connect/reference/app-information/app-and-compliance-information) · [网信办备案与直接调用登记公告](https://www.cac.gov.cn/2026-09/14/c_1791136833136332.htm) · [网信办新备案系统](https://www.cac.gov.cn/2026-11/09/c_1795978604463007.htm)
3. 当前界面为外部响应显示「AI 生成建议」。按实际提供的功能核实交互标识、文件导出和元数据标识的适用范围。App 没有内置公共分发，用户可经系统分享原照片调整后的导出文件，需确认这一数据流和整套功能是否要求独立安全评估。 [生成合成内容标识办法](https://www.cac.gov.cn/2025-03/14/c_1743654684782215.htm)
4. 逐项核实消息、图片及元数据的个人信息流向、数据提供方及境外接收方、必要性、留存和跨境要求，保存适用于实际提供方的审查证据。App 的逐次同意覆盖界面同意流程。若供中国大陆的外部方案暂不具备材料，则暂缓中国大陆可用性，或评审一个在可验证发布配置中仅提供本地顾问的版本。避免修改全球二进制后依赖无法核验的地区判断。
5. 用当前功能、运营主体和最终分发生效日，在 App Store Connect 核实国务院令第810号相关经营者信息字段和任何适用的证明请求。 [Apple 第810号令信息说明](https://developer.apple.com/cn/help/app-store-connect/manage-compliance-information/manage-information-for-state-council-decree-no-810/)

## 阿里云交付顺序

先通过已有授权的阿里云账号核实深圳实例、网站接入资格及备案主体。用 Workbench 或有可信主机密钥的 SSH 仅在独立目录预部署，用环回预览检查中文、英文、隐私和支持页。正式域名、备案与 TLS 条件满足后，启用独立 Nginx 虚拟主机，验证旧服务和新站点，再把合格的公开 URL 写入 Apple 后台。

[阿里云站点部署步骤](site/README.md) · [上架总指南](README.zh-CN.md)
