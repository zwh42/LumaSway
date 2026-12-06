# LumaSway agent guide · 开发 Agent 入口

Read the [M0 handoff](docs/planning/m0-handoff.md) for the current stage, then use the [Chinese project plan](docs/planning/project-plan.zh-CN.md) for scope and acceptance criteria.

## 开工前

1. 读[项目计划](docs/planning/project-plan.zh-CN.md)第 01、02 节，再读第 10 节自己负责的任务及其前置项。第 11 节给出验收方法。本文档和 README 提供导航，功能范围与验收以项目计划为准。
2. 查 [M0 交接](docs/planning/m0-handoff.md)，区分已有证据与待做事项。仓库初始阶段是文档交付。收到后续实现任务时，从对应的任务依赖继续。
3. 涉及上游材料时，先读[来源说明](ThirdParty/README.md)、[固定版本清单](ThirdParty/UPSTREAM.lock.json)和[第三方声明](THIRD_PARTY_NOTICES)。导入时做独立的原样快照提交，再在后续提交中修改。区分实际引入的文件与仅供设计参考的文件。
4. 涉及调色算法、预设、AI 提示词或文档更新时，先读[调色第一性原理指南（中文）](docs/guides/color-grading-first-principles.zh-CN.md) / [English](docs/guides/color-grading-first-principles.md)与[调色知识库](knowledge/grading-styles.json)，确保人类学习教材与 Agent 决策规则、参数护栏、版权溯源保持单一真相源。

## 跨入口约定

- 中文名 **弄影**，英文名 **LumaSway**，可执行命令 **`lumasway`**。产品文档与发布说明提供中英文，立项计划使用中文。
- 保留原片，所有编辑落到版本化配方。GUI 与 CLI 使用同一组可验证的操作、单位和渲染顺序。RAW、内嵌预览和 JPEG 在 UI 与机器输出中均可区分。
- AI 提供候选配方，本地内核校验并渲染。服务商的普通 API、订阅账户和无人值守 CLI 按用途分别验证。Key 不进入仓库、示例、日志或项目包。
- 修改公共行为时一起更新双语文档、例子与相应的验收记录。代码移植保留原头部，标记具体修改并记录上游提交。CLI-Anything 的设计参考与上游实现的文件归属分别维护。
- 关闭任务时记录改动文件、验收所用输入、环境与结论。替身响应、模拟器检查和单个 RAW 样片的结果使用各自的验证标签。
