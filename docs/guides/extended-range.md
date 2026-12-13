# Highlight roll-off and linear TIFF export

[简体中文](extended-range.zh-CN.md) · [Home](../../README.md)

In the Mac darkroom, open **Pro → Light → Highlight roll-off**. Increase this value when bright clouds or lamps lose separation. Exposure sets how much light reaches the display transform. Roll-off changes the way the brightest values approach white. It cannot restore detail that was clipped before decoding.

The recipe control `light.rolloff` accepts 0–100 percent in steps of one. Zero keeps the original SDR rendering, including Filmic for scene-referred input. At 100%, the SDR shoulder begins at a peak channel of 0.45 in linear output RGB. It scales the three channels together to retain their ratios. Intermediate settings blend the two display transforms. This runs after local adjustments and before HSL.

For example, use this operation in an edit plan and validate it before applying.

```json
{"op":"set","id":"light.rolloff","value":60}
```

## Export a linear master

Choose **TIFF 32** in the Mac export sheet. The CLI equivalent is

```sh
lumasway export --project sunset.photoproj --out master.tif --format tiff32 --color-space display-p3 --json
```

The MCP tool `export_image` accepts the same settings.

```json
{"project":"sunset.photoproj","out":"master.tif","format":"tiff32","colorSpace":"display-p3"}
```

The master contains 32-bit floating samples per channel and a linear ICC profile using the selected sRGB or Display P3 primaries. A value of 1 represents diffuse white. For TIFF 32, the renderer carries peak gain above white separately through the bounded color tools and restores it in linear light before geometry and resizing. Zero roll-off retains the gain. At 100%, peaks above 1 approach 16 smoothly. Negative output channels are clipped at zero.

The export thumbnail is SDR. Use a float-aware viewer or editor to inspect values above 1. The TIFF has no gain map or PQ transfer function. Prefer TIFF 16 or JPEG when the recipient needs a conventional SDR rendering.

## JPEG and HEIC gain maps on macOS 15+

Choose **JPEG · HDR gain map** or **HEIC · HDR gain map** in the export menu. Both formats include an SDR rendition for viewers without HDR support. The app renders a 16-bit SDR base and a linear float master in a temporary directory, then uses Core Image to encode an RGB gain map. Allow enough free disk space for both temporary TIFFs (about 18 bytes per pixel) and the output.

Before publishing the file, LumaSway checks for auxiliary gain-map data, reopens the encoded image with HDR expansion, and verifies dimensions and a linear peak above 1.01. It rejects images without sufficient headroom and never silently substitutes a plain SDR file. Existing clipped detail cannot be reconstructed.

The Mac CLI package includes a sibling `lumasway-hdr` executable. Keep it beside `lumasway`. Check `doctor --json` for `gainMapFormats`. On systems without the encoder, export `tiff32` instead. The App Store build runs the encoder in-process.

```sh
lumasway export --project sunset.photoproj --out sunset.jpg --format jpeg-hdr --color-space display-p3 --quality 92 --json
```

MCP `export_image` requires a new destination for gain maps. Successful responses include `gainMapVerified: true`.

```json
{"project":"sunset.photoproj","out":"sunset.heic","format":"heic-hdr","colorSpace":"display-p3","quality":92}
```


## Inspect saved highlights

Open the printer control under the Mac canvas and choose **Inspect EDR highlights of saved edit**. The sheet checks the screen’s capabilities and available headroom for a floating-point Display P3 preview up to 1440 pixels on the long edge. It reads the saved revision. The main canvas and uncommitted plans retain their SDR previews. On a screen without EDR, inspect the values in a linear floating-point TIFF.
