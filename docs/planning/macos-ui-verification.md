# macOS 工作台验收 · Workspace verification

2026-12-07 · macOS 26.6.2 · Apple Silicon · SwiftPM Release · 本机安装包 `/Applications/LumaSway.app`

| 检查 / Check | 输入与结果 / Input and result |
| --- | --- |
| 窗口与外观 / Window and appearance | 用内置《雨后街角》JPEG（1120 × 1400）检查深色和浅色窗口。1046 pt 宽的窗口能同时显示双侧栏、完整照片及对比和缩放控件。/ The installed app displayed the bundled JPEG in dark and light appearances. Both sidebars, the fitted photo and comparison controls fit in a 1046 pt window. |
| 手动调整 / Manual controls | 基础面板曝光改为 +0.50 EV 后，专业面板显示相同数值，修订增至 1，画布更新。/ Setting Exposure in Basic updated the Pro slider, preview and revision. |
| 模型入口 / Model connection | 工具栏、输入区的服务商按钮与 ⌘, 均可打开服务商设置。中英文均实机检查。/ The toolbar, composer provider button and keyboard shortcut opened the provider settings. Both interface languages were exercised. |
| 单行输出 / Streaming | **本地 SSE 替身**通过 LM Studio 配置返回跨行中英文片段。生成中跟随最新文本，结束后生成高光 −10 的候选方案，用量为入 36、出 22、合计 58。全程关闭预览图发送。首次替身使用了错误的操作字段，应用显示校验错误。改用契约字段 `id` 后进入方案预览。/ A localhost SSE fixture streamed multiline chunks with photo sharing off. An invalid operation produced a validation error. The corrected reply staged Highlights at −10 and reported 36 input and 22 output tokens. |
| 回归 / Regression | `swift test --package-path Apps/Mac -c release` 覆盖 Rust 桥接、离线回调、用量及 230 pt 宽度下中英文等待与长回复的行高。/ Release tests include the bridge, offline callback and usage accounting, and equal waiting and streaming row heights at compact width. |
| 安装 / Installation | 运行 `./scripts/build_macos_app.sh`，替换整个应用包，执行 `codesign --verify --deep --strict /Applications/LumaSway.app` 并用 `open /Applications/LumaSway.app` 启动。/ Built the release bundle, replaced the installed app, verified its signature and launched it. |

工作台改动位于 `Apps/Mac/Sources/LumaSwayCore/Views/`。入口、双语标签、示例加载、打包与回归分别位于 `LumaSwayApp.swift`、`AppStrings.swift`、`EditorViewModel.swift`、`scripts/build_macos_app.sh` 和 `AgentStatusLineTests.swift`。README 与模型接入指南同步更新。 / Changes cover workspace views, app commands, bilingual strings, sample loading, packaging and the status-line regression test. Both READMEs and provider guides document the new entry points.

