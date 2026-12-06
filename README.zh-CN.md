# 弄影 · LumaSway

弄影是一款基于纯 Rust 跨平台内核（Apache-2.0）的非破坏性 RAW 与多格式照片编辑器。不懂专业修图术语的摄影爱好者可以通过白话画面诊断、风格预设和自然语言 AI（BYOK 自带 API Key）轻松出片；专业玩家可以使用完整参数、单调色调曲线、3D `.cube` LUT 与 16 位 TIFF 导出。外部 Agent 也可通过 `lumasway` CLI、`lumasway mcp`（stdio MCP 服务器）和内置 Agent Skill 直接无头修图。

[English](README.md) · [软件架构设计](docs/architecture/architecture.md) · [完整项目计划 v2.0](docs/planning/project-plan.zh-CN.md)

## 跨平台路线

- **共享内核与 CLI/MCP**：纯 Rust（`crates/`），在 macOS、iOS、Windows 与 Android 上保持完全一致的像素结果。
- **首发入口**：Apple Silicon macOS（macOS 15+）与原生 `lumasway` CLI / MCP。
- **后续扩展**：基于 UniFFI 的 iOS 18+、Windows 11+ 与 Android 14+ 原生壳。

## 快速开始（macOS 15+）

```sh
# 运行 Rust 全量测试（内核、影像、存储、AI、CLI、MCP、FFI）
cargo test --workspace

# 构建并启动中英双语 macOS 原生应用（内置 Helpers/lumasway CLI）
./scripts/build_macos_app.sh
open build/LumaSway.app
```

## 文档与溯源入口

| 入口 | 内容 |
| :--- | :--- |
| [软件架构设计](docs/architecture/architecture.md) | 基于《软件设计的哲学》的深度模块 Rust 架构、Linear Rec.2020 管线、混合 RAW 方案与 CLI/MCP 契约。 |
| [项目计划 v2.0](docs/planning/project-plan.zh-CN.md) | 双层受众策略、LightCraft 复用与许可、BYOK 与外部 Agent 双模式、开源评测与验收门槛。 |
| [Agent 工作约定](AGENTS.md)与 [M0/M1 交接](docs/planning/m0-handoff.md) | 跨入口约束、已锁定决策与当前开发任务。 |
| [Agent Skill](skills/lumasway/SKILL.md) | 供外部 Agent 通过 CLI 或 MCP 驱动 `lumasway` 的技能文件。 |
| [上游来源说明](ThirdParty/README.md)与[固定版本清单](ThirdParty/UPSTREAM.lock.json) | LightCraft、craft-libs 与 CLI-Anything 的精确提交、哈希与已导入源码记录。 |
| [LICENSE](LICENSE) 与 [第三方声明](THIRD_PARTY_NOTICES) | LumaSway 自有代码的 Apache-2.0 许可与第三方致谢。 |
| [RAW 样本与评测基线](docs/planning/raw-baseline.zh-CN.md)与 [样本清单](fixtures/raw-corpus.json) | 多厂商 CC0 RAW 样片哈希与开源画质评测方法（CIEDE2000、PSNR、SSIM）。 |
