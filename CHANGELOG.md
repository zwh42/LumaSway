# Changelog · 更新记录

## v0.2.3

### English

- Look for an ink-wash camera with a red shutter button in the Mac Dock and on the iPhone Home Screen. The README and support site source include the same artwork.
- This release includes macOS Apple Silicon downloads and the iOS icon in source. Editing, CLI and MCP behavior is unchanged.

### 简体中文

- Mac 程序坞和 iPhone 主屏幕上的弄影图标换成了水墨相机，米色纸面上点缀着一枚红色快门。项目主页和支持站点源码中的图标也已同步。
- 本次提供 Apple Silicon Mac 下载包，iOS 图标随源码提供。修图、CLI 和 MCP 功能保持不变。

## v0.2.2

### English

- The iOS camera inbox prepares portable projects for supported Sony ARW and JPEG originals while you select photos. The project card shows the camera thumbnail until the editor renders the full image. Original bytes and the initial recipe are preserved.
- Passive FTP tests on an iOS 26.5 simulator measured an 8.8–12.7× improvement from send to library entry for two pinned Sony ARW files. Confirming a prepared selection took about 1 ms. See [the timing and verification record](https://github.com/zwh42/LumaSway/blob/v0.2.2/docs/planning/ios-verification.md#sony-相机导入耗时--sony-camera-import-latency) for the benchmark scope and first editable frame timings.
- This GitHub release includes the iOS source update and macOS Apple Silicon downloads.

### 简体中文

- iOS 相机收件箱在选片时为支持的 Sony ARW 和 JPEG 准备可移植项目。项目卡片先显示相机缩略图，首次打开编辑器时再渲染完整图像。原片字节和初始配方保持一致。
- 在 iOS 26.5 模拟器上通过被动 FTP 发送两张固定 Sony ARW 样片，从发送到入库提速 8.8～12.7 倍。后台准备完毕后，确认入库约需 1 毫秒。测试范围与编辑首帧耗时见[验收记录](https://github.com/zwh42/LumaSway/blob/v0.2.2/docs/planning/ios-verification.md#sony-相机导入耗时--sony-camera-import-latency)。
- 此 GitHub 版本包含 iOS 源码更新和 Apple Silicon Mac 下载包。

## v0.2.1

This release includes the changes since v0.1.1 and fixes compilation of the rule-of-thirds crop guide on the macOS 15 build runner. / 本版包含 v0.1.1 以来的功能更新，并修复了三分法裁剪辅助线在 macOS 15 构建环境中的编译问题。

### English

- On Mac, open the bundled *After the rain* photo to try the workspace. Crop with a fixed or free aspect ratio, position a subject with composition guides, and rotate in 90° steps. Crop and rotation share one undo step. Choose System, Light or Dark appearance from the toolbar.
- Photo Info lets you choose which of 11 EXIF fields to write to JPEG, PNG, WebP and 16-bit TIFF. The selection travels with the project, including exports from the CLI and MCP. GPS and maker notes stay out of exports. AI requests omit the export EXIF fields.
- Agent Studio streams provider output below the prompt. Provider connections add proxy support, loopback OAuth callback handling and improved compatibility with reasoning models and Coding Plan endpoints.
- Use `lumasway analyze` to inspect tones, color and scopes, or `lumasway compare` to compare a grade with a reference photo and sample matching regions. The bilingual grading guide includes 16 examples and four runnable color chart exercises.
- The CLI can read original EXIF with `inspect --include-exif` and show model output with `ai plan --stream`. The final JSON proposal remains on stdout. MCP project inspection also accepts `includeExif`.
- The iOS `AppStore` configuration ships the on-device advisor and bilingual privacy resources. Development configurations retain external provider access.
- The source release includes the native iPhone editor with Photos, Files and local FTP import, versioned edits and export. The downloadable app and standalone CLI target Apple Silicon Macs running macOS 15 or later.

### 简体中文

- 在 Mac 上打开内置的《雨后街角》即可试用工作台。裁剪支持自由或固定比例、构图辅助线和 90° 旋转，一次撤销可还原整次取景。工具栏可选择跟随系统、浅色或深色外观。
- 在「照片信息」中选择要写入 JPEG、PNG、WebP 和 16 位 TIFF 的 EXIF 字段，共 11 项。设置随项目保存，CLI 和 MCP 导出也会沿用。GPS 和厂商私有标签不随导出复制，AI 请求会移除配方中的导出 EXIF 字段。
- Agent Studio 在输入框下方实时显示服务商输出。服务商连接支持代理，改进了本机 OAuth 浏览器回调、推理模型和 Coding Plan 端点兼容性。
- 用 `lumasway analyze` 查看影调、颜色和示波器，用 `lumasway compare` 对照参考图并比较对应样区。双语调色指南新增 16 个场景示例和四个可复现的色卡练习。
- CLI 可用 `inspect --include-exif` 读取原片 EXIF，用 `ai plan --stream` 查看模型实时输出，最终方案 JSON 仍从标准输出读取。MCP 项目检查支持 `includeExif`。
- iOS 的 `AppStore` 构建内置本机顾问和双语隐私资源，开发构建可使用外部服务商。
- 源码包含原生 iPhone 编辑器，支持从照片、文件和局域网 FTP 导入，保存编辑历史并导出。可下载安装的 App 和独立 CLI 适用于 macOS 15 及以上的 Apple Silicon Mac。

## v0.2.0

Source tag for the features listed in v0.2.1. The hosted macOS build stopped at the crop guide compilation step. / 此源码标签包含 v0.2.1 所列功能。macOS 托管构建在裁剪辅助线编译阶段停止。

## v0.1.1

- Imported raster images now use their embedded RGB or grayscale ICC profile. JPEG, PNG, WebP, and 16-bit TIFF exports embed the selected sRGB or Display P3 profile.
- A failed `.photoproj` manifest update can be retried with the same request ID. Repeating a committed request returns its original revision.

- 栅格图导入时使用嵌入的 RGB 或灰度 ICC。JPEG、PNG、WebP 和 16 位 TIFF 导出会嵌入所选的 sRGB 或 Display P3 配置文件。
- `.photoproj` 清单更新失败后，可用原请求 ID 重试。重复发送已提交的请求仍会返回其原始版本。