[样片出处 / Sample provenance](ios-prototype/README.md) · [Apple macOS HIG](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos) · [Lightroom 调整分类 / Lightroom controls](https://helpx.adobe.com/lightroom/desktop/edit-photos/edit-photos.html)

## 2026-12-08 · 外观、照片信息与钥匙串 / Appearance, photo information and Keychain

macOS 26.6.2，Apple Silicon，SwiftPM Release。/ Tested on macOS 26.6.2, Apple Silicon, SwiftPM Release.

| 检查 / Check | 输入与结果 / Input and result |
| --- | --- |
| 外观 / Appearance | 在已安装的弄影中用同一张《雨后街角》切换浅色与深色。标题栏、侧栏、画布与浮动控件同步切换。退出并重开后仍显示浅色，已恢复原项目 Rev 5 的分屏对比。/ Switched both ways on the same sample in the installed app. Window chrome, inspectors, canvas and controls updated. Light persisted after relaunch and the previous project reopened at revision 5 with split comparison. |
| 照片信息 / Photo information | 在新的示例项目中输入中文作者并保存，版本从 0 增至 1。独立回读测试用带原始标签的 64 × 40 JPEG 创建便携项目，写入中文作者、相机、ISO 320、1/125 秒与拍摄日期。Pillow 从 JPEG、PNG、16 位 TIFF 和 WebP 均读回写入值与 ICC，撤销、重做和重开通过，原文件 SHA-256 一致。/ Saved a Chinese artist in a fresh sample project. A separate portable JPEG fixture verified four exported formats with Pillow, including ICC and 16-bit TIFF depth, undo, redo, project reopen and an identical source checksum. |
| 钥匙串 / Keychain | 使用本机临时端点、测试密钥及关闭发图的设置，完成保存、连接测试、模型列表及一次流式方案，高光调整 −5。服务收到两次已认证 GET 和一次已认证 POST。12 个并发读取调用共用一次底层读取属于替身回归测试。测试凭据已移除。/ A localhost fixture authenticated two model requests and one streamed proposal after saving a test key. The app staged Highlights −5. A separate instrumented unit test counted one successful backing read for twelve concurrent callers. The fixture credential was removed. |
| 验证入口 / Verification | `cargo test --workspace`、`swift test --package-path Apps/Mac -c release`、`python3 scripts/verify_provider_catalog.py`、`python3 scripts/verify_repo.py`、`./scripts/build_macos_app.sh`、`codesign --verify --deep --strict /Applications/LumaSway.app`。 |

外观实现见 `StudioAppearance.swift`、`MainWorkspaceView.swift` 与 `CanvasView.swift`。钥匙串会话与生命周期见 `ProviderKeySession.swift`、`EditorViewModel.swift` 和 `RustEngineBridge.swift`。照片信息读取、编辑与导出见 `PhotoMetadata.swift`、`ExifEditorSheet.swift`、`crates/lumasway-contract/src/exif.rs` 与 `crates/lumasway-imaging/src/exif.rs`。

## 2026-12-08 · 裁剪、旋转与 EXIF / Crop, rotation and EXIF

macOS 26.6.2 arm64，Swift 6.4.2，SwiftPM Release。输入为内置《雨后街角》JPEG（1120 × 1400）和 Rust 生成的 PNG。/ Tested with the bundled JPEG and a generated PNG in a portable project.

| 检查 / Check | 结果 / Result |
| --- | --- |
| macOS 实机操作 / Installed UI | 在画布打开裁剪，16:9 预设得到 1120 × 630。选择黄金分割，确认虚线和四个交点位于保留区域。拖右下角得到 956 × 538，移动裁框后右转 90°，显示 9:16 和 538 × 956。点完成进入 Rev 1。/ Dragging, moving and rotating a locked selection produced the displayed portrait dimensions in one revision. |
| EXIF 与跨入口导出 / GUI to CLI | 在同一示例项目通过 ⓘ 保存中文作者与拍摄时间，进入 Rev 2。用安装包中的 CLI 导出 JPEG，ImageIO 回读 538 × 956、中文作者、拍摄时间和方向 1。源文件 SHA-256 与导入时一致。/ The bundled CLI exported the GUI revision. Dimensions, author, capture time and upright orientation matched, and the source hash was preserved. |
| 自动回归 / Regression | Swift Release 测试覆盖横竖画幅四角、边界、捏合数学、构图点位、顺逆旋转、撤销重做、项目重开、无效日期和精简标签。用 ImageIO 回读 JPEG、PNG、WebP、16 位 TIFF 的 11 项 EXIF 值。/ Tests include sparse metadata, Unicode attribution, all four exports and a portable project round trip. |
| 检查与安装 / Installation | Rust 工作区测试、macOS Swift Release 测试、服务商目录和仓库校验通过。用构建脚本生成的完整应用包替换本机安装，严格签名验证与启动成功。/ The release bundle was installed under Applications, verified with strict deep codesign and launched. |

改动涉及 macOS 的 CropGeometry、CropEditSession、CropCanvas、CropEditorSheet、PhotoMetadata、ExifEditorSheet、工作台与菜单入口，及 Rust 配方契约、图像编码、CLI/MCP/FFI 导出、AI 请求的 EXIF 排除与回归用例。/ Changes cover the Mac views and editor model, versioned EXIF operation, export encoders, CLI/MCP/FFI paths and model request privacy. [中文操作与点位示例](../guides/crop-and-photo-info.zh-CN.md) · [English guide](../guides/crop-and-photo-info.md)

## v0.2.1 · 本机发行包 / Local release build

2026-12-08 · macOS 26.6.2 arm64 · Cargo 1.100.1 · Swift 6.4.2

在 v0.2.0 的 GitHub 构建中，Swift 将三分线坐标的整数除法推断为 Int。v0.2.1 显式使用 CGFloat，回归用例检查三分之一与三分之二的交点。/ The v0.2.0 hosted build failed to compile the crop guide. The patch uses CGFloat division and tests the location of a thirds intersection.

| 检查 / Check | 结果 / Result |
| --- | --- |
| Rust 与 Swift / Regression | `cargo test --locked --workspace` 通过 88 项。macOS Swift 测试在 Debug 和 Release 各通过 9 项，覆盖裁剪、EXIF 导出、流式回调及钥匙串。/ All 88 Rust tests and all 9 Mac tests in each configuration passed. |
| 安装 / Installation | 运行 `./scripts/build_macos_app.sh`，正常退出旧版后完整替换应用包。`codesign --verify --deep --strict /Applications/LumaSway.app` 成功，`open /Applications/LumaSway.app` 后进程存活。App 和内置 CLI 均报告 0.2.1。/ The installed bundle passed strict signature verification and launched. Both the app and CLI reported 0.2.1. |
| 打包 / Distribution | `scripts/package_macos_release.sh` 生成 DMG、App ZIP、独立 CLI 压缩包和 SHA-256 清单。三个本地包的校验和均匹配，DMG 和 ZIP 完整性检查通过。/ All three local archives matched the checksum file. DMG and ZIP integrity checks passed. |

版本号由 Rust 工作区、构建与打包脚本核对。GitHub 工作流从对应版本的更新记录生成发行说明。/ The build and packaging scripts check the version. The release workflow reads its bilingual notes from the matching changelog entry. [更新记录 / Changelog](../../CHANGELOG.md)

## GitHub 发行构建验证 / GitHub release build verification

2026-12-08，macOS 26.6.2 arm64。以 `v0.2.2` 的源码和锁定依赖重建 App 与 CLI，Rust 工作区、仅本机顾问的 FFI 测试和 9 项 Swift 测试通过。替换本机 App 后，严格签名和启动检查通过。三个发行包均匹配 SHA-256 清单，DMG 与 ZIP 通过完整性检查。/ Rebuilt the v0.2.2 sources with the locked dependencies. The Rust workspace, local-advisor bridge, all nine Swift tests, local installation, and archive checks passed.

GitHub 发布流程在上传前检查签名、校验和及归档完整性。手动运行时可打开 `verify_only` 并留空标签，以验证所选分支的发行构建。/ The workflow checks the signature, checksums, and archive integrity before publishing. Use `verify_only` with no tag to exercise the release build on the selected branch. [中英文构建入口 / Build instructions](../../README.md) · [简体中文](../../README.zh-CN.md)


## CLI 与 GUI 功能核对 / CLI and GUI parity

| 功能 / Feature | CLI 路径与验证 / CLI path and evidence |
| --- | --- |
| 裁剪、旋转及历史 / Crop, rotation and history | `lumasway recipe validate` 与 `recipe apply` 可在一次提交写入 `geometry.rotate90` 和 `geometry.crop`。48 × 36 测试 PNG 转为旋转、裁剪后的 18 × 24 JPEG。撤销恢复全图，原片字节相同。Mac Swift 回归覆盖旋转、裁框、撤销、重做和重开。/ The headless test verified the output dimensions, undo and unchanged source bytes. The Mac test exercises the same recipe operations. |
| 原片与导出 EXIF / Original and export EXIF | 用 `inspect --include-exif` 读取原片。通过 `metadata.exif` 写入中文作者、ISO 与曝光时间，再重新导入 JPEG 验证。默认 `inspect` 保持原 JSON 结构。MCP `inspect_project` 也支持显式请求 EXIF。/ Reimport verified Unicode author, ISO and exposure time. Default inspection retains its JSON shape. |
| AI 建议 / AI proposals | `lumasway ai plan --profile mock --stream --json` 在标准错误流显示建议过程。与关闭流式输出的标准输出逐字节相同。远程协议使用 Rust 回环替身验证。/ The offline CLI proposal had identical stdout with and without streaming. Rust loopback fixtures exercised provider streaming. |
| 平台与交互例外 / Platform and interaction exceptions | 取景辅助线、比例按钮、拖拽、外观、分屏和系统导入界面由 GUI 提供。CLI 接受最终裁框，用 `preview`、`compare` 与 `project create` 完成对应工作。iOS 局域网相机接收、Photos RAW 选择和 Apple 平台解码留在 iOS，CLI 从已取得的文件导入。CLI 的 EXIF 解码覆盖范围受容器类型限制。GUI 使用系统钥匙串，CLI 使用本机凭据文件或环境变量。/ GUI-only surfaces include composition controls, system pickers and iOS camera reception. CLI works with acquired files and numeric recipes. Its metadata container support and credential store differ from the Apple apps. |
| App Store 构建 / App Store configuration | iOS `AppStore` 仅用本机顾问与相机局域网权限，CLI 对应 `ai plan --profile mock`。CLI 和 iOS 开发构建均提供已配置的外部服务商。/ The iOS distribution configuration uses the local advisor. The CLI selects the same advisor with `--profile mock`. |

[双语命令示例 / Command examples](../guides/crop-and-photo-info.md) · [中文](../guides/crop-and-photo-info.zh-CN.md) · [CLI/MCP 回归 / Regression tests](../../crates/lumasway-cli/tests/e2e_cli_and_mcp.rs)

## 2026-12-12 · 水墨相机图标 / Ink-wash camera icon

- **图标资源 / Assets**　使用提供的 2048 × 2048 sRGB JPEG，保留纸纹和红色快门。在 macOS 26.7.3 arm64 上用 `iconutil -c iconset` 解包 `Apps/Mac/Resources/AppIcon.icns`，确认 16、32、128、256、512 pt 的 1× 和 2× 图标均为透明外缘，512 px 图像与双语 README 引用的 `assets/brand/lumasway-icon.png` 逐像素一致。/ All ten Mac representations have transparent corners. The 512 px icon matches the README artwork.
- **本机安装 / Local installation**　执行 `./scripts/build_macos_app.sh`，正常退出后完整替换 `/Applications/LumaSway.app`。构建包和安装包逐文件一致，`codesign --verify --deep --strict /Applications/LumaSway.app` 和 `open /Applications/LumaSway.app` 通过。系统与运行中应用返回相同的新图标。/ Verified the installed bundle, signature, launch and matching NSWorkspace and NSRunningApplication icons. This check covers the app icon only.
