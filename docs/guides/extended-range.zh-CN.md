# 高光滚降与线性浮点 TIFF 导出

[English](extended-range.md) · [返回首页](../../README.zh-CN.md)

在 Mac 暗房的专业模式中展开光线调整，找到「高光滚降」。拍摄云层、灯光等亮部层次丰富的场景时，可以先调曝光，再增加滚降，让高光更平滑地过渡到白色。解码前已彻底裁掉的细节无法恢复。

配方参数 `light.rolloff` 的范围为 0–100%，步长为 1%。零值保留原有 SDR 显示方式，场景参考输入继续使用 Filmic。调至 100% 时，输出线性 RGB 中最大的通道值从 0.45 开始平滑压缩，三通道按相同比例缩放。中间值混合两种显示结果。这一步在局部调整后、HSL 前执行。

例如，可在配方计划中加入以下操作，校验后应用。

```json
{"op":"set","id":"light.rolloff","value":60}
```

## 导出线性母版

在 Mac 导出窗口中选择「TIFF 32」。使用 CLI 时可运行以下命令。

```sh
lumasway export --project sunset.photoproj --out master.tif --format tiff32 --color-space display-p3 --json
```

MCP 工具 `export_image` 接受同样的设置。

```json
{"project":"sunset.photoproj","out":"master.tif","format":"tiff32","colorSpace":"display-p3"}
```

母版每通道使用 32 位浮点值，嵌入采用 sRGB 或 Display P3 原色的线性 ICC 配置。数值 1 代表漫反射白。导出 TIFF 32 时，渲染器单独保存超过白点的亮度增益，完成有界调色后，在几何变换和缩放之前在线性光下恢复增益。滚降为零时保留这些增益，调至 100% 时，超过 1 的峰值平滑趋近于 16。负通道值裁至零。

导出缩略图显示 SDR。请用支持浮点数据的编辑器或查看器检查大于 1 的数值。文件不含增益图，也没有使用 PQ 编码。交付常规 SDR 成片时可选择 TIFF 16 或 JPEG。

## macOS 15 及以上系统的 JPEG 和 HEIC 增益图

在导出格式中选择「JPEG · HDR 增益图」或「HEIC · HDR 增益图」。两种格式都带有供普通屏幕查看的 SDR 底图。应用会在临时目录渲染 16 位 SDR 底图和线性浮点母版，再用 Core Image 编码 RGB 增益图。请为这两份临时 TIFF 和最终文件预留空间，两份 TIFF 合计约每像素 18 字节。

写入目标位置前，弄影会检查增益图辅助数据，重新展开 HDR 图像，核对尺寸以及线性峰值是否超过 1.01。高光余量不足时会报告错误，不会自行改存普通 SDR 文件。拍摄时已经丢失的细节无法恢复。

使用 Mac 版 CLI 时，保留同目录中的 `lumasway-hdr` 程序。可用 `doctor --json` 查看 `gainMapFormats`。缺少编码器时可选 `tiff32`。App Store 版本在应用内直接编码。

```sh
lumasway export --project sunset.photoproj --out sunset.jpg --format jpeg-hdr --color-space display-p3 --quality 92 --json
```

使用 MCP 工具 `export_image` 导出增益图时，请选择不存在的新文件。成功结果包含 `gainMapVerified: true`。

```json
{"project":"sunset.photoproj","out":"sunset.heic","format":"heic-hdr","colorSpace":"display-p3","quality":92}
```


## 检查已保存的 EDR 高光

点击 Mac 画布下方的打印机按钮，选择「检查已保存版本的 EDR 高光」。窗口根据当前屏幕的实际支持和可用余量显示最长边 1440 像素的浮点 Display P3 预览。此处只读取已保存版本，主画布和待应用配方仍用 SDR 预览。屏幕不支持 EDR 时，可改用线性浮点 TIFF 检查数值。
