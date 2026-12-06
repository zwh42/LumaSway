# M0 · RAW 样本索引

这七个文件对应[项目计划第 03 节](project-plan.zh-CN.md#raw)的 macOS 探针。Apple Silicon、macOS 26.6.2（25G83）上，各样本均写出并重开了 16 位 TIFF。该结果只覆盖这些文件和该系统。分机型画质、真实解码路径与 iOS 真机验证仍属于后续任务。

下表取自固定版本的 [LightCraft RAW 样本索引](https://github.com/storytold/lightcraft/blob/84fad67b66816941bd8b35adf86f60ec5155413c/xtask/src/raw_samples.rs)，SHA-256 已与先前实验的本地文件逐一复算。复测时从对应来源获取，核对哈希，并记录 OS、解码器、有效尺寸、方向、图像路径与输出 ICC。样片和输出图未加入仓库。向产品或测试包分发素材前，逐项核对原始授权。

| 样本 | 来源 | SHA-256 |
| :--- | :--- | :--- |
| `arw-sony-a7m4-lossless-m.arw` | [原始来源](https://raw.pixls.us/data/Sony/ILCE-7M4/ILCE-7M4_DSC06675_FullFrame-LossLess-Compressed-Medium.ARW) | `d453005714327addd75bcb99c1c6223173dc92f2a59542d82e6761ef0e0e7571` |
| `cr3-canon-r6m2-craw.cr3` | [原始来源](https://raw.pixls.us/getfile.php/6409/nice/Canon%20-%20EOS%20R6%20Mark%20II%20-%203:2.cr3) | `409eb724212abde94e18fbd3170abf3264951fab13384c36cbf6fb4f22ea4201` |
| `dng-apple-iphone12pro-proraw.dng` | [原始来源](https://raw.pixls.us/data/Apple/iPhone%2012%20Pro/IMG_1361.DNG) | `e91e77a4533ed7cce551d83330676ea5c47dd5e55fb38adda7819366afdbdfc2` |
| `nef-nikon-zf-he.nef` | [原始来源](https://raw.pixls.us/download/data/Nikon/Z%20f/DSC_0043.NEF) | `98d6ca8e6c98048ca7ffed68ccaeda7b2b9f03807f0d320d97d5678db21748c2` |
| `nef-nikon-zf-lossless.nef` | [原始来源](https://raw.pixls.us/download/data/Nikon/Z%20f/DSC_0040.NEF) | `83c82be0be8865d796096dfbcc8ef2abf5af1bd37db44dfad6715070b0c99d15` |
| `orf-olympus-em10iii.orf` | [原始来源](https://raw.pixls.us/getfile.php/1787/nice/Olympus%20-%20E-M10%20Mark%20III%20-%2016bit%20%284:3%29.ORF) | `11d90cbb564ad2c660c7a8d5d81d99c2c018aa27fdec45ed6c461fa5d24f942b` |
| `raf-fuji-xt5-6122.raf` | [原始来源](https://raw.pixls.us/getfile.php/6122/nice/Fujifilm%20-%20X-T5%20-%2014bit%2014bit%20compressed%20%283:2%29.RAF) | `b2a067e7fda16338f15c2532caa12b238b2415dc1c75a96a6d24d3445cfd0ae3` |
