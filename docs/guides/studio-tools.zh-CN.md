# 从选片到交付

[English](studio-tools.md) · [Mac 暗房](mac-darkroom.zh-CN.md) · [本地评测](studio-benchmark.zh-CN.md)

## 筛选和比较

### 无模型选片与分类

在图库按 ⇧⌘I 进入选片，等待当前范围的分析结束，点大图工具栏的清单按钮。也可以在「存储卡与文件夹导入」的筛选菜单旁打开清单。无需开启 Apple Vision。图库只分析当前筛选中的可用照片，离线照片不会被自动选中。导入前的清单以本次扫描为范围。

1. 设定总张数与每组上限。图库爱心或导入前的保留片默认锁定，待删除或跳过的照片默认排除。锁定优先于筛选条件。超过配额时先解锁或增加名额。关闭清单不会改标记。
2. 在「分类」叠加条件，例如竖幅和偏暖。可在本机保存一组分类条件，不保存路径或照片编号。「细节」可选择从左上开始的 4×4 画面区域。窄景深下，把注意力放在你想保留的细节上。
3. 在「分类浏览」锁定或排除单张，在「候选」替换备选。查看「相似画面」的两张缩略图、对应位置细节和变化区。指纹相似度高也可能只是配色接近。点击缩略图会关闭清单并打开该照片。
4. 「拍摄序列」列出需要一起看的画面。系统不自动从包围、疑似全景、焦点堆栈和延时序列里抽取单张。可手动锁定。低纹理、缺预览、缺新版测量时检查「证据不足」。因此结果可能少于目标。
5. 图库选「在网格选中」只改变临时选择。导入前选「仅显示候选」会切换到网格，打开筛选菜单可退出。导入范围依然由用户确认，筛选不会替你打星、加爱心、复制或删除。

```sh
lumasway ingest scan --source ./shoot --find-duplicates --out scan.json --json
lumasway ingest review --catalog scan.json --limit 30 --per-group 2 --json
lumasway ingest review --catalog scan.json --tag portrait --tag warm --cell 5 --limit 9 --json
```

