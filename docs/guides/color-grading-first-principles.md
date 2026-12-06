# LumaSway First-Principles Photo Editing & Color Grading Guide

[简体中文](color-grading-first-principles.zh-CN.md) · [Back to README](../../README.md) · [Grading Knowledge Base JSON](../../knowledge/grading-styles.json) · [Agent Skill](../../skills/lumasway/SKILL.md)

> **Dual-Audience Design**
> 1. **For human photographers (enthusiasts & pros):** Build a lasting mental model grounded in light physics, human visual perception, and color harmony instead of memorizing arbitrary slider recipes.
> 2. **For AI Agents (in-app BYOK Agent Studio & external CLI/MCP Agents):** Follow a deterministic diagnostic, ordering, and guardrail protocol that decomposes any subjective aesthetic request into exact LumaSway parameters with transparent causal rationales.

---

## 1. First Principles: Why Certain Edits Work and Others Fall Apart

Every photo editor exposes dozens of sliders, yet almost all visual outcomes are governed by **three physical and perceptual laws**.

### 1.1 Photons Are Linear; Human Vision Is Logarithmic (Linear vs. Display Domain)

- **Camera sensor:** Photon counts are linear. Adding `+1.0 EV` doubles physical scene radiance (`× 2.0`).
- **Human eye:** Under the Weber-Fechner law, perceived brightness scales roughly logarithmically (`γ ≈ 2.2`). Physical `18%` reflectance (middle gray, Zone V) sits near the visual midpoint between black and white.
- **Engine consequence in LumaSway:**
  - **Exposure (`light.exposure`), White Balance (`color.temperature` / `color.tint`), Highlight/Shadow recovery, Dehaze, Clarity/Sharpening** run in **Linear Rec.2020** so luminance scaling preserves hue and avoids synthetic bright halos.
  - **8-band HSL Mixer, 3-Way Color Grading, 4-Channel Tone Curves, 3D `.cube` LUTs, Fade, Vignette, and Grain** run in **perceptual display space (sRGB / Display P3)** so hue bands and lifted-black curves match visual intuition.

### 1.2 Luminance Before Chroma (Tone Is the Skeleton; Color Is the Skin)

- The human visual system resolves luminance detail at much higher spatial acuity than chroma (the physiological basis of 4:2:0 chroma subsampling).
- **Direct consequence:** **Tonal architecture always comes before stylization.**
  - A flat, muddy frame with unanchored blacks or clipped highlights looks cheap no matter how much saturation or LUT strength you add.
  - Anchoring black and white points, shaping midtone contrast, and preserving highlight roll-off makes an image look crisp and three-dimensional even before touching color.
  - This law unifies Thomas Chu's (Thomas看看世界) landscape post-processing methodology, JustYøu's three-tier system (*Tone builds the skeleton -> Color sets the mood -> Style shapes the soul*), and Alexis Van Hurkman's *Color Correction Handbook* (*Primary Contrast before Primary Color Balance*).

### 1.3 Visual Gravity and Color Opponency

1. **Visual gravity:** Eyes lock onto the **brightest, highest-contrast, and most saturated** regions first. Good grading uses selective subtraction (darkening and desaturating distractions) as much as addition to guide the viewer's eye to the subject.
2. **Opponent color axes:** Human vision balances color along two opponent axes:
   - **Blue–Yellow (`color.temperature`):** Mirrors natural lighting shifts (blue shade vs. golden sunset). High aesthetic tolerance; primary tool for global mood warmth or coolness.
   - **Green–Magenta (`color.tint`):** Associated with fluorescent/LED casts. Human eyes spot green casts on skin immediately. Keep `color.tint` restrained (`±12`) unless intentionally mimicking fluorescent cinema (e.g., Wong Kar-wai Hong Kong neon).

---

## 2. Turning Intuition into Numbers: Histograms, the Zone System & Tonal Quadrants

Human eyes adapt to ambient room light and screen brightness, while AI Agents operate on quantitative telemetry. LumaSway's `ImageStats` (returned by `lumasway inspect --include-stats --json`) digitizes Ansel Adams' **Zone System (Zones 0–X)**.

