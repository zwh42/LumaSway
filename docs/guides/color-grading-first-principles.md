# LumaSway First-Principles Photo Editing & Color Grading Guide

[Proposal checks and targeted refinement](proposal-review.md) · Mark protection points, compare measured strengths and draft a refinement on Mac and iPhone.

[简体中文](color-grading-first-principles.zh-CN.md) · [Grading examples](grading-examples.md) · [Back to README](../../README.md) · [Grading Knowledge Base JSON](../../knowledge/grading-styles.json) · [Agent Skill](../../skills/lumasway/SKILL.md)

> **Dual-Audience Design**
> 1. **For human photographers (enthusiasts & pros):** Build a lasting mental model grounded in light physics, human visual perception, and color harmony instead of memorizing arbitrary slider recipes.
> 2. **For AI Agents (in-app BYOK Agent Studio & external CLI/MCP Agents):** Follow a deterministic diagnostic, ordering, and guardrail protocol that decomposes any subjective aesthetic request into exact LumaSway parameters with transparent causal rationales.

---

## 1. First Principles: Why Certain Edits Work and Others Fall Apart

Start with three distinct questions. How much light reached the sensor, how is the image encoded for display, and how does it appear under the viewing conditions?

### 1.1 From Linear Light to Display Encoding

- **Scene and sensor.** In the sensor's linear range, the signal above black level is approximately proportional to incident exposure. `light.exposure` multiplies the working signal by `2^EV`, so `+1 EV` doubles that signal. Sensor saturation limits the detail available to the renderer.
- **Display encoding and vision.** Linear RGB gray at `0.18` encodes to about `0.461` in standard sRGB. Display encoding, viewing conditions and perceived brightness describe different parts of the process. [W3C sRGB definition](https://www.w3.org/TR/css-color-4/#predefined-sRGB)
- **Illumination and the object.** For an opaque matte surface, approximate the reflected spectrum as `incident illumination × surface reflectance`. This explains why the same gray fabric can look warm in direct light and cool in shade. Sample both areas. If they are lit by different sources, one global white-balance transform will act on both. Preserve local differences that convey the light in the scene. [Course item 3 at 05:35](https://www.bilibili.com/cheese/play/ep72454)
- **Engine consequence in LumaSway:**
  - **Exposure, white balance, basic tone and spatial detail** run in Linear Rec.2020. RAW uses `wb.kelvin` and `wb.tint`. Raster uses `color.warmth` and `color.tint`. Warmth percentages below use the raster control.
  - **HSL, three-way grading, curves, LUTs and finishing** use encoded sRGB or Display P3. Equal HSL angles are convenient bins. Perceived distances also depend on hue, lightness and chroma.

### 1.2 Luminance Before Chroma (Tone Is the Skeleton; Color Is the Skin)

- The human visual system resolves luminance detail at much higher spatial acuity than chroma (the physiological basis of 4:2:0 chroma subsampling).
- **Direct consequence:** **Tonal architecture always comes before stylization.**
  - A flat, muddy frame with unanchored blacks or clipped highlights looks cheap no matter how much saturation or LUT strength you add.
  - Anchoring black and white points, shaping midtone contrast, and preserving highlight roll-off makes an image look crisp and three-dimensional even before touching color.
  - This law unifies Thomas Chu's (Thomas看看世界) landscape post-processing methodology, JustYøu's three-tier system (*Tone builds the skeleton -> Color sets the mood -> Style shapes the soul*), and Alexis Van Hurkman's *Color Correction Handbook* (*Primary Contrast before Primary Color Balance*).

### 1.3 Visual Gravity and Color Opponency

1. **Visual gravity:** Eyes lock onto the **brightest, highest-contrast, and most saturated** regions first. Good grading uses selective subtraction (darkening and desaturating distractions) as much as addition to guide the viewer's eye to the subject.
2. **Opponent color axes:** Human vision balances color along two opponent axes:
   - **Blue–Yellow (`color.warmth`):** Mirrors natural lighting shifts (blue shade vs. golden sunset). High aesthetic tolerance; primary tool for global mood warmth or coolness.
   - **Green–Magenta (`color.tint`):** Associated with fluorescent/LED casts. Human eyes spot green casts on skin immediately. Keep `color.tint` restrained (`±12`) unless intentionally mimicking fluorescent cinema (e.g., Wong Kar-wai Hong Kong neon).

---

## 2. Turning Intuition into Numbers: Histograms, the Zone System & Tonal Quadrants

LumaSway's `inspect --include-stats` measures display-encoded luma from the decoded input. The table borrows Ansel Adams' vocabulary to give intuition for these statistics. Its ranges are working landmarks in LumaSway. The original Zone System describes exposure and print control. A median gives no information about the position of a histogram peak, and the endpoint ratios measure area near black or white.

### 2.1 Ansel Adams Zones Mapped to LumaSway `ImageStats`

| Zone | Visual Role | sRGB Luma Range | LumaSway Metric | Primary Control Strategy |
| :--- | :--- | :--- | :--- | :--- |
| **Zone 0–I** | Pure black, no texture | `0.00 – 0.05` | `shadowClipRatio` (`<0.02`), `lumaP05` | Dramatic hard styles allow `1%–3%` black anchor; airy/portrait styles lift via `light.blacks` or `effects.fade` |
| **Zone II–III** | Deep textured shadows (rock, dark hair, foliage) | `0.05 – 0.25` | `lumaP05` to `lumaP25` | Recover separation with `light.shadows`; infuse mood tint with `grading.shadows` |
| **Zone IV–VI** | Midtone skeleton (`18%` gray, most skin tones, facades) | `0.25 – 0.70` | `lumaP50` (balanced anchor `0.38–0.56`) | Set baseline with `light.exposure`; sculpt depth with `light.contrast`, `detail.clarity`, `curve.master` |
| **Zone VII–VIII** | Textured highlights (clouds, snow, sunlit skin, white cloth) | `0.70 – 0.94` | `lumaP75` to `lumaP95` | Critical band for clarity and roll-off; protect with negative `light.highlights`, set clean ceiling with `light.whites` |
| **Zone IX–X** | Specular glare, light sources, blown clipping | `0.94 – 1.00` | `highlightClipRatio` (`>0.97`) | Keep non-specular details below Zone IX; `highlightClipRatio > 0.04` triggers mandatory highlight recovery |

### 2.2 The Four Tonal Quadrants

High, middle and low key describe where a broad share of the pixels fall on the tonal axis. A long or short tonal range describes the spread. Local softness depends on edges, transitions and lighting contrast. A bright background and a small area of dark hair can produce a high-key image with a long range and soft transitions. Read `lumaP50` and `lumaSpan`, then inspect the distribution and the actual regions. [Course item 11 at 08:21 and 26:58](https://www.bilibili.com/cheese/play/ep72460)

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
3. **Mid-frequency micro-contrast:** Moderate `detail.clarity +8..+20` (landscapes/architecture) or `detail.texture +6..+15` restores tactile crispness without haloing.
4. **Chromatic cleanliness (subtraction beats addition):** Competing high-saturation colors create visual mud; reducing non-primary HSL bands makes the remaining palette look cleaner and more luminous.

---

## 3. Functional Color Theory: Dominant, Focal, and Subordinate Roles

Synthesizing graphic design color hierarchy and Thomas Chu's (Thomas看看世界) essay on functional color roles in photo post-processing, cohesive color grading assigns every hue a deliberate job:

### 3.1 The Three Color Roles

1. **Dominant color** establishes the environment. It can be neutral gray as readily as slate blue, amber or emerald. Use white balance, tonal grading or a coordinated group of hues to shape it.
2. **Focal color** draws attention through position and contrast with its surroundings. Check whether the subject needs greater separation in lightness, chroma or hue.
3. **Supporting colors** connect the other roles and maintain believable object colors. Preserve useful transitions and reduce competing details selectively. [Thomas Chu's essay on color roles](https://thomaskksj.tuchong.com/t/46608705/)

### 3.2 Four Practical Color Harmony Models

| Harmony | Color Wheel Geometry | Visual Character | LumaSway Implementation |
| :--- | :--- | :--- | :--- |
| **Complementary Warm/Cool** | ~`180°` (e.g., Cyan-Blue `205°` vs. Amber-Orange `32°`) | Maximum depth and cinematic tension | `grading.shadows.hue = 200..215`, `grading.highlights.hue = 30..45`; converge HSL blues/oranges, mute purple/magenta/green |
| **Analogous Harmony** | ~`30°–60°` neighbors (e.g., yellow-green + forest + teal) | Cohesive, organic, painterly calm | Shift adjacent HSL `hue` sliders toward a shared center; suppress opposing hues |
| **Monochrome + Single Accent** | Restrained neutral/cool base + 1 distinct hue | Editorial minimalism, Black & Gold urban | Global `color.saturation -15..-30` or mute 6–7 HSL bands; keep only `orange` or `red` active |
| **Black and White** | Tonal separation | Street documentary, architectural minimalism | Set `color.saturation = -100`, reset downstream colorizing grades, RGB curves and LUTs as needed, and shape the grayscale with the master curve |

### 3.3 Non-Negotiable Guardrails: Skin Tones & Deep Skies

- **Skin colors.** Red, orange and adjacent bands can be starting points under natural light. White balance, mixed lighting and earlier edits shift the samples. Inspect the person and other objects sharing that hue after every HSL adjustment.
- **Deep sky rule:** To deepen a washed-out sky, **lower `hsl.blue.lum` (`-15..-35`) and `hsl.aqua.lum`** rather than cranking `hsl.blue.sat` (which produces artificial neon banding).
- **Requested exposure limits.** A request to hold back highlights without brightening the whole photo preserves the current global exposure. A request for a gentle lift without a specific amount adds at most 0.40 EV to the current recipe, or 0.25 EV when the highlight clipping ratio exceeds 4%. Agent proposals explain any exposure correction before the user applies them.
- **Requested shadow detail.** When the user asks to brighten the image and preserve shadow detail, a proposed reduction in Shadows is corrected to an increase of up to 12 points from the current setting. Requests to preserve a silhouette or keep shadows dark take precedence. The proposal explains the correction.

### 3.4 Exact LumaSway HSL Hue Sign Directions (Engine Reference)

In `crates/lumasway-color/src/spaces.rs`, the 8 HSL band centers sit at Red `0°`, Orange `30°`, Yellow `60°`, Green `120°`, Aqua `180°`, Blue `225°`, Purple `280°`, and Magenta `325°`. Slider values in `[-100, +100]` apply up to `±35°` smooth shift:

| Control ID | Center | Negative (`< 0`) | Positive (`> 0`) | Typical Usage |
| :--- | :--- | :--- | :--- | :--- |
| `hsl.red.hue` | `0°` | Toward magenta/rose | Toward orange-red/rust | HK neon & Fuji Classic Neg rust reds use positive |
| `hsl.orange.hue` | `30°` | Toward rosy peach/red | Toward golden yellow | Slight negative (`-4..-8`) removes sallow yellow skin cast |
| `hsl.yellow.hue` | `60°` | Toward warm amber/orange | Toward lemon/yellow-green | Teal & Orange, autumn, Kodak Gold use negative |
| `hsl.green.hue` | `120°` | Toward warm olive/yellow | Toward cool emerald/pine/cyan | Portra warm olive uses negative (`-14`); Nordic pine & Fuji NC use positive (`+18..+26`) |
| `hsl.aqua.hue` | `180°` | Toward teal-green | Toward sky blue | Cinema teal shadows use negative |
| `hsl.blue.hue` | `225°` | Toward cyan/teal | Toward cobalt/violet | Airy Japanese sky, Teal & Orange, Fuji CC use negative (`-12..-28`) |
| `hsl.purple.hue` | `280°` | Toward blue-violet | Toward magenta-purple | Night neon separation |
| `hsl.magenta.hue` | `325°` | Toward purple-magenta | Toward crimson-red | Sunset / floral tint alignment |

---

## 4. Standard 6-Stage Workflow Mapped to LumaSway's Exact Pixel Pipeline

Combining Great Big Photography World's 12-step editing workflow, Alexis Van Hurkman's Primary-to-Secondary grading order, JustYøu's Tone-Color-Style hierarchy, and the exact execution stages in `crates/lumasway-imaging`:

```text
[Decision Order (Human & Agent)]          [LumaSway Rust Engine Pipeline]
1. Geometry & Framing            ──────►  Stage D: Rotate / Flip / Straighten / Crop / Resize
2. Primary Tone Skeleton         ──────►  Stage A (Linear Rec.2020): WB × Exposure -> Tone -> Global Saturation
3. Primary WB & Global Chroma    ──────►  Stage A above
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
- **Key parameters:** `light.exposure +0.35` (clamp to `+0.10` if `lumaP50 > 0.55`), `light.highlights -26`, `light.shadows +38`, `light.contrast -14`, `color.warmth -6`, `color.tint +2`, `color.vibrance -8`, `color.saturation -10`, `hsl.blue.hue -12`, `hsl.blue.sat -18`, `hsl.blue.lum +18`, `hsl.green.hue +12`, `hsl.green.sat -24`, `hsl.orange.lum +10`, `grading.shadows.hue 205`, `grading.shadows.sat 14`, `effects.fade 8`, `effects.grain 10`.
- **Pitfall:** Never combine with positive `detail.clarity` or clipped highlights (`highlightClipRatio > 0.05`).

### Archetype 2: Wong Kar-wai Hong Kong Neon Cinema
- **Target mood:** Humid night neon, fluorescent green shadows, warm amber-red highlights, pushed film grain.
- **Tonal quadrant:** Low-Key + Soft matte shadows.
- **Color roles:** Dominant emerald-cyan shadows; Focal amber-red neon signs; subdued blues/purples.
- **Key parameters:** `light.highlights -32`, `light.shadows +14`, `light.contrast +12`, `effects.fade 16`, `color.warmth +8`, `color.tint -12`, `grading.shadows.hue 152`, `grading.shadows.sat 32`, `grading.highlights.hue 38`, `grading.highlights.sat 22`, `hsl.red.sat +18`, `hsl.yellow.hue -12`, `hsl.green.hue +18`, `curve.green [[0,0.04],[0.5,0.52],[1,0.97]]`, `effects.grain 30`, `effects.vignette -24`.
- **Pitfall:** For close-up portraits, dial `color.tint` back to `-5` and lift `hsl.orange.lum +8` to keep skin healthy.

### Archetype 3: Nordic Moody / Urban Black & Gold (Thomas Chu Warm-Cool Contrast Paradigm)
- **Target mood:** Deep graphite/steel-blue shadows, razor-sharp golden light accents, zero visual clutter.
- **Tonal quadrant:** Low-Key + Hard.
- **Color roles:** Dominant dark steel-blue/slate; Focal warm gold-orange light; all other hues silenced.
- **Key parameters:** `light.exposure -0.25` (skip if `lumaP50 < 0.28`), `light.blacks -22`, `light.highlights -28`, `light.whites +14`, `light.contrast +22`, `light.dehaze +20`, `detail.clarity +18`, `color.warmth -14`, `hsl.green.sat -65`, `hsl.purple.sat -60`, `hsl.magenta.sat -60`, `hsl.blue.sat -30`, `hsl.blue.lum -28`, `hsl.orange.sat +22`, `hsl.orange.lum +10`, `grading.shadows.hue 212`, `grading.shadows.sat 22`, `grading.highlights.hue 36`, `grading.highlights.sat 18`, `effects.vignette -26`.

### Archetype 4: Kodak Portra 400 Warm Film Portrait
- **Target mood:** Luminous natural skin, creamy highlight roll-off, olive-toned foliage, subtle grain.
- **Tonal quadrant:** Mid-High + Soft roll-off.
- **Key parameters:** `light.highlights -28`, `light.shadows +22`, `light.contrast +6`, `detail.clarity -6`, `color.warmth +10`, `color.tint +4`, `hsl.orange.hue -4`, `hsl.orange.sat -6`, `hsl.orange.lum +8`, `hsl.green.hue -18`, `hsl.green.sat -24`, `hsl.blue.sat -20`, `grading.highlights.hue 42`, `grading.highlights.sat 14`, `grading.shadows.hue 190`, `grading.shadows.sat 8`, `effects.fade 10`, `effects.grain 16`.

### Archetype 5: Hollywood Teal & Orange Cinema
- **Target mood:** Theatrical warm-cool depth separation with an S-curve film base.
- **Key parameters:** `curve.master [[0,0.03],[0.25,0.20],[0.75,0.80],[1,0.96]]`, `light.highlights -22`, `light.dehaze +10`, `hsl.blue.hue -24`, `hsl.aqua.hue -10`, `hsl.blue.lum -16`, `hsl.yellow.hue -22`, `hsl.red.hue +10`, `hsl.green.sat -35`, `hsl.purple.sat -45`, `grading.shadows.hue 198`, `grading.shadows.sat 28`, `grading.highlights.hue 34`, `grading.highlights.sat 20`, `grading.balance -10`.
- **Pitfall:** Keep `grading.shadows.sat <= 35` so white shirts and shadow skin never turn artificial cyan.

### Archetype 6: High-Contrast Street Monochrome (Daido Moriyama / Tri-X Push)
- **Target mood:** Graphic shadow geometry, coarse silver grain, zero color distraction.
- **Key parameters.** Start with `color.saturation -100`, `light.contrast +38`, `light.blacks -30`, `light.whites +24`, `detail.clarity +28`, `detail.texture +18`, `effects.grain 42` and `effects.vignette -30`. Check downstream grades, channel curves and LUTs for residual color. A hue-dependent grayscale conversion requires a separate monochrome channel mixer because the HSL stage receives the desaturated image.

---

## 6. Subjective Language -> Parameter Lexicon

| User Phrase | Underlying Physical / Visual Issue | Preferred LumaSway Controls | Anti-Pattern to Avoid |
| :--- | :--- | :--- | :--- |
| "Flat / hazy / washed out" | Narrow dynamic span + atmospheric veil | `light.blacks -10..-22`, `light.whites +8..+18`, `light.dehaze +12..+26`, `detail.clarity +8..+16` | Raising `exposure` alone or blasting `saturation` |
| "Too dark / muddy shadows" | Low `lumaP50` / `lumaP25` | `light.shadows +22..+48`, `light.exposure +0.2..+0.5`, `hsl.orange.lum +8..+15` | Pushing `exposure +1.5` and blowing out the sky |
| "Blown / pale sky" | High `highlightClipRatio` | `light.highlights -35..-70`, `hsl.blue.lum -15..-35`, `light.dehaze +10..+18` | Darkening global `exposure` until the subject turns black |
| "Messy / clashing colors" | 4+ competing high-chroma hues | Mute non-primary HSL bands (`sat -25..-65`), unify neighbor `hue` | Increasing global `vibrance` |
| "Film look / less digital" | Harsh digital contrast & sterile shadow floor | `effects.fade 8..18`, `effects.grain 14..28`, `light.highlights -20..-35`, `detail.clarity -8..0` | High `detail.sharpness` + positive `clarity` |
| "Editorial / muted luxury" | Excessive global chroma, weak hierarchy | `color.saturation -12..-24`, `light.contrast +8..+16`, single focal HSL band | Over-saturated social-media filters |
| "Yellow / flushed skin" | `orange`/`red` chroma or hue imbalance | Yellowish: `hsl.orange.hue -5`, `sat -10`, `lum +8`; Reddish: `hsl.red.hue +6`, `sat -12` | Heavy global blue `color.warmth` / `wb.kelvin` that ruins the background |

---

## 7. Deterministic Agent Decision Protocol

Every AI Agent driving LumaSway (in-app BYOK Agent Studio, `lumasway CLI`, or `lumasway mcp`) must execute this 5-step protocol:

1. **Measure first.** Read `ImageStats` for luminance landmarks, near-black and near-white area, mean RGB and diagnosis hints. Interpret these in context and preserve intentional silhouettes, haze and practical lights. With a reference, measure the current and candidate renders using the [local comparison](#reference-grading).
2. **State `intentUnderstanding` in three parts.** Describe the evidence, your interpretation of the requested tone and color roles, and the visual features to preserve. Frame local details and color roles as hypotheses when working from aggregates alone.
3. **Choose controls by scope and supply a `reason`.** Set framing, base tone and white balance first. Select tonal grading, HSL or curves according to the intended reach and then review details and finishing. The engine applies its fixed pixel order. Explain a visible target and a side effect to check for each edit.
4. **Enforce guardrails:**
   - Restrained single-pass bounds unless explicitly stylized: `exposure ∈ [-0.8, +0.8]`, `saturation ∈ [-35, +25]` (except B&W `-100`), `grading.*.sat ∈ [0, 35]`.
   - Avoid self-canceling conflicts: do not combine `light.blacks < -25` with `effects.fade > 15`; avoid `detail.clarity > +10` on portraits/airy looks; do not max both `detail.denoise` and `detail.sharpness`.
5. **Validate, sanitize & preview non-destructively:** `lumasway-ai` applies deterministic post-generation normalization and guardrails to both online BYOK and offline plans before `validate_plan`. It maps `color.temperature` to `color.warmth` or `wb.kelvin` and `colorSaturation` to `color.saturation`. A normalized saturation value of `-100` still triggers the pure monochrome rules, which reset downstream colorizers and remove HSL adjustments. The guardrails also clamp catalog bounds, ease `blacks`-vs-`fade` conflicts, and cap `detail.clarity` for portrait and soft looks. When `GradingScope` (3-band tonal shares and 12-bin hue distributions) is supplied, use it to ground color-role decisions in observed band hues.

---

<a id="reference-grading"></a>

## 8. Practice with a Reference Photo

These exercises draw on all 45 paid lessons and the public trailer of Thomas Chu's *A Color Course for Photographers*, along with the LumaSway implementation. The review uses the official Chinese captions for each lesson and visual checks of the tone and color matching demonstrations. See the review for source moments and applications. [Lesson-by-lesson review](thomas-color-course-audit.md) · [Color harmony](https://chuweimin.com/tutorials/a/color-schemes-guide/) · [Style analysis](https://chuweimin.com/tutorials/a/analyze-photographer-style/)

| Course topics | Practice in LumaSway |
| :--- | :--- |
| 1–9 · Color foundations | Identify evidence of illumination, object reflectance and editing. Use one image to test exposure, white balance and display encoding, then check the export gamut. |
| 10–19 · Color relationships | Read the grayscale structure, assess warm and cool relationships, then assign dominant, focal and supporting roles through hue, value and chroma. Chu's public harmony article uses an RYB artist's wheel. LumaSway reports RGB/HSL angles. |
| 20–33 · Tools and techniques | Choose the scope of each adjustment. White balance is global, curves map input to output, HSL selects existing hues, and grading targets tonal ranges. Primary calibration, selective color and spatial masks each have their own behavior. Study tone, color and texture in three passes with the same reference. |
| 34–46 · Style studies | Test teal and orange on night, overcast and portrait scenes. Compare teal-green with stylized daylight and dusk to see how much the source light contributes. Practice selective restraint with black and gold, warm-cool contrasts and quiet low-chroma images. For each finished image, infer lighting conditions, protected colors and export choices. |

### 8.1 Prepare Comparable Inputs

Choose a reference with similar subject matter, light direction and lighting contrast. Write an intent such as “Keep the soft gray of a rainy day and let the orange coat stand out against a cooler environment.” Name two things to protect, such as the face and gray road. Set the crop and baseline white balance first. LumaSway honors embedded RGB or grayscale ICC profiles, treats untagged raster images as sRGB, and measures both renders in sRGB. A malformed or unsupported embedded profile returns a decode error.

### 8.2 Compare Tone and Choose What to Transfer

Read `lumaP50` for the center of the tonal distribution and `lumaSpan` (`lumaP95 - lumaP05`) for the spread between the tails. If the medians are close and the reference has a narrower spread, check which end makes the difference. Then try a small change to `light.blacks`, `light.highlights` or the master curve. A curve maps input on the horizontal axis to output on the vertical axis. A steeper segment expands separations in that range. A gradual shoulder compresses bright values. Check the shirt, clouds or lamp for texture. `nearWhiteRatio` describes area near white. Assess sensor or single-channel clipping separately.

### 8.3 Choose the Tool by Its Reach

Assign each color a role before adjusting it. If both the white wall and gray road look green, check the light and the green–magenta white balance. For blue-green shadows with credible neutrals, try `grading.shadows`. If only a blue road sign draws too much attention, try `hsl.blue.sat` and check the blue coat and sky for spillover. A subject and background that share a hue require spatial selection for independent local changes. Study a film reference in three passes. Look at the black and white transitions, follow the color across tonal ranges, then examine grain at the output size.

Primary calibration changes channel foundations, selective color changes complementary components by color category, and a channel mixer combines inputs into an output channel. LumaSway's individual RGB curves each map one channel. `curve.master` applies the same mapping to all three, so check its effect on colored areas too. `grading.balance` changes the shadow-to-highlight pivot, while the renderer determines the falloffs. The course's ACR blending control, intersected masks and color layers illustrate how to choose adjustments by scope. The LumaSway exercise below measures and reviews those effects. [Course items 21–30](thomas-color-course-audit.md#tools-and-techniques)

### 8.4 Run a Local Before-and-After Check

The included color charts are enough to practice exposure, shadow tint, sampling after a rotation and exporting a committed edit. [Color chart exercises](grading-examples.md#color-chart-labs)

```sh
lumasway project create --input photo.jpg --project study.photoproj --json
lumasway compare --project study.photoproj --reference reference.jpg --json
lumasway ai plan --profile mock --project study.photoproj --prompt 'Protect highlights and cool the scene slightly' --out draft.json --json
lumasway compare --project study.photoproj --reference reference.jpg --plan draft.json --strength 0.5 --json
lumasway preview --project study.photoproj --plan draft.json --strength 0.5 --out draft.png --json
```

The `mock` profile supplies a local starting plan. Use the photo and the report to decide which relationships to transfer. A handwritten `EditPlan` also works with `--plan`. Agents can call the MCP `compare_grading` tool and pass `plan` as an object. `current` describes the current recipe, `reference` uses the default recipe, and `candidate` describes the optional plan rendered against `baseRevision`. With no plan, `candidate` is `null`. Each scope measures an sRGB render with a longest edge of at most 512 pixels and reports the actual input classification and decoder.

`shadows`, `midtones` and `highlights` divide encoded luma at `0.25` and `0.70`. `pixelRatio` is the band's share of the frame. Within each band, `neutralRatio` counts pixels whose largest and smallest RGB channels differ by less than `0.08`. `hueRatios` reports the shares in twelve 30° bins, starting with `[0°,30°)`. Reds near `360°` occur in the last bin. The neutral share and hue bins sum to approximately 1 in a populated band. An empty band reports zeros. Inspect the image to confirm focal points, skin colors and local transitions.

<a id="paired-sampling"></a>

### 8.5 Sample Corresponding Areas

Read the whole-frame tonal structure first. Then pick the same visual role in each image, such as a lit white shirt, midtone skin or shaded sky. The locations can differ. Match material, light direction and visual role as closely as the scenes allow. If the reference face has higher `L*`, check the direction and occlusion of the light before lifting the subject. Then check the chroma separation between the face and a neutral surface. A red coat in your photo and a navy coat in the reference can share a similar lightness relationship while keeping their own colors. [Course item 17 at 16:45](https://www.bilibili.com/cheese/play/ep72466) · [Item 32 at 09:40 and 17:35](https://www.bilibili.com/cheese/play/ep72483) · [Item 33 at 15:18](https://www.bilibili.com/cheese/play/ep72480)

Save the paired regions to `samples.json`. Use `0–1` fractions from the top-left corner of each rendered frame for `x`, `y`, `width` and `height`.

```json
[
  {
    "label": "lit white shirt",
    "current": {"x": 0.45, "y": 0.51, "width": 0.06, "height": 0.05},
    "reference": {"x": 0.32, "y": 0.58, "width": 0.05, "height": 0.05}
  }
]
```

```sh
lumasway compare --project study.photoproj --reference reference.jpg --plan draft.json \
  --strength 0.5 --samples samples.json --json
```

MCP `compare_grading` accepts the same array in `samples`. The candidate uses the `current` region by default. Supply a `candidate` rectangle when a crop or rotation moves the intended patch. Each sample reports `pixelCount`, `meanSrgb` encoded from a linear-light average, and `labD65` (`L*`, `a*`, `b*`) and `chroma` for that average color. `hueDegrees` gives the Lab-derived LCh hue angle and is `null` for chroma below 1. Use a common reference white and color-management path when comparing Lab values. Samples come from the same render at up to 512 px on the longest side. Inspect small patches and patches that cross boundaries in the image. Try two areas within one shirt and check whether the shaded patch keeps a believable lightness and color relationship to the lit patch.

### 8.6 Test One Teal-and-Orange Relationship in Three Scenes

| Scene | First experiment | What to check |
| :--- | :--- | :--- |
| City at night | Preserve detail in lamps and wet reflections, add a little teal to shadows, and keep existing warm signs. | Sign lettering and street or building outlines are still legible. |
| Overcast street | Keep the bright gray base, draw the background hues closer together, and let a raincoat or lamp provide a small warm accent. | Check the gray road, the haze, and the coat edges. The scene can keep its naturally soft contrast. |
| Environmental portrait | Confirm the light and color on the face, then start with cool hues present in the background. Apply any global cooling or teal shadow grade gently. | Compare skin, the whites of the eyes, clothing and hair edges to check for spillover. |

Rewrite the goal as a visible check. “The background is cooler, the raincoat is the clearest warm accent, and the gray road and face still look natural.” Keep previews at 50% and 100% strength and use this check at the intended output size before committing the recipe.

<a id="scene-presets"></a>

### 8.7 Choose a preset for the light in the scene

Start with the light and colors already in the photograph. For a street at dusk, try Blue Hour to keep the deep sky and warm windows. To draw attention to a red umbrella, try Red in the Crowd from the same starting revision. Compare both at 50% strength. Check the umbrella, skin and wet pavement. The second look adjusts hues across the frame, including a passerby’s red coat.

| Subject | Looks to try | What to check at full size |
| :--- | :--- | :--- |
| Travel and snapshots | Daylight Slide, Instant Diary | Cloud detail and skin in shade |
| Streets and live music | Noon Facades, Bleach Bypass, Red in the Crowd, Violet Stage | Halos along roofs, dark girders, other red objects and faces under spotlights |
| Flowers and still life | Petal Light, Window Table | Petal veins, white ceramic rims and wood grain |
| Seasons and changing light | Mist over Water, Snow Detail, Maple Canopy, Blue Hour, Milky Way | Foreground silhouettes, footprints, red leaves and faint stars |
| Prints | Platinum Print, Cyanotype, Salted Paper | Paper whites, dark textures and midtone color |

At full strength all three print presets clear the three grading tints and the active LUT. The imported LUT remains in the project. Platinum Print sets saturation to `-100` and resets the RGB channel curves. Cyanotype and Salted Paper use `-97` and `-95` respectively to retain traces of the original color, then use RGB channel curves to tint the print. Review the changes in the context of any earlier edits.

On Mac, search the gallery by name and use the information button to open the references. The CLI lists the same catalog. These commands show how Blue Hour would change an existing project at half strength without saving a revision.

```sh
lumasway preset list --json
lumasway preset apply --project study.photoproj --preset blue-hour --strength 0.5 --dry-run --json
```

LumaSway designed the 32 additional recipes independently. Visual references include [Kodak’s daylight reversal film](https://www.kodak.com/en/still-film/product/professional/ektachrome-e100-film/), [Adobe’s window light exercise](https://lightroom.adobe.com/academy/genres/food/window-light), [Tom Bol’s autumn photography](https://www.nikonusa.com/learn-and-explore/c/tips-and-techniques/autumn-impressions-tips-for-photographing-fall-color) and [a cyanotype in the National Gallery of Art](https://www.nga.gov/artworks/136408-untitled). The recipes approximate visual qualities without bundling third-party presets or LUTs.

<a id="preset-study"></a>

Try [Compare looks](style-review.md) to check the scene and measure a suggested strength. Keep a deliberate silhouette even when it falls outside a reference range.

### 8.8 Practice with community photographs and tutorials

Identify what the photographer captured on location, what the editor can separate in tone and color, and which detail should prompt you to lower the strength. These are selected LumaSway settings at full strength from a default recipe. The creators provided visual references and teaching material. They did not supply or endorse these numbers. Video references use public titles and descriptions.

| Category and looks | Experiment in the manual controls | What to check |
| :--- | :--- | :--- |
| Portrait · Flash Diary, Under the Trees | Try highlights `-37` and contrast `+16` on a [compact-camera flash portrait](https://www.bilibili.com/video/BV1oX4y1o75i/). For [foliage in shade](https://www.bilibili.com/video/BV1jK411879r/) try green saturation `-32`, green luminance `-12` and orange luminance `+9`. | Watch forehead reflections, green clothing and reflected light on skin. |
| Portrait · Deep Skin in Daylight, Backlit Portrait | Study [Tara Pixley’s portrait in natural light](https://lightroom.adobe.com/learn/tutorial/f5bb3d83-04bc-460b-8470-6e83111eb253). Check the cheek after raising shadows to `+12`. For [backlighting](https://lightroom.adobe.com/learn/tutorial/ba43a0d0-705d-4a25-9683-5f8f7b540173), try shadows `+44` and highlights `-44`. | Watch for detail in hair and overly flat background shadows. |
| Night · Neon Circuit, Traffic Ribbons | For [neon](https://www.bilibili.com/video/BV1JT4y1M7WA/) separate signs with blue hue `-30` and purple hue `+27`. For [traffic trails](https://lightroom.adobe.com/learn/tutorial/8bed2c6e-3daa-47cb-bcf0-ab4f7028772f) lower highlights to `-39` and try red luminance `+10`. | The lights and trails must already be present. Inspect lettering and bright edges. |
| Streets and architecture · Rain on Glass, Blocks of Color | Try contrast `-9` and texture `+17` for mist and droplets in [rainy streets](https://iso.500px.com/10-rainy-day-photo-tricks/). Try blue luminance `-14` and yellow saturation `+12` for [graphic street colors](https://blog.flickr.net/all/2026/11/18/in-frame-with-flickr-chasing-color/). | Look for droplets in focus or distinct patches of color. |
| Travel · Island Water, Shallow Reef | For the [sea surface](https://www.bilibili.com/video/BV1ku4y1G7qW/) try aqua luminance `+16` and blue luminance `-9` to separate depths. For [underwater scenes](https://dan.org/alert-diver/article/recovering-color-in-underwater-photography/) raise the middle of the red curve and lower the blue. | Check the sky above water. Underwater correction depends on remaining red information. |
| Travel · Dune Lines, Summer Postcard | Study [Thomas Chu’s desert light](https://chuweimin.com/en/tutorials/a/dunhuang-desert-sandstorm/) with contrast `+17` and texture `+15`. Try exposure `+0.25 EV` and highlights `-35` on [sunny streets](https://fujixweekly.com/2024/06/04/california-summer-fujifilm-x100vi-x-trans-v-film-simulation-recipe/). | Look for existing dune shadows and inspect texture on white walls. |
| Food and still life · Dark Cocoa, White Studio | For [low-key desserts](https://twolovesstudio.com/blog/modifiers-for-food-photographers/) try orange luminance `-10` and texture `+14`. For [products on white](https://www.bhphotovideo.com/explora/photography/tips-and-solutions/tips-for-clean-backgrounds) try whites `+14` and highlights `-20`. | Preserve dark plate edges. Uneven backgrounds need separate correction. |
| Film · Cross Process, Monochrome · Paper Silhouette | For [cross processing](https://fujixweekly.com/2018/10/15/my-fujifilm-x100f-cross-process-film-simulation-recipe/) lift green in the shadows and lower blue in highlights with RGB curves. For [silhouettes](https://www.nikonusa.com/learn-and-explore/c/tips-and-techniques/how-to-shoot-a-silhouette) try saturation `-100`, shadows `-35` and a dark toe on the master curve. | Cross processing alters skin. Silhouettes need clear outlines. At full strength Paper Silhouette resets existing tints, channel curves and LUT. |

For the full recipe, find its ID in `result.presets` from `lumasway preset list --json`. Follow the controls and values in `operations`. A `reset` returns a control to its default. Curves use 0–1 input and output coordinates, grading hues use degrees and exposure uses EV. Compare the preset preview with the manual result from the same starting revision.

<a id="featured-looks"></a>

### 8.9 Insta and Photographers

Swipe through Looks on iPhone. A01–A10 are Insta looks and B01–B10 are photographer studies. Compare 50% and full strength on the same photo. Tap Recipe for the name, changes and references. LumaSway independently designed all 20 looks. Names credit photographic influences. The photographers supplied no settings or endorsements. The light, framing and timing come from your photo.

| Starting light | Try | Check |
| --- | --- | --- |
| Soft window light or pale clothes | A01 Oat Cream, A02 Peach Veil, A03 Matcha Latte | Compare white cups, skin and leaf veins. Preserve facial contours in [pastel portraits](https://www.adobe.com/products/photoshop-lightroom/lightroom-presets/portrait.html). |
| Sun, flash or backlight | A04 Mint Pool, A05 Honey Hour, A09 Sunwashed Roll, A10 Soda Pop | Watch reflections and hair highlights. Compare [VSCO on direct light](https://vsco.co/archive/journal/new-vsco-cam-presets-available-now) with [Adobe on faded color](https://www.adobe.com/learn/lightroom-cc/web/photo-editing-instagram-lightroom-mobile). |
| Dark backgrounds, metal or night lights | A06 Black Cherry, A07 Silver Street, A08 Midnight Denim | Look at texture in red objects, metal edges and noise in deep blues. |
| A small street accent or strong sun | B01 Leiter · Red Umbrella, B04 Eggleston · Dye, B05 Webb · High Sun, B06 Shore · Roadside | Compare a small accent behind wet glass in [Leiter](https://www.saulleiterfoundation.org/biography) with sun and deep shadow in [Webb](https://www.magnumphotos.com/arts-culture/las-calles-in-the-spirit-of-youth/). Check faces in shade. |
| Reflections, dusk or environmental portraits | B02 Kawauchi · Glimmer, B07 Gruyaert · Coast, B09 Meyerowitz · Dusk, B08 McCurry · Scarlet | Compare midtones in [Illuminance](https://rinkokawauchi.com/publications/430/) and [Cape Light](https://www.joelmeyerowitz.com/publications-/cape-light-new-edition). Check for reflected reds on skin. |
| Raking light or a quiet sea | B03 Fan Ho · Alley, B10 Sugimoto · Horizon | Separate figures from haze or soften ripples. At full strength both clear grading tints, RGB channel curves and the active LUT. Imported files remain available. |

Preview both changes from the same revision without saving either.

```sh
lumasway preset apply --project study.photoproj --preset ins-oat --strength 0.5 --dry-run --json
lumasway preset apply --project study.photoproj --preset leiter-umbrella --strength 0.5 --dry-run --json
```

## 9. References & Copyright Attribution

This handbook is an original technical synthesis by LumaSway built on optical/colorimetric first principles, drawing conceptual inspiration from the following educators, authors, and open-source projects. All rights belong to their respective creators:

1. **Thomas Chu (Thomas看看世界)**, *后期调色全靠感觉？浅谈主色调、聚焦色和辅助色理论在摄影后期中的应用*, Tuchong: <https://thomaskksj.tuchong.com/t/46608705/> (Dominant / Focal / Subordinate color role theory, warm-cool separation, tone-before-color discipline)
2. **JustYøu**, *【值得收藏】全网终于有人把后期调色说清楚了！摄影调色没思路？这个视频帮你建立完整的调色体系*, YouTube: <https://www.youtube.com/watch?v=CrOHvPpduag> (Tone-skeleton / Color-foundation / Style-identity hierarchy, skin-tone guardrails, moving beyond blind presets)
3. **Great Big Photography World**, *Photo Editing Workflow Tutorial: 101 Guide*: <https://greatbigphotographyworld.com/blog/photo-editing-workflow-tutorial> (Structured step-by-step editing workflow order from framing and WB through tonal, color, sharpening, and export)
4. **Alexis Van Hurkman**, *Color Correction Handbook: Professional Techniques for Video and Cinema* (Peachpit Press) (Primary Contrast before Primary Color Balance, Primary vs. Secondary grading separation, scope-first grading)
5. **Ansel Adams**, *The Negative* (Zone 0–X tonal mapping framework)
6. **darktable Project**, *Scene-Referred Workflow Documentation*: <https://docs.darktable.org/> (Linear scene-referred vs. perceptual display-referred pipeline architecture)
7. The [LumaSway grading knowledge base](../../knowledge/grading-styles.json) records the settings, use cases, pitfalls and references for all 100 built-in presets.
