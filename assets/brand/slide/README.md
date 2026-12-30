# LumaSway · Dusk

[简体中文](README.zh-CN.md) · [Current camera icon](../camera/README.md) · [Default artwork](Dusk.png) · [Dark artwork](DuskDark.png)

![The original and revised slide, Dock captures, iPhone Home Screen, dark, clear and tinted icons](Proof.png)

A graphite slide holds two overlapping mountain ridges. The farther ridge cuts across the lower edge of the ivory sun. A sliver of light in the valley separates the hills at small sizes. A matte coral index sits outside the picture. Three quiet grooves become visible at larger sizes.

An independent review compared four installed designs. The final icon keeps the wide window, muted blue sky and roughly two pixels of side material in the Dock. The metallic highlight on the index gave way to a flat printed finish. This is the original 1× Dock crop with the earlier blue-hour study on the left and Dusk on the right.

![Original Dock crop](Dock.png)

## Historical build (commit `7dd0b88`)

The built-in image generator produced the two 1254 × 1254 masters from a slide reference. Builds use only the local files. From the repository root on macOS, run the following commands. The second regenerates and compares all seven outputs byte for byte without changing the product files.

```sh
swift scripts/render_app_icon.swift
swift scripts/render_app_icon.swift --check
```

- The [exporter](../../../scripts/render_app_icon.swift) resamples directly to each output size in sRGB. The Mac [ICNS](../../../Apps/Mac/Resources/AppIcon.icns) contains ten entries. Separate 16 and 32 px drawings keep one row between the dash and image. The 1024 px entry matches the brand image. The 128 px entry matches the [guide icon](../../../docs/guides/assets/studio/icon-128.png).
- The [iPhone app icon set](../../../Apps/iOS/Resources/Assets.xcassets/AppIcon.appiconset) has a default image, a darker companion and a grayscale template. All three are opaque, unmasked 1024 × 1024 squares. The [support site icon](../../../Apps/iOS/Release/site/favicon.png) is 64 px.

## Checks on December 27, 2026

Apple silicon, macOS 26.7.3, Xcode 27.3. Temporary apps displayed both icons in the system Dock over two backgrounds. Neither was pinned. The sheet shows the installed LumaSway app on an iPhone 18 Pro simulator running iOS 27.2. Checks covered both wallpapers and the Dark, Clear and grayscale Tinted styles. The crops are enlarged. No physical iPhone was used.

Each source was sampled over the same central region spanning 9–91% of the width and 26–74% of the height. In 8-bit RGB, 399,774 of 616,800 pixels in the red reference had R ≥ 160 with both G and B under 60% of R. Neither final master had any. This check detects prominent red pixels only.

All ten Mac entries were unpacked with `iconutil`. The three mobile squares passed dimension, channel and opacity checks. All seven local support site HTTP checks passed. This identity update leaves recipe semantics, rendering order, CLI and MCP behavior unchanged.