### 2.1 Ansel Adams Zones Mapped to LumaSway `ImageStats`

| Zone | Visual Role | sRGB Luma Range | LumaSway Metric | Primary Control Strategy |
| :--- | :--- | :--- | :--- | :--- |
| **Zone 0–I** | Pure black, no texture | `0.00 – 0.05` | `shadowClipRatio` (`<0.02`), `lumaP05` | Dramatic hard styles allow `1%–3%` black anchor; airy/portrait styles lift via `light.blacks` or `effects.fade` |
| **Zone II–III** | Deep textured shadows (rock, dark hair, foliage) | `0.05 – 0.25` | `lumaP05` to `lumaP25` | Recover separation with `light.shadows`; infuse mood tint with `grading.shadows` |
| **Zone IV–VI** | Midtone skeleton (`18%` gray, most skin tones, facades) | `0.25 – 0.70` | `lumaP50` (balanced anchor `0.38–0.56`) | Set baseline with `light.exposure`; sculpt depth with `light.contrast`, `light.clarity`, `curve.master` |
| **Zone VII–VIII** | Textured highlights (clouds, snow, sunlit skin, white cloth) | `0.70 – 0.94` | `lumaP75` to `lumaP95` | Critical band for clarity and roll-off; protect with negative `light.highlights`, set clean ceiling with `light.whites` |
| **Zone IX–X** | Specular glare, light sources, blown clipping | `0.94 – 1.00` | `highlightClipRatio` (`>0.97`) | Keep non-specular details below Zone IX; `highlightClipRatio > 0.04` triggers mandatory highlight recovery |

### 2.2 The Four Tonal Quadrants

Every subjective look starts by choosing a quadrant along **Key Brightness (High / Mid / Low)** and **Contrast Span (Hard / Soft)**:

| Tonal Quadrant | Histogram Signature | Emotional Read | LumaSway Structural Skeleton |
| :--- | :--- | :--- | :--- |
| **High-Key + Soft** | Right-biased (`p50 ≈ 0.55–0.68`), lifted shadows, gentle roll-off | Airy Japanese film, serene, clean, tender | `exposure +0.25..+0.60`, `highlights -15..-35`, `shadows +25..+45`, `contrast -10..-20`, `fade 5..14` |
| **High-Key + Hard** | Right-biased with anchored blacks and crisp micro-contrast | Editorial fashion, bright summer architecture | `exposure +0.20..+0.40`, `whites +15..+30`, `blacks -10..-20`, `contrast +15..+25`, `clarity +10..+20` |
| **Low-Key + Hard** | Left-biased (`p50 ≈ 0.22–0.36`), deep blacks, crisp highlight accents | Black & Gold city, Nordic/Icelandic drama, gritty B&W | `exposure -0.15..-0.45`, `blacks -15..-35`, `contrast +18..+35`, `dehaze +15..+30`, `vignette -18..-32` |
| **Low-Key + Soft** | Left-biased with matte lifted blacks and rolled highlights | Wong Kar-wai neon cinema, painterly moody portrait | `exposure -0.10..-0.30`, `highlights -25..-45`, `contrast -5..+10`, `fade 10..22`, `clarity -8..+5` |

### 2.3 First-Principles Breakdown of "Clarity / Clean Pop" (通透感)

Beginners often equate "hazy/flat" with "needs more exposure and saturation," which washes out the image. True visual clarity comes from **four physical factors**:
1. **Anchored dynamic range:** When `lumaP95 - lumaP05 < 0.45`, set clean black (`light.blacks -8..-22`) and white (`light.whites +8..+22`) endpoints instead of lifting exposure.
2. **Veil removal:** Backlight haze adds a uniform grey floor to shadows; `light.dehaze +10..+28` subtracts atmospheric veil.
3. **Mid-frequency micro-contrast:** Moderate `light.clarity +8..+20` (landscapes/architecture) or `light.texture +6..+15` restores tactile crispness without haloing.
4. **Chromatic cleanliness (subtraction beats addition):** Competing high-saturation colors create visual mud; reducing non-primary HSL bands makes the remaining palette look cleaner and more luminous.

