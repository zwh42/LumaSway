# 暗房与选片联合验收 / Studio and review checks

2026-12-13 · macOS 26.7.3 (25G342), arm64 · Rust 1.100.1 · [说明](../guides/studio-tools.zh-CN.md) / [Guide](../guides/studio-tools.md)

对照 [Phos 5.0.2](https://github.com/Zenodeng/Phos/tree/fe4c247cd8590e5e3888d677f7a58e2cbeb17d04) 的公开设计，在弄影当前开发工作区验证。未导入上游代码、图片或权重。未对两款应用做同机速度排名。 / Independent implementation, using the pinned source as a design reference. No direct performance comparison.

## 可重复检查 / Reproduction

```sh
export LUMASWAY_RAW_CORPUS="$PWD/target/ios-raw-corpus"
export LUMASWAY_CULL_PORTRAITS="$PWD/target/cull-verification/portraits"
export LUMASWAY_CULL_CLI="$PWD/target/release/lumasway"
cargo clippy --locked --workspace --all-targets -- -D warnings
cargo test --locked --workspace --no-fail-fast -- --include-ignored
cargo test --locked -p lumasway-ffi --features local-advisor-only
./scripts/build_macos_app.sh
swift test --package-path Apps/Mac
python3 scripts/benchmark_studio.py --photos 10000 --repeats 1
python3 scripts/verify_provider_catalog.py
python3 scripts/verify_repo.py
```

- Rust 211/211，另测离线 FFI 7/7。Mac 9 XCTest + 146 Swift Testing 全部通过。本机具备 Metal、11 张 CC0 RAW 及 5 张选片测试图。RAW 样本库主要验证元数据和对焦信息。模型服务使用本地替身。 / Full tests used Metal, local RAW metadata fixtures and a five-image culling set. Network tests used stubs. Cargo reports a future-compatibility warning for transitive dependency `block 0.1.6`.
- [组合测试](../../Apps/Mac/Tests/LumaSwayCoreTests/LookImportParityTests.swift)在《雨后街角》执行含点颜色、两层局部调整、曝光、滚降、纹理和镜头校正的 20 项操作，验证预览、提交、撤销、重做、重开、原片哈希。Mac RustSession、CLI 和 MCP 输出同一 PNG，SHA-256 为 `b878964be4c21adc83b4a86502ee07174bd697a551517175717e03fff68bfa9b`。 / Mac bridge, CLI and MCP matched byte for byte. This checks the editor bridge, not automated gestures.
- [局部调整](../../crates/lumasway-imaging/src/local.rs)、[点颜色](../../crates/lumasway-imaging/src/point_color.rs)、[镜头](../../crates/lumasway-imaging/src/lens.rs)、[参考图匹配](../../crates/lumasway-imaging/src/match_look.rs)均使用共享 Rust 配方。新参数默认不改变旧配方的输出。跨场景对色测试包含真实参考图、同图无变化、强度、肤色保护与范围校验。 / The engine checks candidate scores on a second proxy. The score does not measure artistic quality.
- [XMP](../../crates/lumasway-imaging/src/ingest/xmp.rs)测试覆盖跳过重复副本、未知字段保留、同名配对、幂等、损坏和更新冲突。[基准](../guides/studio-benchmark.md)首次大规模测试发现主体位于最右或最下网格时可能崩溃，现已向内扩展最小检测框。[回归](../../crates/lumasway-imaging/src/ingest.rs)及万张测试通过。 / Seven assertions passed over synthetic inputs. A single release run on 10,000 generated 256 × 64 PNGs measured 729.833 ms for metadata and 2146.471 ms for visual scanning. These timings do not measure GUI scrolling or full-resolution RAW decoding.
- [GPU 实测](gpu-detail-verification.md)与[高光实测](extended-range-verification.md)独立记录。Mac 的画布取样、同步对比、Vision、笔刷、打样和 EDR 检查依赖平台。灰度选区可保存为 PNG 并由 CLI 与 MCP 重用。主画布仍为 SDR，EDR 单独检查已保存版本。 / macOS-only inspection and gestures are separate from the portable recipe. Display and printer calibration remain unverified.

## 后续差距 / Remaining scope

GPU 只覆盖细节增益。DCP 只转主曲线，镜头配置需手动调整。尚无完整 OpenDRT、自动光学配置库、逐部位人像分割、单目深度散景、生成式消除、神经网络降噪或超分、全景拼接和全套外设支持。仅验证了 Mac 及本机自动化入口，未做 iOS、Windows、Android 同步交付或商店发行测试。 / Full-pipeline GPU, calibrated camera and lens profiles, OpenDRT, advanced segmentation and neural tools, panoramas, hardware controllers and other platforms remain outside the verified implementation.

## 本机安装 / Installed build

运行 `./scripts/build_macos_app.sh`，正常退出旧版，整包替换 `/Applications/LumaSway.app`。`codesign --verify --deep --strict /Applications/LumaSway.app`、与构建包递归比对和 `open /Applications/LumaSway.app` 均通过。在中文图库使用 ⇧⌘K，输入 `lens.vertical` 命中「垂直透视」，Esc 返回图库。安装包内 CLI 用 100 张合成图、3 次采样复验，7 项检查通过。 / Verified bundle equality, signature, launch, Chinese tool search and the installed CLI. Manual dark/light appearance, dual-language gesture coverage, HDR screen and paper proof checks are still pending.

## v0.3.1 · 2026-12-13

GitHub Xcode 27.2 在 v0.3.0 未能稳定生成 sRGB 原样结果及 CMYK 绿色警告。SoftProof.swift 对内置 sRGB 直接返回原图，相对色度模式下用 16 级通道偏差补充未标记像素的风险提示。该估计不代表印刷校准。LibraryImportTests.swift 将异步等待上限从 5 秒调至 30 秒，保留结果检查。本机 macOS 26.7.3 运行 `swift test --package-path Apps/Mac --filter 'softProof|directImport'`，合成 RGBX、系统 CMYK、项目导出与临时图库共 6 项通过。
The Mac preview bypasses sRGB identity conversion and supplements missing relative gamut flags with an estimated warning. Six local proof and import tests passed. This display-only change has no CLI or MCP export effect.

## v0.3.2 · 2026-12-13

v0.3.1 的托管 Swift 测试进程异常退出，串行日志最后显示工具搜索开始，无法据此确定根因。移除 SoftProof.swift 的 ColorSync 单比特输出，统一根据相对色度 RGB 往返偏差估计风险。增加感知意图覆盖，StudioGuide.swift 改为小写子串搜索。macOS 26.7.3 上运行 `swift test --package-path Apps/Mac --filter 'softProof|guideSearch'`，5 项通过。
Hosted Swift testing terminated unexpectedly on v0.3.1. Five local tests passed after replacing the one-bit gamut output with a relative RGB comparison and simplifying bilingual search. The magenta overlay is an estimate and does not alter image exports.
