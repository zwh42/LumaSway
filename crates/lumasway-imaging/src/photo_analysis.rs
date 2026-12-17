//! Photographic color, tone, composition, skin-tone, and broadcast-scope analysis engine.
//!
//! Clean-room Apache-2.0 implementation built on standard colorimetry (OKLab, CIE L*a*b*,
//! CIEDE2000, BT.709 luma, BT.601 CbCr, McCamy CCT, Adams 11-zone exposure mapping, and
//! angular color-harmony templates). Operates on rendered display sRGB frames (<= 512 px) so
//! CLI, MCP, AI advisor, and GUI consume the exact same quantitative telemetry.

use super::{DecodedImage, ImagingError, RenderOptions, RenderedImage, display_luma, render_cpu};
use lumasway_color::{
    TargetColorSpace, approx_cct_from_xyz, ciede2000_lab, oklab_chroma, oklab_to_srgb,
    rgb_to_hsl, srgb_to_lab_d65, srgb_to_oklab, srgb_to_xyz_d65, xyz_d65_to_lab,
};
use lumasway_contract::{EditRecipe, InputClassification, LocalizedText};
use serde::{Deserialize, Serialize};
use std::f64::consts::PI;

mod layout;
pub use layout::{Accent, Advice, ColorLayout};
pub const SCRUB_PREVIEW_MAX_EDGE: u32 = 768;
pub const WORK_PREVIEW_MAX_EDGE: u32 = 1600;
const ANALYSIS_MAX_EDGE: u32 = 512;
const OKLAB_HUE_CHROMA_MIN: f64 = 0.02;
const ACCENT_CHROMA_MIN: f64 = 0.075;
const HIGH_CHROMA_PROTECT_MIN: f64 = 0.09;
const NEUTRAL_CHROMA_MAX: f64 = 0.03;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum TonalKeyClass {
    Low,
    Mid,
    High,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum TonalSpanClass {
    Short,
    Medium,
    Long,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TonalAnalysis {
    pub zones: [f32; 11],
    pub key: TonalKeyClass,
    pub contrast: TonalSpanClass,
    pub is_full_range: bool,
    pub label: LocalizedText,
    pub description: LocalizedText,
    pub mean_luma: f32,
    pub median_luma: f32,
    pub std_luma: f32,
    pub luma_p01: f32,
    pub luma_p99: f32,
    pub luma_span: f32,
    pub over_clip_ratio: f32,
    pub under_clip_ratio: f32,
    pub warmth_score: f32,
    pub approx_cct_kelvin: Option<u32>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ColorRole {
    Dominant,
    Focal,
    Subordinate,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PaletteSwatch {
    pub hex: String,
    pub srgb: [f32; 3],
    pub hsl: [f32; 3],
    pub weight: f32,
    pub is_accent: bool,
    pub role: ColorRole,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum HarmonyKind {
    Achromatic,
    Monochromatic,
    Analogous,
    Complementary,
    SplitComplementary,
    Triadic,
    Square,
    Tetradic,
    DominantAccent,
    Scattered,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ColorHarmony {
    pub kind: HarmonyKind,
    pub score: f32,
    pub key_hues: Vec<f32>,
    pub label: LocalizedText,
    pub description: LocalizedText,
    pub chromatic_ratio: f32,
    pub mean_hue_degrees: Option<f32>,
    pub hue_hist_36: Vec<f32>,
    pub sat_hist_20: [f32; 20],
    pub mean_saturation: f32,
    pub saturation_std: f32,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ZoneBiasEntry {
    pub share: f32,
    pub hex: String,
    pub lab_d65: [f64; 3],
    pub chroma_spread: f32,
    pub cast_label: LocalizedText,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ZoneColorBias {
    pub shadows: Option<ZoneBiasEntry>,
    pub midtones: Option<ZoneBiasEntry>,
    pub highlights: Option<ZoneBiasEntry>,
    pub overall: ZoneBiasEntry,
    pub split_tone_distance: f32,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RadarAxis {
    pub id: String,
    pub label: LocalizedText,
    pub value: u8,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SkinToneAnalysis {
    pub pixel_ratio: f32,
    pub hex: String,
    pub lab_d65: [f64; 3],
    pub hue_degrees: f32,
    pub saturation: f32,
    pub value: f32,
    pub in_natural_range: bool,
    pub note: LocalizedText,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompositionAnalysis {
    #[serde(default)]
    pub color_layout: Option<ColorLayout>,
    pub edge_density: f32,
    pub orientations_12: [f32; 12],
    pub dominant_angle_degrees: u16,
    pub horizon_angle_degrees: Option<f32>,
    pub horizon_confidence: f32,
    pub visual_center: [f32; 2],
    pub thirds_distance: f32,
    pub near_rule_of_thirds: bool,
    pub horizontal_symmetry: f32,
    pub brightness_grid_3x3: [f32; 9],
    pub center_luma: f32,
    pub edge_luma: f32,
    pub sharpness_score: f32,
    pub noise_sigma: f32,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PhotoAnalysis {
    pub width: u32,
    pub height: u32,
    pub classification: InputClassification,
    pub decoder: String,
    pub tonal: TonalAnalysis,
    pub palette: Vec<PaletteSwatch>,
    pub harmony: ColorHarmony,
    pub zone_bias: ZoneColorBias,
    pub radar: [RadarAxis; 6],
    pub skin: Option<SkinToneAnalysis>,
    pub composition: CompositionAnalysis,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BroadcastScopes {
    pub waveform_cols: u16,
    pub waveform_bins: u16,
    pub luma_waveform_b64: String,
    pub parade_cols: u16,
    pub parade_bins: u16,
    pub parade_r_b64: String,
    pub parade_g_b64: String,
    pub parade_b_b64: String,
    pub vectorscope_size: u16,
    pub vectorscope_b64: String,
    pub skin_line_degrees: f32,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RadarDelta {
    pub id: String,
    pub label: LocalizedText,
    pub current: u8,
    pub reference: u8,
    pub delta: i16,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ZoneBiasDelta {
    pub zone: String,
    pub delta_l: f64,
    pub delta_a: f64,
    pub delta_b: f64,
    pub delta_e2000: f64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PhotoAnalysisDiff {
    pub mean_luma_delta: f32,
    pub luma_span_delta: f32,
    pub warmth_delta: f32,
    pub split_tone_delta: f32,
    pub tonal_key_matches: bool,
    pub harmony_matches: bool,
    pub radar_deltas: [RadarDelta; 6],
    pub zone_deltas: Vec<ZoneBiasDelta>,
    pub skin_delta_e2000: Option<f64>,
    pub skin_hue_delta: Option<f32>,
    pub highlights: Vec<LocalizedText>,
}

/// Compact token-efficient projection of `PhotoAnalysis` for LLM colorist prompts.
#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PhotoAnalysisAiSummary {
    pub tonal_label_en: String,
    pub tonal_key: TonalKeyClass,
    pub tonal_contrast: TonalSpanClass,
    pub is_full_range: bool,
    pub mean_luma: f32,
    pub luma_span: f32,
    pub warmth_score: f32,
    pub approx_cct_kelvin: Option<u32>,
    pub harmony_kind: HarmonyKind,
    pub harmony_score: f32,
    pub chromatic_ratio: f32,
    pub split_tone_distance: f32,
    pub shadow_cast: String,
    pub midtone_cast: String,
    pub highlight_cast: String,
    pub palette: Vec<(String, ColorRole, f32)>,
    pub skin_detected: bool,
    pub skin_hue_degrees: Option<f32>,
    pub skin_in_natural_range: Option<bool>,
    pub horizon_angle_degrees: Option<f32>,
    pub horizon_confidence: f32,
}

impl PhotoAnalysis {
    pub fn compact_ai_summary(&self) -> PhotoAnalysisAiSummary {
        let cast_of = |z: &Option<ZoneBiasEntry>| {
            z.as_ref()
                .map(|e| {
                    format!(
                        "{} (Lab {:.0},{:.1},{:.1})",
                        e.cast_label.en, e.lab_d65[0], e.lab_d65[1], e.lab_d65[2]
                    )
                })
                .unwrap_or_else(|| "none".into())
        };
        PhotoAnalysisAiSummary {
            tonal_label_en: self.tonal.label.en.clone(),
            tonal_key: self.tonal.key,
            tonal_contrast: self.tonal.contrast,
            is_full_range: self.tonal.is_full_range,
            mean_luma: round3(self.tonal.mean_luma),
            luma_span: round3(self.tonal.luma_span),
            warmth_score: (self.tonal.warmth_score * 10.0).round() / 10.0,
            approx_cct_kelvin: self.tonal.approx_cct_kelvin,
            harmony_kind: self.harmony.kind,
            harmony_score: round3(self.harmony.score),
            chromatic_ratio: round3(self.harmony.chromatic_ratio),
            split_tone_distance: (self.zone_bias.split_tone_distance * 10.0).round() / 10.0,
            shadow_cast: cast_of(&self.zone_bias.shadows),
            midtone_cast: cast_of(&self.zone_bias.midtones),
            highlight_cast: cast_of(&self.zone_bias.highlights),
            palette: self
                .palette
                .iter()
                .take(6)
                .map(|s| (s.hex.clone(), s.role, round3(s.weight)))
                .collect(),
            skin_detected: self.skin.is_some(),
            skin_hue_degrees: self.skin.as_ref().map(|s| (s.hue_degrees * 10.0).round() / 10.0),
            skin_in_natural_range: self.skin.as_ref().map(|s| s.in_natural_range),
            horizon_angle_degrees: self
                .composition
                .horizon_angle_degrees
                .map(|a| (a * 10.0).round() / 10.0),
            horizon_confidence: round3(self.composition.horizon_confidence),
        }
    }
}

pub fn build_working_copy(src: &DecodedImage, max_edge: u32) -> DecodedImage {
    let longest = src.width.max(src.height);
    if longest <= max_edge || max_edge == 0 {
        return src.clone();
    }
    let scale = f64::from(max_edge) / f64::from(longest);
    let nw = ((f64::from(src.width) * scale).round() as u32).max(1);
    let nh = ((f64::from(src.height) * scale).round() as u32).max(1);

    // Bilinear downsample directly in Linear Rec.2020 f32 so slider previews preserve full headroom.
    let mut out = Vec::with_capacity((nw * nh) as usize);
    let sw = src.width as usize;
    let sh = src.height as usize;
    for y in 0..nh {
        let fy = (y as f32 + 0.5) * (sh as f32 / nh as f32) - 0.5;
        let y0 = (fy.floor().max(0.0) as usize).min(sh - 1);
        let y1 = (y0 + 1).min(sh - 1);
        let ty = (fy - y0 as f32).clamp(0.0, 1.0);
        for x in 0..nw {
            let fx = (x as f32 + 0.5) * (sw as f32 / nw as f32) - 0.5;
            let x0 = (fx.floor().max(0.0) as usize).min(sw - 1);
            let x1 = (x0 + 1).min(sw - 1);
            let tx = (fx - x0 as f32).clamp(0.0, 1.0);

            let p00 = src.pixels[y0 * sw + x0];
            let p10 = src.pixels[y0 * sw + x1];
            let p01 = src.pixels[y1 * sw + x0];
            let p11 = src.pixels[y1 * sw + x1];
            let mut rgb = [0.0f32; 3];
            for k in 0..3 {
                let top = p00[k] + (p10[k] - p00[k]) * tx;
                let bot = p01[k] + (p11[k] - p01[k]) * tx;
                rgb[k] = top + (bot - top) * ty;
            }
            out.push(rgb);
        }
    }

    DecodedImage {
        width: nw,
        height: nh,
        pixels: out,
        classification: src.classification,
        decoder: src.decoder.clone(),
        scene_referred: src.scene_referred,
        source_icc_bytes: src.source_icc_bytes.clone(),
    }
}

/// Both cached sessions and standalone analyses use the same linear preview pyramid.
pub fn analysis_input(src: &DecodedImage) -> std::borrow::Cow<'_, DecodedImage> {
    match src.width.max(src.height) {
        0..=SCRUB_PREVIEW_MAX_EDGE => std::borrow::Cow::Borrowed(src),
        n if n <= WORK_PREVIEW_MAX_EDGE => std::borrow::Cow::Owned(build_working_copy(src, SCRUB_PREVIEW_MAX_EDGE)),
        _ => std::borrow::Cow::Owned(build_working_copy(&build_working_copy(src, WORK_PREVIEW_MAX_EDGE), SCRUB_PREVIEW_MAX_EDGE)),
    }
}

/// Render the decoded photo with `recipe` at up to 512 px in display sRGB and run full analysis.
pub fn render_photo_analysis(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    assets: Option<&crate::RenderAssets>,
    include_scopes: bool,
) -> Result<(PhotoAnalysis, Option<BroadcastScopes>), ImagingError> {
    let input = analysis_input(decoded);
    let rendered = render_cpu(
        &input,
        recipe,
        assets,
        RenderOptions {
            target_color_space: TargetColorSpace::Srgb,
            max_edge: Some(ANALYSIS_MAX_EDGE),
        },
    )?;
    let mut analysis = analyze_rendered_photo(&rendered, decoded.classification, &decoded.decoder)?;
    if let Some(layout) = &mut analysis.composition.color_layout {
        layout.advise(recipe);
    }
    let scopes = include_scopes.then(|| compute_broadcast_scopes(&rendered));
    Ok((analysis, scopes))
}

/// Analyze an already rendered display-sRGB frame (`[0, 1]` channels).
pub fn analyze_rendered_photo(
    rendered: &RenderedImage,
    classification: InputClassification,
    decoder: &str,
) -> Result<PhotoAnalysis, ImagingError> {
    let w = rendered.width as usize;
    let h = rendered.height as usize;
    let n = w.saturating_mul(h);
    if w == 0 || h == 0 || rendered.pixels.len() < n {
        return Err(ImagingError::InvalidDimensions);
    }

    let mut layout = layout::LayoutMeter::new(w, h);
    let mut lum_hist = [0u32; 256];
    let mut zones_raw = [0u32; 11];
    let mut hue_hist_raw = [0u32; 36];
    let mut sat_hist_raw = [0u32; 20];
    let mut lum_plane = vec![0u8; n];
    let mut skin_candidates = vec![0u8; n];

    let mut sum_l = 0.0_f64;
    let mut sum_r = 0.0_f64;
    let mut sum_g = 0.0_f64;
    let mut sum_b = 0.0_f64;
    let mut sum_xyz = [0.0_f64; 3];
    let mut sum_s = 0.0_f64;
    let mut sum_s2 = 0.0_f64;
    let mut over_clip = 0u32;
    let mut under_clip = 0u32;
    let mut chromatic_count = 0u32;
    let mut ok_needle_a = 0.0_f64;
    let mut ok_needle_b = 0.0_f64;

    let mut zone_cnt = [0u32; 3];
    let mut zone_xyz = [[0.0_f64; 3]; 3];
    let mut zone_rgb = [[0.0_f64; 3]; 3];

    let mut center_l_sum = 0.0_f64;
    let mut center_cnt = 0u32;
    let mut edge_l_sum = 0.0_f64;
    let mut edge_cnt = 0u32;
    let cx_lo = (w as f64 * 0.28) as usize;
    let cx_hi = (w as f64 * 0.72) as usize;
    let cy_lo = (h as f64 * 0.28) as usize;
    let cy_hi = (h as f64 * 0.72) as usize;

    let sample_stride = (n / 32_768).max(1);
    let mut samples_srgb: Vec<[f32; 3]> = Vec::with_capacity(n / sample_stride + 1);
    let mut sample_indices: Vec<usize> = Vec::with_capacity(n / sample_stride + 1);

    for (idx, &raw_px) in rendered.pixels.iter().take(n).enumerate() {
        let px = [
            if raw_px[0].is_finite() { raw_px[0].clamp(0.0, 1.0) } else { 0.0 },
            if raw_px[1].is_finite() { raw_px[1].clamp(0.0, 1.0) } else { 0.0 },
            if raw_px[2].is_finite() { raw_px[2].clamp(0.0, 1.0) } else { 0.0 },
        ];
        let luma = display_luma(px).clamp(0.0, 1.0);
        let l255 = (luma * 255.0).round().clamp(0.0, 255.0) as u8;
        lum_plane[idx] = l255;
        lum_hist[usize::from(l255)] += 1;

        let zone_idx = ((usize::from(l255) * 11) / 256).min(10);
        zones_raw[zone_idx] += 1;

        if l255 >= 250 {
            over_clip += 1;
        } else if l255 <= 5 {
            under_clip += 1;
        }

        sum_l += f64::from(luma);
        sum_r += f64::from(px[0]);
        sum_g += f64::from(px[1]);
        sum_b += f64::from(px[2]);

        let linear = px.map(lumasway_color::srgb_to_linear);
        let xyz = lumasway_color::spaces::linear_srgb_to_xyz_d65(linear);
        sum_xyz[0] += xyz[0];
        sum_xyz[1] += xyz[1];
        sum_xyz[2] += xyz[2];

        let (x, y) = (idx % w, idx / w);
        if x > cx_lo && x < cx_hi && y > cy_lo && y < cy_hi {
            center_l_sum += f64::from(luma);
            center_cnt += 1;
        } else {
            edge_l_sum += f64::from(luma);
            edge_cnt += 1;
        }

        let (h_deg, s_hsv, v_hsv, spread) = rgb_to_hsv(px);
        sum_s += f64::from(s_hsv);
        sum_s2 += f64::from(s_hsv) * f64::from(s_hsv);
        let s_bin = ((s_hsv * 20.0) as usize).min(19);
        sat_hist_raw[s_bin] += 1;

        let mut ok = [0.; 3];
        let mut is_chromatic = false;
        let mut ok_ab = [0.0_f64; 2];
        if v_hsv >= 0.04 && (v_hsv >= 0.15 || spread >= (8.0 / 255.0)) {
            ok = lumasway_color::spaces::linear_srgb_to_oklab(linear);
            if oklab_chroma(ok) >= OKLAB_HUE_CHROMA_MIN {
                is_chromatic = true;
                ok_ab = [ok[1], ok[2]];
            }
        }
        layout.add(idx, l255, h_deg, ok);
        if is_chromatic {
            chromatic_count += 1;
            let h_bin = ((h_deg / 10.0) as usize).min(35);
            hue_hist_raw[h_bin] += 1;
        }

        let band_i = if l255 < 85 {
            0
        } else if l255 < 170 {
            1
        } else {
            2
        };
        zone_cnt[band_i] += 1;
        for k in 0..3 {
            zone_xyz[band_i][k] += xyz[k];
            zone_rgb[band_i][k] += f64::from(px[k]);
        }

        // Standard BT.601 YCbCr + RGB warm-skin candidate gate.
        let r8 = px[0] * 255.0;
        let g8 = px[1] * 255.0;
        let b8 = px[2] * 255.0;
        if r8 > 95.0 && g8 > 40.0 && b8 > 20.0 && (spread * 255.0) > 15.0 && r8 > g8 && r8 > b8 {
            let cb = 128.0 - 0.168_736 * r8 - 0.331_264 * g8 + 0.5 * b8;
            let cr = 128.0 + 0.5 * r8 - 0.418_688 * g8 - 0.081_312 * b8;
            if (77.0..=127.0).contains(&cb) && (133.0..=173.0).contains(&cr) {
                skin_candidates[idx] = 1;
            }
        }

        if idx % sample_stride == 0 {
            samples_srgb.push(px);
            sample_indices.push(idx);
            if is_chromatic {
                ok_needle_a += ok_ab[0];
                ok_needle_b += ok_ab[1];
            }
        }
    }

    let nf = n as f64;
    let mean_luma = (sum_l / nf) as f32;
    let mean_sat = (sum_s / nf) as f32;
    let sat_std = (sum_s2 / nf - (sum_s / nf).powi(2)).max(0.0).sqrt() as f32;
    let over_clip_ratio = over_clip as f32 / n as f32;
    let under_clip_ratio = under_clip as f32 / n as f32;
    let chromatic_ratio = chromatic_count as f32 / n as f32;

    let mut zones = [0.0_f32; 11];
    for i in 0..11 {
        zones[i] = zones_raw[i] as f32 / n as f32;
    }

    let median_luma = hist_percentile(&lum_hist, n, 0.50);
    let luma_p01 = hist_percentile(&lum_hist, n, 0.01);
    let luma_p99 = hist_percentile(&lum_hist, n, 0.99);
    let mut var_l = 0.0_f64;
    for (i, &c) in lum_hist.iter().enumerate() {
        let d = (i as f64 / 255.0) - f64::from(mean_luma);
        var_l += d * d * f64::from(c);
    }
    let std_luma = (var_l / nf).sqrt() as f32;

    let warmth_score = (((sum_r - sum_b) / nf) * 200.0).clamp(-100.0, 100.0) as f32;
    let approx_cct_kelvin = if mean_sat >= 0.04 {
        approx_cct_from_xyz([sum_xyz[0] / nf, sum_xyz[1] / nf, sum_xyz[2] / nf])
    } else {
        None
    };

    let tonal = classify_tonal(
        zones,
        mean_luma,
        median_luma,
        std_luma,
        luma_p01,
        luma_p99,
        over_clip_ratio,
        under_clip_ratio,
        warmth_score,
        approx_cct_kelvin,
    );

    // Zone Lab chromatic spread computed over sampled pixels.
    let zone_spread = compute_zone_chroma_spread(&samples_srgb);
    let zone_bias = build_zone_color_bias(
        n,
        zone_cnt,
        zone_xyz,
        zone_rgb,
        zone_spread,
        [sum_xyz[0] / nf, sum_xyz[1] / nf, sum_xyz[2] / nf],
        [sum_r / nf, sum_g / nf, sum_b / nf],
    );

    // Saliency, Sobel edges, horizon tilt, 3x3 brightness grid, sharpness, noise.
    let saliency = compute_saliency(&lum_plane, &rendered.pixels[..n], w, h);
    let sample_weights: Vec<f64> = sample_indices
        .iter()
        .map(|&idx| (f64::from(saliency.map[idx]) / 255.0).max(0.05))
        .collect();
    let palette = extract_palette_with_accents(&samples_srgb, &sample_weights);

    let mean_hue_degrees = if chromatic_count == 0 {
        None
    } else if ok_needle_a.hypot(ok_needle_b) > 1e-6 {
        Some(ok_needle_b.atan2(ok_needle_a).to_degrees().rem_euclid(360.0) as f32)
    } else {
        let mut cx = 0.0_f64;
        let mut cy = 0.0_f64;
        for (i, &c) in hue_hist_raw.iter().enumerate() {
            let rad = ((i as f64) * 10.0 + 5.0).to_radians();
            cx += f64::from(c) * rad.cos();
            cy += f64::from(c) * rad.sin();
        }
        Some(cy.atan2(cx).to_degrees().rem_euclid(360.0) as f32)
    };

    let harmony = classify_harmony(
        &palette,
        chromatic_ratio,
        &hue_hist_raw,
        &sat_hist_raw,
        n,
        mean_sat,
        sat_std,
        mean_hue_degrees,
    );

    let radar = build_radar(
        std_luma,
        mean_sat,
        sat_std,
        warmth_score,
        &harmony.hue_hist_36,
        zone_bias.split_tone_distance,
    );

    let skin = analyze_verified_skin(&skin_candidates, &lum_plane, &rendered.pixels[..n], w, h);

    let edges = compute_sobel_edges(&lum_plane, w, h);
    let (horizon_angle_degrees, horizon_confidence) = detect_horizon(&edges.map, w, h);
    let brightness_grid_3x3 = compute_brightness_grid(&lum_plane, w, h);
    let sharpness_score = compute_laplacian_variance(&lum_plane, w, h);
    let noise_sigma = compute_noise_mad_sigma(&lum_plane, w, h);

    let thirds_points = [
        [1.0 / 3.0_f32, 1.0 / 3.0],
        [2.0 / 3.0, 1.0 / 3.0],
        [1.0 / 3.0, 2.0 / 3.0],
        [2.0 / 3.0, 2.0 / 3.0],
    ];
    let thirds_distance = thirds_points
        .iter()
        .map(|p| (saliency.com[0] - p[0]).hypot(saliency.com[1] - p[1]))
        .fold(f32::INFINITY, f32::min);

    let dominant_angle_degrees = edges
        .orientations
        .iter()
        .enumerate()
        .max_by(|a, b| a.1.total_cmp(b.1))
        .map(|(i, _)| (i * 15) as u16)
        .unwrap_or(0);

    let composition = CompositionAnalysis {
        color_layout: layout.finish(),
        edge_density: edges.density,
        orientations_12: edges.orientations,
        dominant_angle_degrees,
        horizon_angle_degrees,
        horizon_confidence,
        visual_center: saliency.com,
        thirds_distance,
        near_rule_of_thirds: thirds_distance <= 0.075,
        horizontal_symmetry: saliency.symmetry,
        brightness_grid_3x3,
        center_luma: if center_cnt > 0 {
            (center_l_sum / f64::from(center_cnt)) as f32
        } else {
            0.0
        },
        edge_luma: if edge_cnt > 0 {
            (edge_l_sum / f64::from(edge_cnt)) as f32
        } else {
            0.0
        },
        sharpness_score,
        noise_sigma,
    };

    Ok(PhotoAnalysis {
        width: rendered.width,
        height: rendered.height,
        classification,
        decoder: decoder.to_string(),
        tonal,
        palette,
        harmony,
        zone_bias,
        radar,
        skin,
        composition,
    })
}

/// Compute compact log-boosted broadcast scope density grids (Waveform, RGB Parade, Vectorscope).
pub fn compute_broadcast_scopes(rendered: &RenderedImage) -> BroadcastScopes {
    let w = rendered.width as usize;
    let h = rendered.height as usize;
    let wf_cols: usize = 128;
    let wf_bins: usize = 64;
    let parade_cols: usize = 64;
    let parade_bins: usize = 64;
    let vec_size: usize = 128;

    let mut wf_counts = vec![0u32; wf_cols * wf_bins];
    let mut pr_counts = vec![0u32; parade_cols * parade_bins];
    let mut pg_counts = vec![0u32; parade_cols * parade_bins];
    let mut pb_counts = vec![0u32; parade_cols * parade_bins];
    let mut vec_counts = vec![0u32; vec_size * vec_size];

    let row_stride = (h / 180).max(1);
    let half = (vec_size as f32) * 0.5;
    let scale = (half - 2.0) / 128.0;

    if w > 0 && h > 0 {
        for y in (0..h).step_by(row_stride) {
            let row = y * w;
            for x in 0..w {
                let px = rendered.pixels[row + x];
                let r = px[0].clamp(0.0, 1.0);
                let g = px[1].clamp(0.0, 1.0);
                let b = px[2].clamp(0.0, 1.0);
                let luma = display_luma([r, g, b]).clamp(0.0, 1.0);

                let wc = (x * wf_cols / w).min(wf_cols - 1);
                let wb = ((luma * wf_bins as f32) as usize).min(wf_bins - 1);
                wf_counts[wb * wf_cols + wc] += 1;

                let pc = (x * parade_cols / w).min(parade_cols - 1);
                let rb = ((r * parade_bins as f32) as usize).min(parade_bins - 1);
                let gb = ((g * parade_bins as f32) as usize).min(parade_bins - 1);
                let bb = ((b * parade_bins as f32) as usize).min(parade_bins - 1);
                pr_counts[rb * parade_cols + pc] += 1;
                pg_counts[gb * parade_cols + pc] += 1;
                pb_counts[bb * parade_cols + pc] += 1;

                let r8 = r * 255.0;
                let g8 = g * 255.0;
                let b8 = b * 255.0;
                let cb = -0.168_736 * r8 - 0.331_264 * g8 + 0.5 * b8;
                let cr = 0.5 * r8 - 0.418_688 * g8 - 0.081_312 * b8;
                let gx = (half + cb * scale) as isize;
                let gy = (half - cr * scale) as isize;
                if gx >= 0 && gx < vec_size as isize && gy >= 0 && gy < vec_size as isize {
                    vec_counts[gy as usize * vec_size + gx as usize] += 1;
                }
            }
        }
    }

    BroadcastScopes {
        waveform_cols: wf_cols as u16,
        waveform_bins: wf_bins as u16,
        luma_waveform_b64: encode_base64(&normalize_scope_u8(&wf_counts)),
        parade_cols: parade_cols as u16,
        parade_bins: parade_bins as u16,
        parade_r_b64: encode_base64(&normalize_scope_u8(&pr_counts)),
        parade_g_b64: encode_base64(&normalize_scope_u8(&pg_counts)),
        parade_b_b64: encode_base64(&normalize_scope_u8(&pb_counts)),
        vectorscope_size: vec_size as u16,
        vectorscope_b64: encode_base64(&normalize_scope_u8(&vec_counts)),
        skin_line_degrees: 123.0,
    }
}

/// Compare two `PhotoAnalysis` frames (current vs reference) and produce structured grading deltas.
pub fn diff_photo_analyses(
    current: &PhotoAnalysis,
    reference: &PhotoAnalysis,
) -> PhotoAnalysisDiff {
    let mean_luma_delta = reference.tonal.mean_luma - current.tonal.mean_luma;
    let luma_span_delta = reference.tonal.luma_span - current.tonal.luma_span;
    let warmth_delta = reference.tonal.warmth_score - current.tonal.warmth_score;
    let split_tone_delta =
        reference.zone_bias.split_tone_distance - current.zone_bias.split_tone_distance;

    let tonal_key_matches = current.tonal.key == reference.tonal.key
        && current.tonal.contrast == reference.tonal.contrast
        && current.tonal.is_full_range == reference.tonal.is_full_range;
    let harmony_matches = current.harmony.kind == reference.harmony.kind;

    let radar_deltas = std::array::from_fn(|i| {
        let cur = &current.radar[i];
        let rf = &reference.radar[i];
        RadarDelta {
            id: cur.id.clone(),
            label: cur.label.clone(),
            current: cur.value,
            reference: rf.value,
            delta: i16::from(rf.value) - i16::from(cur.value),
        }
    });

    let mut zone_deltas = Vec::new();
    for (name, c_opt, r_opt) in [
        ("shadows", &current.zone_bias.shadows, &reference.zone_bias.shadows),
        ("midtones", &current.zone_bias.midtones, &reference.zone_bias.midtones),
        (
            "highlights",
            &current.zone_bias.highlights,
            &reference.zone_bias.highlights,
        ),
    ] {
        if let (Some(c), Some(r)) = (c_opt, r_opt) {
            zone_deltas.push(ZoneBiasDelta {
                zone: name.into(),
                delta_l: r.lab_d65[0] - c.lab_d65[0],
                delta_a: r.lab_d65[1] - c.lab_d65[1],
                delta_b: r.lab_d65[2] - c.lab_d65[2],
                delta_e2000: ciede2000_lab(c.lab_d65, r.lab_d65),
            });
        }
    }

    let (skin_delta_e2000, skin_hue_delta) = match (&current.skin, &reference.skin) {
        (Some(cs), Some(rs)) => {
            let mut dh = rs.hue_degrees - cs.hue_degrees;
            if dh > 180.0 {
                dh -= 360.0;
            } else if dh < -180.0 {
                dh += 360.0;
            }
            (Some(ciede2000_lab(cs.lab_d65, rs.lab_d65)), Some(dh))
        }
        _ => (None, None),
    };

    let mut highlights = Vec::new();
    if mean_luma_delta.abs() >= 0.04 {
        let dir_en = if mean_luma_delta > 0.0 { "brighter" } else { "darker" };
        let dir_zh = if mean_luma_delta > 0.0 { "更亮" } else { "更暗" };
        highlights.push(LocalizedText::new(
            format!(
                "Reference is {dir_en} overall ({:+.0}% luma; {} vs {}).",
                mean_luma_delta * 100.0,
                reference.tonal.label.en,
                current.tonal.label.en
            ),
            format!(
                "参考图整体{dir_zh}（明度差 {:+.0}%；{} 对比 {}）。",
                mean_luma_delta * 100.0,
                reference.tonal.label.zh_cn,
                current.tonal.label.zh_cn
            ),
        ));
    }
    if luma_span_delta.abs() >= 0.08 {
        let dir_en = if luma_span_delta > 0.0 { "wider contrast span" } else { "softer tonal span" };
        let dir_zh = if luma_span_delta > 0.0 { "动态跨度更大（更硬朗）" } else { "动态跨度更收敛（更柔和）" };
        highlights.push(LocalizedText::new(
            format!("Reference has {dir_en} ({:+.0}% span).", luma_span_delta * 100.0),
            format!("参考图{dir_zh}（跨度差 {:+.0}%）。", luma_span_delta * 100.0),
        ));
    }
    if warmth_delta.abs() >= 8.0 {
        let dir_en = if warmth_delta > 0.0 { "warmer" } else { "cooler" };
        let dir_zh = if warmth_delta > 0.0 { "更偏暖" } else { "更偏冷" };
        highlights.push(LocalizedText::new(
            format!("Reference runs {dir_en} ({:+.0} warmth index).", warmth_delta),
            format!("参考图整体色温{dir_zh}（冷暖差 {:+.0}）。", warmth_delta),
        ));
    }
    if split_tone_delta.abs() >= 5.0 {
        let dir_en = if split_tone_delta > 0.0 {
            "stronger shadow/highlight color separation"
        } else {
            "more unified shadow/highlight hue"
        };
        let dir_zh = if split_tone_delta > 0.0 {
            "明暗冷暖分离更强"
        } else {
            "明暗色调更统一"
        };
        highlights.push(LocalizedText::new(
            format!("Reference shows {dir_en} ({:+.1} Lab split-tone).", split_tone_delta),
            format!("参考图{dir_zh}（分离度差 {:+.1}）。", split_tone_delta),
        ));
    }
    if let Some(shd) = zone_deltas.iter().find(|z| z.zone == "shadows")
        && shd.delta_e2000 >= 4.0
    {
        let shift_zh = if shd.delta_b < -2.5 {
            "更冷蓝"
        } else if shd.delta_b > 2.5 {
            "更暖黄"
        } else if shd.delta_a < -2.5 {
            "更偏青绿"
        } else {
            "更偏品红"
        };
        let shift_en = if shd.delta_b < -2.5 {
            "cooler blue"
        } else if shd.delta_b > 2.5 {
            "warmer yellow"
        } else if shd.delta_a < -2.5 {
            "greener/cyan"
        } else {
            "more magenta"
        };
        highlights.push(LocalizedText::new(
            format!(
                "Reference shadows shift {shift_en} (Δa* {:+.1}, Δb* {:+.1}, ΔE00 {:.1}).",
                shd.delta_a, shd.delta_b, shd.delta_e2000
            ),
            format!(
                "参考图阴影{shift_zh}（Δa* {:+.1}，Δb* {:+.1}，ΔE00 {:.1}）。",
                shd.delta_a, shd.delta_b, shd.delta_e2000
            ),
        ));
    }
    if let (Some(de), Some(dh)) = (skin_delta_e2000, skin_hue_delta)
        && de >= 3.0
    {
        highlights.push(LocalizedText::new(
            format!("Verified skin tones differ by ΔE00 {de:.1} (hue {:+.1}°).", dh),
            format!("检测到人像肤色差异 ΔE00 {de:.1}（色相差 {:+.1}°）。", dh),
        ));
    }
    if highlights.is_empty() {
        highlights.push(LocalizedText::new(
            "Current grade closely matches the reference across tone, warmth, and color separation.",
            "当前成片与参考图在影调、冷暖与分区色彩倾向方面已较接近。",
        ));
    }

    PhotoAnalysisDiff {
        mean_luma_delta,
        luma_span_delta,
        warmth_delta,
        split_tone_delta,
        tonal_key_matches,
        harmony_matches,
        radar_deltas,
        zone_deltas,
        skin_delta_e2000,
        skin_hue_delta,
        highlights,
    }
}

#[allow(clippy::too_many_arguments)]
fn classify_tonal(
    zones: [f32; 11],
    mean_luma: f32,
    median_luma: f32,
    std_luma: f32,
    luma_p01: f32,
    luma_p99: f32,
    over_clip_ratio: f32,
    under_clip_ratio: f32,
    warmth_score: f32,
    approx_cct_kelvin: Option<u32>,
) -> TonalAnalysis {
    let luma_span = (luma_p99 - luma_p01).max(0.0);
    let mean255 = mean_luma * 255.0;
    let span255 = luma_span * 255.0;

    let key = if mean255 >= 170.0 {
        TonalKeyClass::High
    } else if mean255 <= 85.0 {
        TonalKeyClass::Low
    } else {
        TonalKeyClass::Mid
    };
    let contrast = if span255 >= 190.0 {
        TonalSpanClass::Long
    } else if span255 <= 100.0 {
        TonalSpanClass::Short
    } else {
        TonalSpanClass::Medium
    };

    let dark_mass: f32 = zones[0..5].iter().sum();
    let light_mass: f32 = zones[6..11].iter().sum();
    let mid_mass: f32 = zones[4..=6].iter().sum();
    let is_full_range = dark_mass > 0.25 && light_mass > 0.25 && mid_mass < 0.20;

    let (label, description) = if is_full_range {
        (
            LocalizedText::new("Full Tonal Range", "全长调"),
            LocalizedText::new(
                "Bimodal shadow and highlight extremes with sparse midtones; strong silhouette tension.",
                "双峰分布：大面积深暗与明亮两端对峙、中间调让位，剪影与戏剧风光常见结构。",
            ),
        )
    } else {
        match (key, contrast) {
            (TonalKeyClass::High, TonalSpanClass::Long) => (
                LocalizedText::new("High-key · Long", "高长调"),
                LocalizedText::new(
                    "Bright dominant frame anchored by dark accents; crisp and luminous.",
                    "大面积明亮中保留深色骨架，通透而有力量，适合雪景与高调人像。",
                ),
            ),
            (TonalKeyClass::High, TonalSpanClass::Medium) => (
                LocalizedText::new("High-key · Medium", "高中调"),
                LocalizedText::new(
                    "Bright and gentle tonal separation; airy and calm mood.",
                    "明快柔和，层次舒展，画面轻盈透气。",
                ),
            ),
            (TonalKeyClass::High, TonalSpanClass::Short) => (
                LocalizedText::new("High-key · Short", "高短调"),
                LocalizedText::new(
                    "Bright low-contrast frame; watch highlights against clipping.",
                    "高调低反差，柔雾轻盈，注意防止亮部过曝失真。",
                ),
            ),
            (TonalKeyClass::Mid, TonalSpanClass::Long) => (
                LocalizedText::new("Mid-key · Long", "中长调"),
                LocalizedText::new(
                    "Full scale from deep shadows to bright highlights; richest tonal detail.",
                    "从暗部到高光全谱铺开，层次最丰富，经典风光与纪实影调。",
                ),
            ),
            (TonalKeyClass::Mid, TonalSpanClass::Medium) => (
                LocalizedText::new("Mid-key · Medium", "中间中调"),
                LocalizedText::new(
                    "Balanced midtone contrast; lean on color roles and structure for punch.",
                    "反差平和沉稳，可依靠色彩分离与局部反差强化立体感。",
                ),
            ),
            (TonalKeyClass::Mid, TonalSpanClass::Short) => (
                LocalizedText::new("Mid-key · Short", "中短调"),
                LocalizedText::new(
                    "Muted low-contrast gray palette; quiet, hazy, suited to subtraction.",
                    "低反差柔和灰调，安静克制，适合雾气阴天与莫兰迪克制风格。",
                ),
            ),
            (TonalKeyClass::Low, TonalSpanClass::Long) => (
                LocalizedText::new("Low-key · Long", "低长调"),
                LocalizedText::new(
                    "Deep shadows pierced by bright accents; strongest dramatic tension.",
                    "大面积深暗中点亮局部高光，戏剧张力最强，适合夜景与黑金风光。",
                ),
            ),
            (TonalKeyClass::Low, TonalSpanClass::Medium) => (
                LocalizedText::new("Low-key · Medium", "低中调"),
                LocalizedText::new(
                    "Heavy composed dark tones with layered shadow detail and restrained glare.",
                    "沉稳厚重，暗部留有层次且不刺眼，情绪内敛。",
                ),
            ),
            (TonalKeyClass::Low, TonalSpanClass::Short) => (
                LocalizedText::new("Low-key · Short", "低短调"),
                LocalizedText::new(
                    "Very dark low-contrast frame; guard dark shadows from losing texture.",
                    "极暗低反差，神秘深邃，需留意死黑吞没主体纹理。",
                ),
            ),
        }
    };

    TonalAnalysis {
        zones,
        key,
        contrast,
        is_full_range,
        label,
        description,
        mean_luma,
        median_luma,
        std_luma,
        luma_p01,
        luma_p99,
        luma_span,
        over_clip_ratio,
        under_clip_ratio,
        warmth_score,
        approx_cct_kelvin,
    }
}

fn compute_zone_chroma_spread(samples: &[[f32; 3]]) -> [f32; 3] {
    let mut sum_a = [0.0_f64; 3];
    let mut sum_b = [0.0_f64; 3];
    let mut sum_a2 = [0.0_f64; 3];
    let mut sum_b2 = [0.0_f64; 3];
    let mut cnt = [0u32; 3];

    let stride = (samples.len() / 8192).max(1);
    for &px in samples.iter().step_by(stride) {
        let l255 = display_luma(px) * 255.0;
        let zi = if l255 < 85.0 {
            0
        } else if l255 < 170.0 {
            1
        } else {
            2
        };
        let lab = srgb_to_lab_d65(px);
        sum_a[zi] += lab[1];
        sum_b[zi] += lab[2];
        sum_a2[zi] += lab[1] * lab[1];
        sum_b2[zi] += lab[2] * lab[2];
        cnt[zi] += 1;
    }

    std::array::from_fn(|i| {
        if cnt[i] == 0 {
            0.0
        } else {
            let c = f64::from(cnt[i]);
            let va = (sum_a2[i] / c - (sum_a[i] / c).powi(2)).max(0.0);
            let vb = (sum_b2[i] / c - (sum_b[i] / c).powi(2)).max(0.0);
            (va + vb).sqrt() as f32
        }
    })
}

fn build_zone_color_bias(
    total_pixels: usize,
    zone_cnt: [u32; 3],
    zone_xyz: [[f64; 3]; 3],
    zone_rgb: [[f64; 3]; 3],
    zone_spread: [f32; 3],
    overall_xyz: [f64; 3],
    overall_rgb: [f64; 3],
) -> ZoneColorBias {
    let make_entry = |i: usize| -> Option<ZoneBiasEntry> {
        let c = zone_cnt[i];
        if c == 0 {
            return None;
        }
        let cf = f64::from(c);
        let lab = xyz_d65_to_lab([
            zone_xyz[i][0] / cf,
            zone_xyz[i][1] / cf,
            zone_xyz[i][2] / cf,
        ]);
        let rgb = [
            (zone_rgb[i][0] / cf) as f32,
            (zone_rgb[i][1] / cf) as f32,
            (zone_rgb[i][2] / cf) as f32,
        ];
        Some(ZoneBiasEntry {
            share: c as f32 / total_pixels as f32,
            hex: srgb_to_hex(rgb),
            lab_d65: lab,
            chroma_spread: zone_spread[i],
            cast_label: lab_cast_label(lab[1], lab[2]),
        })
    };

    let shadows = make_entry(0);
    let midtones = make_entry(1);
    let highlights = make_entry(2);

    let overall_lab = xyz_d65_to_lab(overall_xyz);
    let overall = ZoneBiasEntry {
        share: 1.0,
        hex: srgb_to_hex([overall_rgb[0] as f32, overall_rgb[1] as f32, overall_rgb[2] as f32]),
        lab_d65: overall_lab,
        chroma_spread: 0.0,
        cast_label: lab_cast_label(overall_lab[1], overall_lab[2]),
    };

    let split_tone_distance = match (&shadows, &highlights) {
        (Some(sh), Some(hi)) => {
            (hi.lab_d65[1] - sh.lab_d65[1]).hypot(hi.lab_d65[2] - sh.lab_d65[2]) as f32
        }
        _ => 0.0,
    };

    ZoneColorBias {
        shadows,
        midtones,
        highlights,
        overall,
        split_tone_distance,
    }
}

fn lab_cast_label(a: f64, b: f64) -> LocalizedText {
    let mag = a.hypot(b);
    if mag < 2.0 {
        return LocalizedText::new("Neutral", "基本中性");
    }
    let (dir_en, dir_zh) = if b.abs() >= a.abs() {
        if b > 0.0 {
            ("Warm Yellow", "偏黄(暖)")
        } else {
            ("Cool Blue", "偏蓝(冷)")
        }
    } else if a > 0.0 {
        ("Magenta", "偏品红")
    } else {
        ("Cyan Green", "偏青绿")
    };
    let (lvl_en, lvl_zh) = if mag < 5.0 {
        ("Subtle", "轻微")
    } else if mag < 10.0 {
        ("Noticeable", "明显")
    } else {
        ("Strong", "强烈")
    };
    LocalizedText::new(format!("{dir_en} · {lvl_en}"), format!("{dir_zh} · {lvl_zh}"))
}

struct SaliencyResult {
    map: Vec<u8>,
    com: [f32; 2],
    symmetry: f32,
}

fn compute_saliency(lum: &[u8], pixels: &[[f32; 3]], w: usize, h: usize) -> SaliencyResult {
    let gw = w.clamp(1, 48);
    let gh = (((h as f32 / w.max(1) as f32) * 48.0).round() as usize).clamp(1, h.min(48));

    let mut grid_rgb = vec![[0.0_f32; 3]; gw * gh];
    let mut grid_l = vec![0.0_f32; gw * gh];
    let mut cnt = vec![0u32; gw * gh];

    for y in 0..h {
        let gy = ((y * gh) / h).min(gh - 1);
        for x in 0..w {
            let gx = ((x * gw) / w).min(gw - 1);
            let gi = gy * gw + gx;
            let px = pixels[y * w + x];
            grid_rgb[gi][0] += px[0] * 255.0;
            grid_rgb[gi][1] += px[1] * 255.0;
            grid_rgb[gi][2] += px[2] * 255.0;
            grid_l[gi] += f32::from(lum[y * w + x]);
            cnt[gi] += 1;
        }
    }

    let mut mr = 0.0_f32;
    let mut mg = 0.0_f32;
    let mut mb = 0.0_f32;
    let mut non_empty = 0u32;
    for i in 0..(gw * gh) {
        if cnt[i] == 0 {
            continue;
        }
        let c = cnt[i] as f32;
        grid_rgb[i][0] /= c;
        grid_rgb[i][1] /= c;
        grid_rgb[i][2] /= c;
        grid_l[i] /= c;
        mr += grid_rgb[i][0];
        mg += grid_rgb[i][1];
        mb += grid_rgb[i][2];
        non_empty += 1;
    }
    if non_empty > 0 {
        mr /= non_empty as f32;
        mg /= non_empty as f32;
        mb /= non_empty as f32;
    }

    let mut score = vec![0.0_f32; gw * gh];
    for gy in 0..gh {
        for gx in 0..gw {
            let i = gy * gw + gx;
            if cnt[i] == 0 {
                continue;
            }
            let dr = grid_rgb[i][0] - mr;
            let dg = grid_rgb[i][1] - mg;
            let db = grid_rgb[i][2] - mb;
            let color_dist = (dr * dr + dg * dg + db * db).sqrt();
            let mut local = 0.0_f32;
            let mut lc = 0u32;
            for dy in -1isize..=1 {
                for dx in -1isize..=1 {
                    let nx = gx as isize + dx;
                    let ny = gy as isize + dy;
                    if nx < 0 || ny < 0 || nx >= gw as isize || ny >= gh as isize {
                        continue;
                    }
                    let ni = ny as usize * gw + nx as usize;
                    if cnt[ni] == 0 {
                        continue;
                    }
                    local += (grid_l[i] - grid_l[ni]).abs();
                    lc += 1;
                }
            }
            score[i] = (0.5 * (color_dist / 96.0) + 0.5 * (local / lc.max(1) as f32 / 40.0))
                .clamp(0.0, 1.0);
        }
    }

    let mut map = vec![0u8; w * h];
    let mut sx = 0.0_f64;
    let mut sy = 0.0_f64;
    let mut s_sum = 0.0_f64;
    let mut sym_diff = 0.0_f64;
    let mut sym_cnt = 0u64;

    for y in 0..h {
        let fy = (y as f32 / h as f32) * gh as f32 - 0.5;
        let y0 = (fy.floor().max(0.0) as usize).min(gh - 1);
        let y1 = (y0 + 1).min(gh - 1);
        let ty = (fy - y0 as f32).clamp(0.0, 1.0);
        for x in 0..w {
            let fx = (x as f32 / w as f32) * gw as f32 - 0.5;
            let x0 = (fx.floor().max(0.0) as usize).min(gw - 1);
            let x1 = (x0 + 1).min(gw - 1);
            let tx = (fx - x0 as f32).clamp(0.0, 1.0);
            let s00 = score[y0 * gw + x0];
            let s10 = score[y0 * gw + x1];
            let s01 = score[y1 * gw + x0];
            let s11 = score[y1 * gw + x1];
            let v = (s00 * (1.0 - tx) + s10 * tx) * (1.0 - ty)
                + (s01 * (1.0 - tx) + s11 * tx) * ty;
            let sv = (v * 255.0).round().clamp(0.0, 255.0) as u8;
            map[y * w + x] = sv;

            let mx = w - 1 - x;
            if mx < x {
                sym_diff += f64::from((i16::from(sv) - i16::from(map[y * w + mx])).abs());
                sym_cnt += 1;
            }
            let nx = x as f64 / w as f64;
            let ny = y as f64 / h as f64;
            let center_bias = 1.0 - 0.15 * (nx - 0.5).hypot(ny - 0.5);
            let wgt = f64::from(sv) * center_bias;
            sx += nx * wgt;
            sy += ny * wgt;
            s_sum += wgt;
        }
    }

    SaliencyResult {
        map,
        com: if s_sum > 0.0 {
            [(sx / s_sum) as f32, (sy / s_sum) as f32]
        } else {
            [0.5, 0.5]
        },
        symmetry: if sym_cnt > 0 {
            (1.0 - sym_diff / (sym_cnt as f64 * 255.0)).clamp(0.0, 1.0) as f32
        } else {
            1.0
        },
    }
}

fn extract_palette_with_accents(samples: &[[f32; 3]], weights: &[f64]) -> Vec<PaletteSwatch> {
    if samples.is_empty() {
        return Vec::new();
    }
    let oklabs: Vec<[f64; 3]> = samples.iter().map(|&px| srgb_to_oklab(px)).collect();
    let mut boxes: Vec<Vec<usize>> = vec![(0..samples.len()).collect()];

    // Median-cut split in OKLab up to 16 seed buckets.
    while boxes.len() < 16 {
        let mut best_box = None;
        let mut best_score = -1.0_f64;
        let mut best_ch = 0usize;
        for (bi, indices) in boxes.iter().enumerate() {
            if indices.len() < 2 {
                continue;
            }
            let mut mn = [f64::INFINITY; 3];
            let mut mx = [f64::NEG_INFINITY; 3];
            for &idx in indices {
                for c in 0..3 {
                    mn[c] = mn[c].min(oklabs[idx][c]);
                    mx[c] = mx[c].max(oklabs[idx][c]);
                }
            }
            let span = [mx[0] - mn[0], mx[1] - mn[1], mx[2] - mn[2]];
            let ch = if span[1] >= span[0] && span[1] >= span[2] {
                1
            } else if span[2] >= span[0] && span[2] >= span[1] {
                2
            } else {
                0
            };
            let score = (span[ch] * 255.0 + 1.0) * indices.len() as f64;
            if score > best_score {
                best_score = score;
                best_box = Some(bi);
                best_ch = ch;
            }
        }
        let Some(bi) = best_box else { break };
        let mut bucket = boxes.swap_remove(bi);
        bucket.sort_unstable_by(|&a, &b| oklabs[a][best_ch].total_cmp(&oklabs[b][best_ch]));
        let mid = bucket.len() / 2;
        let right = bucket.split_off(mid);
        boxes.push(bucket);
        boxes.push(right);
    }

    let mut centers: Vec<[f64; 3]> = boxes
        .iter()
        .filter(|b| !b.is_empty())
        .map(|b| {
            let mut sum = [0.0_f64; 3];
            let mut sw = 0.0_f64;
            for &idx in b {
                let w = weights.get(idx).copied().unwrap_or(1.0);
                sw += w;
                for c in 0..3 {
                    sum[c] += oklabs[idx][c] * w;
                }
            }
            let denom = sw.max(1e-9);
            [sum[0] / denom, sum[1] / denom, sum[2] / denom]
        })
        .collect();

    // 3 iterations of weighted K-means refinement in OKLab.
    let k_cnt = centers.len();
    let mut assign = vec![0usize; samples.len()];
    let mut clu_w = vec![0.0_f64; k_cnt];
    let mut clu_sum = vec![[0.0_f64; 3]; k_cnt];
    for _ in 0..3 {
        let mut changed = false;
        for (i, ok) in oklabs.iter().enumerate() {
            let mut best_j = 0;
            let mut best_d = f64::INFINITY;
            for (j, cen) in centers.iter().enumerate() {
                let d = (ok[0] - cen[0]).powi(2)
                    + (ok[1] - cen[1]).powi(2)
                    + (ok[2] - cen[2]).powi(2);
                if d < best_d {
                    best_d = d;
                    best_j = j;
                }
            }
            if assign[i] != best_j {
                assign[i] = best_j;
                changed = true;
            }
        }
        clu_w.fill(0.0);
        clu_sum.fill([0.0; 3]);
        for (i, &j) in assign.iter().enumerate() {
            let w = weights.get(i).copied().unwrap_or(1.0);
            clu_w[j] += w;
            for c in 0..3 {
                clu_sum[j][c] += oklabs[i][c] * w;
            }
        }
        for j in 0..k_cnt {
            if clu_w[j] > 0.0 {
                centers[j] = [
                    clu_sum[j][0] / clu_w[j],
                    clu_sum[j][1] / clu_w[j],
                    clu_sum[j][2] / clu_w[j],
                ];
            }
        }
        if !changed {
            break;
        }
    }

    let total_w: f64 = clu_w.iter().sum::<f64>().max(1e-9);
    struct Cluster {
        ok: [f64; 3],
        srgb: [f32; 3],
        lab: [f64; 3],
        chroma: f64,
        weight: f64,
    }
    let mut clusters: Vec<Cluster> = (0..k_cnt)
        .filter(|&j| clu_w[j] > 0.0)
        .map(|j| {
            let srgb = oklab_to_srgb(centers[j]);
            Cluster {
                ok: centers[j],
                srgb,
                lab: srgb_to_lab_d65(srgb),
                chroma: oklab_chroma(centers[j]),
                weight: clu_w[j] / total_w,
            }
        })
        .collect();
    clusters.sort_by(|a, b| b.weight.total_cmp(&a.weight));

    // CIEDE2000 merge with high-chroma protection for vivid focal patches.
    let mut kept: Vec<Cluster> = Vec::new();
    let mut protected_count = 0usize;
    for c in clusters {
        let is_protected =
            protected_count < 3 && c.chroma >= HIGH_CHROMA_PROTECT_MIN && c.weight >= 0.005;
        let mut merged = false;
        for k in &mut kept {
            if is_protected && k.chroma < NEUTRAL_CHROMA_MAX {
                continue;
            }
            if ciede2000_lab(c.lab, k.lab) < 12.0 {
                let wt = k.weight + c.weight;
                for ch in 0..3 {
                    k.ok[ch] = (k.ok[ch] * k.weight + c.ok[ch] * c.weight) / wt;
                }
                k.chroma = oklab_chroma(k.ok);
                k.weight = wt;
                k.srgb = oklab_to_srgb(k.ok);
                k.lab = srgb_to_lab_d65(k.srgb);
                merged = true;
                break;
            }
        }
        if !merged {
            if is_protected {
                protected_count += 1;
            }
            kept.push(c);
        }
        if kept.len() >= 8 {
            break;
        }
    }
    kept.sort_by(|a, b| b.weight.total_cmp(&a.weight));

    let mut swatches: Vec<PaletteSwatch> = kept
        .into_iter()
        .map(|c| PaletteSwatch {
            hex: srgb_to_hex(c.srgb),
            srgb: c.srgb,
            hsl: rgb_to_hsl(c.srgb),
            weight: c.weight as f32,
            is_accent: false,
            role: ColorRole::Subordinate,
        })
        .collect();

    // Detect up to 2 small-area vivid focal accent swatches.
    let mut bin_cnt = [0u32; 36];
    let mut bin_rgb = [[0.0_f64; 3]; 36];
    let mut bin_sal = [0.0_f64; 36];
    let mut vivid_total = 0u32;
    for (i, &px) in samples.iter().enumerate() {
        let ok = oklabs[i];
        if !(0.15..=0.95).contains(&ok[0]) || oklab_chroma(ok) < ACCENT_CHROMA_MIN {
            continue;
        }
        let (h_deg, _, _, _) = rgb_to_hsv(px);
        let b = ((h_deg / 10.0) as usize).min(35);
        bin_cnt[b] += 1;
        for ch in 0..3 {
            bin_rgb[b][ch] += f64::from(px[ch]);
        }
        bin_sal[b] += weights.get(i).copied().unwrap_or(1.0);
        vivid_total += 1;
    }

    if vivid_total > 0 {
        let mut sorted_sal = weights.to_vec();
        sorted_sal.sort_unstable_by(f64::total_cmp);
        let sal_median = sorted_sal[sorted_sal.len() / 2];

        let mut order: Vec<usize> = (0..36).collect();
        order.sort_unstable_by(|&a, &b| bin_cnt[b].cmp(&bin_cnt[a]));
        let mut accents_added = 0usize;
        let sample_count = samples.len() as f64;
        for b in order {
            if accents_added >= 2 {
                break;
            }
            let c = bin_cnt[b];
            if c < 8 || (f64::from(c) / f64::from(vivid_total)) < 0.004 {
                break;
            }
            if (f64::from(c) / sample_count) > 0.05 {
                continue;
            }
            if (bin_sal[b] / f64::from(c)) < sal_median {
                continue;
            }
            let srgb = [
                (bin_rgb[b][0] / f64::from(c)) as f32,
                (bin_rgb[b][1] / f64::from(c)) as f32,
                (bin_rgb[b][2] / f64::from(c)) as f32,
            ];
            let hsl = rgb_to_hsl(srgb);
            if let Some(near) = swatches
                .iter_mut()
                .filter(|sw| circular_hue_dist(sw.hsl[0], hsl[0]) <= 40.0)
                .min_by(|a, b| {
                    circular_hue_dist(a.hsl[0], hsl[0])
                        .total_cmp(&circular_hue_dist(b.hsl[0], hsl[0]))
                })
            {
                if near.weight < 0.01 && oklab_chroma(srgb_to_oklab(near.srgb)) >= NEUTRAL_CHROMA_MAX
                {
                    near.is_accent = true;
                }
                continue;
            }
            swatches.push(PaletteSwatch {
                hex: srgb_to_hex(srgb),
                srgb,
                hsl,
                weight: (f64::from(c) / sample_count) as f32,
                is_accent: true,
                role: ColorRole::Focal,
            });
            accents_added += 1;
        }
    }

    // Normalize weights and assign photography color roles (Dominant / Focal / Subordinate).
    let w_sum: f32 = swatches.iter().map(|s| s.weight).sum::<f32>().max(1e-6);
    for (idx, sw) in swatches.iter_mut().enumerate() {
        sw.weight /= w_sum;
        sw.role = if sw.is_accent {
            ColorRole::Focal
        } else if idx < 2 || sw.weight >= 0.22 {
            ColorRole::Dominant
        } else {
            ColorRole::Subordinate
        };
    }
    swatches
}

#[allow(clippy::too_many_arguments)]
fn classify_harmony(
    palette: &[PaletteSwatch],
    chromatic_ratio: f32,
    hue_hist_raw: &[u32; 36],
    sat_hist_raw: &[u32; 20],
    total_pixels: usize,
    mean_saturation: f32,
    saturation_std: f32,
    mean_hue_degrees: Option<f32>,
) -> ColorHarmony {
    let hue_total: f32 = hue_hist_raw.iter().map(|&v| v as f32).sum::<f32>().max(1.0);
    let mut hue_hist_36 = [0.0_f32; 36];
    for i in 0..36 {
        hue_hist_36[i] = hue_hist_raw[i] as f32 / hue_total;
    }
    let mut sat_hist_20 = [0.0_f32; 20];
    for i in 0..20 {
        sat_hist_20[i] = sat_hist_raw[i] as f32 / total_pixels.max(1) as f32;
    }

    if chromatic_ratio < 0.15 {
        return make_harmony(
            HarmonyKind::Achromatic,
            0.0,
            Vec::new(),
            chromatic_ratio,
            mean_hue_degrees,
            hue_hist_36,
            sat_hist_20,
            mean_saturation,
            saturation_std,
        );
    }

    let chromatic_swatches: Vec<&PaletteSwatch> = palette
        .iter()
        .filter(|sw| {
            oklab_chroma(srgb_to_oklab(sw.srgb)) >= OKLAB_HUE_CHROMA_MIN
                && (sw.weight >= 0.01 || (sw.is_accent && sw.weight >= 0.0004))
        })
        .collect();
    if chromatic_swatches.is_empty() {
        return make_harmony(
            HarmonyKind::Achromatic,
            0.0,
            Vec::new(),
            chromatic_ratio,
            mean_hue_degrees,
            hue_hist_36,
            sat_hist_20,
            mean_saturation,
            saturation_std,
        );
    }

    // Fuse swatch hue mass with 36-bin pixel hue distribution into a 360-degree histogram.
    let mut swatch_360 = [0.0_f64; 360];
    let mut sw_total = 0.0_f64;
    let kernel: [(i32, f64); 5] = [(-8, 0.1), (-4, 0.2), (0, 0.4), (4, 0.2), (8, 0.1)];
    for sw in &chromatic_swatches {
        let m = f64::from(sw.weight) * f64::from(sw.hsl[1]) * if sw.is_accent { 3.0 } else { 1.0 };
        if m <= 0.0 {
            continue;
        }
        sw_total += m;
        for &(off, kw) in &kernel {
            let deg = ((sw.hsl[0].round() as i32 + off).rem_euclid(360)) as usize;
            swatch_360[deg] += m * kw;
        }
    }
    if sw_total > 0.0 {
        for v in &mut swatch_360 {
            *v /= sw_total;
        }
    }

    let mut fused = [0.0_f64; 360];
    let mut px_sum = 0.0_f64;
    for (deg, slot) in fused.iter_mut().enumerate() {
        let c = deg as f64 / 10.0 - 0.45;
        let i0 = c.floor() as i32;
        let t = c - f64::from(i0);
        let lo = i0.rem_euclid(36) as usize;
        let hi = (lo + 1) % 36;
        let v = f64::from(hue_hist_36[lo]) * (1.0 - t) + f64::from(hue_hist_36[hi]) * t;
        *slot = v;
        px_sum += v;
    }
    if px_sum > 0.0 {
        for deg in 0..360 {
            fused[deg] = 0.5 * (fused[deg] / px_sum) + 0.5 * swatch_360[deg];
        }
    } else {
        fused = swatch_360;
    }

    // Harmony templates ordered from simplest to most complex (Occam's razor tie-breaking).
    let templates: &[(HarmonyKind, &[(f64, f64)])] = &[
        (HarmonyKind::Monochromatic, &[(0.0, 15.0)]),
        (HarmonyKind::Analogous, &[(0.0, 40.0)]),
        (HarmonyKind::Complementary, &[(0.0, 24.0), (180.0, 24.0)]),
        (
            HarmonyKind::SplitComplementary,
            &[(0.0, 20.0), (150.0, 20.0), (210.0, 20.0)],
        ),
        (HarmonyKind::Triadic, &[(0.0, 22.0), (120.0, 22.0), (240.0, 22.0)]),
        (
            HarmonyKind::Square,
            &[(0.0, 20.0), (90.0, 20.0), (180.0, 20.0), (270.0, 20.0)],
        ),
        (
            HarmonyKind::Tetradic,
            &[(0.0, 20.0), (60.0, 20.0), (180.0, 20.0), (240.0, 20.0)],
        ),
        (HarmonyKind::DominantAccent, &[(0.0, 47.0), (180.0, 9.0)]),
    ];

    let accent_hues: Vec<f32> = chromatic_swatches
        .iter()
        .filter(|s| s.is_accent)
        .map(|s| s.hsl[0])
        .collect();

    struct TemplateFit<'a> {
        kind: HarmonyKind,
        sectors: &'a [(f64, f64)],
        score: f64,
        alpha: f64,
    }

    let fits: Vec<TemplateFit<'_>> = templates
        .iter()
        .map(|&(kind, sectors)| {
            let (score, alpha) = fit_hue_template(&fused, sectors);
            TemplateFit {
                kind,
                sectors,
                score,
                alpha,
            }
        })
        .collect();

    let covered: Vec<&TemplateFit<'_>> = fits
        .iter()
        .filter(|fit| {
            accent_hues.iter().all(|&h| {
                fit.sectors
                    .iter()
                    .any(|&(c, hw)| circular_hue_dist(h, (fit.alpha + c) as f32) <= (hw as f32) + 6.0)
            })
        })
        .collect();
    let pool: Vec<&TemplateFit<'_>> = if covered.is_empty() {
        fits.iter().collect()
    } else {
        covered
    };
    let best_score = pool.iter().map(|x| x.score).fold(0.0_f64, f64::max);
    let winner = pool
        .iter()
        .copied()
        .find(|x| x.score >= best_score - 0.02)
        .unwrap_or(pool[0]);

    let key_hues: Vec<f32> = winner
        .sectors
        .iter()
        .map(|&(c, _)| ((winner.alpha + c).rem_euclid(360.0)) as f32)
        .collect();

    let kind = if winner.score < 0.55 {
        HarmonyKind::Scattered
    } else {
        winner.kind
    };

    make_harmony(
        kind,
        winner.score as f32,
        key_hues,
        chromatic_ratio,
        mean_hue_degrees,
        hue_hist_36,
        sat_hist_20,
        mean_saturation,
        saturation_std,
    )
}

fn fit_hue_template(hist: &[f64; 360], sectors: &[(f64, f64)]) -> (f64, f64) {
    let mut pre = [0.0_f64; 361];
    for i in 0..360 {
        pre[i + 1] = pre[i] + hist[i];
    }
    let range_mass = |start_deg: f64, width_deg: f64| -> f64 {
        let a = (start_deg.round() as i32).rem_euclid(360) as usize;
        let w = (width_deg.round() as usize).min(360);
        if a + w <= 360 {
            pre[a + w] - pre[a]
        } else {
            (pre[360] - pre[a]) + pre[(a + w) - 360]
        }
    };

    let mut centers: Vec<f64> = sectors.iter().map(|&(c, _)| c.rem_euclid(360.0)).collect();
    centers.sort_by(f64::total_cmp);
    let template_extent = if centers.len() > 1 {
        let mut max_gap = 0.0_f64;
        for i in 0..centers.len() {
            let gap = if i + 1 == centers.len() {
                360.0 - centers[i] + centers[0]
            } else {
                centers[i + 1] - centers[i]
            };
            max_gap = max_gap.max(gap);
        }
        360.0 - max_gap
    } else {
        0.0
    };

    let w_total: f64 = sectors.iter().map(|&(_, hw)| hw * 2.0).sum();
    let e0 = (w_total / 360.0).min(0.99);

    let mut best_cov = -1.0_f64;
    let mut best_alpha = 0.0_f64;
    let mut best_factor = 1.0_f64;

    for a_step in (0..360).step_by(5) {
        let alpha = f64::from(a_step);
        let mut cov = 0.0_f64;
        let mut occupied = Vec::with_capacity(sectors.len());
        for &(c, hw) in sectors {
            let mass = range_mass(alpha + c - hw, hw * 2.0);
            cov += mass;
            if mass >= 0.005 {
                occupied.push((alpha + c).rem_euclid(360.0));
            }
        }
        if cov <= best_cov {
            continue;
        }
        best_cov = cov;
        best_alpha = alpha;
        if occupied.len() <= 1 {
            best_factor = (1.0 - template_extent / 180.0).max(0.0);
        } else {
            occupied.sort_by(f64::total_cmp);
            let mut max_gap = 0.0_f64;
            for i in 0..occupied.len() {
                let gap = if i + 1 == occupied.len() {
                    360.0 - occupied[i] + occupied[0]
                } else {
                    occupied[i + 1] - occupied[i]
                };
                max_gap = max_gap.max(gap);
            }
            let occupied_extent = 360.0 - max_gap;
            best_factor = 1.0 - ((template_extent - occupied_extent).abs() / 180.0).min(1.0);
        }
    }

    let score = ((best_cov - e0) / (1.0 - e0)).max(0.0) * best_factor;
    (score.clamp(0.0, 1.0), best_alpha)
}

#[allow(clippy::too_many_arguments)]
fn make_harmony(
    kind: HarmonyKind,
    score: f32,
    key_hues: Vec<f32>,
    chromatic_ratio: f32,
    mean_hue_degrees: Option<f32>,
    hue_hist_36: [f32; 36],
    sat_hist_20: [f32; 20],
    mean_saturation: f32,
    saturation_std: f32,
) -> ColorHarmony {
    let (label, description) = match kind {
        HarmonyKind::Achromatic => (
            LocalizedText::new("Achromatic", "无彩色"),
            LocalizedText::new(
                "Black, white, and neutral grays dominate; rely on tonal contrast and texture.",
                "黑白灰主导，依靠影调反差与纹理层次表达。",
            ),
        ),
        HarmonyKind::Monochromatic => (
            LocalizedText::new("Monochromatic", "单色系"),
            LocalizedText::new(
                "Single hue across light and dark variations; calm and cohesive.",
                "同一色相的明暗与纯度变化，最安静统一。",
            ),
        ),
        HarmonyKind::Analogous => (
            LocalizedText::new("Analogous", "邻近色"),
            LocalizedText::new(
                "Adjacent hues blend smoothly for unified atmosphere.",
                "色相相邻过渡，和谐统一，情绪连贯。",
            ),
        ),
        HarmonyKind::Complementary => (
            LocalizedText::new("Complementary", "互补色"),
            LocalizedText::new(
                "Opposing warm/cool hues create strong visual tension; balance area ratio.",
                "约 180° 互补色对比最强、张力最大，注意主次面积配比。",
            ),
        ),
        HarmonyKind::SplitComplementary => (
            LocalizedText::new("Split-Complementary", "分裂互补"),
            LocalizedText::new(
                "One hue against two neighbors of its complement; rich contrast with softer edge.",
                "一色对两邻补，保持张力同时更有过渡层次。",
            ),
        ),
        HarmonyKind::Triadic => (
            LocalizedText::new("Triadic", "三角形"),
            LocalizedText::new(
                "Three evenly spaced hues; lively yet balanced.",
                "三色均衡分布，丰富而稳定。",
            ),
        ),
        HarmonyKind::Square => (
            LocalizedText::new("Square", "方四角"),
            LocalizedText::new(
                "Two perpendicular complementary pairs; mute supporting bands to avoid clutter.",
                "两对正交互补，色彩丰富，需收拢辅助色纯度避免杂乱。",
            ),
        ),
        HarmonyKind::Tetradic => (
            LocalizedText::new("Tetradic", "矩四角"),
            LocalizedText::new(
                "Two complementary pairs offset by 60 degrees; softer than a square scheme.",
                "两对互补呈矩形错位，比方四角更柔和。",
            ),
        ),
        HarmonyKind::DominantAccent => (
            LocalizedText::new("Dominant + Accent", "主色+点睛"),
            LocalizedText::new(
                "Broad ambient dominant tone punctuated by a small opposing focal accent.",
                "大面积主色调铺底，由小面积对立聚焦色点睛引导视线。",
            ),
        ),
        HarmonyKind::Scattered => (
            LocalizedText::new("Multi-Hue", "关系分散"),
            LocalizedText::new(
                "Multiple unclustered hues; selective HSL desaturation can clean up distractions.",
                "多色分散不属于单一经典模板，可用 HSL 减法收拢杂色。",
            ),
        ),
    };

    ColorHarmony {
        kind,
        score,
        key_hues,
        label,
        description,
        chromatic_ratio,
        mean_hue_degrees,
        hue_hist_36: hue_hist_36.to_vec(),
        sat_hist_20,
        mean_saturation,
        saturation_std,
    }
}

fn build_radar(
    std_luma: f32,
    mean_sat: f32,
    sat_std: f32,
    warmth_score: f32,
    hue_hist_36: &[f32],
    split_tone_distance: f32,
) -> [RadarAxis; 6] {
    let hue_bins_used = hue_hist_36.iter().filter(|&&p| p > 0.004).count();
    let hue_coverage = (hue_bins_used as f32 / 9.0).clamp(0.0, 1.0);
    let to_100 = |v: f32| (v.clamp(0.0, 1.0) * 100.0).round() as u8;

    [
        RadarAxis {
            id: "contrast".into(),
            label: LocalizedText::new("Contrast", "明度对比"),
            value: to_100((std_luma * 255.0) / 64.0),
        },
        RadarAxis {
            id: "saturation".into(),
            label: LocalizedText::new("Saturation", "平均饱和"),
            value: to_100(mean_sat),
        },
        RadarAxis {
            id: "satSpread".into(),
            label: LocalizedText::new("Sat Variance", "饱和离散"),
            value: to_100(sat_std / 0.30),
        },
        RadarAxis {
            id: "warmth".into(),
            label: LocalizedText::new("Warm / Cool", "冷暖倾向"),
            value: to_100(0.5 + warmth_score / 200.0),
        },
        RadarAxis {
            id: "hueSpread".into(),
            label: LocalizedText::new("Hue Spread", "色相覆盖"),
            value: to_100(hue_coverage),
        },
        RadarAxis {
            id: "splitTone".into(),
            label: LocalizedText::new("Split Tone", "明暗分离"),
            value: to_100(split_tone_distance / 40.0),
        },
    ]
}

fn analyze_verified_skin(
    candidates: &[u8],
    lum: &[u8],
    pixels: &[[f32; 3]],
    w: usize,
    h: usize,
) -> Option<SkinToneAnalysis> {
    let n = w * h;
    if !candidates.iter().any(|&v| v > 0) {
        return None;
    }

    let mut labels = vec![0u32; n];
    let mut queue = Vec::with_capacity(256);
    struct Comp {
        area: usize,
        x0: usize,
        y0: usize,
        x1: usize,
        y1: usize,
    }
    let mut comps: Vec<Comp> = Vec::new();
    const MAX_COMPS: usize = 2048;

    for start in 0..n {
        if candidates[start] == 0 || labels[start] != 0 {
            continue;
        }
        if comps.len() >= MAX_COMPS {
            break;
        }
        let cid = (comps.len() + 1) as u32;
        let mut comp = Comp {
            area: 0,
            x0: w,
            y0: h,
            x1: 0,
            y1: 0,
        };
        queue.clear();
        queue.push(start);
        labels[start] = cid;
        let mut head = 0;
        while head < queue.len() {
            let p = queue[head];
            head += 1;
            let x = p % w;
            let y = p / w;
            comp.area += 1;
            comp.x0 = comp.x0.min(x);
            comp.x1 = comp.x1.max(x);
            comp.y0 = comp.y0.min(y);
            comp.y1 = comp.y1.max(y);
            let neighbors = [
                (x > 0).then(|| p - 1),
                (x + 1 < w).then(|| p + 1),
                (y > 0).then(|| p - w),
                (y + 1 < h).then(|| p + w),
            ];
            for np in neighbors.into_iter().flatten() {
                if candidates[np] != 0 && labels[np] == 0 {
                    labels[np] = cid;
                    queue.push(np);
                }
            }
        }
        comps.push(comp);
    }

    // Measure internal luminance smoothness per component to reject high-frequency sand/wood.
    let mut grad_sum = vec![0.0_f64; comps.len()];
    let mut grad_cnt = vec![0u32; comps.len()];
    for y in 0..h {
        for x in 0..w {
            let p = y * w + x;
            let lp = labels[p];
            if lp == 0 {
                continue;
            }
            let li = (lp - 1) as usize;
            if x + 1 < w && labels[p + 1] == lp {
                grad_sum[li] += f64::from((i16::from(lum[p]) - i16::from(lum[p + 1])).abs());
                grad_cnt[li] += 1;
            }
            if y + 1 < h && labels[p + w] == lp {
                grad_sum[li] += f64::from((i16::from(lum[p]) - i16::from(lum[p + w])).abs());
                grad_cnt[li] += 1;
            }
        }
    }

    let min_area = ((n as f64) * 0.0015).round().max(120.0) as usize;
    let mut verified_mask = vec![0u8; n];
    let mut verified_count = 0usize;

    for (ci, c) in comps.iter().enumerate() {
        if c.area < min_area || c.area > (n * 65) / 100 {
            continue;
        }
        let bw = c.x1 - c.x0 + 1;
        let bh = c.y1 - c.y0 + 1;
        let aspect = bw as f64 / bh as f64;
        if !(0.4..=2.5).contains(&aspect) {
            continue;
        }
        if bw * 100 >= w * 97 && c.area * 10 > n * 3 {
            continue;
        }
        if (c.area as f64) / ((bw * bh) as f64) < 0.42 {
            continue;
        }
        let smooth = if grad_cnt[ci] > 0 {
            grad_sum[ci] / f64::from(grad_cnt[ci])
        } else {
            0.0
        };
        if smooth > 10.0 {
            continue;
        }

        let cid = (ci + 1) as u32;
        let mut hist = [0u32; 256];
        for yy in c.y0..=c.y1 {
            for xx in c.x0..=c.x1 {
                let p = yy * w + xx;
                if labels[p] == cid {
                    hist[usize::from(lum[p])] += 1;
                }
            }
        }
        let median = (hist_percentile(&hist, c.area, 0.5) * 255.0).round();
        let mut var = 0.0_f64;
        for (v, &cnt) in hist.iter().enumerate() {
            let d = v as f64 - f64::from(median);
            var += d * d * f64::from(cnt);
        }
        let std_l = (var / c.area as f64).sqrt();

        // Detect interior non-skin dark holes (eyes / eyebrows / mouth) via border flood-fill.
        let mut visited = vec![0u8; bw * bh];
        let mut stack = Vec::with_capacity(bw * 2 + bh * 2);
        let mut push_border = |x: usize, y: usize| {
            let q = (y - c.y0) * bw + (x - c.x0);
            if visited[q] == 0 {
                visited[q] = 1;
                if labels[y * w + x] != cid {
                    stack.push(q);
                }
            }
        };
        for x in c.x0..=c.x1 {
            push_border(x, c.y0);
            push_border(x, c.y1);
        }
        for y in c.y0..=c.y1 {
            push_border(c.x0, y);
            push_border(c.x1, y);
        }
        while let Some(q) = stack.pop() {
            let lx = c.x0 + (q % bw);
            let ly = c.y0 + (q / bw);
            let dirs = [
                (lx > c.x0).then(|| (lx - 1, ly)),
                (lx < c.x1).then(|| (lx + 1, ly)),
                (ly > c.y0).then(|| (lx, ly - 1)),
                (ly < c.y1).then(|| (lx, ly + 1)),
            ];
            for (nx, ny) in dirs.into_iter().flatten() {
                let nq = (ny - c.y0) * bw + (nx - c.x0);
                if visited[nq] == 0 {
                    visited[nq] = 1;
                    if labels[ny * w + nx] != cid {
                        stack.push(nq);
                    }
                }
            }
        }
        let dark_cut = (median - 30.0).max(0.0) as u8;
        let mut feat_cnt = 0usize;
        for y in c.y0..=c.y1 {
            for x in c.x0..=c.x1 {
                let q = (y - c.y0) * bw + (x - c.x0);
                if visited[q] == 0 && lum[y * w + x] <= dark_cut {
                    feat_cnt += 1;
                }
            }
        }
        let feat_frac = feat_cnt as f64 / c.area.max(1) as f64;
        let is_face = (0.004..=0.50).contains(&feat_frac);
        let is_body = c.area * 100 >= n * 8 && std_l >= 12.0;
        if !is_face && !is_body {
            continue;
        }
        for y in c.y0..=c.y1 {
            for x in c.x0..=c.x1 {
                let p = y * w + x;
                if labels[p] == cid {
                    verified_mask[p] = 1;
                    verified_count += 1;
                }
            }
        }
    }

    if verified_count < ((n as f64) * 0.002).round().max(8.0) as usize {
        return None;
    }

    let mut sum_xyz = [0.0_f64; 3];
    let mut sum_rgb = [0.0_f64; 3];
    let mut sum_s = 0.0_f64;
    let mut sum_v = 0.0_f64;
    let mut sum_hx = 0.0_f64;
    let mut sum_hy = 0.0_f64;

    for (i, &flag) in verified_mask.iter().enumerate() {
        if flag == 0 {
            continue;
        }
        let px = pixels[i];
        let xyz = srgb_to_xyz_d65(px);
        for k in 0..3 {
            sum_xyz[k] += xyz[k];
            sum_rgb[k] += f64::from(px[k]);
        }
        let (h_deg, s, v, _) = rgb_to_hsv(px);
        sum_s += f64::from(s);
        sum_v += f64::from(v);
        let rad = f64::from(h_deg).to_radians();
        sum_hx += rad.cos();
        sum_hy += rad.sin();
    }

    let cf = verified_count as f64;
    let lab_d65 = xyz_d65_to_lab([sum_xyz[0] / cf, sum_xyz[1] / cf, sum_xyz[2] / cf]);
    let mean_rgb = [
        (sum_rgb[0] / cf) as f32,
        (sum_rgb[1] / cf) as f32,
        (sum_rgb[2] / cf) as f32,
    ];
    let hue_degrees = sum_hy.atan2(sum_hx).to_degrees().rem_euclid(360.0) as f32;
    let in_natural_range = (10.0..=55.0).contains(&hue_degrees);
    let note = if in_natural_range {
        LocalizedText::new(
            "Skin hue falls in the natural warm range; keep hsl.orange.sat moderate and guard against green tint.",
            "肤色色相落在自然暖区，建议保持橙色饱和克制并避免绿偏色。",
        )
    } else {
        LocalizedText::new(
            "Skin hue drifts outside the natural warm range (green/magenta cast); check WB tint or hsl.orange.hue.",
            "肤色色相偏离自然暖区（偏绿或偏品红），建议检查白平衡色调或橙色色相。",
        )
    };

    Some(SkinToneAnalysis {
        pixel_ratio: verified_count as f32 / n as f32,
        hex: srgb_to_hex(mean_rgb),
        lab_d65,
        hue_degrees,
        saturation: (sum_s / cf) as f32,
        value: (sum_v / cf) as f32,
        in_natural_range,
        note,
    })
}

struct EdgeAnalysis {
    map: Vec<u8>,
    density: f32,
    orientations: [f32; 12],
}

fn compute_sobel_edges(lum: &[u8], w: usize, h: usize) -> EdgeAnalysis {
    let mut map = vec![0u8; w * h];
    let mut counts = [0u32; 12];
    let mut edge_cnt = 0u32;
    let mut sample_cnt = 0u32;

    if w >= 3 && h >= 3 {
        for y in 1..(h - 1) {
            for x in 1..(w - 1) {
                sample_cnt += 1;
                let i = y * w + x;
                let tl = f32::from(lum[i - w - 1]);
                let t = f32::from(lum[i - w]);
                let tr = f32::from(lum[i - w + 1]);
                let l = f32::from(lum[i - 1]);
                let r = f32::from(lum[i + 1]);
                let bl = f32::from(lum[i + w - 1]);
                let bo = f32::from(lum[i + w]);
                let br = f32::from(lum[i + w + 1]);

                let gx = tr + 2.0 * r + br - (tl + 2.0 * l + bl);
                let gy = bl + 2.0 * bo + br - (tl + 2.0 * t + tr);
                let mag = (gx * gx + gy * gy).sqrt() * 0.25;
                if mag < 26.0 {
                    continue;
                }
                map[i] = mag.min(255.0) as u8;
                edge_cnt += 1;
                let line_deg = (gy.atan2(gx).to_degrees() + 90.0).rem_euclid(180.0);
                let bin = ((line_deg / 15.0) as usize).min(11);
                counts[bin] += 1;
            }
        }
    }

    let total_e = edge_cnt.max(1) as f32;
    let orientations = counts.map(|c| c as f32 / total_e);
    EdgeAnalysis {
        map,
        density: edge_cnt as f32 / sample_cnt.max(1) as f32,
        orientations,
    }
}

fn detect_horizon(edge_map: &[u8], w: usize, h: usize) -> (Option<f32>, f32) {
    if w < 16 || h < 16 {
        return (None, 0.0);
    }
    let scale = (256.0_f32 / w.max(h) as f32).min(1.0);
    let sw = ((w as f32 * scale).round() as usize).max(2);
    let sh = ((h as f32 * scale).round() as usize).max(2);
    let mut coarse = vec![0.0_f32; sw * sh];

    for y in 0..h {
        let cy = ((y as f32 * scale) as usize).min(sh - 1);
        for x in 0..w {
            let v = f32::from(edge_map[y * w + x]);
            if v == 0.0 {
                continue;
            }
            let cx = ((x as f32 * scale) as usize).min(sw - 1);
            let ci = cy * sw + cx;
            if v > coarse[ci] {
                coarse[ci] = v;
            }
        }
    }

    let stride = if sw * sh > 16_384 { 2 } else { 1 };
    let mut pts: Vec<(f64, f64, f64)> = Vec::new();
    let mut total = 0.0_f64;
    let half_w = sw as f64 * 0.5;
    let half_h = sh as f64 * 0.5;
    for y in (1..(sh - 1)).step_by(stride) {
        for x in (1..(sw - 1)).step_by(stride) {
            let g = f64::from(coarse[y * sw + x]);
            if g >= 8.0 {
                pts.push((x as f64 - half_w, y as f64 - half_h, g));
                total += g;
            }
        }
    }
    if pts.is_empty() || total <= 0.0 {
        return (None, 0.0);
    }

    let mut sums = vec![0.0_f64; sh];
    let mut best_var = -1.0_f64;
    let mut best_angle = 0.0_f32;
    for a in -30..=30 {
        sums.fill(0.0);
        let deg = a as f64 * 0.2;
        let th = deg * PI / 180.0;
        let (sn, cs) = th.sin_cos();
        for &(dx, dy, g) in &pts {
            let ry = (-sn * dx + cs * dy + half_h).round() as isize;
            if ry >= 0 && ry < sh as isize {
                sums[ry as usize] += g;
            }
        }
        let mut s1 = 0.0_f64;
        let mut s2 = 0.0_f64;
        for &v in &sums {
            s1 += v;
            s2 += v * v;
        }
        let r = sh as f64;
        let var = s2 / r - (s1 / r).powi(2);
        if var > best_var {
            best_var = var;
            best_angle = deg as f32;
        }
    }
    let r = sh as f64;
    let max_var = total * total * (r - 1.0) / (r * r);
    let confidence = if max_var > 0.0 {
        (best_var / max_var).clamp(0.0, 1.0) as f32
    } else {
        0.0
    };
    (Some(best_angle), confidence)
}

fn compute_brightness_grid(lum: &[u8], w: usize, h: usize) -> [f32; 9] {
    let mut sums = [0.0_f64; 9];
    let mut cnts = [0u32; 9];
    for y in 0..h {
        let gy = ((y * 3) / h).min(2);
        for x in 0..w {
            let gx = ((x * 3) / w).min(2);
            let idx = gy * 3 + gx;
            sums[idx] += f64::from(lum[y * w + x]) / 255.0;
            cnts[idx] += 1;
        }
    }
    std::array::from_fn(|i| {
        if cnts[i] > 0 {
            (sums[i] / f64::from(cnts[i])) as f32
        } else {
            0.0
        }
    })
}

fn compute_laplacian_variance(lum: &[u8], w: usize, h: usize) -> f32 {
    if w < 3 || h < 3 {
        return 0.0;
    }
    let mut sum = 0.0_f64;
    let mut sum2 = 0.0_f64;
    let mut cnt = 0u64;
    for y in 1..(h - 1) {
        for x in 1..(w - 1) {
            let i = y * w + x;
            let l = 4.0 * f64::from(lum[i])
                - f64::from(lum[i - 1])
                - f64::from(lum[i + 1])
                - f64::from(lum[i - w])
                - f64::from(lum[i + w]);
            sum += l;
            sum2 += l * l;
            cnt += 1;
        }
    }
    if cnt == 0 {
        return 0.0;
    }
    let mean = sum / cnt as f64;
    (sum2 / cnt as f64 - mean * mean).max(0.0) as f32
}

fn compute_noise_mad_sigma(lum: &[u8], w: usize, h: usize) -> f32 {
    if w < 3 || h < 3 {
        return 0.0;
    }
    let mut hist = [0u32; 512];
    let mut cnt = 0u64;
    for y in 1..(h - 1) {
        for x in 1..(w - 1) {
            let i = y * w + x;
            let r = (4 * i32::from(lum[i])
                - i32::from(lum[i - 1])
                - i32::from(lum[i + 1])
                - i32::from(lum[i - w])
                - i32::from(lum[i + w]))
                .clamp(-255, 255);
            hist[(r + 255) as usize] += 1;
            cnt += 1;
        }
    }
    if cnt == 0 {
        return 0.0;
    }
    let half = cnt / 2;
    let mut acc = 0u64;
    let mut med = 0i32;
    for (i, &c) in hist.iter().enumerate() {
        acc += u64::from(c);
        if acc >= half {
            med = i as i32 - 255;
            break;
        }
    }
    let mut abs_h = [0u32; 512];
    for (i, &c) in hist.iter().enumerate() {
        if c != 0 {
            let d = (i as i32 - 255 - med).unsigned_abs().min(511) as usize;
            abs_h[d] += c;
        }
    }
    acc = 0;
    let mut mad = 0u32;
    for (i, &c) in abs_h.iter().enumerate() {
        acc += u64::from(c);
        if acc >= half {
            mad = i as u32;
            break;
        }
    }
    mad as f32 * 1.4826
}

fn hist_percentile(hist: &[u32; 256], total: usize, q: f64) -> f32 {
    if total == 0 {
        return 0.0;
    }
    let target = (total as f64 * q.clamp(0.0, 1.0)).ceil() as u64;
    let mut acc = 0u64;
    for (i, &c) in hist.iter().enumerate() {
        acc += u64::from(c);
        if acc >= target {
            return i as f32 / 255.0;
        }
    }
    1.0
}

fn rgb_to_hsv(rgb: [f32; 3]) -> (f32, f32, f32, f32) {
    let (r, g, b) = (rgb[0], rgb[1], rgb[2]);
    let mx = r.max(g).max(b);
    let mn = r.min(g).min(b);
    let d = mx - mn;
    let h = if d <= 1e-6 {
        0.0
    } else {
        let mut raw = if (mx - r).abs() <= 1e-6 {
            (g - b) / d
        } else if (mx - g).abs() <= 1e-6 {
            (b - r) / d + 2.0
        } else {
            (r - g) / d + 4.0
        };
        raw *= 60.0;
        if raw < 0.0 { raw + 360.0 } else { raw }
    };
    let s = if mx <= 1e-6 { 0.0 } else { d / mx };
    (h.rem_euclid(360.0), s.clamp(0.0, 1.0), mx.clamp(0.0, 1.0), d)
}

fn srgb_to_hex(rgb: [f32; 3]) -> String {
    let r = (rgb[0].clamp(0.0, 1.0) * 255.0).round() as u8;
    let g = (rgb[1].clamp(0.0, 1.0) * 255.0).round() as u8;
    let b = (rgb[2].clamp(0.0, 1.0) * 255.0).round() as u8;
    format!("#{r:02X}{g:02X}{b:02X}")
}

fn circular_hue_dist(a: f32, b: f32) -> f32 {
    let d = (a - b).abs().rem_euclid(360.0);
    if d > 180.0 { 360.0 - d } else { d }
}

fn round3(v: f32) -> f32 {
    (v * 1000.0).round() / 1000.0
}

fn normalize_scope_u8(counts: &[u32]) -> Vec<u8> {
    let peak = counts.iter().copied().max().unwrap_or(0);
    if peak == 0 {
        return vec![0u8; counts.len()];
    }
    let log_peak = (1.0 + f64::from(peak)).ln();
    counts
        .iter()
        .map(|&c| {
            if c == 0 {
                0
            } else {
                let norm = (1.0 + f64::from(c)).ln() / log_peak;
                (norm.clamp(0.0, 1.0) * 255.0).round().max(18.0) as u8
            }
        })
        .collect()
}

pub fn encode_base64(bytes: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    let mut i = 0;
    while i < bytes.len() {
        let b0 = bytes[i];
        let b1 = if i + 1 < bytes.len() { bytes[i + 1] } else { 0 };
        let b2 = if i + 2 < bytes.len() { bytes[i + 2] } else { 0 };
        out.push(TABLE[(b0 >> 2) as usize] as char);
        out.push(TABLE[(((b0 & 0x03) << 4) | (b1 >> 4)) as usize] as char);
        if i + 1 < bytes.len() {
            out.push(TABLE[(((b1 & 0x0F) << 2) | (b2 >> 6)) as usize] as char);
        } else {
            out.push('=');
        }
        if i + 2 < bytes.len() {
            out.push(TABLE[(b2 & 0x3F) as usize] as char);
        } else {
            out.push('=');
        }
        i += 3;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn synthetic_render(w: u32, h: u32, mut f: impl FnMut(u32, u32) -> [f32; 3]) -> RenderedImage {
        let mut pixels = Vec::with_capacity((w * h) as usize);
        for y in 0..h {
            for x in 0..w {
                pixels.push(f(x, y));
            }
        }
        RenderedImage {
            width: w,
            height: h,
            target_color_space: TargetColorSpace::Srgb,
            pixels,
        }
    }

    #[test]
    fn classifies_bimodal_full_range_and_complementary_teal_orange() {
        let rendered = synthetic_render(96, 64, |x, y| {
            if y < 32 {
                // Cool dark teal shadows
                [0.08, 0.22, 0.30]
            } else if x > 48 {
                // Warm bright amber highlights
                [0.95, 0.72, 0.38]
            } else {
                [0.88, 0.78, 0.62]
            }
        });
        let analysis = analyze_rendered_photo(&rendered, InputClassification::Raster, "synthetic").unwrap();
        assert!(analysis.tonal.is_full_range);
        assert_eq!(analysis.tonal.label.zh_cn, "全长调");
        assert!(analysis.zone_bias.split_tone_distance > 18.0);
        assert!(matches!(
            analysis.harmony.kind,
            HarmonyKind::Complementary | HarmonyKind::DominantAccent | HarmonyKind::SplitComplementary
        ));
        assert!(!analysis.palette.is_empty());
        assert_eq!(analysis.radar.len(), 6);
    }

    #[test]
    fn detects_achromatic_monochrome_without_spurious_cct() {
        let rendered = synthetic_render(64, 64, |x, _| {
            let v = x as f32 / 63.0;
            [v, v, v]
        });
        let analysis = analyze_rendered_photo(&rendered, InputClassification::Raster, "synthetic").unwrap();
        assert_eq!(analysis.harmony.kind, HarmonyKind::Achromatic);
        assert!(analysis.tonal.approx_cct_kelvin.is_none());
        assert!(analysis.skin.is_none());
    }

    #[test]
    fn verifies_portrait_skin_face_with_dark_eye_features_and_rejects_flat_tan_wall() {
        // Flat warm beige wall (no dark features, low luminance std) must be rejected.
        let wall = synthetic_render(120, 90, |_, _| [0.80, 0.62, 0.48]);
        let wall_a = analyze_rendered_photo(&wall, InputClassification::Raster, "synthetic").unwrap();
        assert!(wall_a.skin.is_none(), "flat warm wall should not trigger portrait skin");

        // Synthetic centered oval face with two darker eye regions.
        let portrait = synthetic_render(120, 90, |x, y| {
            let dx = (x as f32 - 60.0) / 22.0;
            let dy = (y as f32 - 45.0) / 28.0;
            if dx * dx + dy * dy <= 1.0 {
                let left_eye = ((x as f32 - 52.0).hypot(y as f32 - 38.0)) < 3.2;
                let right_eye = ((x as f32 - 68.0).hypot(y as f32 - 38.0)) < 3.2;
                if left_eye || right_eye {
                    [0.18, 0.14, 0.12]
                } else {
                    [0.84, 0.63, 0.50]
                }
            } else {
                [0.14, 0.22, 0.30]
            }
        });
        let portrait_a =
            analyze_rendered_photo(&portrait, InputClassification::Raster, "synthetic").unwrap();
        let skin = portrait_a.skin.expect("expected verified face skin");
        assert!(skin.in_natural_range);
        assert!(skin.pixel_ratio > 0.10);
    }

    #[test]
    fn detects_tilted_horizon_and_computes_scopes_and_diff() {
        // Draw a crisp horizon tilted by ~3 degrees.
        let tilted = synthetic_render(160, 120, |x, y| {
            let slope = (3.0_f32).to_radians().tan();
            let boundary = 60.0 + (x as f32 - 80.0) * slope;
            if (y as f32) < boundary {
                [0.72, 0.82, 0.94]
            } else {
                [0.12, 0.16, 0.14]
            }
        });
        let warm_ref = synthetic_render(160, 120, |_, y| {
            if y < 60 {
                [0.95, 0.78, 0.52]
            } else {
                [0.18, 0.16, 0.14]
            }
        });
        let a_cur = analyze_rendered_photo(&tilted, InputClassification::Raster, "synthetic").unwrap();
        let a_ref = analyze_rendered_photo(&warm_ref, InputClassification::Raster, "synthetic").unwrap();

        let angle = a_cur.composition.horizon_angle_degrees.unwrap();
        assert!((angle - 3.0).abs() <= 0.8, "expected ~3 deg tilt, got {angle}");

        let scopes = compute_broadcast_scopes(&tilted);
        assert_eq!(scopes.waveform_cols, 128);
        assert_eq!(scopes.vectorscope_size, 128);
        assert!(!scopes.luma_waveform_b64.is_empty());
        assert!(!scopes.vectorscope_b64.is_empty());

        let diff = diff_photo_analyses(&a_cur, &a_ref);
        assert!(diff.warmth_delta > 15.0);
        assert!(!diff.highlights.is_empty());
    }
}
