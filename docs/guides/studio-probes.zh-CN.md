# 从画面取样到批量导出

[English](studio-probes.md) · [Mac 暗房](mac-darkroom.zh-CN.md) · [组照调色](series-review.zh-CN.md)

## 先看暖墙，再看天空

1. 打开「雨后街角」，在 Mac 直方图下的「画面取样与调色」选择「固定取样点」。点暖墙和天空。最多保留四点，第一点固定当时的配方为基准。切换 L*、C* 读数与 0–255 RGB，或点「更新基准」重新比较。位置跟随原图，裁掉的点暂停读数。切换项目会清空这些临时标记。
2. 选择「拖动饱和度」，从墙上向下拖。取色发生在 HSL 混色之前，相关色段按权重共同变化，其他位置的同色物体也会改变。松手形成一步历史。灰色或明暗极端的样区可能没有可靠色相。白平衡吸管应点未剪切的中性灰，求解原图白平衡时不会把滤镜造成的色偏算进去。
3. 从「历史」点开一个版本，命名后可筛选、并排查看或恢复。名称存入项目的 `snapshot-names.json`，恢复会新增可撤销版本。也可从参考图面板点「固定参考图到画布」。外部图只读，RAW 参考预览与实际开发结果可能不同。
4. 点「100%」按屏幕物理像素检查细节。拖动画面移动视口。完整渲染一次，再显示可见的 512 像素分块。若输入是内嵌预览，检查范围限于预览分辨率。支持 EDR 的屏幕上，可在「EDR 高光检查」切换同一已保存版本的 Display P3 SDR 底图和线性高光预览。

固定点、基准、对照布局、屏幕动态范围与拖动手势只改变界面。命令行可用下文的取样、历史、导出和现有 `compare` 命令复核。显示读数取自最长边 768 像素的工作图生成的最长边 512 像素 sRGB 渲染，适合区域比较，不能代替全尺寸像素检查。

## 修复和胶片效果

- 在「污点修复」选择 1–3 号位置，从污点拖向干净的纹理。专业面板可微调半径、两端坐标和不透明度。再次拖动会替换所选位置，清除可复原该位置。按编号顺序在细节处理前匹配两处边缘的平均色差并羽化。源区超出图像的部分不参与。线性、径向和矩形局部蒙版也可从图层面板选择「在主画布上定位」，点按放置中心。
- 「效果」里的柔光和光晕在细节处理后、局部调色前扩散高光。先调高「黑白混合」的黑白强度，再按原色调整灰阶。黑白混合位于 LUT 后、褪色前。所有新效果默认关闭。iPhone 用工具搜索调整同一组胶片和修复数值，画布拖动、快照与批量导出入口本轮限 Mac。
- `repair.1` 至 `repair.3` 的 `x/y/sourceX/sourceY` 是旋正后裁切前的归一化坐标，左上为原点，默认 0.5。`radius` 为短边的 0.001–0.1，默认 0.015。`opacity` 为 0–1，默认 0。`film.bloom`、`film.halation`、`film.mono` 为 0–100，`film.red/orange/yellow/green/aqua/blue/purple/magenta` 各为 −100 至 100。使用普通 EditPlan 和 `recipe apply` 或 MCP `apply_plan`。

## 组照交付

组照调色的「锁定参数」可按组或单项保留每张的值，数字表示参与同步的项数与候选总数。复核每张差异后再确认。曝光默认各自保留，白平衡、裁切、局部和修复位置不跟随风格同步。

按 ⌘E 选择「批量导出」，或从组照调色打开。选择项目和一个全新文件夹。Mac 创建任务后自动执行，关闭面板可在应用内继续，停止会等待当前照片完成。重启后选「打开任务文件夹」继续未完成项，修复问题后可只重试失败项。任务依赖原项目及原片，移动后需还原路径。隐藏清单含本机路径，分享时只选成片。

## CLI 和 MCP 示例

在含有 a.photoproj、b.photoproj 的目录运行。下列取样只读取已保存的配方。monitor 和 target 用输出坐标，区域宽高与坐标均为 0–1。target 的 axis 可选 hue、sat、lum，delta 为 −200 至 200。whiteBalance 用旋正后的原图坐标，RAW 返回色温与色调，其他输入返回相对冷暖与色调。后两种模式返回的 operations 可连同 assetId、baseRevision、新 requestId 和 schemaVersion 1 组成编辑计划。

```sh
lumasway probe --json --request - <<'JSON'
{"project":"a.photoproj","probe":{"mode":"monitor","regions":[{"x":0.33,"y":0.31,"width":0.02,"height":0.02}]}}
JSON
lumasway probe --json --request - <<'JSON'
{"project":"a.photoproj","probe":{"mode":"target","axis":"sat","delta":-30,"region":{"x":0.33,"y":0.31,"width":0.02,"height":0.02}}}
JSON
lumasway snapshot --confirm --json --request - <<'JSON'
{"action":"name","project":"a.photoproj","revision":0,"name":"Start"}
JSON
lumasway batch-export --confirm --json --request - <<'JSON'
{"action":"create","job":"delivery","projects":["a.photoproj","b.photoproj"],"format":"png","colorSpace":"srgb","maxEdge":1600}
JSON
echo '{"action":"run","job":"delivery"}' | lumasway batch-export --request - --confirm --json
echo '{"action":"status","job":"delivery"}' | lumasway batch-export --request - --json
```

快照支持 list、name、unname 与 restore。恢复要给出目标 revision、当前 baseRevision 和唯一 requestId。任务支持 jpeg、png、[png16 和导出校验](look-tools.zh-CN.md)、webp、tiff16、tiff32，色域 srgb 或 display-p3，JPEG 质量默认 92，省略 maxEdge 保留原尺寸。create 固定已保存版本，run 处理待执行和待核对项，retry 只重试失败项，可用从 0 开始的 index 限定单项。检查 rows 中每项的 status 和 error。任务不覆盖同名文件，也不会重建已标记完成的输出。

MCP 的 probe_photo 直接接收取样对象（含 project 和 probe）。edit_snapshot 和 batch_export 将以上 JSON 放在 request 中，除 list 和 status 外还要在外层设置 confirm 为 true。需要 Apple 解码器时使用 Mac App 内的配套 CLI。
