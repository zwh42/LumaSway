# 弄影 iOS 上架准备

**2026-12-31 · iOS 0.1.9 (27)** · [玻璃相机图标](byok-0.1.9/README.md)

正式支持页面使用 https://beyondthisday.cc/lumasway/support/ ，隐私政策使用 https://beyondthisday.cc/lumasway/privacy/ 。以项目设置为准，归档时不要再传入旧的支持网址。

**2026-12-28 · iOS 0.1.8（26）** · [快速收藏与佳能预览](byok-0.1.8/README.md)

**2026-12-28 · iOS 0.1.7（25）** · [匹配机内直出、四款内置胶片与双机校时](byok-0.1.7/README.md) · [送审验收](../../../docs/planning/ios-verification.md)

**2026-12-27 · iOS 0.1.6（24）** · [固定风格、画布调节、导出检查与暮蓝图标](byok-0.1.6/README.md) · [验收记录](../../../docs/planning/ios-verification.md)

**2026-12-26 · iOS 0.1.5（23）** · [风格对比、蒙版细调和色表导出](byok-0.1.5/README.md) · [验收记录](../../../docs/planning/ios-verification.md)

**2026-12-20 · iOS 0.1.4（22）** · AppStoreBYOK 已送审，审核通过后自动发布。提交时 0.1.3（20）在售。[送审验收](../../../docs/planning/ios-verification.md) · [摄影技能验收](../../../docs/planning/photography-skills-verification.md) · [地区核对](china.zh-CN.md) · [送审材料](byok-0.1.4/README.md)

**2026-12-19 · iOS 0.1.2（18）** · [送审资料与验收](byok-0.1.2/README.md)。

**2026-12-18 · iOS 0.1.1（17）**。本次使用 AppStoreBYOK，见[送审资料与核查表](byok-0.1.1/README.md)。下文的本机版材料仅供旧版核查。

包含中国大陆的首发使用 `AppStore` 配置（`0.1.0 (4)`）。当前源码的该配置关闭 Agent 连接，随包包含相应的双语隐私文本。正式支持站用 `site/build.py --local-advisor-only` 构建，并从同一 IPA 核对网址、隐私文本及已签发的备案号。App Store Connect 的 `0.1.0 (1)` 是此前的 BYOK 候选。 归档时选择 `AppStore`，通过命令行归档可为 `xcodebuild archive` 加上 `-configuration AppStore`。

