# 弄影 iOS

[English](README.md) · [交互设计](../../docs/planning/ios-app-design.zh-CN.md)

弄影把风格、手动调整与 Agent 对话放在同一个画布。照片和文件入口创建本地 `.photoproj`，保留导入时的原片字节。最近项目显示上次应用的缩略图。重开后可继续调整、查看历史、撤销或重做。

打开照片时可点 **取消** 回到项目库。打开失败时，点 **重试** 可以重新加载本次所选的照片。

## 从 Wi‑Fi 相机导入

1. 将 iPhone 与支持 FTP 发送的相机接到同一个可信 Wi‑Fi。在弄影项目库打开 **更多导入方式 → 从相机导入 → 开启 Wi‑Fi 接收**。
2. 在 Sony α7C II 的 **网络 → FTP 传输 → FTP 传输功能 → 服务器设置** 中填入弄影显示的主机、端口、用户名和本次密码。启用被动模式，使用根目录，关闭安全协议。本次 FTP 传输未加密，发送时请保持弄影接收页面打开。 [Sony α7C II FTP 设置](https://helpguide.sony.net/di/ftp_2360/v1/en/contents/FTP_server_registration.html)
3. 开启相机的 **FTP 功能**，选择发送 RAW、JPEG 或两者。进入 **FTP 传输** 后，在选择步骤按 **Fn** 逐张挑选。回到弄影勾选收到的文件，导入到 **最近项目**。RAW+JPEG 会显示为两个文件。关闭面板会清除未导入的临时文件。 [Sony 批量选片](https://helpguide.sony.net/di/ftp_2360/v1/en/contents/batch_transfer.html) · [Sony 文件类型设置](https://helpguide.sony.net/di/ftp_2360/v1/en/contents/target_file_setting.html)

接收端使用通用的被动 FTP。Sony α7C II 是首个真机验收目标。厂商手册也列出了 Nikon Z8、Canon EOS R5 Mark II 和配备 FT‑XH 的 Fujifilm X‑H2S，可纳入后续联调。 [Nikon](https://onlinemanual.nikonimglib.com/z8/en/nwm_connect_to_ftp_server_354.html) · [Canon](https://cam.start.canon/en/C017/manual/html/UG-06_Network_0060.html) · [Fujifilm](https://fujifilm-dsc.com/en/manual/x-h2s_connection/overview_usage/ftp_upload/index.html)

## 在 iPhone 模拟器运行

需要 Apple Silicon、Xcode 的 iOS SDK 和模拟器、XcodeGen，以及带 iOS 标准库的 Rust 工具链。最低系统为 iOS 18。

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
xcodegen generate --spec Apps/iOS/project.yml
open Apps/iOS/LumaSway.xcodeproj
```

在 Xcode 选择 `LumaSway` scheme 后运行。构建阶段会自动编译 Rust 静态库。使用独立 Rust 工具链时，可让 Xcode 构建进程读取 `LUMASWAY_RUST_BIN`，其值指向同时含 `cargo` 和 `rustc` 的目录。真机运行还需要可用的 Apple Development 签名和设备连接。

## 编辑和导出

- 导入照片后，手动调整、风格和 Agent 使用 Rust 控件目录和配方。专业入口包括曲线、裁切、旋转和 `.cube` LUT。曲线显示 RGB、红、绿或蓝通道的输入分布，可在同一份草稿中切换通道并一次应用。画布旁的直方图统计当前显示的帧，可配合原片、修改前与当前预览比较。
- 长按画布查看原片，松手回到原先选中的对比画面。照片适合画布且打开单项数值工具时，可以横拖改值，点 **完成** 写入一次修订。双击在适合画布与 2 倍之间切换，可双指缩放并拖动已放大的照片。VoiceOver 可步进改变缩放，并通过 **适合画布** 恢复。
- 对话默认使用本地画面顾问。可修改强度、勾选改动后应用，也可从一项操作跳到手调。发送时记录照片与基础版本，过期方案可重新生成。点停止会保留输入并丢弃晚到的回复。
- 可在设置选用 OpenAI 兼容服务，手填模型或查询 `/models`。密钥保存在设备钥匙串。发送区显示接收端。文字模式发送意图、配方和图像摘要。只有在本次明确附加预览时才发送去元数据的 JPEG 缩略图。
- 请求被拒绝或服务商返回无效方案时，对话会保留草稿，给出可读的原因，并按情况提供设置或重试入口。重试需要重新同意发送。如需再次发送预览，请重新附加。
- 导出使用已应用的配方。支持 JPEG、PNG、WebP 和 16 位 TIFF，可选 sRGB 或 Display P3。HEIC 和支持的 RAW 由 iOS 系统解码后交给 Rust 渲染。完整解码不可用时，部分 TIFF 容器的 RAW 和 Fujifilm RAF 可打开其中的 JPEG。App 会标明内嵌预览，导出限为最长边 1600 px 的 sRGB JPEG。项目会记录导入时所用的解码器。

## 测试

`LumaSway` scheme 包含运行于 App 内的集成测试和 UI 测试。签名采用模拟器默认的本地签名，以便运行钥匙串用例。

```sh
xcodebuild -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway \
  -destination 'platform=iOS Simulator,name=iPhone 17e' \
  -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test
cargo test --locked --workspace
```

基础测试使用随 App 分发的演示 JPEG 和 [合成 HEIC](../../fixtures/ios/orientation.heic)。可选用例在测试 App 的 `Documents/LumaSway QA` 中寻找下列输入。

- `proraw.dng` 使用清单锁定的 iPhone 12 Pro ProRAW 样片。还可加入 `olympus.orf` 验证 Olympus E-M10 Mark III。下载后核对 SHA-256。 [RAW 清单](../../fixtures/raw-corpus.json)
- `provider-url` 写入本地替身启动时输出的 URL。运行 `python3 scripts/test_ios_provider_stub.py`。它只在回环地址监听，检查摘要和显式图片模式的请求载荷。 [替身脚本](../../scripts/test_ios_provider_stub.py)
- `RAW Corpus/` 可放入 `python3 scripts/fetch_raw_corpus.py --tier all` 下载并验证的文件。测试报告已放入的样片数量，逐一核对解码器、来源标记、原片哈希和重开结果。 [固定样片清单](../../fixtures/raw-corpus.json)
- `export-parity.json` 由同版本的主机 CLI 生成。运行 `cargo build --locked --release -p lumasway-cli`，再运行 `python3 scripts/prepare_ios_export_parity.py --out target/ios-verification/export-parity.json` 并放入测试 App 容器。测试对比四种格式与两个色域的导出字节。

要单独重测 24 MP RAW，先放入固定清单里的 Canon CR3，使用 Release 配置并传入 `-only-testing:LumaSwayTests/EditorPerformanceTests ENABLE_TESTABILITY=YES`。测试记录导入到首帧、预览 p50/p95、全尺寸 TIFF16 耗时与测试进程峰值内存。

要验证重试界面，请在本机 11434 端口运行替身，设置 `TEST_RUNNER_PROVIDER_RECOVERY_UI=1`，并在专用模拟器运行 `LumaSwayUITests/ProviderRecoveryUITests`。此用例会在设置中选用 Ollama。

`CameraImportTests` 使用被动 FTP 客户端，通过回环传输演示 JPEG 和清单中的 Sony α7C II ARW。`AgentQualityTests` 验证内置顾问处理 20 条中英文请求时的候选、渲染、提交及原片哈希。 [中英文用例](../../fixtures/ios/agent-quality-cases.json)

在专用模拟器上设置 `TEST_RUNNER_CAMERA_IMPORT_UI=1`，运行 `LumaSwayUITests/CameraTransferUITests`。测试从界面启动接收、发送 JPEG，确认只有勾选的文件生成项目。将 `TEST_RUNNER_CAMERA_IMPORT_ARW_PATH` 设为固定 Sony 样片的绝对路径，可同时覆盖 JPEG 与 RAW 双文件导入。模拟器测试默认使用回环地址。若主机允许接收该 Wi‑Fi 地址的连接，可设置 `TEST_RUNNER_CAMERA_IMPORT_LAN=1` 检查实际显示的地址。

## Agent 服务商评测与摄影复核

在专用模拟器的 Agent 设置中选择服务商预设，将密钥保存在 App 中。沿用预设端点，选一个明确支持文字对话的模型。设置 `TEST_RUNNER_AGENT_QA_PREFLIGHT=1` 后运行 `AgentQualityTests/testProviderQualityReadiness`，可在本地检查四个预设的钥匙串记录。该检查只报告是否配置密钥，不向服务商发送请求。

将 `TEST_RUNNER_AGENT_QA_PROFILE` 设为 `glm`、`deepseek`、`minimax` 或 `kimi`，将 `TEST_RUNNER_AGENT_QA_MODEL` 设为具体模型 ID，运行 `AgentQualityTests/testBilingualProviderQualityCases`。Release 配置传入 `ENABLE_TESTABILITY=YES`。测试使用随 App 提供的同一张演示照片，经逐次授权流程发送 20 条摘要请求。要在本地演练，启动 `scripts/test_ios_provider_stub.py`，将服务商选为 `ollama`，并把替身输出的回环 URL 写入 `TEST_RUNNER_AGENT_QA_STUB_URL`。

测试日志中的 `AGENT QUALITY REVIEW` 会打印运行 ID。用模拟器 App 数据容器下 `Documents/LumaSway QA/Agent Reviews` 中对应的目录执行 `python3 scripts/package_ios_agent_review.py --run <运行目录> --out <新输出目录>`。对照 `index.html`，在 `photography-review.csv` 把每一条记为 `pass` 或 `fail`。评完后可带 `--review <已填写的CSV>` 重新打包到新目录。正式验收要求每个真实服务商机械校验 20/20，20 条全部完成摄影复核且至少 18 条确认方向正确。本地替身报告只用于流程验收。

编译、样片、替身与实际设备验证分别记录在 [iOS 验证记录](../../docs/planning/ios-verification.md)。

可选的外部 Agent 会在每次发送与照片有关的请求前征求同意，设置内可查看内置隐私政策。商店文案、截图流程及中国大陆和阿里云材料见 [App Store 上架准备](Release/README.zh-CN.md)。
