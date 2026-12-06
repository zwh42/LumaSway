# M0 交接 · Repository and provenance

**2026-12-06 · 文档基线。** 项目由 `zwh42` 在独立仓库 [zwh42/LumaSway](https://github.com/zwh42/LumaSway) 维护，工作分支为 `main`。本阶段启动了 M0 的仓库、资料和溯源工作。M0 的编译、移动端探针及原型验收仍待开发。完整立项计划仅保留[一份中文正文](project-plan.zh-CN.md)。

## 已就绪的输入

| 项目 | 证据 | 边界 |
| :--- | :--- | :--- |
| 产品立项 | [计划 v1.2](project-plan.zh-CN.md) | 包含 12 项带依赖的任务与验收方式。CLI 示例描述拟开发的接口。 |
| 上游登记 | [候选来源与固定版本](../../ThirdParty/UPSTREAM.lock.json) | 已核对 Git commit 和文件 blob；引入实现文件数为零。 |
| 许可证与致谢 | [授权原文索引](../../ThirdParty/README.md)及[第三方声明](../../THIRD_PARTY_NOTICES) | 归档的许可证、NOTICE 和归属说明可追溯至各自的固定版本。未来实际打包时按使用范围整理声明。 |
| RAW 样本 | [七张样片的来源和哈希](raw-baseline.zh-CN.md)及[计划中的输出尺寸](project-plan.zh-CN.md#raw) | 继承立项阶段的 macOS 可行性实验。实物照片、账户凭据和探针程序均未入库。 |
| 国产模型 | [服务商与订阅资格表](project-plan.zh-CN.md#providers) | 已区分普通 API 与个人订阅。四家真 Key、实际传图及无人值守资格分别验收。 |

## 后续任务从哪里开始

| 计划任务 | 下一份交付及验收依据 |
| :--- | :--- |
| T01 · 仓库与溯源 | 本次完成独立仓库与授权文档。进入实现阶段后，对实际选中的文件产生原样导入提交，登记目标路径、授权与修改情况。 |
| T02 · 编辑契约 | 从 `light.exposure` 与 `look.lut` 定义数值范围、输入适用性、错误和有效/无效样例。与 CLI、GUI、AI 共用同一份契约。 |
| T03 · 影像基线 | 按固定版本准备曲线与 LUT 对照用例，核对 Mac 和 iOS 切片，登记最低系统版本、基准机与测量方法。已有的七张 RAW 样本可用于复测。 |
| T07 / T11 · 供应商与文档 | 以 T02 契约为输入接入四家普通 API，逐模型保存脱敏验证结果。用户和 Agent 文档随接口演进同步提供中英文。 |

首次实现演示以一张 DNG、一张 JPEG 和一份非恒等 3D LUT 为起点，目标是让 GUI 与 CLI 在同一环境重现同一张成片。项目计划第 10 节给出完整依赖顺序。工期、内存和延迟均是目标预算。

## 术语

| 中文 | English | 在本项目中的含义 |
| :--- | :--- | :--- |
| 编辑配方 | Edit recipe | 可保存、重放的非破坏性参数。 |
| 编辑计划 | Edit plan | 模型或 Agent 针对某个项目版本提出的一组待应用操作。 |
| 原片 | Original asset | 原始输入文件，编辑与导出保留其内容。 |
| 内嵌预览 | Embedded preview | RAW 容器中的预览图，与经 RAW 解码器得到的画面分别标注。 |
| 用户自带密钥 | Bring your own key / BYOK | 用户对选定地区、服务商和账户类型提供凭据。 |
| 固定上游版本 | Pinned upstream revision | 来源仓库中的确切提交，结合文件 blob 标识用于复现与审计。 |

**English handoff.** The repository and attribution groundwork is in place. Implementation starts with the edit contract and audited curve/LUT inputs. No app, CLI executable or provider integration has shipped. See the [English entry point](../../README.md) for the project summary and evidence index.
