# Model-free computational photography roadmap

[中文研究全文与来源](computational-photography.zh-CN.md) · [Project plan §11](project-plan.zh-CN.md#photography-roadmap) · [Current import design](batch-import-culling-design.md)

December 13, 2026. Research and proposed experiments. See the [first implementation record](batch-import-culling-design.md) for Vision isolation and optional SHA-256 checks.

**2026-12-14 update.** [First T10b–d implementation and limits](batch-import-culling-design.md#shoot-review). Other methods below remain research candidates.

## First milestone

- **T10a — Establish provenance.** Reuse the [Rust measurements](../../crates/lumasway-imaging/src/ingest.rs). Skip Vision jobs, service calls and learned descriptors throughout scanning, background refresh, search and ranking. Ignore cached scene, eye, foreground and derived ranking data. Recompute from trusted inputs or report unknown. Preserve manual decisions. Repeat without camera AF metadata.
- **T10b — Preserve capture order and find revisits.** Check equal-size files by SHA-256. Search both temporal neighbors and distant fingerprint matches. Compare simple alignment with [SIFT](https://www.ipol.im/pub/art/2014/82/) and robust geometric verification. Report overlap, residual changes and ambiguity. Keep bursts, exposure brackets, focus stacks, panoramas and time lapses intact. Never suppress a frame just because the background matches.
- **T10c — Compare corresponding regions.** Compare the current sharpness score with multiscale gradients, edge width and [noise estimates](https://www.ipol.im/pub/art/2013/45/). Report the selected region separately from a moving background. Distinguish preview clipping from measured RAW channel saturation. Abstain for weak texture or failed registration.
- **T10d — Search and shortlist.** Combine time, lens, orientation, tonal range, color area, negative space and line direction with manual labels. Query by color or composition separately. Reserve locked shots and protected sequences first. Count RAW+JPEG once. Report quota conflicts. Compare one-per-group, quality-only and diversity-aware ranking. Show alternatives and unknowns. Never change ratings or files automatically.

## Validation and follow-on work

The [Chinese report](computational-photography.zh-CN.md) includes the exact CLI reproduction. On macOS 26.7.3 arm64, CLI 0.3.2 produced three singles for a PNG, an unrelated JPEG and a byte-identical copy of the PNG in modification-time order. Both perceptual hashes matched across the copies. Preserve those three groups and add a separate duplicate link. This small check provides no estimate of field accuracy.

Split development and evaluation by shoot. Compare pair precision and recall, sequence F1, sharpness agreement at equal coverage, per-filter accuracy, must-keep recall at fixed quota, redundancy, review time, cold and warm latency, and peak memory. Verify zero model calls even with populated caches. Replay the same inputs and normalized regions through Mac, CLI and MCP. The iOS batch workspace remains pending.

T11 tests matched patches for exposure and white balance. T12 tests line geometry and editable masks. Gate [burst denoising](https://www.ipol.im/pub/art/2021/336/), [exposure fusion](https://www.ipol.im/pub/art/2018/230/) and [handheld super-resolution](https://www.ipol.im/pub/art/2023/460/) separately on detail, artifacts, memory and safe fallback. Record all source frames in a derived asset. Real shoots and full cross-client evaluation remain pending.
