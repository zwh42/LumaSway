# 从修图教程、对比照片和外部文件制作预设

[English](portable-looks.md) · [Mac 暗房](mac-darkroom.zh-CN.md) · [按拍摄条件选预设](color-grading-first-principles.zh-CN.md#scene-presets) · [验收记录](../planning/photography-skills-verification.md)

## 快速收藏与佳能 CR3 大图预览

**Mac** 在图库侧栏点「快速收藏」旁的更多按钮，新建或选择相册。选中照片按 Q，或在右键菜单选择「加入」。混选时先补齐未收藏项，全部已收藏时再按 Q 会整组移出。大图模式只切换当前一张。点相册名称筛选，点「所有照片」返回。输入搜索文字时不拦截 Q。

**iPhone** 在「继续编辑」下点相册旁的更多按钮切换目标，轻点项目卡片或项目选片详情里的书签。轻点相册名只看收藏，再点一次恢复全部。外部文件夹中的照片需要先导入项目。

相册仅在本机保存，Mac 按图库条目、iPhone 按项目标识记录。重命名、切换和移出不会改变原片、星级、爱心、选片候选或项目历史。至少保留一个相册。移除整个相册前需要确认。不会创建系统照片相册，也不会通过项目副本跨设备同步。

**佳能 CR3** 在文件前 16 MiB 内按像素数选择完整的内嵌 JPEG，最多 4800 万像素。大图不完整时可回退到较小的有效预览。Mac 图库按显示尺寸解码，内嵌路径长边最高 4096 像素。iPhone 选片详情和相机接收大图最高 3072 像素。请在完整 RAW 上确认焦点和成片细节。CLI 的 `match --mode camera` 和 MCP 的 `match_reference` 也用此规则查找参考图。

## 机内直出、胶片与双机校时

- **匹配机内直出**。完整解码 RAW 后，在 Agent 的参考图入口选择本机分析，点「匹配机内直出并预览」。不需要另选照片。弄影在文件前 16 MiB 中查找完整内嵌 JPEG，短边至少 480 像素，上限 4800 万像素。找不到合适的 JPEG 时可手动提供参考图。候选调整使用已保存的 RAW 配方，逐项复核、调整强度后再应用。可撤销。机内裁切、黑白模式和过曝可能使拟合偏离原意。分布误差仅用于比较明暗和颜色，建议检查肤色与高光。
- **四款内置胶片**。Mac 在专业面板的 LUT 区域，iPhone 在「全部工具 → 色彩 → 自定义 LUT」选择「内置胶片 · FilmSim」。Provia Std 适合日常，Classic Chrome 可试街景，Velvia Vivid v2 可试风光，Acros 在满强度下为黑白。初始强度 85%，如花瓣或天空出现偏色请降低强度。选择后色表注册到项目，取消预览不移除已注册的色表。四款独立于 100 套参数预设。感谢 [Sébastien Guyader](https://github.com/sguyader/FilmSim) 的 CC0 原作。弄影重采样为 64³ Hald 表，保留原始 8 位精度限制，未经厂商认证。
- **双机校时**。Mac 在批量导入的分组区或图库无模型选片，iPhone 在选片规则中点「双机校时」。先选基准照片 A，再选另一机型同一时刻的照片 B。核对秒差后对齐，B 所属厂商和机型中有 EXIF 时间的照片一起偏移，仅影响此次选片的顺序和分组。重新配对会替换上次偏移，可点「恢复原时间」。同型号机身无法区分，文件修改时间不参与，原片和 EXIF 不变。

```sh
lumasway match --project raw.photoproj --mode camera --out camera.json --json
lumasway recipe apply --project raw.photoproj --plan camera.json --dry-run --json
lumasway lut import --project raw.photoproj --builtin classic-chrome --json
lumasway ingest regroup --catalog scan.json --clock-anchors photo-00001 photo-00003 --out aligned.json
lumasway ingest regroup --catalog aligned.json --reset-clocks --out restored.json
```

MCP · `match_reference` → `mode: "camera"` (omit `reference`), `import_lut` → `builtin: "provia" | "classic-chrome" | "velvia" | "acros"`, `ingest_regroup_catalog` → `clockAnchors: ["photo-00001","photo-00003"]` or `[]`. The returned `clockOffsetMs` is in milliseconds. Set `look.lut` with the registered SHA-256 and `strength` from 0 to 1. [Credits · 致谢](../../THIRD_PARTY_NOTICES).

## 选片时先看原片

在 Mac 的大图预览或暗房左下角点**拍摄信息**。可以核对机身、镜头、焦距、光圈、快门、ISO、曝光补偿、测光模式、白平衡、闪光灯及拍摄时间。批量选片时按 **I** 查看信息，按 **F** 切换对焦与检测标记。

打开**显示相机对焦点**，方框标出相机记录的位置。连拍中先比对焦点是否落在眼睛附近，再放大看睫毛是否清楚。相机可能在对焦后重新构图，也可能因快门过慢而模糊。批量选片里的圆圈和虚线框来自眼睛与主体检测，EXIF 的主体区域也单独列出。

读取支持部分 [Sony FocusLocation](https://exiftool.sourceforge.net/TagNames/Sony.html)、[Nikon AFInfo2](https://exiftool.sourceforge.net/TagNames/Nikon.html#AFInfo2V0400)（0400/0401）和 [Fujifilm FocusPixel](https://exiftool.sourceforge.net/TagNames/FujiFilm.html) 记录。机型、固件和导出软件都会影响可读字段。缺少可信坐标时不画相机对焦框，优先尝试相机原文件。

## 摄影技能与批量预设

在支持 Agent 的版本中，打开照片，选 **Agent → 摄影技能**。先看步骤和来源，选 **加入草稿**。例如选「电影配色」，再补一句「保留路灯的暖色」。切换或移除技能会保留另起一行的补充要求。已手改的模板按个人文字保留。添加技能不会改变照片、勾选附件或发送请求。选「参考图追色」后另选参考成片，选「组照基准」只为当前照片建议可复用的调整。发送前核对模型与附件，预览后再决定应用或丢弃。

Mac 打开 **⌘3 → 预设**，iPhone 打开 **风格 → 导入风格**。单选时预览，多选只存入本机风格库，重复文件只保留一份。选择解压后的独立文件，不能直接打开整个 ZIP 或 manifest.json。M01–M16「户外光影」与 N01–N16「城市微光」是独立创作的 32 套预设。社区文件由用户在本机导入，未随产品分发。

```sh
lumasway preset list --json | jq '.result.photoSkills[] | {id,title,prompt,reference}'
lumasway preset import --project scene.photoproj --file street.rrpreset --strength 0.5 --dry-run --json
```

MCP 用 `list_presets` 读取 `photoSkills`，用 `import_preset` 预览转换。先核对 `creator`、`skipped` 与 `warnings`。

## 现有风格从哪里来

按 **⌘3** 打开预设，按类别筛选或搜索。100 套内置配方分为 INS 风、摄影师、胶片、电影、日系、风光、人像、旅行、街头建筑、美食静物、夜景、单色、户外光影和城市微光。点预设的信息按钮看参考出处。[调色知识库](../../knowledge/grading-styles.json)记录每套的场景、注意事项和参数。公开教程、摄影社区与作品用于研究光线和色彩，参数由弄影独立编写。补充的参考链接不能证明原作者用了相同数值，也不代表其授权分发预设文件。

- **雨窗街景**参考 [500px 雨天摄影练习](https://iso.500px.com/10-rainy-day-photo-tricks/)。高光 −26 保留亮点层次，纹理 +17 强调雨滴。如果远景的电线也变得扎眼，先回调纹理。
- **反转负冲**参考 [Fuji X Weekly 的交叉冲洗示例](https://fujixweekly.com/2018/10/15/my-fujifilm-x100f-cross-process-film-simulation-recipe/)。绿通道曲线抬起暗部，蓝通道曲线压低亮部，让反光偏琥珀色。如果人物肤色偏绿，可先减小整体强度。

## 从另一张照片匹配风格

在 Mac 暗房打开目标照片，按 **⌘L**，选**参考图对色**。拖入一张本地 JPEG 或 PNG，构图和场景都可以不同。如果已经在分析面板选了参考图，也可以从文件名旁的按钮进入。

想保留当前曝光，选**色彩**。只想借鉴明暗关系，选**影调**。默认的**色彩和影调**同时拟合两者。可勾选**减小近似肤色区域的偏色**，限制采样中近似肤色的颜色变化。该选项不识别人脸。点**本机拆解并预览**，逐项检查参数、调节强度，再选择应用或存为预设。

引擎在当前配方基础上比较 OKLab 亮度分位和分区色彩。分布差距下降表示两张照片的统计特征更相似。不同场景中的物体比例也会影响分数，请检查肤色和中性色。若没有改善，项目保持原样，CLI 和 MCP 返回 `plan: null`。

```sh
lumasway match --project street.photoproj --reference film.jpg --mode full --strength 1 --protect-skin --lang zh --out match.json --json
```

MCP 工具 `match_reference` 接受 `project`、`reference`、`mode`（`color`、`tone` 或默认的 `full`）、`strength`（0 到 1，默认 1）、`protectSkin`（默认关闭）和 `lang`。生成候选不会提交修改。文件中的目标值已经包含指定强度，应用时无需再次缩放。

## 把教程或两张照片变成可调参数

先打开**要应用风格的目标照片**，按 **⌘L** 打开机器人图标的 Agent。下面两种本地拆解都可以离线进行。

| 手头的资料 | 在 Agent 中怎么做 | 怎样判读结果 |
| --- | --- | --- |
| 一张照片的两个版本 | 选**修前修后**，将同一张照片的两个版本分别拖入对应框。选择构图一致、没有拼图边框和文字遮挡的版本。 | 引擎比较同位置的采样颜色，尝试曝光、明暗、色彩、HSL 和 RGB 曲线。拟合误差越小，候选在这对图上越接近修后效果。 |
| 教程中的文字 | 选**文字教程**，将步骤分行或用逗号分开。如“曝光 +0.3 EV，高光 -25，提亮阴影，橙色饱和度 -12”。 | 明确数字会直接转成目标值，只有方向的步骤会标为估算。同一参数重复时采用最后一次，遇到无法识别的内容会跳过该段余文并提示。 |

修前修后建议用两张 JPEG 或 PNG。内核也可读取 TIFF、WebP、BMP 和 QOI。每张短边至少 24 像素，最大 4800 万像素、96 MiB，两张图的宽高比差异不超过约 1.5%。构图不一致、缺少可比细节或调整带来的改善太小时，可能无法生成候选。只能估计全局效果，原作者的步骤顺序、局部蒙版和修饰细节无法唯一还原。RAW 的绝对白平衡需手动复核。只有一张参考图或两图内容不同，可用[参考图仿色练习](color-grading-first-principles.zh-CN.md#reference-grading)。

本地教程解析支持中英文，最多 16 KiB UTF-8 文本。只有“电影感更强”之类的主观描述时，可以点**交给 AI 解读**。对本地结果点**AI 细化**会把估算摘要与所选参数放进输入框，两张参考图留在本机。两种操作都先生成草稿，默认关闭当前照片预览的发送选项。检查内容与所选服务后再发送。

1. 点**本机拆解并预览**。在候选中检查每一项操作，关闭不合适的项，调整整体强度。满强度时数值覆盖对应控件，例如已有曝光 +0.2 EV，教程给出 +0.3 EV，最终为 +0.3 EV。没有涉及的参数保持原值。
2. 要复用这次效果，点**存为预设**并命名，以后在**我的预设**里选用。保存的是启用项在当前强度下的实际数值和曲线。参考照片、教程原文、裁切、EXIF、项目 LUT 和蒙版不随这个预设保存。
3. 点**应用**写入一条历史记录。在已应用的调整项旁点**手动微调**，可打开对应控件。用 **⌘4** 调 HSL 或分级、**⌘5** 调曲线，按 **⌘Z** 撤销。换图后先看预览，部分白平衡控件只适用于 RAW 或已渲染的图像。

## 从 Lightroom、Photoshop 等软件导入

在 **⌘3** 的导入区选择**预设**、**LUT** 或**蒙版**。两个 PNG 入口用途不同，彩色查找表走 LUT，灰度覆盖图走蒙版。

| 文件 | 可转换或应用的内容 | 限制 |
| --- | --- | --- |
| Lightroom / Camera Raw [XMP](https://developer.adobe.com/xmp/docs/xmp-namespaces/crs/) | 普通显影预设或边车文件中的兼容全局调整，如曝光、明暗、白平衡、HSL、分级、细节和点曲线 | 不重建[自适应蒙版](https://helpx.adobe.com/lightroom-classic/desktop/process-and-develop-photos/masking.html)、相机配置文件或嵌入式外观。局部参数不会套到全图。 |
| Photoshop [ACV](https://www.adobe.com/devnet-apps/photoshop/fileformatashtml/) | v1、v4 的主曲线和 RGB 分通道曲线，每条 2–19 个点 | 使用弄影的曲线插值。 |
| [RawTherapee PP3](https://github.com/RawTherapee/RawTherapee/tree/ed85e6628fdc7a7ef305cb8c32c7075f70111abf/rtdata/profiles) | 曝光、对比度、饱和度、黑白开关和 RGB 点曲线。主曲线优先取曝光区第一条 Standard、FilmLike 或 SatAndValueBlending 点曲线，缺失时尝试 LCurve。 | 不复现 Lab 运算、胶片混色、黑白通道混合、直方图自动匹配、像素位移或底片反相。 |
| [RapidRAW 社区预设](https://github.com/CyberTimon/RapidRAW-Presets) | 单个 UTF-8 .rrpreset 文件中一套全局调整。读取明暗、HSL、三段分级、四条点曲线、细节、暗角和颗粒，保留有效作者署名。 | 相对冷暖与色调只用于普通图像。跳过嵌入 LUT、外部路径、局部蒙版和裁切。不同软件的参数并非等效。 |
| DCP [ProfileToneCurve](https://exiftool.org/TagNames.pdf#page=18) | 将独立相机配置中的影调曲线近似转换为主曲线，超过 32 个节点会简化。 | 跳过相机矩阵、色相饱和度映射和颜色查找表。无曲线时拒绝导入，线性曲线会复原现有主曲线。 |
| [CUBE、3DL、CSP](https://helpx.adobe.com/photoshop/desktop/save-and-export/export-files-to-different-formats/export-color-lookup-tables.html) 或 [Hald CLUT PNG](https://usage.imagemagick.org/color_mods/#hald-clut) | 独立 1D 表 2–65,536 点，3D 表每边 2–65 点。3DL 支持从零开始的严格递增整数网格，可非等距，[CSP](https://aswf-openrv.readthedocs.io/en/latest/rv-manuals/rv-user-manual/rv-user-manual-chapter-g.html) 用线性预映射，Hald 用不透明的 2–8 级方图。 | 每个文件最多 32 MiB。应匹配显示域色彩空间。无自动 Log 转换，不支持复合 1D + 3D 表。未声明位深的 3DL 按最大值推断，极暗的表可能偏差较大。 |
| 灰度 PNG / TIFF | 单张不透明 8 或 16 位覆盖图。白色应用整套调色，黑色保留原片，灰色混合。可反相。 | 对齐按方向转正、尚未裁切的原片，宽高比允许约 1% 误差。最大 6400 万像素、128 MiB。几何调整作用于混合后的整幅画面。 |

例如，.3dl 文件的输入网格为 `0 64 1024` 时，第一段只覆盖输入范围的 6.25%，第二段覆盖其余部分。各节点偏离均匀位置不超过一个码值时沿用原来的取样方式。含非等距色表的项目请用更新后的版本打开。[验收记录](../planning/3dl-verification.md)

XMP、ACV、PP3、RRPreset 和 DCP 文件各限 2 MiB，XMP 与 PP3 需 UTF-8。请检查转换详情和跳过项，跨软件渲染会有差异。若无兼容全局参数，导入会失败。可从原软件单独导出一张灰度蒙版。每张照片可同时启用一张 LUT 和一张蒙版，蒙版也会影响此前已应用的调色。

App 的本机预设库存放转换后的调整。项目另存 LUT 原文件及去除元数据的标准化蒙版 PNG。导入蒙版或扩展 LUT 格式会将项目升级为格式 2，即使随后丢弃预览，项目资源仍会保留。若要用旧版打开，请先复制项目。分享项目之前检查 LUT 的分发许可。

## 手动校正镜头与透视

Mac 暗房打开**几何 → 镜头与透视**。先用“镜头畸变”扶直弯曲的线条，正值校正桶形，负值校正枕形。再用水平和垂直透视校正汇聚线。三项范围均为 −100 到 +100，按原片方向合并采样，自动放大以避免黑边，然后再旋转和裁切。暗角补偿在调色前以线性光调整四角曝光，范围 ±2 EV，中心不变。四项默认值均为 0。

例如在 CLI 或 MCP 的计划中设置 `{"op":"set","id":"lens.vertical","value":-10}`，其余参数名为 `lens.horizontal`、`lens.distortion` 和 `lens.vignette`。导入 XMP 时，弄影近似转换 [Camera Raw 的手动校正字段](https://exiftool.org/TagNames/XMP.html) `LensManualDistortionAmount`、`PerspectiveHorizontal`、`PerspectiveVertical`，跳过外部镜头配置文件。应用前请检查画面边缘和裁切。

## 跟着样片跑一次 CLI

在仓库根目录开始，确保可直接运行 `lumasway`。示例把[雨街样片](../planning/ios-prototype/rainy-street.jpg)复制到临时目录。先用文字生成修后图，再用原图和修后图估计参数。也可在空目录放好自己的 `before.jpg`，从 `photo-info` 开始。

```sh
work=$(mktemp -d)
cp docs/planning/ios-prototype/rainy-street.jpg "$work/before.jpg"
cd "$work"
lumasway photo-info before.jpg --json
lumasway project create --input before.jpg --project scene.photoproj --json
lumasway preset learn --project scene.photoproj \
  --text '曝光 +0.3 EV，高光 -25，阴影 +18，自然饱和度 +10' \
  --lang zh --out lesson.json --json
lumasway preview --project scene.photoproj --plan lesson.json --out after.png --json
lumasway preset learn --project scene.photoproj --before before.jpg --after after.png \
  --lang zh --out pair.json --json
lumasway preview --project scene.photoproj --plan pair.json --strength 0.7 --out trial.png --json
lumasway recipe apply --project scene.photoproj --plan pair.json --strength 0.7 --dry-run --json
```

- `photo-info` 无需项目。`result.metadata.focusPointNorm` 是按方向转正的原片上从左上角起算的 [x,y]，各在 0–1。`subjectPointNorm` 单列主体位置。样片没有相机对焦点，`timeSource=file-mtime` 表示文件修改时间。报告排除 GPS 和机身序列号。
- 对照 `result.operations` 与 `warnings`。`errorBefore` 和 `errorAfter` 是图对采样点的 sRGB 各通道平均绝对误差，满刻度 255，无法预测另一张照片的效果。
- `preset learn` 不改变项目。一次选用一对照片、`--text`、`--text-file lesson.txt` 或 `--text-file -`（标准输入）。`--out` 在项目包外新建只含操作计划的文件。计划绑定目标照片和版本，换图或版本变化后请重新生成。

检查 `trial.png` 和试算结果，确认后用相同强度提交。

```sh
lumasway recipe apply --project scene.photoproj --plan pair.json --strength 0.7 --json
```

### 试算外部预设

接着在同一目录运行，需 `jq`。CLI 的 `preset import` 默认提交，预览时保留 `--dry-run`。

```sh
cat > light.xmp <<'XMP'
<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
         xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/">
  <rdf:Description crs:Exposure2012="+0.50" crs:Contrast2012="+12"/>
</rdf:RDF>
XMP
lumasway preset import --project scene.photoproj --file light.xmp --strength 0.7 --dry-run --json > conversion.json
jq '.result | {skipped, warnings, changes: .receipt.changes}' conversion.json
jq -e '.result.plan' conversion.json > converted.json
lumasway preview --project scene.photoproj --plan converted.json --strength 0.7 --out converted.png --json
```

### 在项目中登记 LUT 和蒙版并预览

本例用 ImageMagick 的 `magick` 生成 4∶5 的渐变蒙版。已有同名测试文件时可跳过前两行。资源导入会写项目，预览不会提交配方。使用返回的摘要，蒙版的摘要对应标准化后的 PNG。

```sh
printf 'LUT_1D_SIZE 2\n0.03 0 0\n1 0.99 0.90\n' > warm.cube
magick -size 4x5 gradient:white-black -depth 8 -type Grayscale sky.png
lut=$(lumasway lut import --project scene.photoproj --file warm.cube --json | jq -er '.result.sha256')
mask=$(lumasway mask import --project scene.photoproj --file sky.png --json | jq -er '.result.sha256')
lumasway inspect --project scene.photoproj --json |
  jq -e --arg lut "$lut" --arg mask "$mask" '
    .result.project as $p |
    {schemaVersion, assetId:$p.assetId, baseRevision:$p.currentRevision,
     requestId:"warm-sky-1", operations:[
       {op:"set", id:"look.lut", value:{sha256:$lut, strength:0.65}},
       {op:"set", id:"look.mask", value:{sha256:$mask, inverted:false}}
     ]}' > masked.json
lumasway preview --project scene.photoproj --plan masked.json --out masked.png --json
```

用 `lumasway lut list --project scene.photoproj --json` 和 `lumasway mask list --project scene.photoproj --json`查找已登记的资源。将操作改为 `{"op":"reset","id":"look.mask"}` 或 `{"op":"reset","id":"look.lut"}` 可取消应用。蒙版选择在整体强度达到 50% 时切换，渐变程度由灰度图控制。

## 从外部 Agent 调用 MCP

在上面的临时目录运行。每行是一个独立的工具调用。

```sh
lumasway mcp <<'MCP'
{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"photo_info","arguments":{"file":"before.jpg"}}}
{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"learn_preset","arguments":{"project":"scene.photoproj","text":"曝光 +0.3 EV，高光 -25","lang":"zh"}}}
{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"learn_preset","arguments":{"project":"scene.photoproj","before":"before.jpg","after":"after.png"}}}
{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"import_preset","arguments":{"project":"scene.photoproj","file":"light.xmp","strength":0.7,"dryRun":true}}}
MCP
```

读取 `result.structuredContent`。将 `plan` 对象交给 `apply_plan`，配上 `project`、相同的 `strength` 和 `dryRun:true` 可核对变化。MCP 的 `import_preset` 默认试算，直接提交时传入 `dryRun:false`、稳定的 `requestId` 及已审阅计划中的 `baseRevision`。文字也可通过 `textFile` 提供，MCP 标准输入用于协议。资源工具 `import_lut` 和 `import_mask` 接收 `project` 与 `file`，`list_luts` 和 `list_masks` 接收 `project`。
