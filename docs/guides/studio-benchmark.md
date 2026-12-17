# Offline studio benchmark

[简体中文](studio-benchmark.zh-CN.md) · [Benchmark script](../../scripts/benchmark_studio.py) · [README](../../README.md)

From the repository root, use Python 3.9 or later and a locally built CLI. No Python packages, network connection, accounts or personal photos are required. The script generates its own fixtures and projects in a temporary directory.

```sh
cargo build --locked --release -p lumasway-cli
python3 scripts/benchmark_studio.py --photos 100 --repeats 20 --out "$(mktemp -d)/report"
```

For a quick installed-build check, run the following on macOS.

```sh
python3 scripts/benchmark_studio.py \
  --cli /Applications/LumaSway.app/Contents/Helpers/lumasway \
  --photos 4 --repeats 1
```

The script prints JSON to stdout. An optional new directory supplied with `--out` receives `studio.json` and `studio.md`. Existing directories are refused. A failed correctness check or command returns a nonzero status. The report records the platform and CLI SHA-256.

## Checks and timing

- A 1,024-pixel PNG holds separate red, green, blue and grayscale ramps. At 0, −1 and +1 EV, every exported channel must be within one 8-bit step of the independently computed sRGB transfer, linear exposure and clipping result. The source hash must stay unchanged.
- The CLI and MCP export the same +1 EV project. Their PNG hashes must agree. Metadata-only scans of the same directory must produce identical catalogs after excluding elapsed time.
- A duplicate import must skip copying the photo, preserve both photo hashes and retain the existing XMP description while writing four stars.
- The script times metadata and visual scans of 256 × 64 PNGs, then analysis, a 512-pixel preview and full PNG export from a 1,024 × 768 raster. Each elapsed time includes launching a fresh process, file access and JSON parsing. Fixture generation is excluded.

Default settings use 100 photos and five samples per command. The ranges are 1–10,000 and 1–100 respectively. The report includes raw milliseconds, median and nearest-rank P95. With fewer than 20 samples P95 equals the maximum. Compare runs with the same hardware, build profile, workload, power settings and cache conditions. Timings are informational. This suite does not measure GUI latency, RAW quality or GPU throughput.

## Regression record

On 2026-12-13 on macOS 26.7.3 arm64, four photos and one repeat caught the lost description with the preceding release binary (SHA-256 prefix `15189f4b`). The updated debug CLI (`d669c993`) passed all seven checks. Maximum channel errors at 0, −1 and +1 EV were 0, 1 and 0. The CLI and MCP PNG hashes both began with `66b06fa2`. This smoke run checks correctness only.

Timings include reference retrieval and single-target series planning. The 12 checks cover shortlist stability, CLI/MCP layout and series preview parity, gray-patch exposure adaptation, replay and undo across entry points. [2026-12-14](../planning/macos-ui-verification.md#series-verification)
