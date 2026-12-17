# 暗房离线基准测试

[English](studio-benchmark.md) · [测试脚本](../../scripts/benchmark_studio.py) · [项目首页](../../README.zh-CN.md)

在仓库根目录使用 Python 3.9 或更高版本和本机 CLI。脚本在临时目录生成测试图和项目，无需额外 Python 包、网络、账号或个人照片。

```sh
cargo build --locked --release -p lumasway-cli
python3 scripts/benchmark_studio.py --photos 100 --repeats 20 --out "$(mktemp -d)/report"
```

在 macOS 上快速检查已安装的版本，可运行以下命令。

```sh
python3 scripts/benchmark_studio.py \
  --cli /Applications/LumaSway.app/Contents/Helpers/lumasway \
  --photos 4 --repeats 1
```

脚本向标准输出打印 JSON。可用 `--out` 指定新目录，生成 `studio.json` 和 `studio.md`。若目录已存在，脚本会拒绝覆盖。命令执行失败或任一正确性检查未通过时，退出码非零。报告包含系统信息和 CLI 的 SHA-256。

## 验收与计时

- 用 1,024 像素的 PNG 表示红、绿、蓝和灰阶的完整渐变。在 0、−1、+1 EV 下独立计算 sRGB 传递函数、线性曝光和裁切结果。导出后每个通道的误差最多为一个 8 位码值，源图哈希保持不变。
- 用 CLI 和 MCP 导出同一 +1 EV 项目，两份 PNG 的哈希应一致。对同一目录执行仅元数据扫描，去掉耗时字段后，目录内容应完全相同。
- 重复导入时，应跳过照片复制，源图和目标图哈希均保持不变。写入四星评分后，目标 XMP 原有描述仍须保留。
- 对 256 × 64 PNG 分别计时元数据扫描和视觉扫描，再对 1,024 × 768 栅格图计时照片分析、长边 512 像素预览、全尺寸 PNG 导出。每次计时包含启动独立进程、文件读写和 JSON 解析，生成样本的耗时单独排除。

默认 100 张图，每条命令执行 5 次，分别可设为 1 至 10,000 张和 1 至 100 次。报告列出毫秒原始值、中位数和最近秩法 P95。少于 20 次时 P95 等于最大值。比较时应保持硬件、构建模式、任务量、电源设置和缓存条件一致。耗时仅作参考，本测试不衡量 GUI 交互延迟、RAW 画质或 GPU 吞吐量。

## 回归记录

2026-12-13 在 macOS 26.7.3 arm64 上使用 4 张图、每项执行 1 次。修改前的 release 二进制（SHA-256 前缀 `15189f4b`）复现了 XMP 描述丢失。更新后的 debug CLI（`d669c993`）通过全部 7 项检查。0、−1、+1 EV 下的通道最大误差依次为 0、1、0。CLI 和 MCP 导出 PNG 的哈希前缀均为 `66b06fa2`。本轮快速测试仅用于核对正确性。

新增按图检索与单目标组照规划耗时。12 项检查包含检索不改清单、CLI/MCP 构图与组照预览一致、灰块曝光适配、跨入口重试和撤销。 [2026-12-14](../planning/macos-ui-verification.md#series-verification)
