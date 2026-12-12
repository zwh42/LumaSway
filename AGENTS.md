# LumaSway agent guide · 开发 Agent 入口

Read the [M0 handoff](docs/planning/m0-handoff.md) for the current stage, then use the [Chinese project plan](docs/planning/project-plan.zh-CN.md) for scope and acceptance criteria.

## 开工前

1. 读[项目计划](docs/planning/project-plan.zh-CN.md)第 01、02 节，再读第 10 节自己负责的任务及其前置项。第 11 节给出验收方法。本文档和 README 提供导航，功能范围与验收以项目计划为准。
2. 查 [M0 交接](docs/planning/m0-handoff.md)，区分已有证据与待做事项。仓库初始阶段是文档交付。收到后续实现任务时，从对应的任务依赖继续。
3. 涉及上游材料时，先读[来源说明](ThirdParty/README.md)、[固定版本清单](ThirdParty/UPSTREAM.lock.json)和[第三方声明](THIRD_PARTY_NOTICES)。导入时做独立的原样快照提交，再在后续提交中修改。区分实际引入的文件与仅供设计参考的文件。
4. 涉及调色算法、预设、AI 提示词或文档更新时，先读[调色第一性原理指南（中文）](docs/guides/color-grading-first-principles.zh-CN.md) / [English](docs/guides/color-grading-first-principles.md)与[调色知识库](knowledge/grading-styles.json)，确保人类学习教材与 Agent 决策规则、参数护栏、版权溯源保持单一真相源。
5. **重点持续维护项**：涉及大模型服务商、Coding Plan、网页 OAuth / 设备码登录或凭据存储时，先读[AI 订阅与 Coding Plan 接入指南（中文）](docs/guides/ai-providers-and-subscriptions.zh-CN.md) / [English](docs/guides/ai-providers-and-subscriptions.md)与单一真相源[服务商目录](knowledge/provider-catalog.json)。变更后必须运行 `python3 scripts/verify_provider_catalog.py` 与 `python3 scripts/verify_repo.py`，并同步更新中英文指南与验收记录。
6. 涉及原生 UI 时，先读 [DESIGN.md](DESIGN.md) 中的配色、布局和组件约定。修改 Mac 界面时，按 [macOS 界面设计规范](docs/planning/macos-studio-plan.zh-CN.md#mac-ui-rules) 区分操作状态和图像数据，复用单色图标，按[界面复核步骤](docs/planning/macos-ui-verification.md#mac-style-checks)验收。需要查阅 Awesome DESIGN.md 示例时，从[上游来源说明](ThirdParty/README.md)进入固定版本。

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
