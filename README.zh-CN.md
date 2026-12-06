# 弄影 · LumaSway

弄影是一款规划中的 Mac 非破坏性 RAW/JPEG 照片编辑器。用户可以本地调色、导入 3D LUT，也可以在 App 内用自己的 API Key 选择模型，让 AI 提议一组可预览、修改和撤销的参数。Mac App 和 `lumasway` CLI 将共用渲染器和编辑配方，同时为后续 iOS 版本保留共享内核。

[English](README.md) · [完整项目计划 v1.2](docs/planning/project-plan.zh-CN.md)

## 项目进度

M0 已建立独立仓库，归档项目计划、上游来源及许可证原文。首次提交仅含文档与来源记录。App、可执行 CLI、原生库和模型实测属于后续交付。

| 入口 | 内容 |
| :--- | :--- |
| [项目计划](docs/planning/project-plan.zh-CN.md) | 产品目标、架构取舍、模型与订阅资格、CLI 契约、任务依赖及验收条件。 |
| [Agent 工作约定](AGENTS.md)与 [M0 交接](docs/planning/m0-handoff.md) | 已完成事项、本轮边界和下一批开发任务。 |
| [上游来源说明](ThirdParty/README.md)与[固定版本清单](ThirdParty/UPSTREAM.lock.json) | 曲线与 LUT 的实际来源、设计参考和本地归档文件。 |
| [第三方声明](THIRD_PARTY_NOTICES) | 上游授权、品牌条款及 LumaSway 自有内容的授权状态。 |
| [RAW 样本索引](docs/planning/raw-baseline.zh-CN.md) | 七个立项样本的原始链接与校验值。 |

弄影从 LightCraft 中选择合适的图像处理组件。3D LUT 的实现来自它的依赖 craft-libs。CLI 设计参考 CLI-Anything。三者在来源清单中分别登记。
