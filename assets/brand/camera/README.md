# 弄影 · 玻璃相机 / LumaSway · Glass camera

[Mac 成品 / Mac icon](../lumasway-icon.png) · [默认母图 / Light](Camera.png) · [深色母图 / Dark](CameraDark.png) · [iPhone](../../../Apps/iOS/Resources/Assets.xcassets/AppIcon.appiconset) · [验收 / Checks](../../../docs/planning/studio-workspace-verification.md#glass-camera)

<img src="../lumasway-icon.png" width="256" alt="玻璃里的银黑旁轴相机 · Silver and black rangefinder in clear glass">

![iPhone 18 Pro 模拟器主屏幕，从左到右为默认、深色、透明和色调 / Simulator Home Screen, from left to right, Default, Dark, Clear and Tinted](HomeScreen.png)

## 设计取舍 / Design choices

- **相机**　考虑过斜放机身来表现厚度。正面的银黑旁轴让镜头居中，缩小后仍能看出圆形轮廓，玻璃边缘和左上高光负责表现厚度。皮纹、拨轮和红点只需在大图里看清。
- **Camera**　An angled body would show more depth. The front view keeps the lens round and centered at small sizes. The curved reflection and refracted edge give the tile depth. The leather grain, dial and red dot are details for larger sizes.
- **尺寸**　沿用 Mac 的 100/1024 留白，阴影跟随玻璃轮廓。曾考虑为 16 和 32 像素重画简版。直接缩放能保留镜头镀膜的颜色，代价是最小尺寸看不清拨轮。
- **Scale**　The Mac shadow follows the glass with a 100/1024 inset. A separate 16 and 32 px drawing could simplify the controls. Resampling keeps the lens colors consistent at the expense of dial detail.
- **外观**　考虑过整体压暗。单独生成深色母图能让银色顶盖保持明亮，反光细节会略有变化。着色模板取自深色母图的灰阶，和默认、深色图一样由系统裁切。
- **Appearance**　A global darkening pass would dull the silver top plate. A second master keeps it bright with slight variations in the reflections. The tinted template uses its luminance. iOS masks all three opaque squares.

## 导出 / Export

在 macOS 仓库根目录执行。两份 1254 × 1254 透明母图由内置图像生成工具制作。导出只读本地素材。第二条命令重做七项资源并逐字节比对，不写回产品目录。

The built-in image generator produced both transparent 1254 × 1254 masters. Run the [exporter](../../../scripts/render_app_icon.swift) offline from the repository root on macOS. The second command compares all seven files byte for byte without overwriting them.

```sh
swift scripts/render_app_icon.swift
swift scripts/render_app_icon.swift --check
```

<details>
<summary>生成提示词 / Generation prompts</summary>

#### Camera.png

Use case: logo-brand. Create ONE final square 1:1 macOS photo editor app icon asset on genuine transparent alpha. A single crystal-clear liquid glass squircle encapsulates a beautiful miniature vintage analog rangefinder camera. Perfectly front-facing orthographic, upright level, centered, perfectly square outer silhouette, equal small transparent margins on all sides, whole icon visible and filling about 92% of canvas width and height. No rotation.
The subject is large and instantly legible: a minimalist 1960s retro film camera about 77% as wide as the glass tile, satin silver top plate and thin silver base, tactile black pebbled leather body, a tiny coral red dot, one rectangular viewfinder and a knurled shutter dial. A big optically centered circular lens is the hero with a fine silver rim, deep ink black rings and exquisite deep teal, blue and violet coated optical reflections. Simple iconic forms and restrained detail that survive tiny Dock sizes. No lettering, numbers, logos or brand.
Premium liquid glass app icon, water droplet aesthetics, glossy domed surface, softly inflated squircle shape, natural surface tension, thick rounded pure clear glass bevels, realistic optical refraction, delicate Fresnel reflections, subtle chromatic dispersion, soft curved specular highlights on the upper left, luminous glass edges, realistic light caustics, soft ambient contact shadows INSIDE the glass around the camera. Very pale luminous icy blue water-clear glass with a whisper of refracted sky color. Exquisite tactile physically based 3D rendering. The camera is inside the clear glass, visible sharply through the surface. No frosted glass, no heavy blur, no metallic frame around tile, no opaque plastic, no excessive glow, no extra droplets, no sparkles, no other objects, no floor or backdrop, no mockup, no second nested tile.

#### CameraDark.png · input Camera.png

Use case: precise-object-edit. Reproduce this very same app icon as its dark mode counterpart. Change ONLY the color of the light blue background behind the vintage camera within the glass to a very dark midnight navy / inky blue-black, as if the transparent water-clear glass were in front of a dark backdrop. Retain the crystalline see-through bright glossy ice-blue glass bevel and curved white highlights around the outer rim in contrast. Preserve the same silver and black camera, red dot, leather, multicoated teal and purple lens, exact size and position and the existing squircle shape and front view. Keep the same transparent alpha OUTSIDE the squircle, same square 1:1 framing with the same small margins. No text, no logo, no new elements, no extra border, no metallic frame, no frosted or blurred glass, no neon or glow.

</details>