---

## 3. Functional Color Theory: Dominant, Focal, and Subordinate Roles

Synthesizing graphic design color hierarchy and Thomas Chu's (Thomas看看世界) essay on functional color roles in photo post-processing, cohesive color grading assigns every hue a deliberate job:

### 3.1 The Three Color Roles

1. **Dominant Color (~60%–70% of frame area):** Sets the emotional climate (cool slate-blue, warm amber, moody emerald). Driven by `color.temperature` / `color.tint`, `grading.shadows` / `grading.midtones`, and nudging neighboring HSL hues toward one unified family.
2. **Focal / Accent Color (~5%–15%):** Breaks monotony and locks viewer attention (a red tent on snow, warm neon in green shadow, orange light trails in steel-blue night). Preserved or subtly boosted via `hsl.<band>.sat` and `hsl.<band>.lum`.
3. **Subordinate Color (~15%–30%):** Bridges dominant and focal colors while keeping real-world believability (foliage green, natural skin orange, sky blue). Moderately restrained (`sat -10..-35`) without grotesque hue distortion.

### 3.2 Four Practical Color Harmony Models

| Harmony | Color Wheel Geometry | Visual Character | LumaSway Implementation |
| :--- | :--- | :--- | :--- |
| **Complementary Warm/Cool** | ~`180°` (e.g., Cyan-Blue `205°` vs. Amber-Orange `32°`) | Maximum depth and cinematic tension | `grading.shadows.hue = 200..215`, `grading.highlights.hue = 30..45`; converge HSL blues/oranges, mute purple/magenta/green |
| **Analogous Harmony** | ~`30°–60°` neighbors (e.g., yellow-green + forest + teal) | Cohesive, organic, painterly calm | Shift adjacent HSL `hue` sliders toward a shared center; suppress opposing hues |
| **Monochrome + Single Accent** | Restrained neutral/cool base + 1 distinct hue | Editorial minimalism, Black & Gold urban | Global `color.saturation -15..-30` or mute 6–7 HSL bands; keep only `orange` or `red` active |
| **Black & White Luminance** | Zero chroma; pure tonal geometry | Street documentary, architectural minimalism | `color.saturation = -100`; use **HSL `lum` as virtual B&W glass filters** (darken `hsl.blue.lum` for dramatic skies, lift `hsl.orange.lum` for faces) |

### 3.3 Non-Negotiable Guardrails: Skin Tones & Deep Skies

- **Skin-tone line:** Across all complexions, healthy human skin lies tightly along **`20°–45°` (orange with slight red/yellow)**, controlled by `hsl.orange` and `hsl.red`. When cooling an image, protect skin with subtle `hsl.orange.lum +5..+15` and keep `hsl.orange.sat` within `[-20, +15]`.
- **Deep sky rule:** To deepen a washed-out sky, **lower `hsl.blue.lum` (`-15..-35`) and `hsl.aqua.lum`** rather than cranking `hsl.blue.sat` (which produces artificial neon banding).

---

## 4. Standard 6-Stage Workflow Mapped to LumaSway's Exact Pixel Pipeline

Combining Great Big Photography World's 12-step editing workflow, Alexis Van Hurkman's Primary-to-Secondary grading order, JustYøu's Tone-Color-Style hierarchy, and the exact execution stages in `crates/lumasway-imaging`:

```text
[Decision Order (Human & Agent)]          [LumaSway Rust Engine Pipeline]
1. Geometry & Framing            ──────►  Stage D: Rotate / Straighten / Flip / Crop
2. Primary Tone Skeleton         ──────►  Stage A1 (Linear Rec.2020): Exposure -> Highlights/Shadows -> Whites/Blacks/Dehaze -> Contrast
3. Primary WB & Global Chroma    ──────►  Stage A2 (Linear Rec.2020): Temperature/Tint -> Vibrance/Saturation
4. Spatial Detail & Micro-Tone   ──────►  Stage B (Linear Rec.2020): Clarity / Texture / Sharpness / Denoise
5. Secondary Color & Curves      ──────►  Stage C (Display sRGB/P3): 8-Band HSL -> 3-Way Grading -> 4-Ch Curves -> 3D LUT
6. Darkroom Finishing            ──────►  Stage C-end: Fade -> Vignette -> Grain
```