扫描后可断开原片。旧目录和 `--fast` 缺少局部测量，需完整重扫才能得到全部结果。MCP 调用 `ingest_review_catalog`，传入 `catalog` 对象以及可选的 `options`。例如 `{"limit":9,"perGroup":2,"tags":["portrait","warm"],"cell":5}`。用 `locked` 和 `excluded` 数组传本次扫描的 ID，对应可重复的 CLI 参数 `--lock` 和 `--exclude`。编号只适用于该目录。输出见[算法与验收](../planning/batch-import-culling-design.zh-CN.md#shoot-review)。

### 元数据与并排比较

在 Mac 图库展开筛选项，按相机、镜头、焦距、光圈、快门、ISO、拍摄日和画幅方向组合选择。同一项内满足一个值即可，不同项必须同时满足。数字表示保留其他条件时可用的照片数。没有对应 EXIF 的照片不参与该项匹配。搜索可组合文件名、文件夹和已识别题材，例如「街拍 35mm」。开启 Apple Vision 后，题材来自本机分类索引，未分析的照片没有此项标签。

按住 ⌘ 选择 2 至 4 张照片，点击网格底部的比较按钮。放大和拖动会同步改变各张照片的查看区域。这里比较原片预览，确认细节时请区分内嵌 JPEG 和完整 RAW 解码。关闭比较不会改动评分、已选状态或配方。图库最多并发解码两张缩略图，大图优先于网格，邻片预取排在最后。

命令行可从已有目录筛选，不需要重新读取存储卡。先不带条件运行以查看可用值，再添加条件。MCP 的 `ingest_filter_catalog` 接受目录对象和字符串数组 `filters`。自动化入口只处理目录中的元数据，Mac 图库还可读取其私有题材索引。

```sh
lumasway ingest scan --source ./photos --out scan.json --json
lumasway ingest filter --catalog scan.json --json
lumasway ingest filter --catalog scan.json --filter 'iso=200' --filter 'orientation=竖幅' --json
```

导入时，评级和色标会合并进已有 XMP。未提供的评级、色标及第三方描述仍保留。同名 RAW 和 JPEG 使用带原扩展名的独立名称，例如 `A.ARW.xmp`。超过 16 MiB、非 UTF-8、结构有歧义或检测到外部修改时，检查导入报告的 `errors`。照片复制和 XMP 写入分别报告。要完全禁用写入，使用 `--no-xmp` 或关闭 Mac 导入窗口中的 XMP 选项。

## 调色与局部调整

按 ⇧⌘K 或选择「帮助 → 查找暗房工具」。输入「曝光」、英文关键词或参数 ID。打开照片并结束未决预览后，可直接跳到对应面板。

1. 在 Agent 中选[参考图对色](portable-looks.zh-CN.md)，选择色彩、影调或两者。先看候选和逐项变化，再应用。肤色保护通过暖色样本估计，需人工核对。明确说「只把曝光提高 0.3 EV」或「不要改变白平衡」可限定被识别的参数。对参数的限制不能保证物体的外观不变。
2. 在颜色面板（⌘4）选择「点颜色」的一个位置并取色。取样基于 HSL 之后、点颜色和分级之前的画面。调整色相、彩度和明度范围，再调偏移。最多三个取样点。色彩值使用 sRGB 0–255，色相以度为单位。低彩度保护会减弱接近灰色区域的变化。
3. 在专业模式的「蒙版与局部调整」启用一层。选择线性、径向、矩形、亮度或色相，把第二个选区相加、减去或相交，分别调整羽化与反相。灰度预览中白色表示选中，预览显示合成选区，忽略图层开关和不透明度。最多三层，每层独立控制曝光、暖度、饱和度和不透明度。坐标相对方向已校正、尚未裁切的原片。
4. 在预设面板使用本机 Vision 生成主体或人物选区。可用画笔和橡皮擦修整，也可以直接从空白蒙版开始。确认前可撤销最近 12 笔。应用或保存 PNG 后保留最长边 1600 像素的灰度图，重开后只能撤销整项编辑。它使用现有的整体调整蒙版 `look.mask`，不是新增的第 4 层。CLI 和 MCP 可用 `mask import` 和 `import_mask` 导入已保存的灰度图，重现项目无需再次运行 Vision。
5. 用镜头工具调整边缘曝光（±2 EV）、畸变、水平和垂直透视（±100%）。核对画面边缘，再做旋转与裁切。部分 XMP 手动校正仅近似转换，不能据此断定镜头型号已经匹配。
6. 画布底栏的打印机按钮可打开软打样。选择通用 CMYK、sRGB、Display P3 或本地 ICC/ICM（不超过 32 MiB），再比较相对色度、绝对色度和感知意图。洋红色可提示超色域。各渲染意图统一用相对色度估计风险，任一 8 位通道往返偏差超过 16 级时会用洋红色提示可能的色域损失。该功能只模拟当前 8 位 sRGB 预览，不改变取色、直方图、配方和导出。高光输出另见[浮点 TIFF](extended-range.zh-CN.md)。

## 复用配方

下面是 EditPlan 的 `operations` 数组。把它放入当前项目对应的计划，再用 `preview` 或 MCP 的 `apply_plan`（`dryRun: true`）检查。完整范围见 `lumasway schema --json`。

```json
[
  {"op":"set","id":"local.1.enabled","value":1},
  {"op":"set","id":"local.1.a.kind","value":4},
  {"op":"set","id":"local.1.a.stretch","value":1.2},
  {"op":"set","id":"local.1.a.angle","value":12},
  {"op":"set","id":"local.1.a.radius","value":0.35},
  {"op":"set","id":"local.1.exposure","value":0.4},
  {"op":"set","id":"point.1.chroma","value":-20},
  {"op":"set","id":"lens.vertical","value":8},
  {"op":"set","id":"frame.style","value":2},
  {"op":"set","id":"frame.inset","value":5},
  {"op":"set","id":"frame.tone","value":25}
]
```

这里在中央矩形选区提亮 0.4 EV，降低默认红色取样点的彩度并校正垂直透视。调色内核依次执行边缘曝光与全局光线、细节、局部调整、显示变换、HSL、点颜色、分级、曲线、LUT、效果、整体调整蒙版和几何处理。Mac 可选用 [GPU 细节计算](../planning/gpu-detail-verification.md)。默认使用 CPU。

可用 `lumasway mask preview --project scene.photoproj --slot 1 --out selection.png --json` 导出选区，或调用 MCP 的 `preview_local_mask`。16 位灰度 PNG 默认最长边 384，`--max-edge` 可设 1–8000。目标文件必须是项目外的新文件。Mac 使用交互预览图，CLI 使用完整解码，细小边缘可能存在差异。仅有平台解码器能打开的项目需在对应平台操作。


矩形的 `kind` 为 4，径向为 1。两者均可设 `stretch`（0.1–3，默认 1），按归一化坐标缩放高度后顺时针旋转 `angle`（−180° 至 180°）。示例最后加入浅灰方框。按顺序，`frame.style` 的整数 0–7 对应关闭、等宽、1:1、4:5、5:4、9:16、2:1、16:9。`frame.inset` 是最窄边距占输出短边的百分比（0–30），`frame.tone` 从白到黑（0–100）。三项默认 0。相框与最终缩放合并处理，带框画布上限为 1.28 亿像素。

[按图检索、构图评片与组照调色](series-review.zh-CN.md) · `ingest review --reference-id` · `analyze` · `series`
