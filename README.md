# LumaSway · 弄影

LumaSway is a planned non-destructive RAW and JPEG photo editor for Mac. Photographers will be able to grade photos locally, import 3D LUTs, and ask a model of their choice to propose edits using their own API key. The Mac app and the `lumasway` CLI will share a renderer and an edit recipe format. The architecture also targets a future iOS app.

[简体中文](README.zh-CN.md) · [中文项目计划](docs/planning/project-plan.zh-CN.md)

## Current milestone

M0 has started with an independent repository, the project plan, verified upstream references and original license texts. The initial commit contains documentation and provenance records only. App builds, a runnable CLI, native libraries and live provider tests are future deliverables.

| Start here | What it contains |
| :--- | :--- |
| [Project plan v1.2 (Chinese)](docs/planning/project-plan.zh-CN.md) | Product scope, architecture, provider eligibility, CLI examples, work items and acceptance criteria. |
| [Agent instructions](AGENTS.md) and [M0 handoff](docs/planning/m0-handoff.md) | Current scope, completed checks and the next engineering work. |
| [Upstream provenance](ThirdParty/README.md) and [pinned manifest](ThirdParty/UPSTREAM.lock.json) | Candidate curve and LUT sources, design references and the exact files archived locally. |
| [Third-party notices](THIRD_PARTY_NOTICES) | Applicable upstream documents, brand terms and licensing status. |
| [RAW fixture index](docs/planning/raw-baseline.zh-CN.md) | Original links and verified hashes for the seven planning samples. |

LightCraft is the starting point for selected image-processing components. The LUT implementation comes from its craft-libs dependency. CLI-Anything informs CLI design. Each source has its own entry in the provenance manifest.