**Why order matters:** Cropping distractions changes histogram balance; fixing primary tone before color prevents luminance clipping from distorting hue judgment; setting global WB before secondary HSL prevents later WB changes from shifting every HSL hue target; adding Fade/Vignette/Grain last keeps true black-point evaluation unmasked.

---

## 5. Step-by-Step Decomposition: Subjective Style to Exact Parameters

Every subjective prompt flows through a **5-layer derivation chain**:
`L1 Intent Decoding` -> `L2 ImageStats Diagnosis` -> `L3 Tonal Quadrant` -> `L4 Color Roles (Dominant/Focal/Subordinate)` -> `L5 Exact Parameters + Guardrails`.

### Archetype 1: Airy Japanese Film (Rinko Kawauchi / Hideaki Hamada aesthetic)
- **Target mood:** Bright, weightless, cool pastel cyan-blue tint, open shadows, restrained saturation.
- **Tonal quadrant:** High-Key + Soft.
- **Color roles:** Dominant pale cyan-blue & soft white; Focal clean skin / soft pastel foliage; muted clutter.
- **Key parameters:** `light.exposure +0.35` (clamp to `+0.10` if `lumaP50 > 0.55`), `light.highlights -26`, `light.shadows +38`, `light.contrast -14`, `color.temperature -6`, `color.tint +2`, `color.vibrance -8`, `color.saturation -10`, `hsl.blue.hue -12`, `hsl.blue.sat -18`, `hsl.blue.lum +18`, `hsl.green.hue +12`, `hsl.green.sat -24`, `hsl.orange.lum +10`, `grading.shadows.hue 205`, `grading.shadows.sat 14`, `effects.fade 8`, `effects.grain 10`.
- **Pitfall:** Never combine with positive `clarity` or clipped highlights (`highlightClipRatio > 0.05`).

### Archetype 2: Wong Kar-wai Hong Kong Neon Cinema
- **Target mood:** Humid night neon, fluorescent green shadows, warm amber-red highlights, pushed film grain.
- **Tonal quadrant:** Low-Key + Soft matte shadows.
- **Color roles:** Dominant emerald-cyan shadows; Focal amber-red neon signs; subdued blues/purples.
- **Key parameters:** `light.highlights -32`, `light.shadows +14`, `light.contrast +12`, `effects.fade 16`, `color.temperature +8`, `color.tint -12`, `grading.shadows.hue 152`, `grading.shadows.sat 32`, `grading.highlights.hue 38`, `grading.highlights.sat 22`, `hsl.red.sat +18`, `hsl.yellow.hue -12`, `hsl.green.hue +18`, `curve.green [[0,0.04],[0.5,0.52],[1,0.97]]`, `effects.grain 30`, `effects.vignette -24`.
- **Pitfall:** For close-up portraits, dial `color.tint` back to `-5` and lift `hsl.orange.lum +8` to keep skin healthy.

### Archetype 3: Nordic Moody / Urban Black & Gold (Thomas Chu Warm-Cool Contrast Paradigm)
- **Target mood:** Deep graphite/steel-blue shadows, razor-sharp golden light accents, zero visual clutter.
- **Tonal quadrant:** Low-Key + Hard.
- **Color roles:** Dominant dark steel-blue/slate; Focal warm gold-orange light; all other hues silenced.
- **Key parameters:** `light.exposure -0.25` (skip if `lumaP50 < 0.28`), `light.blacks -22`, `light.highlights -28`, `light.whites +14`, `light.contrast +22`, `light.dehaze +20`, `light.clarity +18`, `color.temperature -14`, `hsl.green.sat -65`, `hsl.purple.sat -60`, `hsl.magenta.sat -60`, `hsl.blue.sat -30`, `hsl.blue.lum -28`, `hsl.orange.sat +22`, `hsl.orange.lum +10`, `grading.shadows.hue 212`, `grading.shadows.sat 22`, `grading.highlights.hue 36`, `grading.highlights.sat 18`, `effects.vignette -26`.

