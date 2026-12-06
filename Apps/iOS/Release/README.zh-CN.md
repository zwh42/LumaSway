# 弄影 iOS 上架准备

以 Pixort 的深圳 ECS、独立 App 备案和 App Store Connect 回读流程为参考。弄影独立维护 Bundle ID、商品页、备案记录和站点入口。当前 iPhone 版标识为 `com.lumasway.ios`，首版候选为 `0.1.0 (1)`。

| 环节 | 当前证据 | 上架前验收 |
| --- | --- | --- |
| Apple 项目 | Apple 后台已注册独立 Bundle ID，官方 API 已查到 | 登录 App Store Connect 创建 iOS 项目，锁定主语言、SKU 和商品名后回读 |
| 构建与签名 | Xcode 27.2 已归档 arm64 iPhone 版，用 Apple 云管理签名导出 IPA。已验证实际签名及描述文件 | 建立商店记录后完成 Apple 服务端验证，确认分发配置并上传 TestFlight |
| 商店素材 | [英文](metadata/en-US.json)、[简体中文](metadata/zh-Hans.json)和[审核备注](review-notes.md)已准备 | 确认命名、价格、版权、截图库、支持 URL、隐私 URL、联系人及版本后，按语言回读 |
| 隐私 | 本地默认、外部 AI 逐次同意、可选预览和内置政策 | 核对实际分发包和服务商的数据留存、关联与用途，填写隐私问卷，验证拒绝及同意 |
| 中国大陆 | [阿里云与中国区核对表](china.zh-CN.md) | 回读新增 App 备案、AI 声明及实际开放的中国大陆版本 |
| 真机与发布 | 已有模拟器与 RAW 样片验证记录 | 在真机和 TestFlight 验证安装、相册、导出、RAW 与适用的服务商，再提交人工控制发布的版本 |

## 商店生成与审核

- 主语言先按 `en-US` 拟稿，补齐 `zh-Hans`。拟用 Photography 类别，首版免费、无内购、审核通过后手动发布。以运营方确认和实际审核记录为准。
- 当前 Apple 要求至少一张带灵动岛中号屏幕的 iPhone 截图。提供 iPhone 17 Pro 的 1206 × 2622 版和 iPhone 17 Pro Max 的 1320 × 2868 版，各有中英文原生界面截图。App 仅支持 iPhone。 [Apple 截图规格](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
- 年龄分级按实际功能答题。App 提供私人照片编辑和任务型 Agent，未实现公开 UGC、聊天对象匹配、用户间消息或位置共享。照片内容由用户选择，外部模型输出有独立数据流，依据实际功能处理问卷涉及的内容与互动。 [Apple 年龄分级](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions)
- `PrivacyInfo.xcprivacy` 随 App 打包。隐私标签还要逐项审查消息、照片及摘要在服务商侧的保留期限、与身份关联、产品改进或训练用途。确认外部数据流后填写问卷并保留回读，按实际分发范围维护网站和 App 内政策。 [Apple 隐私标签](https://developer.apple.com/app-store/app-privacy-details/) · [App 审核指南 5.1.2](https://developer.apple.com/app-store/review/guidelines/)
- 导出合规要以实际二进制确认系统 TLS 和 Rust 端的 rustls/ring，以及是否满足 Apple 和适用地区的豁免规则。完成问卷前保留当前未声明状态。销售地区涉及 DSA 时，在 App Store Connect 核实经营者分类和已验证联系方式。 [Apple 加密出口合规](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/)
- 生成式说明和参数方案在 App 中标记为 AI 生成建议。人工选择的导出效果由本地内核渲染。中国区需确认具体服务、输出标识和分发形态，再配置对应商品页与声明。 [Apple 中国大陆合规字段](https://developer.apple.com/help/app-store-connect/reference/app-information/app-and-compliance-information)

## 构建与取证

在仓库根目录生成项目并使用已安装目标的 Rust。当前截图运行命令中 `DEVICE` 可替换为专用的 iPhone 17 Pro 或 Pro Max 模拟器 UDID。截图来自 `StoreScreenshots` 的实际 App 界面。

```sh
xcodegen generate --spec Apps/iOS/project.yml
TEST_RUNNER_STORE_SCREENSHOTS=1 xcodebuild \
  -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway \
  -destination "platform=iOS Simulator,id=$DEVICE" \
  -parallel-testing-enabled NO -only-testing:LumaSwayUITests/StoreScreenshots \
  -resultBundlePath target/ios-release/store.xcresult test CODE_SIGNING_ALLOWED=NO
xcrun xcresulttool export attachments --path target/ios-release/store.xcresult \
  --filter 'Store*' --output-path target/ios-release/store-raw
python3 Apps/iOS/Release/prepare-screenshots.py target/ios-release/store-raw \
  target/ios-release/screenshots 1206x2622
```

若主机上的 Rust 位于独立工具链，使用 `LUMASWAY_RUST_BIN` 指向其 `bin`。正式签名并导出后使用实际证书提取发布 SHA-1、公钥及有效期。首次提交前，在 TestFlight 验证归档版本、隐私政策、发行分区和支持链接。正式构建可以通过 `LUMASWAY_APP_FILING_NUMBER` 与 `LUMASWAY_SUPPORT_URL` 注入已验证的展示值，默认均为空。

使用 `python3 Apps/iOS/Release/verify-ipa.py target/ios-release/app-store/LumaSway.ipa target/ios-release/signing-proof` 核验 App Store 签名和内置材料。2026-12-06 的实际签名证书与后台列表中先查到的团队证书不同，备案材料使用从 IPA 中提取的公钥与指纹。

审核与发布应在后台回读至少以下项目。保存实际数字 App ID、处理完的构建、隐私标签、年龄分级、两个语言的截图与链接、地区和中国区合规状态。审核通过后回读各地区可用状态及公开商品页。

[English release guide](README.md) · [iOS 验证记录](../../../docs/planning/ios-verification.md)
