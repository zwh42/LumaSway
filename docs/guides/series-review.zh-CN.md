# 从按图检索到组照调色

[English](series-review.md) · [选片](studio-tools.zh-CN.md) · [调色原理](color-grading-first-principles.zh-CN.md)

## 先找画面，再决定取舍

在 Mac 图库或导入预览打开选片清单，点某张照片的「以此图检索」，调整配色权重。想找相同机位就降低权重，想找相近色调就提高。清除参考图恢复普通浏览。命令行先完整扫描，从 `scan.json` 的 `items` 取一个可测量的 ID。

在 iPhone 上，打开[选片或文件夹预选](../../Apps/iOS/README.zh-CN.md#ios-offline-review)，点照片后选「查找相似照片」。要对照文件夹预选，请将下面的扫描命令加上 `--no-recursive --no-pair-raw-jpeg --find-duplicates`。最近项目用本机项目标识，不能直接替代目录扫描得到的照片 ID。

```sh
lumasway ingest scan --source ./shoot --out scan.json --json
lumasway ingest review --catalog scan.json --reference-id photo-00001 --color-weight 25 --json
lumasway analyze --project a.photoproj --json > analysis.json
```

MCP `ingest_review_catalog` 使用 `catalog` 与 `options`，例如 `{"referenceId":"photo-00001","colorWeight":25}` 放在 `options` 内。`referenceHits` 独立排序。配色用 16 档色相直方图交集，布局比较 4×4 明度。配色占 0–100%，默认 50%。跳过自身、排除项和缺测帧，遵守标签筛选。检索不改变配额、必留片或推荐名单。相似度不能证明文件相同。

## 看构图证据

暗房按 ⌘7，选择纪实或极简。对照九宫格冷暖分布、边缘亮区和点睛色，区分当前可试的调整与下次拍摄建议。可预览后放弃，项目版本保持不变。高光和饱和度建议会影响全图，应用前也检查主体。

CLI `result.analysis.composition.colorLayout` 与 MCP `analyze_photo` 的同名字段使用长边至多 512 像素的渲染图。任一边不足 16 像素时布局不可用。冷暖按 OKLab b 的 ±0.03 阈值统计，边缘为外围 10%。最多列出三处连通彩色区域，面积占 0.1–5%，至少 8 像素。坐标从左上起按宽高归一化。`advice` 中的 `evidence` 指向统计依据。只将自己认可的非空 `operation` 放入当前版本的编辑计划，先 `preview`。读数不足以判断人物身份、动作或故事。

## 同一光线一组

1. 保存代表作，在 ⌘7 选「以当前项目为代表作调色」。选择其他已建立的 `.photoproj` 项目包或同名后缀的项目文件夹。日光、室内暖光与夜景分别操作。
2. 只共享代表作偏离默认值的影调、曲线、HSL、分级、饱和度、自然饱和度、褪色、颗粒与暗角。保留各自白平衡、裁切、局部调整和 LUT。默认保留曝光。锁定不希望覆盖的参数。
3. 仅在两张成片同一格确实是同一景物时匹配曝光。`matchCell` 从左上角按行编号 0–15，5 是第 2 行第 2 列。省略时只计算全图样本色差。锁定 `light.exposure` 优先。证据不足、剪影风险高、补偿超过 1 EV 或未能降低样区色差时保留曝光。
4. 先看报错和调整后色差较大的照片。对照预览及 `deltaBefore`、`deltaStyle`、`deltaAfter` 三个样本 ΔE00 中位数。取消勾选例外片，确认后才写入。Mac 针对每个代表作路径只保留最近一次确认清单，含本机路径。可重试、撤销或清除清单。清除清单不会撤销编辑。

```sh
cat > plan.json <<'JSON'
{"action":"plan","reference":"a.photoproj","targets":["b.photoproj","c.photoproj"],"batchId":"walk-01","locks":["light.contrast"],"matchCell":5,"previews":true}
JSON
lumasway series --request plan.json --json > report.json
jq '.result.rows[] | {project,status,deltaBefore,deltaStyle,deltaAfter,exposure,error}' report.json
```

`beforeJpeg` 与 `afterJpeg` 是 Base64 预览。以下例子只批准 `b.photoproj`。保留对应 `entry` 原文及回执，下一批换新 `batchId`。清单含路径与预览，请留在本机。

```sh
jq '{action:"apply",entries:[.result.rows[] | select(.status=="ready" and (.project|endswith("/b.photoproj"))) | .entry]}' report.json > selected.json
lumasway series --request selected.json --confirm --json > receipts.json
jq '.result.rows' receipts.json
```

中断后用原清单重跑，已写入项返回 `replayed`。逐项检查 `conflict` 和 `error`，其他项目可独立成功。需要撤销时才运行以下命令。有后续编辑的项目会报告冲突并保留当前版本。

```sh
jq '.action="undo"' selected.json | lumasway series --request - --confirm --json
```

MCP `grade_series` 把同样的 JSON 放入 `request`，写入或撤销需在同级传 `"confirm":true`。本流程使用本地规则，无需模型。参见[回归测试](studio-benchmark.zh-CN.md)。
