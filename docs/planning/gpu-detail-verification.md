# 空间细节 GPU 验证 · GPU detail verification

2026-12-13 · Apple M4 · arm64 · macOS 26.7.3 (25G342) · Rust 1.100.1

macOS 默认使用 CPU。给进程设置 `LUMASWAY_GPU=1` 可试用 wgpu 的 Metal 后端，计算清晰度、纹理、锐化和降噪的亮度增益。Mac App、CLI 和 MCP 共用同一渲染代码。配方与历史记录保持不变。其他平台继续使用 CPU。

macOS uses the CPU by default. Set `LUMASWAY_GPU=1` for the app, CLI or MCP process to try wgpu on Metal for clarity, texture, sharpness and denoise luminance gains. All three share the same renderer, recipes and history. Other platforms use the CPU.

```sh
# Quit an existing instance before launching the Mac app this way.
LUMASWAY_GPU=1 /Applications/LumaSway.app/Contents/MacOS/LumaSway
```

[细节运算 / Detail stage](../../crates/lumasway-imaging/src/detail.rs) · [Metal 调度 / Dispatch](../../crates/lumasway-imaging/src/detail/gpu.rs) · [WGSL](../../crates/lumasway-imaging/src/detail/detail.wgsl)

每个进程复用一条计算管线和三个 16 MiB 缓冲区。相邻条带读取三行重叠区域。降噪边缘阈值附近的像素由 CPU 复核。设备缺失、忙碌或回读失败时，CPU 从尚未处理的第一行继续。未测整条 GPU 渲染管线或交互速度。

Each process reuses a compute pipeline and three 16 MiB buffers. Strips read a three-row halo. The CPU rechecks samples near the denoise threshold. If the device is unavailable or busy, or readback fails, CPU processing starts at the first unfinished row. The tests cover this stage only. They do not establish a speedup.

## 实机验证 · Hardware checks

```sh
cargo test --locked -p lumasway-imaging detail::tests -- --include-ignored --nocapture
```

实机测试要求所有条带均在 Metal 上执行。3×3、77×63、257×129、4099×1031 四组合成样本在转换为 sRGB 后、量化前的最大通道误差为 0.00000154，低于 0.002。CPU 从中间行恢复和取消测试通过。

The hardware test requires every strip to run on Metal. The maximum pre-quantization sRGB channel error across synthetic frames of 3×3, 77×63, 257×129 and 4099×1031 was 0.00000154, below 0.002. CPU resume and cancellation passed.

```sh
cargo build --release --locked -p lumasway-cli
d=$(mktemp -d)
cli=target/release/lumasway
"$cli" project create --input docs/planning/ios-prototype/rainy-street.jpg --project "$d/p.photoproj"
"$cli" preset learn --project "$d/p.photoproj" --text 'Clarity +26, Texture +16, Sharpness +35, Denoise +30' --out "$d/plan.json"
for mode in 0 1; do
  LUMASWAY_GPU=$mode "$cli" preview --project "$d/p.photoproj" --plan "$d/plan.json" --out "$d/$mode.png"
done
```

使用 ImageIO 解码两份 1120×1400 的 CLI 预览。6,272,000 个字节中有 6 个相差一个 8 位阶。要求逐字节复现时，所有入口都建议保留默认 CPU 设置。本次未单独验证 GUI 的 GPU 路径。

ImageIO decoded the two 1120×1400 CLI previews. Six of 6,272,000 bytes differed by one 8-bit step. Keep the default CPU path across all entry points for byte-level reproducibility. The GUI GPU path was not separately exercised here.

同配方提交后，启用 GPU 的 CLI 预览、CLI 导出和 MCP 导出得到相同的 PNG。The opt-in CLI preview, CLI export and MCP export were identical for this plan. SHA-256 `f3009351431010dabb58bd4a5b9abaf43e1e641747d962f09c6959fec18ae038`.

```sh
"$cli" recipe apply --project "$d/p.photoproj" --plan "$d/plan.json" --json
LUMASWAY_GPU=1 "$cli" export --project "$d/p.photoproj" --out "$d/cli.png" --format png --json
printf '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"export_image","arguments":{"project":"%s/p.photoproj","out":"%s/mcp.png","format":"png"}}}\n' "$d" "$d" | LUMASWAY_GPU=1 "$cli" mcp
shasum -a 256 "$d/cli.png" "$d/mcp.png" "$d/1.png"
```
