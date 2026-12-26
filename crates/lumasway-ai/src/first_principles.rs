//! First-principles subjective-style-to-parameter decomposition and guardrail enforcement.
//!
//! Translates free-form bilingual aesthetic descriptions into structured tonal/color axes,
//! adapts knowledge-base style recipes to the photo's measured telemetry (`ImageStats` and
//! optional `GradingScope`), and sanitizes both online BYOK and offline candidate plans.

use crate::AiPlanRequest;
use lumasway_contract::{
    EditOperation, EditPlan, EditRecipe, InputClassification, SmartPreset, control_catalog,
    smart_presets,
};
use serde_json::json;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TonalKey {
    High,
    Low,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ContrastFeel {
    Soft,
    Hard,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ClarityMode {
    CrispPop,
    MatteFilm,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ColorTempIntent {
    Warm,
    Cool,
    WarmCoolSplit,
    Monochrome,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ChromaIntent {
    Muted,
    Vivid,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct SubjectiveIntent {
    pub is_zh: bool,
    pub tonal_key: Option<TonalKey>,
    pub contrast: Option<ContrastFeel>,
    pub clarity_mode: Option<ClarityMode>,
    pub color_temp: Option<ColorTempIntent>,
    pub chroma: Option<ChromaIntent>,
    pub protect_portrait: bool,
    pub protect_sky: bool,
    pub protect_shadow_detail: bool,
    pub preserve_silhouette: bool,
    pub preserve_haze: bool,
    pub no_brighten: bool,
    pub explicit_brighten: bool,
    pub gentle_brighten: bool,
    pub explicit_darken: bool,
    pub explicit_soften_contrast: bool,
    pub explicit_reduce_saturation: bool,
}

impl SubjectiveIntent {
    pub fn has_subjective_axes(&self) -> bool {
        self.tonal_key.is_some()
            || self.contrast.is_some()
            || self.clarity_mode.is_some()
            || self.color_temp.is_some()
            || self.chroma.is_some()
    }

    /// Concise human-readable description of the decoded first-principles axes.
    pub fn describe_axes(&self) -> String {
        let mut parts: Vec<&str> = Vec::new();
        if self.is_zh {
            match (self.tonal_key, self.contrast) {
                (Some(TonalKey::High), Some(ContrastFeel::Soft)) => parts.push("高调软反差影调"),
                (Some(TonalKey::High), Some(ContrastFeel::Hard)) => parts.push("高调硬朗反差影调"),
                (Some(TonalKey::High), None) => parts.push("偏明亮高调基准"),
                (Some(TonalKey::Low), Some(ContrastFeel::Hard)) => parts.push("低调戏剧硬反差影调"),
                (Some(TonalKey::Low), Some(ContrastFeel::Soft)) => parts.push("低调柔和雾面影调"),
                (Some(TonalKey::Low), None) => parts.push("偏沉稳低调基准"),
                (None, Some(ContrastFeel::Soft)) => parts.push("柔和低反差过渡"),
                (None, Some(ContrastFeel::Hard)) => parts.push("立体硬朗反差"),
                (None, None) => {}
            }
            match self.clarity_mode {
                Some(ClarityMode::CrispPop) => parts.push("黑白场锚定与去灰通透"),
                Some(ClarityMode::MatteFilm) => parts.push("胶片微抬黑位与银盐质感"),
                None => {}
            }
            match self.color_temp {
                Some(ColorTempIntent::Warm) => parts.push("暖调环境主色"),
                Some(ColorTempIntent::Cool) => parts.push("冷调环境主色"),
                Some(ColorTempIntent::WarmCoolSplit) => parts.push("冷暗暖亮互补色彩分离"),
                Some(ColorTempIntent::Monochrome) => parts.push("纯粹黑白单色明度结构"),
                None => {}
            }
            match self.chroma {
                Some(ChromaIntent::Muted) => parts.push("克制低饱和净化杂色"),
                Some(ChromaIntent::Vivid) => parts.push("明快清透色彩活力"),
                None => {}
            }
            if parts.is_empty() {
                "温和平衡影调与色彩层次".into()
            } else {
                parts.join(" + ")
            }
        } else {
            match (self.tonal_key, self.contrast) {
                (Some(TonalKey::High), Some(ContrastFeel::Soft)) => {
                    parts.push("high-key soft tone")
                }
                (Some(TonalKey::High), Some(ContrastFeel::Hard)) => {
                    parts.push("high-key crisp tone")
                }
                (Some(TonalKey::High), None) => parts.push("high-key tonal base"),
                (Some(TonalKey::Low), Some(ContrastFeel::Hard)) => {
                    parts.push("low-key dramatic contrast")
                }
                (Some(TonalKey::Low), Some(ContrastFeel::Soft)) => parts.push("low-key matte tone"),
                (Some(TonalKey::Low), None) => parts.push("low-key moody base"),
                (None, Some(ContrastFeel::Soft)) => parts.push("soft gentle contrast"),
                (None, Some(ContrastFeel::Hard)) => parts.push("crisp sculpted contrast"),
                (None, None) => {}
            }
            match self.clarity_mode {
                Some(ClarityMode::CrispPop) => parts.push("anchored black/white clarity & dehaze"),
                Some(ClarityMode::MatteFilm) => parts.push("matte film roll-off & grain"),
                None => {}
            }
            match self.color_temp {
                Some(ColorTempIntent::Warm) => parts.push("warm dominant palette"),
                Some(ColorTempIntent::Cool) => parts.push("cool dominant palette"),
                Some(ColorTempIntent::WarmCoolSplit) => {
                    parts.push("complementary warm/cool separation")
                }
                Some(ColorTempIntent::Monochrome) => {
                    parts.push("pure monochrome luminance geometry")
                }
                None => {}
            }
            match self.chroma {
                Some(ChromaIntent::Muted) => parts.push("restrained chroma & distraction cleanup"),
                Some(ChromaIntent::Vivid) => parts.push("lively clean chroma"),
                None => {}
            }
            if parts.is_empty() {
                "balanced tonal separation and natural color".into()
            } else {
                parts.join(" + ")
            }
        }
    }
}

pub fn parse_subjective_intent(prompt: &str) -> SubjectiveIntent {
    let is_zh = prompt
        .chars()
        .any(|c| ('\u{4E00}'..='\u{9FFF}').contains(&c));
    let p = prompt.to_lowercase();
    let has = |terms: &[&str]| terms.iter().any(|t| p.contains(t));

    let no_brighten = has(&[
        "without brightening",
        "don't brighten",
        "do not brighten",
        "不要提亮",
        "不提亮",
        "别提亮",
        "不要提高曝光",
    ]);
    let explicit_darken = has(&[
        "darken",
        "lower exposure",
        "reduce exposure",
        "整体压暗",
        "压暗整体",
        "降低曝光",
        "调暗一点",
        "暗一点",
    ]);
    let explicit_brighten = !no_brighten
        && !explicit_darken
        && has(&[
            "brighten",
            "raise exposure",
            "lift exposure",
            "提亮",
            "提高曝光",
            "增加曝光",
            "整体亮一点",
            "亮一点",
        ]);
    let has_exposure_amount = ["ev", "stop", "档", "级"].iter().any(|unit| {
        p.match_indices(unit).any(|(offset, _)| {
            p[..offset]
                .trim_end()
                .chars()
                .next_back()
                .is_some_and(|c| c.is_ascii_digit())
        })
    });
    let gentle_brighten = explicit_brighten
        && !has_exposure_amount
        && has(&["gently", "slightly", "a little", "轻轻", "稍微", "一点"]);
    let protect_shadow_detail = has(&[
        "reveal shadow detail",
        "preserve shadow detail",
        "preserve detail in the shadows",
        "bring out shadow detail",
        "保留暗部细节",
        "保留阴影细节",
        "保护暗部细节",
        "提亮暗部细节",
    ]) && !has(&[
        "don't reveal shadow detail",
        "do not reveal shadow detail",
        "don't preserve shadow detail",
        "do not preserve shadow detail",
        "without revealing shadow detail",
        "without lifting shadows",
        "crush the shadows",
        "不要保留暗部细节",
        "无需保留暗部细节",
        "不必保留暗部细节",
        "不提亮阴影",
        "压低阴影",
        "压低暗部",
    ]);
    let explicit_soften_contrast = has(&[
        "soften the contrast",
        "soften contrast",
        "reduce contrast",
        "降低对比度",
        "对比度稍微降低",
        "反差低一点",
        "低反差",
    ]);
    let explicit_reduce_saturation = has(&[
        "reduce overall saturation",
        "reduce saturation",
        "lower saturation",
        "desaturate slightly",
        "降低饱和度",
        "降低整体饱和度",
        "减少饱和度",
        "不要太艳",
        "别太艳",
    ]);

    let tonal_key = if explicit_darken
        || has(&[
            "low-key", "low key", "moody", "noir", "暗调", "低调", "黑金", "深邃", "阴郁", "暗黑",
            "夜景",
        ]) {
        Some(TonalKey::Low)
    } else if !no_brighten
        && has(&[
            "high-key",
            "high key",
            "airy",
            "luminous",
            "日系",
            "空气感",
            "高调",
            "清新",
            "清透",
            "明亮",
        ])
    {
        Some(TonalKey::High)
    } else {
        None
    };

    let contrast = if explicit_soften_contrast
        || has(&[
            "soft",
            "gentle",
            "creamy",
            "pastel",
            "柔和",
            "软调",
            "奶油",
            "温柔",
            "日系",
            "莫兰迪",
        ]) {
        Some(ContrastFeel::Soft)
    } else if has(&[
        "hard contrast",
        "high contrast",
        "punchy",
        "dramatic",
        "gritty",
        "硬调",
        "高反差",
        "强对比",
        "硬朗",
        "大片",
        "黑金",
        "刀锋",
    ]) {
        Some(ContrastFeel::Hard)
    } else {
        None
    };

    let clarity_mode = if has(&[
        "flat",
        "hazy",
        "washed out",
        "clean pop",
        "crisp",
        "发灰",
        "太灰",
        "去灰",
        "蒙了层雾",
        "不通透",
        "通透",
    ]) {
        Some(ClarityMode::CrispPop)
    } else if has(&[
        "film",
        "analog",
        "vintage",
        "retro",
        "matte",
        "less digital",
        "胶片",
        "复古",
        "不要数码味",
        "雾面",
        "港风",
        "柯达",
        "富士",
    ]) {
        Some(ClarityMode::MatteFilm)
    } else {
        None
    };

    let color_temp = if has(&[
        "bw",
        "b&w",
        "black and white",
        "black-and-white",
        "monochrome",
        "黑白",
        "单色",
    ]) {
        Some(ColorTempIntent::Monochrome)
    } else if has(&[
        "teal and orange",
        "teal & orange",
        "warm cool",
        "warm-cool",
        "cinematic",
        "wong kar",
        "hong kong",
        "black gold",
        "青橙",
        "冷暖对比",
        "冷暖分离",
        "电影感",
        "港风",
        "王家卫",
        "黑金",
    ]) {
        Some(ColorTempIntent::WarmCoolSplit)
    } else if has(&[
        "cool",
        "cold",
        "nordic",
        "iceland",
        "cyan",
        "blue tone",
        "冷调",
        "偏冷",
        "冷一点",
        "清冷",
        "冷峻",
        "北欧",
        "冰岛",
        "蓝调",
    ]) {
        Some(ColorTempIntent::Cool)
    } else if has(&[
        "warm",
        "golden",
        "sunset",
        "amber",
        "autumn",
        "暖调",
        "偏暖",
        "暖一点",
        "温暖",
        "日落",
        "黄金",
        "夕阳",
        "晚霞",
        "琥珀",
        "暖阳",
    ]) {
        Some(ColorTempIntent::Warm)
    } else {
        None
    };

    let chroma = if explicit_reduce_saturation
        || has(&[
            "muted",
            "morandi",
            "editorial",
            "minimal",
            "clean color",
            "clashing colors",
            "莫兰迪",
            "高级灰",
            "低饱和",
            "杂志风",
            "克制",
            "杂色",
            "压杂色",
            "太杂",
            "显脏",
            "高级感",
        ]) {
        Some(ChromaIntent::Muted)
    } else if has(&[
        "vivid",
        "vibrant",
        "summer sky",
        "anime",
        "鲜艳",
        "宫崎骏",
        "夏日晴空",
        "鲜活",
    ]) {
        Some(ChromaIntent::Vivid)
    } else {
        None
    };

    SubjectiveIntent {
        is_zh,
        tonal_key,
        contrast,
        clarity_mode,
        color_temp,
        chroma,
        protect_portrait: has(&[
            "portrait", "skin", "face", "person", "人像", "人物", "肤色", "皮肤", "脸",
        ]),
        protect_sky: has(&[
            "sky",
            "cloud",
            "highlight",
            "snow",
            "天空",
            "云",
            "高光",
            "雪",
        ]),
        protect_shadow_detail,
        preserve_silhouette: has(&["silhouette", "剪影"]),
        preserve_haze: has(&[
            "keep haze",
            "keep mist",
            "keep fog",
            "保留雾",
            "薄雾",
            "保留薄雾",
        ]),
        no_brighten,
        explicit_brighten,
        gentle_brighten,
        explicit_darken,
        explicit_soften_contrast,
        explicit_reduce_saturation,
    }
}

/// Retrieve matching styles combining lexical hits with first-principles tonal/color axis alignment.
pub fn retrieve_matching_styles_first_principles(
    prompt: &str,
    max_results: usize,
) -> Vec<SmartPreset> {
    let q = prompt.to_lowercase();
    let intent = parse_subjective_intent(prompt);

    let mut scored: Vec<(usize, SmartPreset)> = smart_presets()
        .into_iter()
        .filter_map(|style| {
            let mut lexical = 0usize;
            if q.contains(&style.id.to_lowercase())
                || q.contains(&style.name.en.to_lowercase())
                || q.contains(&style.name.zh_cn.to_lowercase())
            {
                lexical += 12;
            }
            for tag in &style.tags {
                let t = tag.to_lowercase();
                if t.len() >= 2 && q.contains(&t) {
                    lexical += 3;
                }
            }

            let mut structural = 0usize;
            if let Some(key) = intent.tonal_key {
                let want = match key {
                    TonalKey::High => "high",
                    TonalKey::Low => "low",
                };
                if style.tonal_profile.key == want {
                    structural += 2;
                }
            }
            if let Some(c) = intent.contrast {
                let want = match c {
                    ContrastFeel::Soft => "soft",
                    ContrastFeel::Hard => "hard",
                };
                if style.tonal_profile.contrast == want {
                    structural += 2;
                }
            }
            if let Some(cm) = intent.clarity_mode {
                let want = match cm {
                    ClarityMode::CrispPop => "crisp",
                    ClarityMode::MatteFilm => "matte",
                };
                if style.tonal_profile.finish == want {
                    structural += 2;
                }
            }
            if let Some(ct) = intent.color_temp {
                let want = match ct {
                    ColorTempIntent::Warm => "warm",
                    ColorTempIntent::Cool => "cool",
                    ColorTempIntent::WarmCoolSplit => "warm-cool",
                    ColorTempIntent::Monochrome => "monochrome",
                };
                if style.color_roles.temperature == want {
                    structural += 3;
                }
            }
            if let Some(ch) = intent.chroma {
                let want = match ch {
                    ChromaIntent::Muted => "muted",
                    ChromaIntent::Vivid => "vivid",
                };
                if style.color_roles.chroma == want {
                    structural += 2;
                }
            }

            // Require either an explicit lexical match OR multi-axis structural agreement (>= 5)
            // so narrow corrective tweaks ("太灰不通透", "降低饱和度") stay surgical rather than
            // dragging in a full stylized preset.
            let qualifies = lexical >= 3 || structural >= 5;
            qualifies.then_some((lexical + structural, style))
        })
        .collect();

    scored.sort_by_key(|a| std::cmp::Reverse(a.0));
    scored
        .into_iter()
        .take(max_results)
        .map(|(_, s)| s)
        .collect()
}

fn upsert_op(ops: &mut Vec<EditOperation>, id: &str, value: serde_json::Value, reason: String) {
    if let Some(existing) = ops.iter_mut().find(|o| o.control_id() == id) {
        *existing = EditOperation::Set {
            id: id.into(),
            value,
            reason: Some(reason),
        };
    } else {
        ops.push(EditOperation::Set {
            id: id.into(),
            value,
            reason: Some(reason),
        });
    }
}

fn find_scalar(ops: &[EditOperation], id: &str) -> Option<f64> {
    ops.iter().find_map(|o| match o {
        EditOperation::Set { id: oid, value, .. } if oid == id => value.as_f64(),
        _ => None,
    })
}

fn find_scalar_or_reset(ops: &[EditOperation], id: &str, default: f64) -> Option<f64> {
    ops.iter().find_map(|op| match op {
        EditOperation::Set { id: key, value, .. } if key == id => value.as_f64(),
        EditOperation::Reset { id: key, .. } if key == id => Some(default),
        _ => None,
    })
}

/// Recognize an intact visible task line, never a hidden instruction or a
/// partial keyword match. Edited templates revert to ordinary free text.
pub(crate) fn technical_task(prompt: &str) -> Option<&'static str> {
    let line = prompt.lines().next()?.trim();
    lumasway_contract::photo_skills()
        .iter()
        .find(|task| {
            matches!(task.id.as_str(), "finish" | "tone" | "series" | "match")
                && (line == task.prompt.en || line == task.prompt.zh_cn)
        })
        .map(|task| task.id.as_str())
}

fn technical_edits(req: &AiPlanRequest, task: &str, zh: bool) -> Vec<EditOperation> {
    let mut ops = Vec::new();
    let mut add = |id: &str, value: f64, cn: &str, en: &str| {
        upsert_op(&mut ops, id, json!(value), if zh { cn } else { en }.into());
    };
    let r = &req.current_recipe;
    match task {
        "finish" => {
            // Preview-scale high-frequency residuals also respond to texture.
            // Use a bounded starting point and never claim a sensor noise level.
            let residual = req
                .photo_analysis
                .as_ref()
                .map(|a| a.composition.noise_sigma);
            if let Some(sigma) = residual.filter(|s| *s > 0.) {
                let suggested = f64::from(sigma).round().clamp(3., 18.);
                if suggested > r.detail_denoise {
                    add(
                        "detail.denoise",
                        suggested,
                        "在平滑区域检查去噪是否抹去纹理",
                        "Check smooth areas for smeared texture",
                    );
                }
            }
            let lift = if residual.is_some_and(|s| s > 10.) {
                3.
            } else {
                7.
            };
            add(
                "detail.sharpness",
                (r.detail_sharpness + lift).min(100.),
                "放大检查高反差边缘的光晕",
                "Inspect high-contrast edges for halos at full size",
            );
        }
        "series" => {
            let span = req.stats.luma_p95 - req.stats.luma_p05;
            add(
                "light.contrast",
                if span < 0.55 { 7. } else { -6. },
                "为组照建立温和反差，逐张复核曝光",
                "Start with gentle contrast and review exposure per photo",
            );
            add(
                "color.vibrance",
                6.,
                "统一低饱和色彩，白平衡留给各张照片",
                "Lift muted colors and leave white balance to each photo",
            );
        }
        _ => {
            let clipped = req.stats.highlight_clip_ratio > 0.01 || req.stats.luma_p95 > 0.92;
            if clipped {
                add(
                    "light.highlights",
                    (r.light_highlights - 16.).max(-100.),
                    "压低亮部，检查接近白场的细节",
                    "Ease highlights and check near-white detail",
                );
            }
            if req.stats.luma_p25 < 0.25
                && !parse_subjective_intent(&req.prompt).preserve_silhouette
            {
                add(
                    "light.shadows",
                    (r.light_shadows + 8.).min(100.),
                    "轻提暗部，检查黑位",
                    "Lift deep tones gently and check the black point",
                );
            }
            if ops.is_empty() {
                upsert_op(
                    &mut ops,
                    "light.contrast",
                    json!(if req.stats.luma_p95 - req.stats.luma_p05 < 0.6 {
                        5.
                    } else {
                        -4.
                    }),
                    if zh {
                        "轻调反差，保留现有光线"
                    } else {
                        "Balance contrast while retaining the lighting"
                    }
                    .into(),
                );
            }
        }
    }
    ops
}

/// Synthesize a photo-aware, first-principles offline grading plan grounded in `ImageStats`,
/// optional `GradingScope`, decoded `SubjectiveIntent`, and matched knowledge-base styles.
pub fn synthesize_first_principles_plan(
    req: &AiPlanRequest,
    matched_styles: &[SmartPreset],
) -> (String, EditPlan) {
    let mut intent = parse_subjective_intent(&req.prompt);
    let mut protected_notes: Vec<String> = Vec::new();
    if !intent.protect_portrait
        && intent.color_temp != Some(ColorTempIntent::Monochrome)
        && req
            .photo_analysis
            .as_ref()
            .and_then(|a| a.skin.as_ref())
            .is_some()
    {
        intent.protect_portrait = true;
        protected_notes.push(if intent.is_zh {
            "画面检出可信人像肤色区域，自动启用肤色自然保护".into()
        } else {
            "detected verified portrait skin tones and enabled automatic skin protection".into()
        });
    }
    let is_zh = intent.is_zh;
    let luma_span = (req.stats.luma_p95 - req.stats.luma_p05).max(0.0);
    let mut ops: Vec<EditOperation> = Vec::new();

    // 1. Telemetry diagnosis (Layer 2: Measure first)
    let diag_text = if is_zh {
        let mut d = format!(
            "当前画面中位亮度 p50={:.2}、跨度 {:.2}（近白 {:.1}%、近黑 {:.1}%）",
            req.stats.luma_p50,
            luma_span,
            req.stats.highlight_clip_ratio * 100.0,
            req.stats.shadow_clip_ratio * 100.0,
        );
        if let Some(scope) = &req.grading_scope {
            d.push_str(&format!(
                "，三段分布暗/中/亮占比 {:.0}%/{:.0}%/{:.0}%",
                scope.shadows.pixel_ratio * 100.0,
                scope.midtones.pixel_ratio * 100.0,
                scope.highlights.pixel_ratio * 100.0,
            ));
        }
        if let Some(analysis) = &req.photo_analysis {
            d.push_str(&format!(
                "，影调属「{}」，配色「{}」（咬合 {:.0}%），明暗色偏分离 {:.1}",
                analysis.tonal.label.zh_cn,
                analysis.harmony.label.zh_cn,
                analysis.harmony.score * 100.0,
                analysis.zone_bias.split_tone_distance,
            ));
        }
        d
    } else {
        let mut d = format!(
            "Measured frame luma p50={:.2}, span {:.2} (near-white {:.1}%, near-black {:.1}%)",
            req.stats.luma_p50,
            luma_span,
            req.stats.highlight_clip_ratio * 100.0,
            req.stats.shadow_clip_ratio * 100.0,
        );
        if let Some(scope) = &req.grading_scope {
            d.push_str(&format!(
                ", shadow/mid/highlight shares {:.0}%/{:.0}%/{:.0}%",
                scope.shadows.pixel_ratio * 100.0,
                scope.midtones.pixel_ratio * 100.0,
                scope.highlights.pixel_ratio * 100.0,
            ));
        }
        if let Some(analysis) = &req.photo_analysis {
            d.push_str(&format!(
                ", tonal class '{}', {} harmony ({:.0}%), split-tone {:.1}",
                analysis.tonal.label.en,
                analysis.harmony.label.en,
                analysis.harmony.score * 100.0,
                analysis.zone_bias.split_tone_distance,
            ));
        }
        d
    };

    // 2. Ground in matched style ONLY when the user asked for a style/multi-axis mood,
    //    NOT when they only asked for a single corrective tweak like "太灰不通透".
    let is_pure_corrective_clarity = intent.clarity_mode == Some(ClarityMode::CrispPop)
        && intent.color_temp.is_none()
        && intent.tonal_key.is_none()
        && intent.chroma.is_none()
        && matched_styles
            .first()
            .is_some_and(|s| s.id == "hamada-airy-jp");

    let prompt = req.prompt.to_lowercase();
    let is_global_temperature_adjustment = matches!(
        intent.color_temp,
        Some(ColorTempIntent::Cool | ColorTempIntent::Warm)
    ) && [
        "overall color balance",
        "overall white balance",
        "整体色温",
        "整体白平衡",
    ]
    .iter()
    .any(|term| prompt.contains(term));

    let active_style = if is_pure_corrective_clarity || is_global_temperature_adjustment {
        None
    } else {
        matched_styles.first()
    };

    if let Some(style) = active_style {
        ops.extend(style.operations.clone());

        // Adapt style exposure to THIS photo's actual luminance rather than pasting blindly.
        if let Some(exp) = find_scalar(&ops, "light.exposure") {
            let delta = exp - req.current_recipe.light_exposure;
            if delta > 0.25 && (req.stats.luma_p50 > 0.55 || req.stats.highlight_clip_ratio > 0.04) {
                let adapted = req.current_recipe.light_exposure + (delta * 0.4).min(0.15);
                upsert_op(
                    &mut ops,
                    "light.exposure",
                    json!(adapted),
                    if is_zh {
                        format!(
                            "原图已偏亮或高光接近上限，将风格曝光收敛至 {:+.2} EV 以保护亮部",
                            adapted
                        )
                    } else {
                        format!(
                            "Trimmed style exposure to {:+.2} EV because the input is already bright or near highlight clipping",
                            adapted
                        )
                    },
                );
            } else if delta < -0.10 && req.stats.luma_p50 < 0.28 && !intent.explicit_darken {
                ops.retain(|o| o.control_id() != "light.exposure");
                protected_notes.push(if is_zh {
                    "底片本身偏暗，跳过风格负曝光并保留暗部结构".into()
                } else {
                    "skipped negative style exposure on an already-dark input".into()
                });
            }
        }
    }

    // 3. First-principles tonal skeleton (Layer 3)
    if intent.no_brighten {
        ops.retain(|o| o.control_id() != "light.exposure");
    } else if intent.explicit_darken {
        let target = (req.current_recipe.light_exposure - 0.35).clamp(-5.0, 5.0);
        upsert_op(
            &mut ops,
            "light.exposure",
            json!(target),
            if is_zh {
                "按你的要求适度压低整体曝光，沉稳画面明度"
            } else {
                "Lower overall exposure gently per request"
            }
            .into(),
        );
    } else if intent.explicit_brighten {
        let target = modest_exposure_target(req);
        upsert_op(
            &mut ops,
            "light.exposure",
            json!(target),
            if is_zh {
                format!(
                    "适度提高曝光至 {:+.2} EV，改善偏暗观感并留意亮部余量",
                    target
                )
            } else {
                format!(
                    "Lift exposure to {:+.2} EV while checking highlight headroom",
                    target
                )
            },
        );
        upsert_op(
            &mut ops,
            "light.shadows",
            json!(24.0),
            if is_zh {
                "温和打开暗部细节 +24，避免阴影发闷"
            } else {
                "Open shadows +24 to reveal dark tonal detail"
            }
            .into(),
        );
    } else if req.stats.luma_p50 < 0.28
        && intent.tonal_key != Some(TonalKey::Low)
        && !intent.preserve_silhouette
        && active_style.is_none()
    {
        // Only auto-lift underexposed images when the user did NOT ask for a low-key/silhouette look!
        upsert_op(
            &mut ops,
            "light.exposure",
            json!((req.current_recipe.light_exposure + 0.35).min(5.0)),
            if is_zh {
                "当前画面整体偏暗（p50 < 0.28），轻提曝光 +0.35 EV 建立正常中间调骨架"
            } else {
                "Input median is dark (p50 < 0.28); lift exposure +0.35 EV to establish midtone structure"
            }
            .into(),
        );
        upsert_op(
            &mut ops,
            "light.shadows",
            json!(26.0),
            if is_zh {
                "打开暗部纹理 +26，避免主体阴影死黑"
            } else {
                "Open shadow detail +26 to prevent crushed dark areas"
            }
            .into(),
        );
    }

    // Highlight protection when stats or user flags bright skies/highlights
    if (req.stats.highlight_clip_ratio > 0.04 || intent.protect_sky)
        && find_scalar(&ops, "light.highlights").is_none_or(|v| v > -20.0)
    {
        upsert_op(
            &mut ops,
            "light.highlights",
            json!(-34.0),
            if is_zh {
                "压低高光 -34，回收天空与受光面细节避免惨白溢出"
            } else {
                "Pull highlights -34 to recover sky and bright highlight texture"
            }
            .into(),
        );
        if intent.protect_sky {
            upsert_op(
                &mut ops,
                "hsl.blue.lum",
                json!(-20.0),
                if is_zh {
                    "通过降低蓝色明度 -20 让天空更深邃，而非暴拉蓝色饱和度"
                } else {
                    "Deepen sky via blue luminance (-20) instead of pushing artificial blue saturation"
                }
                .into(),
            );
            protected_notes.push(if is_zh {
                "压回高光并用蓝色明度稳住天空层次".into()
            } else {
                "protected sky highlights and deepened blue luminance cleanly".into()
            });
        }
    }

    // First-principles Clarity / "通透感" (anchor endpoints + dehaze + midtone clarity, NOT blind exposure!)
    if intent.clarity_mode == Some(ClarityMode::CrispPop) && active_style.is_none() {
        upsert_op(
            &mut ops,
            "light.blacks",
            json!(-14.0),
            if is_zh {
                "轻压黑位 -14 锚定暗部端点，从根源去除画面发灰感"
            } else {
                "Anchor black point (-14) to remove flat haze instead of washing out with exposure"
            }
            .into(),
        );
        upsert_op(
            &mut ops,
            "light.whites",
            json!(12.0),
            if is_zh {
                "轻提白色阶 +12 拉开动态跨度，增强干净通透感"
            } else {
                "Lift whites +12 to widen tonal span cleanly"
            }
            .into(),
        );
        if !intent.preserve_haze {
            upsert_op(
                &mut ops,
                "light.dehaze",
                json!(16.0),
                if is_zh {
                    "去雾 +16 扣除暗部灰雾偏移，恢复远景与主体层次"
                } else {
                    "Apply +16 dehaze to subtract atmospheric veil"
                }
                .into(),
            );
        }
        if !intent.protect_portrait && intent.contrast != Some(ContrastFeel::Soft) {
            upsert_op(
                &mut ops,
                "detail.clarity",
                json!(12.0),
                if is_zh {
                    "适度提升清晰度 +12 增强中频立体感（人像皮肤需注意克制）"
                } else {
                    "Add moderate +12 clarity for mid-frequency crispness"
                }
                .into(),
            );
        }
    } else if intent.clarity_mode == Some(ClarityMode::MatteFilm) && active_style.is_none() {
        upsert_op(
            &mut ops,
            "light.highlights",
            json!(-24.0),
            if is_zh {
                "柔和压回高光 -24，模拟胶片高光肩部滚降"
            } else {
                "Soften highlights (-24) for negative-film shoulder roll-off"
            }
            .into(),
        );
        upsert_op(
            &mut ops,
            "effects.fade",
            json!(10.0),
            if is_zh {
                "轻抬黑位褪色 +10，消除生硬数码死黑"
            } else {
                "Lift matte black floor (+10 fade) to soften digital contrast"
            }
            .into(),
        );
        upsert_op(
            &mut ops,
            "effects.grain",
            json!(18.0),
            if is_zh {
                "加入细腻银盐颗粒 +18 提升胶片触感"
            } else {
                "Add fine silver grain (+18) for analog texture"
            }
            .into(),
        );
    }

    // Explicit contrast & saturation refinements
    if intent.explicit_soften_contrast {
        let target = (req.current_recipe.light_contrast - 15.0).clamp(-100.0, 100.0);
        upsert_op(
            &mut ops,
            "light.contrast",
            json!(target),
            if is_zh {
                "柔和降低整体对比度，让明暗过渡更平缓"
            } else {
                "Soften overall contrast for gentler tonal transitions"
            }
            .into(),
        );
    } else if intent.contrast == Some(ContrastFeel::Hard)
        && find_scalar(&ops, "light.contrast").is_none()
    {
        upsert_op(
            &mut ops,
            "light.contrast",
            json!(22.0),
            if is_zh {
                "提升对比度 +22 强化明暗骨架与戏剧张力"
            } else {
                "Boost contrast +22 for structured tonal drama"
            }
            .into(),
        );
    }

    if intent.explicit_reduce_saturation
        || (intent.chroma == Some(ChromaIntent::Muted) && active_style.is_none())
    {
        let target = (req.current_recipe.color_saturation - 20.0).clamp(-100.0, 100.0);
        upsert_op(
            &mut ops,
            "color.saturation",
            json!(target),
            if is_zh {
                "克制全局饱和度，净化杂色呈现高级耐看色调"
            } else {
                "Restrain global saturation to reduce visual clutter"
            }
            .into(),
        );
    }

    // 4. First-principles color role & temperature mapping (Layer 4)
    match intent.color_temp {
        Some(ColorTempIntent::Cool) if active_style.is_none() => {
            if req.classification.is_raw() {
                upsert_op(
                    &mut ops,
                    "wb.kelvin",
                    json!(4800.0),
                    if is_zh {
                        "RAW 白平衡调至 4800 K，奠定清冷环境主色调"
                    } else {
                        "Set RAW white balance to 4800 K for a cool dominant atmosphere"
                    }
                    .into(),
                );
            } else {
                upsert_op(
                    &mut ops,
                    "color.warmth",
                    json!(-16.0),
                    if is_zh {
                        "色温微向左偏 -16，建立清爽冷调环境底色"
                    } else {
                        "Cool global warmth (-16) to establish a calm cool backdrop"
                    }
                    .into(),
                );
            }
            if intent.protect_portrait {
                upsert_op(
                    &mut ops,
                    "hsl.orange.lum",
                    json!(10.0),
                    if is_zh {
                        "整体偏冷时轻提橙色明度 +10 保护人物肤色通透"
                    } else {
                        "Lift orange luminance (+10) to keep skin tones healthy under cool balance"
                    }
                    .into(),
                );
                protected_notes.push(if is_zh {
                    "已保护橙色肤色带避免偏冷显灰".into()
                } else {
                    "protected orange skin tones against cool cast".into()
                });
            }
        }
        Some(ColorTempIntent::Warm) if active_style.is_none() => {
            if req.classification.is_raw() {
                upsert_op(
                    &mut ops,
                    "wb.kelvin",
                    json!(6400.0),
                    if is_zh {
                        "RAW 白平衡升至 6400 K，营造暖阳金色环境主色"
                    } else {
                        "Warm RAW white balance to 6400 K for golden warmth"
                    }
                    .into(),
                );
            } else {
                upsert_op(
                    &mut ops,
                    "color.warmth",
                    json!(16.0),
                    if is_zh {
                        "色温向右偏 +16，增添温暖柔和阳光氛围"
                    } else {
                        "Warm color balance (+16) for sunlit golden atmosphere"
                    }
                    .into(),
                );
            }
        }
        Some(ColorTempIntent::Monochrome) => {
            upsert_op(
                &mut ops,
                "color.saturation",
                json!(-100.0),
                if is_zh {
                    "饱和度拉至 -100，抽离色度专注黑白明暗几何"
                } else {
                    "Desaturate fully (-100) for pure monochrome luminance form"
                }
                .into(),
            );
            if find_scalar(&ops, "light.contrast").is_none() {
                upsert_op(
                    &mut ops,
                    "light.contrast",
                    json!(28.0),
                    if is_zh {
                        "增强对比度 +28，突出黑白影调结构与张力"
                    } else {
                        "Boost contrast +28 to strengthen monochrome tonal structure"
                    }
                    .into(),
                );
            }
        }
        _ => {}
    }

    // Fallback: small, surgical, reviewable enhancement when prompt is very generic
    if ops.is_empty() {
        upsert_op(
            &mut ops,
            "light.contrast",
            json!(12.0),
            if is_zh {
                "适度增加对比度 +12，拉开主体与背景明暗层次"
            } else {
                "Add +12 contrast to separate tonal depth cleanly"
            }
            .into(),
        );
        if luma_span < 0.55 && !intent.preserve_haze {
            upsert_op(
                &mut ops,
                "light.dehaze",
                json!(10.0),
                if is_zh {
                    "画面动态跨度偏窄，轻度去雾 +10 提升通透度"
                } else {
                    "Tonal span is narrow; apply subtle +10 dehaze for clarity"
                }
                .into(),
            );
        }
        upsert_op(
            &mut ops,
            "color.vibrance",
            json!(10.0),
            if is_zh {
                "温和提升自然饱和度 +10，保持肤色与高饱和区自然"
            } else {
                "Lift vibrance +10 to enliven muted hues while protecting skin"
            }
            .into(),
        );
    }

    if let Some(task) = technical_task(&req.prompt) {
        ops = technical_edits(req, task, is_zh);
        if task == "match" {
            protected_notes.push(
                if is_zh {
                    "未读入参考图，仅提供基础影调建议"
                } else {
                    "No reference image supplied. Basic tone adjustments only."
                }
                .into(),
            );
        }
    }

    let mut plan = EditPlan {
        schema_version: lumasway_contract::SCHEMA_VERSION,
        asset_id: req.asset_id.clone(),
        base_revision: req.base_revision,
        request_id: req.request_id.clone(),
        summary: None,
        intent_understanding: None,
        operations: ops,
    };

    // 5. Enforce deterministic first-principles guardrails (Layer 5)
    let guardrail_notes = sanitize_and_enforce_guardrails(&mut plan, req, &intent);
    protected_notes.extend(guardrail_notes);

    // 6. Compose transparent 3-part intentUnderstanding
    let style_part = if let Some(style) = active_style {
        if is_zh {
            format!(
                "主观意图拆解为「{}」，对齐知识库「{}」（主色：{}；聚焦：{}）",
                intent.describe_axes(),
                style.name.zh_cn,
                style.color_roles.dominant,
                style.color_roles.focal,
            )
        } else {
            format!(
                "Decoded aesthetic as ({}), matched to '{}' (dominant: {}; focal: {})",
                intent.describe_axes(),
                style.name.en,
                style.color_roles.dominant,
                style.color_roles.focal,
            )
        }
    } else if is_zh {
        format!(
            "将你的主观需求「{}」按第一性原理拆解为「{}」",
            req.prompt,
            intent.describe_axes()
        )
    } else {
        format!(
            "Decomposed '{}' from first principles into ({})",
            req.prompt,
            intent.describe_axes()
        )
    };

    let mut intent_parts = vec![diag_text, style_part];
    if !protected_notes.is_empty() {
        intent_parts.push(if is_zh {
            format!("护栏与保护：{}", protected_notes.join("、"))
        } else {
            format!("Guardrails & protections: {}", protected_notes.join("; "))
        });
    }
    let intent_text = intent_parts.join("。");

    let summary = if let Some(style) = active_style {
        if is_zh {
            format!(
                "基于「{}」与第一性原理诊断生成 {} 项调色动作",
                style.name.zh_cn,
                plan.operations.len()
            )
        } else {
            format!(
                "Proposed {} first-principles adjustments grounded in '{}'",
                plan.operations.len(),
                style.name.en
            )
        }
    } else if is_zh {
        format!(
            "按第一性原理与直方图诊断生成 {} 项精简调色动作",
            plan.operations.len()
        )
    } else {
        format!(
            "Proposed {} reviewable first-principles adjustments",
            plan.operations.len()
        )
    };

    plan.summary = Some(summary);
    plan.intent_understanding = Some(intent_text.clone());
    (intent_text, plan)
}

/// Sanitize and enforce first-principles guardrails on ANY candidate plan (online BYOK or offline).
///
/// - Normalizes known LLM control-ID aliases (`color.temperature` -> `color.warmth`/`wb.kelvin`,
///   `colorSaturation` -> `color.saturation`, `light.clarity` -> `detail.clarity`,
///   `light.texture` -> `detail.texture`, RAW/raster WB swap).
/// - Clamps out-of-range scalar values cleanly to catalog bounds.
/// - Enforces documented mutual-exclusion guardrails (B&W resetting downstream colorizers,
///   `blacks` vs `fade` cancellation check, portrait/soft clarity cap, and exposure protection).
pub fn sanitize_and_enforce_guardrails(
    plan: &mut EditPlan,
    req: &AiPlanRequest,
    intent: &SubjectiveIntent,
) -> Vec<String> {
    let is_zh = intent.is_zh;
    let is_raw = req.classification.is_raw();
    let catalog = control_catalog();
    let mut notes: Vec<String> = Vec::new();

    // 1. Alias normalization & RAW/raster white-balance mapping + catalog range clamping
    for op in &mut plan.operations {
        match op {
            EditOperation::Set { id, value, .. } => {
                let normalized_id = normalize_control_alias(id, is_raw, value);
                if normalized_id != *id {
                    *id = normalized_id;
                }
                if let Some(spec) = catalog.iter().find(|c| c.id == *id)
                    && let (Some(min), Some(max), Some(v)) = (spec.min, spec.max, value.as_f64())
                    && (v < min || v > max)
                {
                    let clamped = v.clamp(min, max);
                    *value = json!(clamped);
                }
            }
            EditOperation::Reset { id, .. } => {
                let mut dummy = serde_json::Value::Null;
                let normalized_id = normalize_control_alias(id, is_raw, &mut dummy);
                if normalized_id != *id {
                    *id = normalized_id;
                }
            }
        }
    }

    // Drop any operation still inapplicable to this input classification (e.g. unknown or mismatched).
    plan.operations.retain(|op| {
        catalog
            .iter()
            .find(|c| c.id == op.control_id())
            .is_some_and(|c| req.classification.allows(c.applicability))
    });

    let scope = crate::edit_scope::EditScope::parse(req);
    // Locked operations must not trigger other adjustments (e.g. a denied
    // desaturation must not generate downstream monochrome resets).
    let scope_note = scope.enforce(&mut plan.operations, is_zh);

    // 2. Monochrome cleanliness guardrail:
    //    `color.saturation = -100` runs in Stage A BEFORE Display HSL, 3-Way Grading, Curves, and LUT.
    //    Drop no-op HSL ops and reset downstream colorizers so pure B&W stays genuinely neutral.
    let is_bw = find_scalar(&plan.operations, "color.saturation").is_some_and(|v| v <= -99.5);
    if is_bw {
        let had_hsl = plan
            .operations
            .iter()
            .any(|o| o.control_id().starts_with("hsl."));
        plan.operations
            .retain(|o| !o.control_id().starts_with("hsl."));
        if had_hsl {
            notes.push(if is_zh {
                "移除纯黑白管线中无作用的 HSL 项".into()
            } else {
                "removed no-op HSL ops under pure monochrome".into()
            });
        }

        let neutral = EditRecipe::default();
        let mut reset_any = false;
        for id in [
            "grading.shadows.sat",
            "grading.midtones.sat",
            "grading.highlights.sat",
            "curve.red",
            "curve.green",
            "curve.blue",
            "look.lut",
        ] {
            let previously_set = req.current_recipe.get(id) != neutral.get(id);
            let proposed = plan.operations.iter().any(|o| o.control_id() == id);
            if (previously_set || proposed) && scope.allows(id) {
                plan.operations.retain(|o| o.control_id() != id);
                plan.operations.push(EditOperation::Reset {
                    id: id.into(),
                    reason: Some(
                        if is_zh {
                            "清除会在去饱和后重新着色的下游调整，保持纯粹黑白"
                        } else {
                            "Reset downstream colorizing control so monochrome stays neutral"
                        }
                        .into(),
                    ),
                });
                reset_any = true;
            }
        }
        if reset_any {
            notes.push(if is_zh {
                "已重置下游着色项确保纯黑白无偏色".into()
            } else {
                "reset downstream colorizers for clean monochrome".into()
            });
        }
    }

    // 3. Blacks vs Fade self-cancellation guardrail
    if let (Some(blacks), Some(fade)) = (
        find_scalar(&plan.operations, "light.blacks"),
        find_scalar(&plan.operations, "effects.fade"),
    ) && blacks < -25.0
        && fade > 15.0
    {
        upsert_op(
            &mut plan.operations,
            "light.blacks",
            json!(-18.0),
            if is_zh {
                "护栏修正：同时重压黑位与高褪色会互相抵消，将黑位温和回调至 -18"
            } else {
                "Guardrail: eased blacks to -18 so heavy crushed blacks do not fight lifted fade"
            }
            .into(),
        );
        notes.push(if is_zh {
            "缓和黑位与褪色冲突".into()
        } else {
            "resolved blacks-vs-fade conflict".into()
        });
    }

    // 4. Portrait / soft-look clarity cap guardrail
    let has_verified_skin = req
        .photo_analysis
        .as_ref()
        .and_then(|a| a.skin.as_ref())
        .is_some();
    if (intent.protect_portrait || has_verified_skin || intent.contrast == Some(ContrastFeel::Soft))
        && let Some(clarity) = find_scalar(&plan.operations, "detail.clarity")
        && clarity > 10.0
    {
        upsert_op(
            &mut plan.operations,
            "detail.clarity",
            json!(6.0),
            if is_zh {
                "护栏修正：人像或柔和风格限制清晰度上限至 +6，避免皮肤粗糙与生硬光晕"
            } else {
                "Guardrail: capped clarity at +6 to protect skin texture and soft transitions"
            }
            .into(),
        );
        notes.push(if is_zh {
            "人像/柔和模式限制清晰度防止皮肤显糙".into()
        } else {
            "capped clarity for portrait/soft protection".into()
        });
    }

    // 5. Apply the requested exposure limits before the generic highlight guard.
    if intent.no_brighten {
        let count = plan.operations.len();
        plan.operations
            .retain(|op| op.control_id() != "light.exposure");
        if plan.operations.len() < count {
            notes.push(if is_zh {
                "按要求保留当前整体曝光".into()
            } else {
                "Kept the current global exposure as requested".into()
            });
        }
    } else if intent.gentle_brighten {
        let target = modest_exposure_target(req);
        let exposure = find_scalar_or_reset(&plan.operations, "light.exposure", 0.0);
        if exposure.is_some_and(|value| value > target) {
            let reason = if is_zh {
                format!("按轻微提亮的要求，将整体曝光限制在 {target:+.2} EV")
            } else {
                format!("Limited global exposure to {target:+.2} EV for the requested gentle lift")
            };
            upsert_op(
                &mut plan.operations,
                "light.exposure",
                json!(target),
                reason.clone(),
            );
            notes.push(reason);
        }
    } else if req.stats.highlight_clip_ratio > 0.04
        && !intent.explicit_brighten
        && let Some(exp) = find_scalar(&plan.operations, "light.exposure")
        && exp - req.current_recipe.light_exposure > 0.35 + 1e-9
    {
        upsert_op(
            &mut plan.operations,
            "light.exposure",
            json!(modest_exposure_target(req)),
            if is_zh {
                "护栏修正：高光接近上限，将曝光增幅限制在 +0.25 EV 防止天空死白"
            } else {
                "Guardrail: capped exposure boost at +0.25 EV to prevent highlight clipping"
            }
            .into(),
        );
        notes.push(if is_zh {
            "限制高光溢出场景的曝光增幅".into()
        } else {
            "capped exposure lift under highlight clipping risk".into()
        });
    }

    let current_shadows = req.current_recipe.light_shadows;
    if intent.explicit_brighten
        && intent.protect_shadow_detail
        && !intent.preserve_silhouette
        && find_scalar_or_reset(&plan.operations, "light.shadows", 0.0)
            .is_some_and(|value| value < current_shadows)
    {
        let target = (current_shadows + 12.0).min(100.0);
        let reason = if is_zh {
            "修正阴影方向，保留暗部纹理".to_owned()
        } else {
            "Corrected the shadow adjustment to preserve dark detail".to_owned()
        };
        upsert_op(
            &mut plan.operations,
            "light.shadows",
            json!(target),
            reason.clone(),
        );
        notes.push(reason);
    }

    // Automatic guardrails may also synthesize operations. Keep the final
    // plan inside the same allowlist without undoing numerical safety caps.
    plan.operations.retain(|op| scope.allows(op.control_id()));
    notes.extend(scope_note);
    notes
}

fn modest_exposure_target(req: &AiPlanRequest) -> f64 {
    let delta = if req.stats.highlight_clip_ratio > 0.04 {
        0.25
    } else {
        0.40
    };
    (req.current_recipe.light_exposure + delta).clamp(-5.0, 5.0)
}

fn normalize_control_alias(id: &str, is_raw: bool, value: &mut serde_json::Value) -> String {
    match id {
        "colorSaturation" => "color.saturation".into(),
        "light.clarity" => "detail.clarity".into(),
        "light.texture" => "detail.texture".into(),
        "color.temperature" | "wb.temperature" => {
            if is_raw {
                if let Some(v) = value.as_f64()
                    && (-100.0..=100.0).contains(&v)
                {
                    *value = json!((5500.0 + v * 25.0).clamp(2000.0, 12000.0));
                }
                "wb.kelvin".into()
            } else {
                if let Some(k) = value.as_f64()
                    && k > 500.0
                {
                    *value = json!(((k - 5500.0) / 25.0).clamp(-100.0, 100.0));
                }
                "color.warmth".into()
            }
        }
        "color.warmth" if is_raw => {
            if let Some(v) = value.as_f64() {
                *value = json!((5500.0 + v * 25.0).clamp(2000.0, 12000.0));
            }
            "wb.kelvin".into()
        }
        "wb.kelvin" if !is_raw => {
            if let Some(k) = value.as_f64() {
                *value = json!(((k - 5500.0) / 25.0).clamp(-100.0, 100.0));
            }
            "color.warmth".into()
        }
        "color.tint" if is_raw => "wb.tint".into(),
        "wb.tint" if !is_raw => "color.tint".into(),
        other => other.into(),
    }
}

/// Convenience helper for converting `InputClassification` into a human-readable WB hint.
pub fn wb_controls_hint(classification: InputClassification) -> &'static str {
    if classification.is_raw() {
        "wb.kelvin (2000..12000 K) and wb.tint (-100..100)"
    } else {
        "color.warmth (-100..100) and color.tint (-100..100)"
    }
}
