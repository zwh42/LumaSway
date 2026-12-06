# RAW 样本库与开源画质评测基线

本文件与 [fixtures/raw-corpus.json](../../fixtures/raw-corpus.json) 共同维护 LumaSway 的多厂商 CC0 RAW 样本索引与开源画质评测规范。实物照片不进入 Git 仓库，测试时通过 `scripts/fetch_raw_corpus.py` 按需下载并逐一核对 SHA-256。

## 前期 Apple 探针基线（macOS 26.6.2）

在 Apple Silicon、macOS 26.6.2（25G83）上，核心 7 张样本通过 `CIRAWFilter(imageURL:)` 均写出并重开了 16 位 TIFF。LightCraft v0.22.0 对其中 5 张完成纯 Rust 真 RAW 解码，对 Nikon Z f HE 与 Olympus E-M10 Mark III ORF 回退为内嵌预览。这两张样本因此被标记为混合解码回退压力用例。

## 多厂商 CC0 样本清单（来源 raw.pixls.us）

| 层级 | 样本 | 厂商与机型 | 传感器 / 变体 | SHA-256 |
| :--- | :--- | :--- | :--- | :--- |
| core | `arw-sony-a7m4-lossless-m.arw` | Sony α7 IV | Bayer / Lossless M | `d453005714327addd75bcb99c1c6223173dc92f2a59542d82e6761ef0e0e7571` |
| core | `cr3-canon-r6m2-craw.cr3` | Canon EOS R6 Mark II | Bayer / C-RAW | `409eb724212abde94e18fbd3170abf3264951fab13384c36cbf6fb4f22ea4201` |
| core | `dng-apple-iphone12pro-proraw.dng` | Apple iPhone 12 Pro | LinearRaw / ProRAW | `e91e77a4533ed7cce551d83330676ea5c47dd5e55fb38adda7819366afdbdfc2` |
| core | `nef-nikon-zf-lossless.nef` | Nikon Z f | Bayer / Lossless | `83c82be0be8865d796096dfbcc8ef2abf5af1bd37db44dfad6715070b0c99d15` |
| core | `nef-nikon-zf-he.nef` | Nikon Z f | HE（混合回退重点） | `98d6ca8e6c98048ca7ffed68ccaeda7b2b9f03807f0d320d97d5678db21748c2` |
| core | `orf-olympus-em10iii.orf` | Olympus E-M10 Mark III | ORF（混合回退重点） | `11d90cbb564ad2c660c7a8d5d81d99c2c018aa27fdec45ed6c461fa5d24f942b` |
| core | `raf-fuji-xt5-6122.raf` | Fujifilm X-T5 | X-Trans / 14-bit | `b2a067e7fda16338f15c2532caa12b238b2415dc1c75a96a6d24d3445cfd0ae3` |
| extended | `dng-google-pixel8pro-7751.dng` | Google Pixel 8 Pro | Mobile DNG | `45420c595401547cca950ae58d552bc82b32d31ce1d58c082df33004016197f5` |
| extended | `dng-hasselblad-l2d20c-5140.dng` | Hasselblad L2D-20c | Drone DNG | `dbe98cb202f884ff11e0144899613b26d33cf9cddd9f1a62226f4352397f18e4` |
| extended | `dng-dji-fc9287-8041.dng` | DJI FC9287 | Drone DNG | `901b7970f02f7197c782f111363feef02108f75811342d8cc4a2b66757bb7af0` |

## 开源客观评测方法

- **色彩准确度**：内置 **CIEDE2000 ΔE**（在 `lumasway-color` 中实现），配合 ColorChecker Classic 24 色卡与合成色条测试白平衡、色空间转换与 CPU/GPU 一致性。
- **结构与像素保真**：内置 **PSNR** 与 **SSIM**，用于验证编解码无损度、锐化伪影与跨版本画质回归。
- **公开修图数据集对接**：评测脚本支持对 **MIT-Adobe FiveK**（5,000 张多场景 RAW + 5 位专家调色参考）和 **PPR10K**（11,000+ 人像 RAW + 肤色保护基准）运行批量离线配方评估，统计平均 ΔE、SSIM 与过曝率。
