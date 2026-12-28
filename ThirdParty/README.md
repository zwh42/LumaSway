# 上游来源与授权 · Upstream provenance

[固定版本清单](UPSTREAM.lock.json)登记上游仓库、提交、文件路径、Git blob、用途、归档路径及维护角色。已归档原文另记 SHA-256。初始提交中的第三方材料皆为授权或归属文档。拟移植的代码与设计参考只记录标识。项目的 [M0 交接](../docs/planning/m0-handoff.md) 和[第三方声明](../THIRD_PARTY_NOTICES)给出当前状态。

## 上游项目

| 项目与基线 | 对弄影的用途 | 授权证据 |
| :--- | :--- | :--- |
| [LightCraft v0.22.0](https://github.com/storytold/lightcraft/tree/84fad67b66816941bd8b35adf86f60ec5155413c) · `84fad67b66816941bd8b35adf86f60ec5155413c` | 拟移植 `crates/color/src/spline.rs` 的单调曲线和相关数值用例。控件目录、MCP 和样本索引用于设计及核对。 | [MIT](../LICENSES/lightcraft/LICENSE-MIT)、[Apache-2.0](../LICENSES/lightcraft/LICENSE-APACHE)、[NOTICE](../LICENSES/lightcraft/NOTICE)、[素材归属](../LICENSES/lightcraft/ATTRIBUTION.md)、[品牌条款](../LICENSES/lightcraft/LICENSE-brand.txt) |
| [craft-libs](https://github.com/storytold/craft-libs/tree/b2d2a1e948c43d95aa769d4f0a06fe6b869edc39) · `b2d2a1e948c43d95aa769d4f0a06fe6b869edc39` | LightCraft 工作区固定的依赖。`crates/develop/src/lut.rs` 是计划复用的 3D LUT 解析和三线性参考采样实现。 | [MIT](../LICENSES/craft-libs/LICENSE-MIT)、[Apache-2.0](../LICENSES/craft-libs/LICENSE-APACHE)、[NOTICE](../LICENSES/craft-libs/NOTICE)、[第三方归属](../LICENSES/craft-libs/ATTRIBUTION.md) |
| [HKUDS/CLI-Anything](https://github.com/HKUDS/CLI-Anything/tree/34f519533bc175d2fe287ab8316b0dd99bb9cc43) · `34f519533bc175d2fe287ab8316b0dd99bb9cc43` | 参考其命令发现、结构化输出和真实后端端到端验证方法。未采用其生成器、运行时或工具代码。 | [上游许可证](../LICENSES/CLI-Anything/LICENSE)、[固定版本的设计指南](https://github.com/HKUDS/CLI-Anything/blob/34f519533bc175d2fe287ab8316b0dd99bb9cc43/cli-anything-plugin/HARNESS.md) |
| [Anicrop Studio](https://github.com/R4ksh4/AnicropStudio/tree/66d9f8e3f70cb7daf02d2c9f3035a273605cba80) | 设计参考。逐帧眼部特写与相机对焦框。 | [Apache-2.0](https://github.com/R4ksh4/AnicropStudio/blob/66d9f8e3f70cb7daf02d2c9f3035a273605cba80/LICENSE) |
| [Sift](https://github.com/kinyokun/sift/tree/b9c8477b68aebd5bf312f867c5140e6701c1851f) | 设计参考。同组多窗格对比与快速切换预览。 | [上游许可说明](https://github.com/kinyokun/sift/blob/b9c8477b68aebd5bf312f867c5140e6701c1851f/README.en.md#license) |
| [Sift 0.16.0](https://github.com/kinyokun/sift/releases/tag/v0.16.0) | 非等距 3DL 功能参考。弄影独立实现，未使用上游代码或色表。 Independent implementation based on the release announcement. | [GPL-3.0-or-later](https://github.com/kinyokun/sift/blob/dde2fa78c9bc31ad8079de7b6e51158a3c96a5bb/README.en.md#license) |
| [Flipic Lens](https://github.com/xmasdong/flipic/tree/4ee1dd4b6a09412926860afcb22e73f73d6d4522) | 设计参考。从一张照片进入目录浏览、方向键翻片、切换缩略图带。 | [MIT](https://github.com/xmasdong/flipic/blob/4ee1dd4b6a09412926860afcb22e73f73d6d4522/LICENSE) |
| [RawLab](https://github.com/dancancer/RawLab/tree/15f9e4bf3684531a18612bb2983edc7777e4d1cf) | 固定取样、定向调色、调整同步、像素检查、污点修复和导出任务的交互参考。独立实现，未引入代码、图像、模型或 LUT。 | [GPL-3.0-only 及上游例外说明](https://github.com/dancancer/RawLab/blob/15f9e4bf3684531a18612bb2983edc7777e4d1cf/docs/reference/licensing.md) |
| [RawLab v0.18.0](https://github.com/dancancer/RawLab/releases/tag/v0.18.0) · dancancer 与贡献者 | 暗房助手的取样、候选复测和窗口协作设计参考。[弄影验收记录](../docs/planning/proposal-review-verification.md) · Design reference for sample measurements, proposal review and desktop sessions. No code, prompts or assets imported. | [GPL-3.0-only 及上游例外说明](https://github.com/dancancer/RawLab/blob/c52806ca937a6a0fcb3b193493b3695830e8ac27/docs/reference/licensing.md) |
| [Phos 5.0.2](https://github.com/Zenodeng/Phos/tree/fe4c247cd8590e5e3888d677f7a58e2cbeb17d04) | 选片调度、XMP 合并、局部调整、参考图匹配与软打样的设计参考。未引入源文件、模型或素材。 | [MIT](https://github.com/Zenodeng/Phos/blob/fe4c247cd8590e5e3888d677f7a58e2cbeb17d04/LICENSE) |
| [光颜 Guangyan v0.3.0](https://github.com/TurboRadiator/darktable-guangyan/tree/f33c53d69c52cbb70f32afb6e51b4760cb2da188) | LUT 交换、选区边界与导出校验的设计参考。独立实现，未引入源码、预设、模型或样片。 / Design reference for LUT exchange, selections and export verification. No upstream files distributed. | [GPL-3.0-or-later](https://github.com/TurboRadiator/darktable-guangyan/blob/f33c53d69c52cbb70f32afb6e51b4760cb2da188/LICENSE) |
| [AI Photography Post-Processing · Wenjun6326](https://github.com/Wenjun6326/ai-photography-post-processing/tree/8b27f6b38f64c4c918e6808970bf3dd367b6d329) | 参考图校准、场景适配、局部细节、自动蒙版与偏好排序的设计参考。[弄影独立实现](../docs/guides/style-review.zh-CN.md)。Design only. No upstream code, assets or presets imported. | [MIT](https://github.com/Wenjun6326/ai-photography-post-processing/blob/8b27f6b38f64c4c918e6808970bf3dd367b6d329/LICENSE) |
| [Awesome DESIGN.md](https://github.com/VoltAgent/awesome-design-md/tree/7bbe41f49bf73c902d5825b4374976c3be3f3f62) | [弄影设计规范](../DESIGN.md)的文档结构参考。[Apple 网站分析](https://github.com/VoltAgent/awesome-design-md/blob/7bbe41f49bf73c902d5825b4374976c3be3f3f62/design-md/apple/DESIGN.md)用于参考照片与控件的视觉层级。 | [MIT](https://github.com/VoltAgent/awesome-design-md/blob/7bbe41f49bf73c902d5825b4374976c3be3f3f62/LICENSE) |

LightCraft 的 [LUT 入口](https://github.com/storytold/lightcraft/blob/84fad67b66816941bd8b35adf86f60ec5155413c/crates/pipeline/src/lut.rs)重新导出 craft-libs 的实现。后续引入解析代码时直接登记 [craft-libs 的源文件](https://github.com/storytold/craft-libs/blob/b2d2a1e948c43d95aa769d4f0a06fe6b869edc39/crates/develop/src/lut.rs)。移植 [LightCraft 曲线](https://github.com/storytold/lightcraft/blob/84fad67b66816941bd8b35adf86f60ec5155413c/crates/color/src/spline.rs)时，单独追踪它引用的 `craft_color_transform::curve` 类型，并按实际引入范围登记。

## 如何看清单

- `planned-port` 表示拟引入的实现。当前 `localPath` 为空，`importedSourceFiles` 为空数组。候选代码位于上游仓库。
- `legal` 表示从固定提交原样归档的法律或归属文件，`localPath` 指向本仓库中的副本。归档文中原有的相对链接以各自上游树为准。
- 其余用途表示依赖/许可证证据、设计参考、转导出入口或样片索引。维护角色在当次引入或升级时记录实际负责人员。

## 首次引入及升级

1. 依计划挑选实际需要的文件和依赖，对照固定提交及逐文件声明。对确属 MIT OR Apache-2.0 的拟用部分，计划采用 Apache-2.0。专用资产或另有授权的文件单列。
2. 首次引入时先单独提交原样快照，记录来源、Git blob、实际目标路径、所选许可与原版权头。对源码裁剪或移植放入后续提交，显著标明修改内容及日期。
3. 对照实际打包范围更新根目录第三方声明、归属和许可证。保留适用的上游 NOTICE 内容。App 与 CLI 分别提供离线查看入口，复核分发包中的文件。品牌、示例照片、LUT 素材和模型权重按各自条款处理。
4. 升级时记录新旧提交和变动文件，重跑曲线与 LUT 数值对照，确认 CLI 与 GUI 的渲染结果，再调整清单。

LumaSway 自有内容采用 Apache-2.0 许可（见根目录 [LICENSE](../LICENSE)）。`LICENSES/` 内各项原文按所属上游项目归档。

**English summary.** The lock manifest distinguishes candidate source files, references and archived legal documents. The originals of the license and attribution documents were verified against the pinned Git blobs. Future imports need their own file inventory, license election, modification history and release notices. The archived third-party licenses apply to their respective materials.

## 摄影格式和任务参考 / Photography interoperability

仅用于研究公开文件结构与工作流。转换器、内置风格和任务提示均由弄影独立编写。没有导入下表中的源码、提示词、预设或图像。每个测试文件的 Git blob 见[版本清单](UPSTREAM.lock.json)。

No material from these repositories is bundled. NOASSERTION denotes no observed root license. The [notices](../THIRD_PARTY_NOTICES) credit contributors.

| Project | Root license | Reference only |
|---|---|---|
| [CyberTimon/RapidRAW](https://github.com/CyberTimon/RapidRAW/tree/1443ffddd4235f69cc1fbe300f7f38385ccf28d4) | AGPL-3.0 | Editor workflows and community preset format |
| [CyberTimon/RapidRAW-Presets](https://github.com/CyberTimon/RapidRAW-Presets/tree/2e08bee4484a0a55db9b91553b19c96c926ef3cc) | NOASSERTION | Individual .rrpreset files for local compatibility testing |
| [RawTherapee/RawTherapee](https://github.com/RawTherapee/RawTherapee/tree/ed85e6628fdc7a7ef305cb8c32c7075f70111abf) | GPL-3.0 | PP3 global curve and monochrome settings |
| [adobe/skills](https://github.com/adobe/skills/tree/365c512b2b85fc60599944bb64bc56c7d454703d) | Apache-2.0 | Batch photo editing and portrait tone workflows |
| [Wyyyyuu/lightroom-style](https://github.com/Wyyyyuu/lightroom-style/tree/0dfe6649c439f28a4a9a037ee80016beb292f97c) | MIT | Reference matching workflow |
| [konanok/photo-skills](https://github.com/konanok/photo-skills/tree/85c58e83baa2405bbf90ed4d01fb865870bb4684) | NOASSERTION | Photo Grader workflow |
| [aipiratesMunich/photo-editing-craft](https://github.com/aipiratesMunich/photo-editing-craft/tree/448f34fc8e53f406e8c002cf061c0471fe6030c2) | MIT | Photo editing and finishing workflow |

## FilmSim · 2026-12-28

[Sébastien Guyader 的原始色表](https://github.com/sguyader/FilmSim/tree/1453b2b55c48d99a889b1e455f91f6898ba2db41)按 [CC0 1.0](FilmSim/1453b2b/LICENSE) 归档于独立快照 6542c11。运行 `python3 scripts/build_filmsim.py` 从四份原件重建内置 Hald PNG。打包内容及参考项目的区别见[第三方声明](../THIRD_PARTY_NOTICES)。原始文件和转换输出均记录 SHA-256。

The unmodified FilmSim TIFFs and CC0 dedication are in the snapshot above. The offline NumPy and Pillow script generates the four Hald grids in the store crate. Each input and output digest is pinned. RapidRAW v1.7.5 and Sift v0.20.0 informed workflow design. Guangyan v0.5.0 identified FilmSim. None of these three supplied implementation code or shipped data.

## Lap · 2026-12-28

[julyx10/lap](https://github.com/julyx10/lap) · GPL-3.0-or-later · [Quick Collection](https://github.com/julyx10/lap/commit/9ffa0657525a011338be9376ca6a6d446fc75367) · [Canon CR3](https://github.com/julyx10/lap/commit/f8fd319b811a6a2c0d2f3453198d01b58a819bcf)

仅参考两个尚未发布的交互与预览改进，使用弄影已有的本机图库、JPEG 解析器和平台解码器。No source files or assets were imported, so no upstream snapshot was needed.