弄影独立维护 Bundle ID `com.lumasway.ios`、商品页、备案与支持站。12 月 8 日的验收记录显示，App Store Connect 已接受 build 4 并关联 iOS 0.1.0，App 独立备案与 App Review 仍待完成。[iOS 发行记录](../../../docs/planning/ios-verification.md#app-store-local-advisor)

| 环节 | 当前证据 | 上架前验收 |
| --- | --- | --- |
| Apple 项目 | App Store Connect 已将 build 4 关联至 iOS 0.1.0 | 审核前检查当前关联构建、简体中文名称与发行地区 |
| 构建与签名 | Xcode 27.2 已归档 arm64 iPhone 版。早期开发候选为 `target/ios-release/app-store-project-library-performance/LumaSway.ipa`。关闭编辑器时局部更新项目卡片，短时间重开小尺寸照片时可复用预览。 [性能与回归验收](../../../docs/planning/ios-verification.md#project-library-performance) 中英文局域网授权说明覆盖相机接收和已配置的本地 AI 服务。RAW 导入使用分配器预归零的浮点缓冲，沿用当前解码设置与精度。相机接收支持主动和被动 FTP。主动 FTP 等待 iOS 的本地网络授权，权限受限时提供系统设置入口。在 Wi‑Fi 地址变化时保留完成的相机接收项，并标明要重发的照片。支持保留和重新分享当前 iOS 无法解码的完整 RAW 项目，也可基于相机内嵌预览另建项目。还支持从内嵌预览项目新建独立的完整 RAW 项目，复用输入配方相同的曲线直方图，以及原片、修改前与当前方案预览，支持停止导出和直接存储到文件，同时包含精简 Agent 请求、追问重试恢复当前方案与发送前展示方案内容、从本次会话的新增修订同步撤销重做与方案卡片、曝光与暗部细节校验、系统「文件」直接打开项目、可取消的项目恢复与副本准备、优先打开画布、按页加载修订历史及后台建立索引加速长历史项目保存并在撤销重做后继续复用、同一 RAW 原片的已校验副本复用解码、项目加载缩略图、最近项目卡片对齐、项目库大字号布局、相册 RAW 原片导入和有限访问恢复、相机预览、批量全选和导入进度及停止操作、可选的相机密码复用、前台接收时保持亮屏、RAW 容器截断识别、后台中断及设备空间不足后的逐文件重发指引、更多 RAW 缩略图的内嵌预览回退、传输校验和面板内重传去重、低内存 TIFF16 导出、批量导入失败文件提示和单独重试，以及 OpenRouter 浏览器授权。已核对分发签名和描述文件。线性调整与显示转换可在同一遍像素遍历中完成。 [渲染验收](../../../docs/planning/ios-verification.md#preview-pass-fusion) 辅助功能字号下，对比状态与按钮分行，调整项名称跟随系统字号。 [大字号验收](../../../docs/planning/ios-verification.md#comparison-larger-text) 本地视觉候选的同源 Release 构建通过真实模型的中英文附图验收，并在 iOS 18.5 与 26.5 回放两条原始回复。 [附图验收](../../../docs/planning/ios-verification.md#本地视觉模型与附图授权--local-vision-and-photo-approval) | 建立商店记录后重新运行 Apple 构建验证，确认分发配置并上传 TestFlight |
| 商店素材 | [英文](metadata/en-US.json)、[简体中文](metadata/zh-Hans.json)和[审核备注](review-notes.md)已准备 | 确认命名、价格、版权、截图库、支持 URL、隐私 URL、联系人及版本后，按语言回读 |
| 隐私 | 首发 `AppStore` 构建关闭 Agent 连接，包含双语隐私文本。已核对商店隐私标签 | 对最终签名包和支持站重新比对隐私正文哈希 |
| 中国大陆 | [阿里云与中国区核对表](china.zh-CN.md) | 回读新增 App 备案、AI 声明及实际开放的中国大陆版本 |
| 真机与发布 | iPhone 12 在先前的发布候选上通过 58 项离线 Release 回归，11 张 RAW 样片可线性解码，原片哈希一致。另验证了由 Mac 经 Wi‑Fi 发送 Sony α7C II ARW 和 JPEG 的接收流程。 [真机验收记录](../../../docs/planning/ios-verification.md#主动-ftp-本地网络权限与支持站--active-ftp-permission-and-the-support-site) | 完成实体相机互通和真机界面验收，在 TestFlight 验证分发构建与适用的服务商，再提交人工控制发布的版本 |

## 商店生成与审核

- 主语言先按 `en-US` 拟稿，补齐 `zh-Hans`。拟用 Photography 类别，首版免费、无内购、审核通过后手动发布。以运营方确认和实际审核记录为准。
- iPhone 提交可使用 1320 × 2868 的 Dynamic Island 大屏组，1206 × 2622 的中屏组提供专用素材。两组均有中英文原生界面截图。Apple 已公布从 2027 年 4 月起，使用 iOS 27.1 SDK 或更新版本的 App 需提供 iPhone Duo 截图。届时若提交使用 Xcode 27.2 构建的版本，需补齐外屏与内屏素材。 [Apple 截图规格](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
- 年龄分级按实际功能答题。App 提供私人照片编辑和任务型 Agent，未实现公开 UGC、聊天对象匹配、用户间消息或位置共享。照片内容由用户选择，外部模型输出有独立数据流，依据实际功能处理问卷涉及的内容与互动。 [Apple 年龄分级](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions)
- App Store 无障碍标签按 iPhone 上的常用任务逐项核验，覆盖照片导入、手动调整、Agent 方案审阅与应用、导出。VoiceOver 与较大文本分别进行验收。Apple 的较大文本标准要求常用任务中的文字可放大到至少 200%。 [Apple 无障碍标签](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels/) · [较大文本验收标准](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/larger-text-evaluation-criteria/)
- `PrivacyInfo.xcprivacy` 随 App 打包。隐私标签还要逐项审查消息、照片及摘要在服务商侧的保留期限、与身份关联、产品改进或训练用途。确认外部数据流后填写问卷并保留回读，按实际分发范围维护网站和 App 内政策。 [Apple 隐私标签](https://developer.apple.com/app-store/app-privacy-details/) · [App 审核指南 5.1.2](https://developer.apple.com/app-store/review/guidelines/)
- 导出合规要以实际二进制确认系统 TLS 和 Rust 端的 rustls/ring，以及是否满足 Apple 和适用地区的豁免规则。完成问卷前保留当前未声明状态。销售地区涉及 DSA 时，在 App Store Connect 核实经营者分类和已验证联系方式。 [Apple 加密出口合规](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/)
- 生成式说明和参数方案在 App 中标记为 AI 生成建议。人工选择的导出效果由本地内核渲染。中国区需确认具体服务、输出标识和分发形态，再配置对应商品页与声明。 [Apple 中国大陆合规字段](https://developer.apple.com/help/app-store-connect/reference/app-information/app-and-compliance-information)

## 构建与取证

0.1.6 的[截图测试](../UITests/StoreScreenshots.swift)依次展示 A01 与 L03 分屏对照、手动调节、风格库、导出版本选择、本地教学方案和相机选片。风格库在可见缩略图渲染后才截图。两种语言、两种尺寸各六张，共 24 张。每版使用单独的输出目录，按下方命令校验像素尺寸和不透明度。旧版每组四张的截图在运行脚本时加 `--legacy`。

在仓库根目录生成项目并使用已安装目标的 Rust。将 `DEVICE` 设为专用的 iPhone 18 Pro 或 Pro Max 模拟器 UDID。相机截图使用 [RAW 样片清单](../../../fixtures/raw-corpus.json) 内的 Sony α7C II ARW 和内置 JPEG，通过模拟器回环 FTP 接收。

```sh
xcodegen generate --spec Apps/iOS/project.yml
TEST_RUNNER_STORE_SCREENSHOTS=1 \
TEST_RUNNER_STORE_SCREENSHOT_ARW_PATH="$PWD/target/ios-raw-corpus/arw-sony-a7c2-aps-c.arw" \
xcodebuild -configuration AppStoreBYOK \
  -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway \
  -destination "platform=iOS Simulator,id=$DEVICE" \
  -parallel-testing-enabled NO -only-testing:LumaSwayUITests/StoreScreenshots \
  -resultBundlePath target/ios-release/store.xcresult test CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES
xcrun xcresulttool export attachments --path target/ios-release/store.xcresult \
  --filter 'Store*' --output-path target/ios-release/store-raw
python3 Apps/iOS/Release/prepare-screenshots.py target/ios-release/store-raw \
  target/ios-release/screenshots 1206x2622
```

用 iPhone 18 Pro Max 重跑截图测试，另存结果并将附件导出到 `target/ios-release/store-raw-large`。下列命令校验两组已准备的截图，然后按语言和尺寸写入 ZIP。

```sh
python3 Apps/iOS/Release/prepare-screenshots.py target/ios-release/store-raw-large \
  target/ios-release/screenshots 1320x2868 \
  --archive target/ios-release/LumaSway-App-Store-Screenshots.zip
```

若主机上的 Rust 位于独立工具链，使用 `LUMASWAY_RUST_BIN` 指向其 `bin`。正式签名并导出后使用实际证书提取发布 SHA-1、公钥及有效期。首次提交前，在 TestFlight 验证归档版本、隐私政策、发行分区和支持链接。正式构建可以通过 `LUMASWAY_APP_FILING_NUMBER` 与 `LUMASWAY_SUPPORT_URL` 注入已验证的展示值，备案号默认留空，支持网址默认指向[工作室的弄影支持页](https://beyondthisday.cc/lumasway/support/)。

使用 `python3 Apps/iOS/Release/verify-ipa.py target/ios-release/app-store-project-library-performance/LumaSway.ipa target/ios-release/signing-proof-project-library-performance` 核验 App Store 签名和内置材料。输出目录的 `china-app-features.json` 将阿里云特征字段、公钥和有效期关联到实际 IPA。2026-12-06 的实际签名证书与后台列表中先查到的团队证书不同，备案材料使用从 IPA 中提取的公钥与指纹。

审核与发布应在后台回读至少以下项目。保存实际数字 App ID、处理完的构建、隐私标签、年龄分级、两个语言的截图与链接、地区和中国区合规状态。审核通过后回读各地区可用状态及公开商品页。

[English release guide](README.md) · [iOS 验证记录](../../../docs/planning/ios-verification.md)
