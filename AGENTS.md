# LumaSway agent guide · 开发 Agent 入口

Read the [M0 handoff](docs/planning/m0-handoff.md) for the current stage, then use the [Chinese project plan](docs/planning/project-plan.zh-CN.md) for scope and acceptance criteria.

## 开工前

1. 读[项目计划](docs/planning/project-plan.zh-CN.md)第 01、02 节，再读第 09 节自己负责的任务及其前置项。按第 10 节验收，摄影工作流另查第 11 节。本文档和 README 提供导航，功能范围与验收以项目计划为准。
2. 查 [M0 交接](docs/planning/m0-handoff.md)，区分已有证据与待做事项。仓库初始阶段是文档交付。收到后续实现任务时，从对应的任务依赖继续。
3. 涉及上游材料时，先读[来源说明](ThirdParty/README.md)、[固定版本清单](ThirdParty/UPSTREAM.lock.json)和[第三方声明](THIRD_PARTY_NOTICES)。导入时做独立的原样快照提交，再在后续提交中修改。区分实际引入的文件与仅供设计参考的文件。
4. 涉及调色算法、预设、AI 提示词或文档更新时，先读[调色第一性原理指南（中文）](docs/guides/color-grading-first-principles.zh-CN.md) / [English](docs/guides/color-grading-first-principles.md)与[调色知识库](knowledge/grading-styles.json)，确保人类学习教材与 Agent 决策规则、参数护栏、版权溯源保持单一真相源。
5. **重点持续维护项**：涉及大模型服务商、Coding Plan、网页 OAuth / 设备码登录或凭据存储时，先读[AI 订阅与 Coding Plan 接入指南（中文）](docs/guides/ai-providers-and-subscriptions.zh-CN.md) / [English](docs/guides/ai-providers-and-subscriptions.md)与单一真相源[服务商目录](knowledge/provider-catalog.json)。变更后必须运行 `python3 scripts/verify_provider_catalog.py` 与 `python3 scripts/verify_repo.py`，并同步更新中英文指南与验收记录。
6. 涉及原生 UI 时，先读 [DESIGN.md](DESIGN.md) 中的配色、布局和组件约定。修改 Mac 界面时，按 [macOS 界面设计规范](docs/planning/macos-studio-plan.zh-CN.md#mac-ui-rules) 区分操作状态和图像数据，复用单色图标，按[界面复核步骤](docs/planning/macos-ui-verification.md#mac-style-checks)验收。需要查阅 Awesome DESIGN.md 示例时，从[上游来源说明](ThirdParty/README.md)进入固定版本。

## 多端分层约束

面向 iOS、macOS、Android 和 Windows 开工前先查[架构图与接入规则](docs/architecture/architecture.zh-CN.md)及[验证范围](docs/planning/platform-verification.md)。M0 记录立项时的设想。当前使用 C ABI，Android 和 Windows 尚无可发布的原生壳。

1. 按职责选择最低可复用层。L0 为独立的 `contract`、`color`，L1 为 `imaging`，L2 为 `store` 与可选的 `ai`，L3 为 `app`，最外侧为 `ffi` 和 `cli`（含 MCP）。`ai` 可读取 `store`，反向禁止。离线 `app` 不依赖 `ai`、网络、UI 或系统 SDK。内层不得依赖入口，两个入口不得互相链接。依赖白名单见 [verify_architecture.py](scripts/verify_architecture.py)。
2. 涉及多个模块的编辑流程先在 `lumasway-app` 实现并从安全 Rust 接口测试。项目预览用 `preview_plan`，分析用 `analyze_project`，交互渲染用 `Session`。提交仍由 `ProjectStore` 加锁复核，禁止把预览成功当作写入授权。单模块操作可直接复用公开接口。
3. 原生壳负责交互、系统权限、授权回调、凭据保管和平台能力。Apple 共用源码放在 `Apps/Apple/Shared`，保留 Mac SwiftPM 的 `Shared` 目录链接。禁止跨壳引用源码或复制实现。Swift 只在 `Bridge/` 对接 C。新增平台在自己的目录提供绑定和系统适配，禁止把平台字段写入通用配方。
4. [C 头文件](crates/lumasway-ffi/include/lumasway_ffi.h)是唯一声明源。FFI 负责指针、生命周期、回调、错误转换和 panic 隔离。新增接口须说明单位、缓冲区所有权、释放方式及取消行为。保留既有符号、解码器标识与项目兼容性。平台解码缺失时明确报告，禁止静默把内嵌预览当作 RAW。
5. 每轮运行 `python3 scripts/verify_repo.py`。新增 crate、平台依赖或 ABI 时同步核对分层检查、双语架构文档及 CI。对共享逻辑运行 Rust 全量测试、两端 Apple 回归和 Windows、Android 目标检查。分别记录代码检查、链接、模拟器和真机证据，未验证的部分说明原因。

## 跨入口约定

- 中文名 **弄影**，英文名 **LumaSway**，可执行命令 **`lumasway`**。产品文档与发布说明提供中英文，立项计划使用中文。
- 保留原片，所有编辑落到版本化配方。GUI 与 CLI 使用同一组可验证的操作、单位和渲染顺序。RAW、内嵌预览和 JPEG 在 UI 与机器输出中均可区分。
- AI 提供候选配方，本地内核校验并渲染。服务商的普通 API、订阅账户和无人值守 CLI 按用途分别验证。Key 不进入仓库、示例、日志或项目包。
- 修改公共行为时一起更新双语文档、例子与相应的验收记录。代码移植保留原头部，标记具体修改并记录上游提交。CLI-Anything 的设计参考与上游实现的文件归属分别维护。
- 关闭任务时记录改动文件、验收所用输入、环境与结论。替身响应、模拟器检查和单个 RAW 样片的结果使用各自的验证标签。

## CLI 与 GUI 功能同步

- 新增或修改图像处理、配方、项目、导出、分析或 AI 能力时，在同一轮变更中检查 GUI 与 CLI。共用 Rust 实现和契约，核对参数单位、默认值、校验、渲染顺序、历史与机器可读输出。已有 MCP 对应入口时一并核对。
- 验收用同一输入与配方实跑两端，记录命令、结果和已验证的平台。发布前补齐相应 CLI 入口、中英文文档与示例。
- 对构图辅助线、画布手势、系统照片选择器、系统钥匙串界面、平台专用解码器、发行配置等例外，在验收记录与交付说明中列明对应入口、原因、替代路径和缺口。跟踪需要补齐的能力。

## 每次修改后更新本机弄影 App

1. 每轮修改及相关验证完成后，从仓库根目录运行 `./scripts/build_macos_app.sh`，生成最新的 `build/LumaSway.app`。
2. 构建成功后，直接将 App 安装到 `/Applications/LumaSway.app`。已有安装时，用完整的新应用包替换旧包。若弄影正在运行，先正常退出，更新后重新打开。
3. 对安装后的 App 运行 `codesign --verify --deep --strict /Applications/LumaSway.app`，并用 `open /Applications/LumaSway.app` 确认能启动。在交付说明中记录更新和验证结果。构建失败时保留旧版并报告具体错误。