### Archetype 4: Kodak Portra 400 Warm Film Portrait
- **Target mood:** Luminous natural skin, creamy highlight roll-off, olive-toned foliage, subtle grain.
- **Tonal quadrant:** Mid-High + Soft roll-off.
- **Key parameters:** `light.highlights -28`, `light.shadows +22`, `light.contrast +6`, `light.clarity -6`, `color.temperature +10`, `color.tint +4`, `hsl.orange.hue -4`, `hsl.orange.sat -6`, `hsl.orange.lum +8`, `hsl.green.hue -18`, `hsl.green.sat -24`, `hsl.blue.sat -20`, `grading.highlights.hue 42`, `grading.highlights.sat 14`, `grading.shadows.hue 190`, `grading.shadows.sat 8`, `effects.fade 10`, `effects.grain 16`.

### Archetype 5: Hollywood Teal & Orange Cinema
- **Target mood:** Theatrical warm-cool depth separation with an S-curve film base.
- **Key parameters:** `curve.master [[0,0.03],[0.25,0.20],[0.75,0.80],[1,0.96]]`, `light.highlights -22`, `light.dehaze +10`, `hsl.blue.hue -24`, `hsl.aqua.hue -10`, `hsl.blue.lum -16`, `hsl.yellow.hue -22`, `hsl.red.hue +10`, `hsl.green.sat -35`, `hsl.purple.sat -45`, `grading.shadows.hue 198`, `grading.shadows.sat 28`, `grading.highlights.hue 34`, `grading.highlights.sat 20`, `grading.balance -10`.
- **Pitfall:** Keep `grading.shadows.sat <= 35` so white shirts and shadow skin never turn artificial cyan.

### Archetype 6: High-Contrast Street Monochrome (Daido Moriyama / Tri-X Push)
- **Target mood:** Graphic shadow geometry, coarse silver grain, zero color distraction.
- **Key parameters:** `color.saturation -100`, `light.contrast +38`, `light.blacks -30`, `light.whites +24`, `light.clarity +28`, `light.texture +18`, `hsl.blue.lum -32` (virtual red filter darkening skies), `hsl.orange.lum +10` (lifting faces), `effects.grain 42`, `effects.vignette -30`.

---

## 6. Subjective Language -> Parameter Lexicon

| User Phrase | Underlying Physical / Visual Issue | Preferred LumaSway Controls | Anti-Pattern to Avoid |
| :--- | :--- | :--- | :--- |
| "Flat / hazy / washed out" | Narrow dynamic span + atmospheric veil | `light.blacks -10..-22`, `light.whites +8..+18`, `light.dehaze +12..+26`, `light.clarity +8..+16` | Raising `exposure` alone or blasting `saturation` |
| "Too dark / muddy shadows" | Low `lumaP50` / `lumaP25` | `light.shadows +22..+48`, `light.exposure +0.2..+0.5`, `hsl.orange.lum +8..+15` | Pushing `exposure +1.5` and blowing out the sky |
| "Blown / pale sky" | High `highlightClipRatio` | `light.highlights -35..-70`, `hsl.blue.lum -15..-35`, `light.dehaze +10..+18` | Darkening global `exposure` until the subject turns black |
| "Messy / clashing colors" | 4+ competing high-chroma hues | Mute non-primary HSL bands (`sat -25..-65`), unify neighbor `hue` | Increasing global `vibrance` |
| "Film look / less digital" | Harsh digital contrast & sterile shadow floor | `effects.fade 8..18`, `effects.grain 14..28`, `light.highlights -20..-35`, `light.clarity -8..0` | High `detail.sharpness` + positive `clarity` |
| "Editorial / muted luxury" | Excessive global chroma, weak hierarchy | `color.saturation -12..-24`, `light.contrast +8..+16`, single focal HSL band | Over-saturated social-media filters |
| "Yellow / flushed skin" | `orange`/`red` chroma or hue imbalance | Yellowish: `hsl.orange.hue -5`, `sat -10`, `lum +8`; Reddish: `hsl.red.hue +6`, `sat -12` | Heavy global blue `temperature` that ruins the background |

