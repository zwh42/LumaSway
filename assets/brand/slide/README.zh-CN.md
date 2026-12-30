# 弄影 · 暮蓝反转片

[English](README.md) · [现用相机图标](../camera/README.md) · [默认母图](Dusk.png) · [深色母图](DuskDark.png)

![暮蓝初稿和定稿、Mac Dock、iPhone 默认与三种自定义外观](Proof.png)

一片石墨蓝的反转片里，远山遮住暖白色太阳的下缘。前景山脊从左向右落下，后面留一线山谷的亮色。哑光珊瑚色短标放在画窗外，右下角三道刻纹只在大尺寸显现。

独立复核比较了四张实装稿。最终保留大画窗和低饱和灰蓝色，取消短标上的凸起高光。Dock 里两侧片框各留约两像素。下面是 1× 显示器的原始截屏裁片，左边为暮蓝初稿，右边为定稿。

![实拍 Dock 裁片](Dock.png)

## 历史构建（提交 `7dd0b88`）

两份 1254 × 1254 原图由内置图像生成工具根据反转片参考稿制作。构建只读取本地文件。在 macOS 仓库根目录运行以下命令。第二条命令重做七项资源并逐字节核对，不写回产品目录。

```sh
swift scripts/render_app_icon.swift
swift scripts/render_app_icon.swift --check
```

- [导出脚本](../../../scripts/render_app_icon.swift)用 sRGB 直接采样到最终尺寸。Mac 的 [ICNS](../../../Apps/Mac/Resources/AppIcon.icns) 包含十档资源。16 和 32 像素档单独绘制，短标和画窗之间保留一行。1024 像素档与品牌图相同，128 像素档与[文档图标](../../../docs/guides/assets/studio/icon-128.png)相同。
- [iPhone 资源](../../../Apps/iOS/Resources/Assets.xcassets/AppIcon.appiconset)包含默认、深色与灰阶模板。三张均为不透明的 1024 × 1024 正方形，由系统裁切和着色。[支持页图标](../../../Apps/iOS/Release/site/favicon.png)为 64 像素。

## 2026-12-27 校验

macOS 26.7.3，Apple 芯片，Xcode 27.3。用两份临时应用在系统 Dock 并排检查，两种底色均未固定图标。右图为实际安装弄影后的 iPhone 18 Pro 模拟器主屏幕，iOS 27.2。检查了深浅壁纸、深色、透明与灰阶色调。未使用实体 iPhone。图中的局部截屏已放大。

在母图中央取相同区域，宽度从 9% 到 91%，高度从 26% 到 74%。按 8 位 RGB 中 R ≥ 160 且 G、B 均低于 R 的 60% 计数。红色参考图有 399,774 个像素命中，定稿两张各 616,800 个采样像素均未命中。此项只检查偏红区域，不衡量整体色彩质量。

用 `iconutil` 回读十档图标，检查了 iPhone 资源的尺寸、通道与不透明度。支持站本地预览七项 HTTP 检查通过。图标属于系统外观和发行资源，不改变配方、渲染顺序、CLI 或 MCP。
