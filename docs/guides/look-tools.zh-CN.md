# 把调色带到下一张照片

[English](look-tools.md) · [导入色表与蒙版](portable-looks.zh-CN.md) · [验收](../planning/look-tools-verification.md)

以《雨后街角》为例。想保留暖墙的原色，同时让其他区域偏冷，可以先在蒙版里选中墙，再调冷暖。要把同一套风格交给另一款软件，则单独导出色表。两种操作都保留原片。

## 用取色和画笔保护一片区域

1. 在 Mac 的预设与导入面板选择「手绘」，或在 iPhone 的「创建蒙版」中选择「手绘」。有已应用蒙版时可选「续绘」，从当前实际覆盖范围继续。反相会计入起始覆盖范围。
2. 选「保护取色（替换）」，点一下原片上的墙。它用取样点附近的颜色估计范围，从该点向相邻像素扩展。隔着一条深色门框的同色墙面可能需要再取一次。容差越大，越容易选中邻近色。滑块只影响下一笔或下一次取色。
3. **白色应用全部调色，黑色保留原片。** 保护取色会把相连的近似色变黑，其他区域变白。要继续保护另一片区域，用「取色减去」。相加取较大值，相交取较小值。用画笔补白，用擦除补黑。羽化控制边缘过渡宽度。Mac 可开关叠加，iPhone 可只看蒙版。
4. 应用前可撤销最近 12 笔或复原。Mac 可另存灰度 PNG。iPhone 点「预览」后确认应用。应用会把新灰度图存进项目，配方通过摘要引用它。重开项目可以续绘或回退历史，单笔轨迹不入项目。

**人像。** 「人物」包含身体与衣物。「面部」将本机 Vision 的人物区域与脸部轮廓相交，向内羽化并避开眉、眼和嘴唇。可在此基础上用取色相交、画笔或橡皮调整。要保留面部颜色，可反相面部蒙版。侧脸、遮挡、反光和小脸都可能导致漏选。请检查发际线和眼镜。识别失败可改用手绘。只有主动选用主体、人物或面部才会为这项编辑调用 Vision。重放蒙版与普通取色均不需要模型。

选区基于旋正后、裁切前的原片，工作图长边最多 1600 像素，覆盖精度 8 位。续绘高精度蒙版时请保留原始蒙版。单张照片只有一张整体调色蒙版，作用包括已应用的调整。几何变换和相框仍在其后处理。只想局部调整曝光、暖度或饱和度时，可用[局部图层](studio-tools.zh-CN.md)。

## 在原尺寸检查细节

在专业模式的细节面板或 iPhone 工具搜索中找到「多尺度降噪」和「中频纹理」。前者取 0–100，抑制两个尺度的微弱亮度起伏。后者取 −100 至 100，负值柔化、正值加强中等尺度的质感。两项默认 0。可从降噪 25、纹理 −10 起步，在 100% 下比较文字边缘与暗部噪点。它们在修复后、常规细节处理前由 CPU 执行。工作图和原尺寸的纹理尺度不同。

首次提交非零值后，项目格式升至 3，撤销后仍保留此版本以便重做。旧版应用可能只能只读打开，无法还原新细节效果。

## 导出外观或成片

在 Mac 按 ⌘E 或打开 iPhone 导出面板。照片与 LUT 都从已保存版本生成。有方案或草稿时，先核对两张预览。要将当前调整带入文件，选应用并继续。若只导出已保存版本，方案仍可继续编辑。

- **导出 LUT** 使用非线性 sRGB D65 输入和输出。17³ 文件较小，33³ 为默认，65³ 采样更密。只包括 HSL、点颜色、色彩分级、曲线、已有 LUT、黑白混合与褪色。检查包含与忽略列表。曝光、白平衡、降噪、局部蒙版、暗角、颗粒和裁切等不会写入。没有可用调整时会得到恒等表。蒙版以内的全局风格会按全图处理。
- **避免重复调色。** 原色表的强度和本次导出强度均已计入。请在新照片上按 100% 使用，避免再套原配方。报告用 2744 个 RGB 样本比较原变换与重新读取的色表，展示平均和最大 ΔE00。它只衡量所选变换的插值误差。切换到 P3、Log 或 HDR 管线前需核对颜色空间。
- **PNG 16** 保留每通道 16 位，支持 sRGB 和 Display P3。普通 PNG 仍为 8 位。保存线性超白数据请选 [TIFF 32](extended-range.zh-CN.md)。

| 校验档位 | 保存前的检查 |
| --- | --- |
| 快速 | 文件非空，格式和尺寸正确 |
| 标准（默认） | 加查通道位深、ICC、方向和配方指定的 EXIF |
| 严格 | 完整解码。无损格式逐通道比较编码前的目标值。JPEG 报告归一化平均绝对误差，不设统一画质阈值。耗时和内存会增加。 |

校验失败不会用临时文件替换目标。HDR 增益图使用独立的系统校验。Mac 批量导出支持相同三档。默认不复制原片 GPS。

## CLI 和 MCP

以下命令假设已有 scene.photoproj，目标文件尚不存在。先创建选区，查看后导入。导入仅登记资源。用返回的摘要设置 [look.mask](portable-looks.zh-CN.md)，再提交细节参数。色表和成片可独立导出。

```sh
lumasway mask create --request - --json <<'JSON'
{"project":"scene.photoproj","out":"wall.png","marks":[
  {"tool":"sample","point":[0.32,0.49],"tolerance":0.28,"blend":"protect"},
  {"tool":"brush","points":[[0.1,0.1],[0.3,0.2]],"radius":0.05,"feather":0.8,"blend":"add"}
]}
JSON
lumasway mask import --project scene.photoproj --file wall.png --json
lumasway lut export --project scene.photoproj --size 33 --strength 0.5 --out street.cube --json
lumasway export --project scene.photoproj --format png16 --verification strict --color-space display-p3 --out street.png --json
```

```json
[
  {"op":"set","id":"detail.waveletDenoise","value":42},
  {"op":"set","id":"detail.bandTexture","value":-20},
  {"op":"set","id":"effects.fade","value":14}
]
```

MCP 的 `create_mask`、`import_mask`、`export_lut`、`export_image` 直接接收相同字段，色域用 `colorSpace`。批量任务创建时传 `verification`，取 `quick`、`standard` 或 `strict`。坐标从左上角起算，x、y、容差和羽化均为 0–1，半径为短边比例。混合方式为 `add`、`subtract`、`intersect`、`protect`。起点 `base` 默认为 `blank`，也可用 `current`。`subject`、`people` 和 `face` 需 Mac 安装包内的 CLI 和同目录的 `lumasway-portrait`。其他平台可导入已生成的灰度 PNG。命令输出用 16 位容器存放 8 位覆盖值。