---

## 7. Deterministic Agent Decision Protocol

Every AI Agent driving LumaSway (in-app BYOK Agent Studio, `lumasway CLI`, or `lumasway mcp`) must execute this 5-step protocol:

1. **Measure first:** Read `ImageStats` (`lumaP05..p95`, `shadowClipRatio`, `highlightClipRatio`, `meanSrgb`, `diagnoses`). Never apply negative `exposure` to an underexposed photo (`lumaP50 < 0.28`); always recover highlights when `highlightClipRatio > 0.04`.
2. **State `intentUnderstanding` in 3 parts:** (a) current photo telemetry diagnosis, (b) decomposition of user intent into Tonal Quadrant + Dominant/Focal/Subordinate color roles, and (c) protective constraints (sky/skin preservation).
3. **Emit operations in pipeline order with causal `reason`:** Primary Tone -> Primary WB/Color -> Secondary HSL/Grading/Curves -> Spatial Detail & Finishing. Each `reason` must explain the visual target and avoided side-effect.
4. **Enforce guardrails:**
   - Restrained single-pass bounds unless explicitly stylized: `exposure ∈ [-0.8, +0.8]`, `saturation ∈ [-35, +25]` (except B&W `-100`), `grading.*.sat ∈ [0, 35]`.
   - Avoid self-canceling conflicts: do not combine `light.blacks < -25` with `effects.fade > 15`; avoid `light.clarity > +10` on portraits/airy looks; do not max both `detail.denoise` and `detail.sharpness`.
5. **Validate & preview non-destructively:** Always pass candidate plans through `recipe validate` / local render before committing.

---

## 8. References & Copyright Attribution

This handbook is an original technical synthesis by LumaSway built on optical/colorimetric first principles, drawing conceptual inspiration from the following educators, authors, and open-source projects. All rights belong to their respective creators:

1. **Thomas Chu (Thomas看看世界)**, *后期调色全靠感觉？浅谈主色调、聚焦色和辅助色理论在摄影后期中的应用*, Tuchong: <https://thomaskksj.tuchong.com/t/46608705/> (Dominant / Focal / Subordinate color role theory, warm-cool separation, tone-before-color discipline)
2. **JustYøu**, *【值得收藏】全网终于有人把后期调色说清楚了！摄影调色没思路？这个视频帮你建立完整的调色体系*, YouTube: <https://www.youtube.com/watch?v=CrOHvPpduag> (Tone-skeleton / Color-foundation / Style-identity hierarchy, skin-tone guardrails, moving beyond blind presets)
3. **Great Big Photography World**, *Photo Editing Workflow Tutorial: 101 Guide*: <https://greatbigphotographyworld.com/blog/photo-editing-workflow-tutorial> (Structured step-by-step editing workflow order from framing and WB through tonal, color, sharpening, and export)
4. **Alexis Van Hurkman**, *Color Correction Handbook: Professional Techniques for Video and Cinema* (Peachpit Press) (Primary Contrast before Primary Color Balance, Primary vs. Secondary grading separation, scope-first grading)
5. **Ansel Adams**, *The Negative* (Zone 0–X tonal mapping framework)
6. **darktable Project**, *Scene-Referred Workflow Documentation*: <https://docs.darktable.org/> (Linear scene-referred vs. perceptual display-referred pipeline architecture)
7. **LumaSway 16-Style Knowledge Base:** Individual style attributions and references are tracked in [knowledge/grading-styles.json](../../knowledge/grading-styles.json).
