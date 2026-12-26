//! LumaSway imaging engine (L1).
//!
//! Deep module providing:
//! - Multi-format raster decoding (JPEG, PNG, 8/16-bit TIFF, WebP, BMP, QOI) with EXIF orientation
//! - Pluggable `RawDecoder` seam for pure-Rust `lightcraft-raw` and optional platform decoders
//! - 32-bin RGB + Luma histograms and bilingual plain-language photo diagnosis
//! - Fast, parallel, zero-cost-bypass Linear Rec.2020 CPU develop pipeline supporting
//!   Basic & Pro controls (Light, Dehaze, WB, 8-Band HSL, 3-Way Grading, 4-Channel Curves,
//!   Clarity, Texture, Sharpness, Denoise, Vignette, Grain, Fade, LUT, Mask, Straighten, Flip, Crop).

#[cfg(target_os = "macos")]
mod apple_decode;
mod platform_frame;
pub use platform_frame::PlatformFrameSource;
mod detail;
pub mod look;
mod verify;
pub use verify::Verification;
mod exif;
mod grading_scope;
mod film;
mod repair;
mod local;
mod icc;
mod highlights;
mod lens;
pub mod ingest;
pub mod maker_note;
pub mod mask;
pub mod learn_look;
pub mod match_look;
pub mod painting;
pub mod style;
pub mod photo_analysis;
mod photo_metadata;
mod point_color;

pub use photo_metadata::read_photo_metadata;

pub use grading_scope::{scope_for_render, GradingScope, render_grading_scope, render_grading_scope_with_samples};
pub use ingest::{
    BatchCopyReport, BatchCopyRequest, ColorLabel, CopiedItemRecord, CullDecision, CullFlag,
    GroupKind, GroupingOptions, GroupingPreset, ImportLayout, ImportScope, IngestCatalog,
    IngestPhotoItem, IngestPhotoMetadata, IngestProgress, IngestSummary, IssueSeverity, PhotoGroup, QualityIssue,
    QualityIssueKind, QualityTriage, ScanOptions, VisualFingerprint, analyze_items_visual_batch,
    compute_quality_triage, compute_visual_fingerprint, execute_batch_copy,
    execute_batch_copy_with_progress, group_analyzed_items,
    is_supported_photo_path, isolate_model_free_review, refresh_catalog_review, regroup_catalog, scan_and_group_directory,
    scan_and_group_directory_with_progress, visual_similarity,
};
pub use maker_note::{CameraMakerNoteInfo, CameraReleaseMode};
pub use photo_analysis::{
    BroadcastScopes, ColorHarmony, ColorRole, CompositionAnalysis, HarmonyKind, PaletteSwatch,
    PhotoAnalysis, PhotoAnalysisAiSummary, PhotoAnalysisDiff, RadarAxis, RadarDelta,
    SkinToneAnalysis, TonalAnalysis, TonalKeyClass, TonalSpanClass, ZoneBiasDelta, ZoneBiasEntry,
    ZoneColorBias, analyze_rendered_photo, compute_broadcast_scopes, diff_photo_analyses,
    render_photo_analysis,
};

use image::codecs::jpeg::JpegEncoder;
use image::codecs::png::PngEncoder;
use image::codecs::webp::WebPEncoder;
use image::imageops::FilterType;
use image::{
    DynamicImage, ExtendedColorType, ImageDecoder as _, ImageEncoder, ImageFormat, ImageReader,
    Rgb, Rgb32FImage, RgbImage,
};
use lumasway_color::{
    Lut1, Lut3d, MonotoneCurve, TargetColorSpace, apply_color_grading, apply_hsl_mixer,
    display_srgb_to_linear_rec2020, kelvin_wb_gains, linear_rec2020_to_display, rec2020_luma,
    relative_wb_gains,
};
use lumasway_contract::{EditRecipe, ExifFields, InputClassification, LocalizedText, is_curve_identity_pts};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

use std::io::{BufWriter, Cursor, Seek, Write};
use std::path::Path;
use std::sync::Arc;
use thiserror::Error;

/// Decoded, immutable project assets shared by preview, analysis and export.
#[derive(Clone, Default)]
pub struct RenderAssets {
    pub lut: Option<Arc<Lut3d>>,
    pub mask: Option<Arc<mask::Mask>>,
}

#[derive(Debug, Error)]
pub enum ImagingError {
    #[error("failed to read image `{path}`: {source}")]
    Io {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("unsupported or corrupt image format: {0}")]
    Decode(String),
    #[error("RAW format `{0}` requires a registered RAW decoder backend or valid embedded preview")]
    UnsupportedRaw(String),
    #[error("failed to encode output image: {0}")]
    Encode(String),
    #[error("invalid crop or output dimensions")]
    InvalidDimensions,
    #[error("missing render asset for {0}")]
    MissingRenderAsset(&'static str),
    #[error("image export cancelled")]
    Cancelled,
}

fn check_cancelled(is_cancelled: &dyn Fn() -> bool) -> Result<(), ImagingError> {
    if is_cancelled() {
        Err(ImagingError::Cancelled)
    } else {
        Ok(())
    }
}

#[derive(Clone, Debug)]
pub struct DecodedImage {
    pub width: u32,
    pub height: u32,
    pub pixels: Vec<[f32; 3]>,
    pub classification: InputClassification,
    pub decoder: String,
    pub scene_referred: bool,
    pub source_icc_bytes: Option<Vec<u8>>,
}

pub trait RawDecoder: Send + Sync {
    fn decode_raw(&self, path: &Path) -> Result<Option<DecodedImage>, ImagingError>;
}

const RAW_EXTENSIONS: &[&str] = &[
    "dng", "arw", "cr2", "cr3", "crw", "nef", "nrw", "raf", "orf", "rw2", "rwl", "pef", "3fr",
    "fff", "srw", "raw",
];

pub fn is_raw_extension(path: &Path) -> bool {
    path.extension()
        .and_then(|e| e.to_str())
        .is_some_and(|ext| RAW_EXTENSIONS.iter().any(|r| r.eq_ignore_ascii_case(ext)))
}

pub fn decode_file(
    path: &Path,
    raw_decoder: Option<&dyn RawDecoder>,
) -> Result<DecodedImage, ImagingError> {
    if is_raw_extension(path) {
        if let Some(decoder) = raw_decoder
            && let Some(decoded) = decoder.decode_raw(path)?
        {
            return Ok(decoded);
        }
        #[cfg(target_os = "macos")]
        if let Ok(native) = apple_decode::decode(path, "auto", 2048) {
            return Ok(native);
        }
        if let Ok(mut fallback) = decode_raster_file(path) {
            fallback.classification = InputClassification::EmbeddedPreview;
            fallback.decoder = "lumasway-embedded-fallback".into();
            fallback.scene_referred = false;
            return Ok(fallback);
        }
        return Err(ImagingError::UnsupportedRaw(
            path.extension()
                .and_then(|e| e.to_str())
                .unwrap_or("raw")
                .to_string(),
        ));
    }
    #[cfg(target_os = "macos")]
    if path.extension().and_then(|e|e.to_str()).is_some_and(|e|
        ["heic","heif","hif","avif","jxl"].iter().any(|name|e.eq_ignore_ascii_case(name))) {
        return apple_decode::decode(path,"apple-imageio",2048);
    }
    decode_raster_file(path)
}

/// Existing projects never auto-upgrade an embedded preview to a sensor decode.
pub fn decode_saved_source(path: &Path, decoder: &str, classification: InputClassification,
                           size: (u32,u32)) -> Result<DecodedImage, ImagingError> {
    let image = match decoder {
        #[cfg(target_os="macos")]
        "apple-raw" | "apple-embedded-preview" | "apple-imageio" =>
            apple_decode::decode(path,decoder,if decoder=="apple-embedded-preview" {size.0.max(size.1)} else {2048})?,
        "lumasway-embedded-fallback" => {
            let mut image = decode_raster_file(path)?;
            image.classification = InputClassification::EmbeddedPreview;
            image.decoder = decoder.into();
            image
        }
        name if platform_frame::requires_native_frame(name) => {
            return Err(ImagingError::Decode("this project requires its original decoder and dimensions".into()));
        }
        _ => decode_file(path,None)?,
    };
    if image.classification != classification || (platform_frame::requires_native_frame(decoder) &&
        (image.decoder != decoder || (image.width,image.height) != size)) {
        return Err(ImagingError::Decode("this project requires its original decoder and dimensions".into()));
    }
    Ok(image)
}

fn read_raster(path: &Path, working_byte_limit: Option<u64>) -> Result<(DynamicImage, Option<Vec<u8>>), ImagingError> {
    let reader = ImageReader::open(path)
        .map_err(|e| ImagingError::Io {
            path: path.display().to_string(),
            source: e,
        })?
        .with_guessed_format()
        .map_err(|e| ImagingError::Io {
            path: path.display().to_string(),
            source: e,
        })?;

    let is_tiff = reader.format() == Some(ImageFormat::Tiff);
    let (reader, tiff_profile) = if is_tiff {
        let mut source = reader.into_inner();
        let profile = icc::read_tiff_profile(&mut source)?;
        source.rewind().map_err(|source| ImagingError::Io {
            path: path.display().to_string(),
            source,
        })?;
        (ImageReader::with_format(source, ImageFormat::Tiff), profile)
    } else {
        (reader, None)
    };
    let mut decoder = reader
        .into_decoder()
        .map_err(|e| ImagingError::Decode(e.to_string()))?;
    let orientation = decoder.orientation().ok();
    let icc = if is_tiff {
        tiff_profile
    } else {
        decoder
            .icc_profile()
            .map_err(|e| ImagingError::Decode(format!("cannot read ICC profile: {e}")))?
    };
    if let Some(limit) = working_byte_limit {
        let (width, height) = decoder.dimensions();
        // An ICC conversion holds input and output float RGB buffers. Leave larger
        // jobs to the selected-photo path rather than allocating them while browsing.
        let color_bytes = if icc.is_some() {
            u64::from(width).saturating_mul(u64::from(height)).saturating_mul(24)
        } else {
            0
        };
        if decoder.total_bytes().saturating_add(color_bytes) > limit {
            return Err(ImagingError::Decode("image exceeds the background preparation budget".into()));
        }
    }
    let mut img =
        DynamicImage::from_decoder(decoder).map_err(|e| ImagingError::Decode(e.to_string()))?;
    if let Some(ori) = orientation {
        img.apply_orientation(ori);
    }

    Ok((img, icc))
}

/// Validate the camera JPEG with the editor's decoder, orientation and embedded profile.
/// An untagged image needs no floating-point working buffer just to enter the library.
pub fn camera_jpeg_dimensions(path: &Path) -> Result<(u32, u32), ImagingError> {
    let (image, profile) = read_raster(path, Some(128 * 1024 * 1024))?;
    let dimensions = (image.width(), image.height());
    if let Some(profile) = profile {
        icc::to_linear_rec2020(image, &profile)?;
    }
    Ok(dimensions)
}

fn decode_raster_file(path: &Path) -> Result<DecodedImage, ImagingError> {
    let (img, icc) = read_raster(path, None)?;
    let (width, height) = (img.width(), img.height());
    let pixels = if let Some(profile) = &icc {
        icc::to_linear_rec2020(img, profile)?
    } else {
        img.into_rgb32f()
            .as_raw()
            .par_chunks_exact(3)
            .map(|px| display_srgb_to_linear_rec2020([px[0], px[1], px[2]]))
            .collect()
    };

    Ok(DecodedImage {
        width,
        height,
        pixels,
        classification: InputClassification::Raster,
        decoder: "lumasway-raster".into(),
        scene_referred: false,
        source_icc_bytes: icc,
    })
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DiagnosisItem {
    pub code: String,
    pub severity: String,
    pub message: LocalizedText,
    pub suggested_control: String,
    pub suggested_direction: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImageStats {
    pub width: u32,
    pub height: u32,
    pub histogram_luma_16: [f32; 16],
    pub histogram_luma_32: [f32; 32],
    pub histogram_r_32: [f32; 32],
    pub histogram_g_32: [f32; 32],
    pub histogram_b_32: [f32; 32],
    pub luma_p05: f32,
    pub luma_p25: f32,
    pub luma_p50: f32,
    pub luma_p75: f32,
    pub luma_p95: f32,
    pub shadow_clip_ratio: f32,
    pub highlight_clip_ratio: f32,
    pub mean_srgb: [f32; 3],
    pub diagnoses: Vec<DiagnosisItem>,
}

pub fn analyze_image(decoded: &DecodedImage) -> ImageStats {
    let count = decoded.pixels.len();
    let stride = (count / 65536).max(1);
    let samples = decoded.pixels.iter().step_by(stride).map(|&px| {
        linear_rec2020_to_display(px, decoded.scene_referred, TargetColorSpace::Srgb)
    });
    analyze_srgb_samples(decoded.width, decoded.height, decoded.classification, samples)
}

/// Measures an sRGB display frame produced by the RGBA8 preview renderer.
pub fn analyze_preview_rgba8(
    width: u32,
    height: u32,
    classification: InputClassification,
    rgba: &[u8],
) -> ImageStats {
    let stride = (rgba.len() / 4 / 65536).max(1);
    let samples = rgba.as_chunks::<4>().0.iter().step_by(stride).map(|pixel| {
        [pixel[0], pixel[1], pixel[2]].map(|channel| f32::from(channel) / 255.0)
    });
    analyze_srgb_samples(width, height, classification, samples)
}

/// Measures the display-encoded values of a render in the sRGB preview space.
pub fn analyze_srgb_render(rendered: &RenderedImage, classification: InputClassification) -> ImageStats {
    let stride = (rendered.pixels.len() / 65536).max(1);
    let samples = rendered.pixels.iter().step_by(stride).copied();
    analyze_srgb_samples(rendered.width, rendered.height, classification, samples)
}

fn analyze_srgb_samples(
    width: u32,
    height: u32,
    classification: InputClassification,
    samples: impl ExactSizeIterator<Item = [f32; 3]>,
) -> ImageStats {
    let mut hist16 = [0u64; 16];
    let mut hist_l32 = [0u64; 32];
    let mut hist_r32 = [0u64; 32];
    let mut hist_g32 = [0u64; 32];
    let mut hist_b32 = [0u64; 32];

    let mut lumas = Vec::with_capacity(samples.len());

    let mut shadow_clip = 0u64;
    let mut highlight_clip = 0u64;
    let mut sum_rgb = [0.0f64; 3];
    let mut count = 0u64;

    for srgb in samples {
        let luma = display_luma(srgb);
        hist16[((luma * 16.0) as usize).min(15)] += 1;
        hist_l32[((luma * 32.0) as usize).min(31)] += 1;
        hist_r32[((srgb[0] * 32.0) as usize).min(31)] += 1;
        hist_g32[((srgb[1] * 32.0) as usize).min(31)] += 1;
        hist_b32[((srgb[2] * 32.0) as usize).min(31)] += 1;
        lumas.push(luma);
        if luma < 0.02 {
            shadow_clip += 1;
        }
        if luma > 0.97 {
            highlight_clip += 1;
        }
        sum_rgb[0] += f64::from(srgb[0]);
        sum_rgb[1] += f64::from(srgb[1]);
        sum_rgb[2] += f64::from(srgb[2]);
        count += 1;
    }

    let n = count.max(1) as f32;
    let mut histogram_luma_16 = [0.0f32; 16];
    for i in 0..16 {
        histogram_luma_16[i] = hist16[i] as f32 / n;
    }
    let mut histogram_luma_32 = [0.0f32; 32];
    let mut histogram_r_32 = [0.0f32; 32];
    let mut histogram_g_32 = [0.0f32; 32];
    let mut histogram_b_32 = [0.0f32; 32];
    for i in 0..32 {
        histogram_luma_32[i] = hist_l32[i] as f32 / n;
        histogram_r_32[i] = hist_r32[i] as f32 / n;
        histogram_g_32[i] = hist_g32[i] as f32 / n;
        histogram_b_32[i] = hist_b32[i] as f32 / n;
    }

    let [luma_p05, luma_p25, luma_p50, luma_p75, luma_p95] = luma_percentiles(&mut lumas);
    let shadow_clip_ratio = shadow_clip as f32 / n;
    let highlight_clip_ratio = highlight_clip as f32 / n;
    let mean_srgb = [
        (sum_rgb[0] / f64::from(n)) as f32,
        (sum_rgb[1] / f64::from(n)) as f32,
        (sum_rgb[2] / f64::from(n)) as f32,
    ];

    let mut diagnoses = Vec::new();
    if luma_p50 < 0.28 {
        diagnoses.push(DiagnosisItem {
            code: "underexposed".into(),
            severity: "medium".into(),
            message: LocalizedText::new(
                "Photo looks dark overall; lifting Overall Brightness or Dark Area Detail can help.",
                "画面整体偏暗，建议适度提高「画面明暗」或提亮「暗部细节」。",
            ),
            suggested_control: "light.exposure".into(),
            suggested_direction: "increase".into(),
        });
    } else if luma_p50 > 0.78 {
        diagnoses.push(DiagnosisItem {
            code: "overexposed".into(),
            severity: "medium".into(),
            message: LocalizedText::new(
                "Photo looks bright overall; lowering Overall Brightness can add depth.",
                "画面整体偏亮，建议适当降低「画面明暗」增强层次。",
            ),
            suggested_control: "light.exposure".into(),
            suggested_direction: "decrease".into(),
        });
    }

    if highlight_clip_ratio > 0.05 {
        diagnoses.push(DiagnosisItem {
            code: "highlight-clipping".into(),
            severity: "high".into(),
            message: LocalizedText::new(
                "Bright areas are close to clipping; pull Highlights left to recover sky and bright detail.",
                "亮部接近过曝发白，建议向左拉低「亮部与天空细节（高光）」。",
            ),
            suggested_control: "light.highlights".into(),
            suggested_direction: "decrease".into(),
        });
    }

    if (luma_p95 - luma_p05) < 0.42 {
        diagnoses.push(DiagnosisItem {
            code: "flat-contrast".into(),
            severity: "low".into(),
            message: LocalizedText::new(
                "Tones look slightly flat; adding Contrast or Dehaze makes the subject pop.",
                "画面略显灰蒙平淡，建议适度增加「明暗反差」或「通透去雾」。",
            ),
            suggested_control: "light.dehaze".into(),
            suggested_direction: "increase".into(),
        });
    }

    if (mean_srgb[0] - mean_srgb[2]) > 0.14 {
        diagnoses.push(DiagnosisItem {
            code: "warm-cast".into(),
            severity: "low".into(),
            message: LocalizedText::new(
                "Color balance leans warm/yellow; shifting cooler can neutralize whites.",
                "整体色调偏暖发黄，如需更清爽可适当向冷色调微调。",
            ),
            suggested_control: if classification.is_raw() {
                "wb.kelvin".into()
            } else {
                "color.warmth".into()
            },
            suggested_direction: "decrease".into(),
        });
    } else if (mean_srgb[2] - mean_srgb[0]) > 0.14 {
        diagnoses.push(DiagnosisItem {
            code: "cool-cast".into(),
            severity: "low".into(),
            message: LocalizedText::new(
                "Color balance leans cool/blue; warming slightly makes skin and sunlight friendlier.",
                "整体色调偏冷偏蓝，如需更温暖自然可向右微调色温。",
            ),
            suggested_control: if classification.is_raw() {
                "wb.kelvin".into()
            } else {
                "color.warmth".into()
            },
            suggested_direction: "increase".into(),
        });
    }

    ImageStats {
        width,
        height,
        histogram_luma_16,
        histogram_luma_32,
        histogram_r_32,
        histogram_g_32,
        histogram_b_32,
        luma_p05,
        luma_p25,
        luma_p50,
        luma_p75,
        luma_p95,
        shadow_clip_ratio,
        highlight_clip_ratio,
        mean_srgb,
        diagnoses,
    }
}

fn display_luma([r, g, b]: [f32; 3]) -> f32 {
    (0.2126 * r + 0.7152 * g + 0.0722 * b).clamp(0.0, 1.0)
}

fn luma_percentile(sorted: &[f32], q: f32) -> f32 {
    sorted
        .get(percentile_rank(sorted.len(), q))
        .copied()
        .unwrap_or_default()
}

fn percentile_rank(len: usize, q: f32) -> usize {
    (q * len.saturating_sub(1) as f32).round() as usize
}

fn luma_percentiles(mut samples: &mut [f32]) -> [f32; 5] {
    let mut result = [0.0; 5];
    let count = samples.len();
    if count == 0 {
        return result;
    }
    let mut first_rank = 0;
    let mut previous = 0.0;
    for (slot, quantile) in result.iter_mut().zip([0.05, 0.25, 0.50, 0.75, 0.95]) {
        let rank = percentile_rank(count, quantile);
        if rank >= first_rank {
            // Once a rank is selected, only the remaining suffix can contain higher ranks.
            let (_, sample, suffix) =
                samples.select_nth_unstable_by(rank - first_rank, f32::total_cmp);
            previous = *sample;
            samples = suffix;
            first_rank = rank + 1;
        }
        *slot = previous;
    }
    result
}

#[derive(Clone, Copy, Debug)]
pub struct RenderOptions {
    pub target_color_space: TargetColorSpace,
    pub max_edge: Option<u32>,
}

impl Default for RenderOptions {
    fn default() -> Self {
        Self {
            target_color_space: TargetColorSpace::Srgb,
            max_edge: None,
        }
    }
}

#[derive(Clone, Debug)]
pub struct RenderedImage {
    pub width: u32,
    pub height: u32,
    pub target_color_space: TargetColorSpace,
    pub pixels: Vec<[f32; 3]>,
}

fn compile_curve(pts: &[[f64; 2]]) -> Option<Lut1> {
    if is_curve_identity_pts(pts) {
        return None;
    }
    let pairs: Vec<(f64, f64)> = pts.iter().map(|p| (p[0], p[1])).collect();
    let lut1 = MonotoneCurve::new(&pairs).to_lut(512);
    if lut1.is_identity() { None } else { Some(lut1) }
}

/// Deterministic coordinate hash in `[-1.0, 1.0]` for flicker-free film grain.
#[inline]
fn grain_hash(x: u32, y: u32) -> f32 {
    let mut n = x.wrapping_mul(374_761_393).wrapping_add(y.wrapping_mul(668_265_263));
    n = (n ^ (n >> 13)).wrapping_mul(1_274_126_177);
    let bits = n ^ (n >> 16);
    ((bits & 0xFFFF) as f32 / 32767.5) - 1.0
}

/// Deterministic CPU reference renderer for the shared Basic and Pro controls.
pub fn render_cpu(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    assets: Option<&RenderAssets>,
    options: RenderOptions,
) -> Result<RenderedImage, ImagingError> {
    render_cpu_with_cancel(decoded, recipe, assets, options, &|| false)
}

/// Checks cancellation on the caller's thread between render stages.
pub fn render_cpu_with_cancel(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    assets: Option<&RenderAssets>,
    options: RenderOptions,
    is_cancelled: &dyn Fn() -> bool,
) -> Result<RenderedImage, ImagingError> {
    render_pixels(decoded, recipe, assets, options, false, None, is_cancelled)
}

/// Grayscale coverage in oriented source coordinates, before layer opacity,
/// optical warp, crop and display transform. The slot number is one-based.
pub fn render_local_mask(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    slot: usize,
    max_edge: u32,
) -> Result<RenderedImage, ImagingError> {
    if !(1..=recipe.local_layers.len()).contains(&slot) || max_edge == 0 {
        return Err(ImagingError::InvalidDimensions);
    }
    render_pixels(decoded, recipe, None, RenderOptions::default(), false,
        Some((&recipe.local_layers[slot - 1], max_edge)), &|| false)
}

fn render_pixels(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    assets: Option<&RenderAssets>,
    options: RenderOptions,
    extended: bool,
    mask_preview: Option<(&lumasway_contract::local::LocalLayer, u32)>,
    is_cancelled: &dyn Fn() -> bool,
) -> Result<RenderedImage, ImagingError> {
    check_cancelled(is_cancelled)?;
    let wb_gains = if decoded.classification.is_raw() {
        match (recipe.wb_kelvin, recipe.wb_tint) {
            (None, None) => [1.0, 1.0, 1.0],
            (k, t) => kelvin_wb_gains(k.unwrap_or(5500.0) as f32, t.unwrap_or(0.0) as f32),
        }
    } else if recipe.color_warmth.abs() < 1e-6 && recipe.color_tint.abs() < 1e-6 {
        [1.0, 1.0, 1.0]
    } else {
        relative_wb_gains(recipe.color_warmth as f32, recipe.color_tint as f32)
    };

    let exp_mult = 2.0_f32.powf(recipe.light_exposure as f32);
    let highlights = (recipe.light_highlights as f32) / 100.0;
    let shadows = (recipe.light_shadows as f32) / 100.0;
    let whites = (recipe.light_whites as f32) / 100.0;
    let blacks = (recipe.light_blacks as f32) / 100.0;
    let contrast = (recipe.light_contrast as f32) / 100.0;
    let dehaze = (recipe.light_dehaze as f32) / 100.0;
    let vibrance = (recipe.color_vibrance as f32) / 100.0;
    let saturation = (recipe.color_saturation as f32) / 100.0;

    let clarity = (recipe.detail_clarity as f32) / 100.0;
    let texture = (recipe.detail_texture as f32) / 100.0;
    let sharpness = (recipe.detail_sharpness as f32) / 100.0;
    let denoise = (recipe.detail_denoise as f32) / 100.0;

    let has_tone = highlights.abs() > 1e-5
        || shadows.abs() > 1e-5
        || whites.abs() > 1e-5
        || blacks.abs() > 1e-5
        || contrast.abs() > 1e-5
        || dehaze.abs() > 1e-5;
    let has_chroma = vibrance.abs() > 1e-5 || saturation.abs() > 1e-5 || dehaze.abs() > 1e-5;
    let has_wb_or_exp = (exp_mult - 1.0).abs() > 1e-6
        || (wb_gains[0] - 1.0).abs() > 1e-6
        || (wb_gains[1] - 1.0).abs() > 1e-6
        || (wb_gains[2] - 1.0).abs() > 1e-6;
    let lens_frame = lens::Frame::new(decoded.width, decoded.height);
    let corner_ev = recipe.lens.vignette as f32;
    let has_linear_adjustment = has_wb_or_exp || has_tone || has_chroma || corner_ev != 0.0;
    let gamma = (1.0 + contrast * 0.65 + dehaze * 0.35).clamp(0.35, 2.2);

    // Stage A: Linear Rec.2020 tone + WB + exposure + dehaze + chroma.
    let adjust_linear = |(idx, px): (usize, [f32; 3])| {
        if !has_linear_adjustment {
            return px;
        }
        let px = lens_frame.compensate(idx, px, corner_ev);
        let mut rgb = [
            (px[0] * wb_gains[0] * exp_mult).max(0.0),
            (px[1] * wb_gains[1] * exp_mult).max(0.0),
            (px[2] * wb_gains[2] * exp_mult).max(0.0),
        ];

        if has_tone {
            let luma = rec2020_luma(rgb).max(1e-6);
            let mut adj = luma;

            if highlights.abs() > 1e-5 || shadows.abs() > 1e-5 {
                let hi_mask = luma / (luma + 0.35);
                let hi_m2 = hi_mask * hi_mask;
                let sh_mask = 1.0 - luma / (luma + 0.18);
                let sh_m2 = sh_mask * sh_mask;
                let ev_shift = highlights * 1.1 * hi_m2 + shadows * 1.3 * sh_m2;
                adj *= 2.0_f32.powf(ev_shift);
            }

            // Dehaze subtracts atmospheric veil and increases depth.
            let veil = -dehaze * 0.045;
            let white_scale = 1.0 + whites * 0.35 + dehaze * 0.12;
            let black_offset = blacks * 0.035 + veil;
            adj = (adj * white_scale + black_offset).max(0.0);

            if (gamma - 1.0).abs() > 1e-5 && adj > 1e-6 {
                let pivot = 0.18_f32;
                adj = pivot * (adj / pivot).powf(gamma);
            }

            let scale = (adj / luma).clamp(0.0, 16.0);
            rgb = [rgb[0] * scale, rgb[1] * scale, rgb[2] * scale];
        }

        if has_chroma {
            let luma = rec2020_luma(rgb).max(0.0);
            let max_c = rgb[0].max(rgb[1]).max(rgb[2]);
            let min_c = rgb[0].min(rgb[1]).min(rgb[2]);
            let sat_est = if max_c > 1e-5 {
                ((max_c - min_c) / max_c).clamp(0.0, 1.0)
            } else {
                0.0
            };
            let vib_eff = vibrance + dehaze * 0.25;
            let vib_factor = 1.0 + vib_eff * 0.65 * (1.0 - sat_est);
            let sat_factor = (1.0 + saturation).max(0.0);
            let total = (vib_factor * sat_factor).max(0.0);
            rgb = [
                (luma + (rgb[0] - luma) * total).max(0.0),
                (luma + (rgb[1] - luma) * total).max(0.0),
                (luma + (rgb[2] - luma) * total).max(0.0),
            ];
        }

        rgb
    };

    // Stage B: Spatial luminance detail pass (Clarity / Texture / Sharpness / Denoise).
    let has_spatial = (clarity.abs() > 1e-5
        || texture.abs() > 1e-5
        || sharpness > 1e-5
        || denoise > 1e-5)
        && decoded.width >= 3
        && decoded.height >= 3;

    // Only neighborhood operations need a materialized linear frame.
    let diffusion = recipe.film.bloom > 0.0 || recipe.film.halation > 0.0;
    let repairing = recipe.repairs.iter().any(|spot| spot.opacity > 0.);
    let multiscale = recipe.detail_band_texture != 0. || recipe.detail_wavelet_denoise != 0.;
    let mut spatial_pixels = (multiscale || has_spatial || diffusion || repairing).then(|| {
        if has_linear_adjustment {
            decoded
                .pixels
                .par_iter()
                .copied()
                .enumerate()
                .map(adjust_linear)
                .collect()
        } else {
            decoded.pixels.clone()
        }
    });
    check_cancelled(is_cancelled)?;
    if let Some(linear_buf) = spatial_pixels.as_mut() {
        if repairing {
            for spot in recipe.repairs {
                repair::heal(linear_buf, decoded.width as usize, spot);
                check_cancelled(is_cancelled)?;
            }
        }
        if multiscale {
            detail::multiscale(
                decoded.width as usize,
                linear_buf,
                recipe.detail_band_texture as f32 / 100.,
                recipe.detail_wavelet_denoise as f32 / 100.,
                is_cancelled,
            )?;
        }
        if has_spatial {
            let detail = detail::Detail::new(sharpness, texture, denoise, clarity);
            detail.apply(decoded.width as usize, linear_buf, is_cancelled)?;
        }
        if diffusion {
            film::diffuse(linear_buf, decoded.width as usize, recipe.film);
            check_cancelled(is_cancelled)?;
        }
    }

    if let Some((layer, edge)) = mask_preview {
        return Ok(local::preview(decoded, layer, edge, |idx| match &spatial_pixels {
            Some(buf) => buf[idx],
            None => adjust_linear((idx, decoded.pixels[idx])),
        }));
    }

    let mask = recipe.look_mask.as_ref().map(|reference| {
        assets.and_then(|a| a.mask.as_deref()).map(|m| (m, reference.inverted))
            .ok_or(ImagingError::MissingRenderAsset("look.mask"))
    }).transpose()?;
    let apply_look = look::compile(recipe, assets, options.target_color_space)?;
    let vignette = (recipe.effects_vignette as f32) / 100.0;
    let grain = (recipe.effects_grain as f32) / 100.0;
    let has_effects = vignette.abs() > 1e-5 || grain > 1e-5;

    let w_usize = decoded.width as usize;
    let inv_w = 2.0 / decoded.width.max(1) as f32;
    let inv_h = 2.0 / decoded.height.max(1) as f32;

    check_cancelled(is_cancelled)?;
    // Stage C: Local masks -> Display transform -> HSL -> OKLCH points -> 3-Way Grading -> 4-Channel Curves -> 3D LUT -> Effects.
    let local_pass = local::LocalPass::compile(&recipe.local_layers, decoded.scene_referred);
    let display = highlights::DisplayTransform {
        scene: decoded.scene_referred,
        target: options.target_color_space,
        extended,
        rolloff: (recipe.light_rolloff / 100.0).clamp(0.0, 1.0) as f32,
    };
    let to_display = |idx: usize, pixel: [f32; 3]| {
        let pixel = if let Some(pass) = &local_pass {
            let x = ((idx % w_usize) as f32 + 0.5) * (inv_w * 0.5);
            let y = ((idx / w_usize) as f32 + 0.5) * (inv_h * 0.5);
            pass.apply(x, y, pixel)
        } else {
            pixel
        };
        let (mut c, gain) = display.prepare(pixel);

        c = apply_look(c);
        if has_effects {
            if vignette.abs() > 1e-5 {
                let x = (idx % w_usize) as f32 * inv_w - 1.0;
                let y = (idx / w_usize) as f32 * inv_h - 1.0;
                let r2 = (x * x + y * y) * 0.5;
                let mask = (r2 * r2).min(1.5);
                let mult = (1.0 + vignette * 0.72 * mask).clamp(0.15, 1.85);
                c = [c[0] * mult, c[1] * mult, c[2] * mult];
            }
            if grain > 1e-5 {
                let gx = (idx % w_usize) as u32;
                let gy = (idx / w_usize) as u32;
                let n = grain_hash(gx, gy) * grain * 0.085;
                c = [c[0] + n, c[1] + n, c[2] + n];
            }
        }

        let graded = display.finish(c, gain);
        // Coverage is anchored to the oriented original, before any shared geometry.
        // Sample at pixel centers even when rendering a lower resolution proxy.
        if let Some((map, inverted)) = mask {
            let sample = map.sample_pixel(idx, decoded.width, decoded.height);
            let coverage = if inverted { 1.0 - sample } else { sample };
            if coverage < 1.0 {
                let neutral = highlights::DisplayTransform { rolloff: 0.0, ..display };
                let (base, base_gain) = neutral.prepare(decoded.pixels[idx]);
                let original = neutral.finish(base, base_gain);
                return std::array::from_fn(|i| original[i] + (graded[i] - original[i]) * coverage);
            }
        }
        graded
    };
    let display_pixels = if let Some(mut pixels) = spatial_pixels {
        pixels.par_iter_mut().enumerate().for_each(|(idx, pixel)| {
            *pixel = to_display(idx, *pixel);
        });
        pixels
    } else {
        // A and C are point operations, so they can write the result in one pass.
        decoded
            .pixels
            .par_iter()
            .enumerate()
            .map(|(idx, &pixel)| to_display(idx, adjust_linear((idx, pixel))))
            .collect()
    };

    check_cancelled(is_cancelled)?;
    // Stage D: optical warp -> rotate90 -> flip -> straighten -> crop -> optional resize.
    let display_pixels = lens_frame.warp(display_pixels, recipe.lens);
    check_cancelled(is_cancelled)?;
    let (mut width, mut height, mut pixels) = rotate_buffer(
        decoded.width,
        decoded.height,
        display_pixels,
        recipe.geometry_rotate90,
    );

    if recipe.geometry_flip_h || recipe.geometry_flip_v {
        flip_buffer(width, height, &mut pixels, recipe.geometry_flip_h, recipe.geometry_flip_v);
    }

    if recipe.geometry_straighten.abs() > 1e-3 {
        check_cancelled(is_cancelled)?;
        pixels = straighten_buffer(width, height, &pixels, recipe.geometry_straighten as f32);
    }

    if !recipe.geometry_crop.is_identity() {
        let (cw, ch, cropped) = crop_buffer(width, height, &pixels, recipe.geometry_crop)?;
        width = cw;
        height = ch;
        pixels = cropped;
    }

    let layout = frame_layout(width, height, recipe.frame, options.max_edge)?;
    let (nw, nh) = layout.photo;
    if (nw, nh) != (width, height) {
        check_cancelled(is_cancelled)?;
        // The image crate resamples float images in the unit range.
        let peak = if extended {
            pixels.iter().flatten().copied().fold(1.0, f32::max)
        } else { 1.0 };
        if peak > 1.0 {
            pixels.par_iter_mut().for_each(|p| *p = p.map(|v| v / peak));
        }
        pixels = resize_buffer(width, height, &pixels, nw, nh);
        if peak > 1.0 {
            pixels.par_iter_mut().for_each(|p| *p = p.map(|v| v * peak));
        }
    }
    (width, height) = layout.canvas;
    if (nw, nh) != (width, height) {
        check_cancelled(is_cancelled)?;
        let tone = 1.0 - recipe.frame.tone as f32 / 100.0;
        let mut canvas = vec![[tone; 3]; width as usize * height as usize];
        let left = ((width - nw) / 2) as usize;
        let top = ((height - nh) / 2) as usize;
        for (row, photo) in canvas.chunks_exact_mut(width as usize).skip(top)
            .zip(pixels.chunks_exact(nw as usize))
        {
            row[left..left + photo.len()].copy_from_slice(photo);
        }
        pixels = canvas;
    }

    check_cancelled(is_cancelled)?;
    Ok(RenderedImage {
        width,
        height,
        target_color_space: options.target_color_space,
        pixels,
    })
}

#[derive(Debug)]
struct FrameLayout {
    canvas: (u32, u32),
    photo: (u32, u32),
}

// Keep the cropped long edge; resample the photo once even for a small export.
fn frame_layout(w: u32, h: u32, frame: lumasway_contract::PhotoFrame, limit: Option<u32>)
    -> Result<FrameLayout, ImagingError>
{
    let longest = w.max(h);
    let edge = limit.filter(|&n| n > 0).unwrap_or(longest).min(longest);
    let scale = f64::from(edge) / f64::from(longest);
    let scaled = |n: f64| (n.round() as u32).max(1);
    let (x, y) = (f64::from(w), f64::from(h));
    if frame.style == 0 || (frame.style == 1 && frame.inset == 0.0) {
        let photo = (scaled(x * scale), scaled(y * scale));
        return Ok(FrameLayout { canvas: photo, photo });
    }
    if !(0.0..=30.0).contains(&frame.inset) || !(0.0..=100.0).contains(&frame.tone) {
        return Err(ImagingError::InvalidDimensions);
    }
    let f = frame.inset / 100.0;
    let ratio = match frame.style {
        1 => {
            let pad = x.min(y) * f / (1.0 - 2.0 * f);
            (x + 2.0 * pad) / (y + 2.0 * pad)
        }
        2 => 1.0,
        3 => 4.0 / 5.0,
        4 => 5.0 / 4.0,
        5 => 9.0 / 16.0,
        6 => 2.0,
        7 => 16.0 / 9.0,
        _ => return Err(ImagingError::InvalidDimensions),
    };
    let (cw, ch) = if ratio >= 1.0 { (edge, scaled(f64::from(edge) / ratio)) }
                   else { (scaled(f64::from(edge) * ratio), edge) };
    if u64::from(cw) * u64::from(ch) > 128_000_000 {
        return Err(ImagingError::InvalidDimensions);
    }
    let margin = ((f64::from(cw.min(ch)) * f).round() as u32).min((cw.min(ch) - 1) / 2);
    let fit = (f64::from(cw - margin * 2) / x).min(f64::from(ch - margin * 2) / y);
    Ok(FrameLayout { canvas: (cw, ch), photo: (scaled(x * fit), scaled(y * fit)) })
}

fn rotate_buffer(
    w: u32,
    h: u32,
    pixels: Vec<[f32; 3]>,
    degrees: u16,
) -> (u32, u32, Vec<[f32; 3]>) {
    let wu = w as usize;
    let hu = h as usize;
    match degrees % 360 {
        0 => (w, h, pixels),
        90 => {
            let mut out = vec![[0.0; 3]; wu * hu];
            for y in 0..hu {
                for x in 0..wu {
                    let nx = hu - 1 - y;
                    let ny = x;
                    out[ny * hu + nx] = pixels[y * wu + x];
                }
            }
            (h, w, out)
        }
        180 => {
            let mut out = pixels;
            out.reverse();
            (w, h, out)
        }
        270 => {
            let mut out = vec![[0.0; 3]; wu * hu];
            for y in 0..hu {
                for x in 0..wu {
                    let nx = y;
                    let ny = wu - 1 - x;
                    out[ny * hu + nx] = pixels[y * wu + x];
                }
            }
            (h, w, out)
        }
        _ => (w, h, pixels),
    }
}

fn flip_buffer(w: u32, h: u32, pixels: &mut [[f32; 3]], flip_h: bool, flip_v: bool) {
    let wu = w as usize;
    let hu = h as usize;
    if flip_h {
        for y in 0..hu {
            pixels[y * wu..(y + 1) * wu].reverse();
        }
    }
    if flip_v {
        for y in 0..(hu / 2) {
            let top = y * wu;
            let bot = (hu - 1 - y) * wu;
            for x in 0..wu {
                pixels.swap(top + x, bot + x);
            }
        }
    }
}

/// Bilinear straighten rotation with automatic inscribed zoom so no black corners appear.
fn straighten_buffer(w: u32, h: u32, pixels: &[[f32; 3]], degrees: f32) -> Vec<[f32; 3]> {
    let wu = w as usize;
    let hu = h as usize;
    let rad = degrees.to_radians();
    let (sin_a, cos_a) = rad.sin_cos();
    let abs_sin = sin_a.abs();
    let abs_cos = cos_a.abs();

    // Zoom slightly to keep rotated rectangle inscribed inside source bounds.
    let wf = w as f32;
    let hf = h as f32;
    let zoom = (abs_cos + abs_sin * (hf / wf).max(wf / hf)).max(1.0);
    let inv_zoom = 1.0 / zoom;
    let cx = (wf - 1.0) * 0.5;
    let cy = (hf - 1.0) * 0.5;

    let mut out = vec![[0.0f32; 3]; wu * hu];
    out.par_chunks_mut(wu).enumerate().for_each(|(y, row)| {
        let dy = (y as f32 - cy) * inv_zoom;
        for (x, dst) in row.iter_mut().enumerate() {
            let dx = (x as f32 - cx) * inv_zoom;
            let sx = (dx * cos_a + dy * sin_a + cx).clamp(0.0, wf - 1.0);
            let sy = (-dx * sin_a + dy * cos_a + cy).clamp(0.0, hf - 1.0);
            let x0 = (sx.floor() as usize).min(wu - 1);
            let y0 = (sy.floor() as usize).min(hu - 1);
            let x1 = (x0 + 1).min(wu - 1);
            let y1 = (y0 + 1).min(hu - 1);
            let tx = sx - x0 as f32;
            let ty = sy - y0 as f32;

            let p00 = pixels[y0 * wu + x0];
            let p10 = pixels[y0 * wu + x1];
            let p01 = pixels[y1 * wu + x0];
            let p11 = pixels[y1 * wu + x1];
            for k in 0..3 {
                let top = p00[k] + (p10[k] - p00[k]) * tx;
                let bot = p01[k] + (p11[k] - p01[k]) * tx;
                dst[k] = top + (bot - top) * ty;
            }
        }
    });
    out
}

fn crop_buffer(
    w: u32,
    h: u32,
    pixels: &[[f32; 3]],
    crop: lumasway_contract::CropRect,
) -> Result<(u32, u32, Vec<[f32; 3]>), ImagingError> {
    let x0 = ((crop.x * f64::from(w)).floor() as u32).min(w.saturating_sub(1));
    let y0 = ((crop.y * f64::from(h)).floor() as u32).min(h.saturating_sub(1));
    let cw = ((crop.width * f64::from(w)).round() as u32)
        .max(1)
        .min(w - x0);
    let ch = ((crop.height * f64::from(h)).round() as u32)
        .max(1)
        .min(h - y0);
    if cw == 0 || ch == 0 {
        return Err(ImagingError::InvalidDimensions);
    }
    let mut out = Vec::with_capacity((cw * ch) as usize);
    for y in y0..(y0 + ch) {
        let row_start = (y * w + x0) as usize;
        out.extend_from_slice(&pixels[row_start..(row_start + cw as usize)]);
    }
    Ok((cw, ch, out))
}

fn resize_buffer(w: u32, h: u32, pixels: &[[f32; 3]], nw: u32, nh: u32) -> Vec<[f32; 3]> {
    let mut flat = Vec::with_capacity(pixels.len() * 3);
    for p in pixels {
        flat.extend_from_slice(p);
    }
    if let Some(img) = Rgb32FImage::from_raw(w, h, flat) {
        let resized = DynamicImage::ImageRgb32F(img).resize_exact(nw, nh, FilterType::Lanczos3);
        let r32 = resized.to_rgb32f();
        return r32
            .as_raw()
            .as_chunks::<3>()
            .0
            .iter()
            .map(|c| [c[0].clamp(0.0, 1.0), c[1].clamp(0.0, 1.0), c[2].clamp(0.0, 1.0)])
            .collect();
    }
    pixels.to_vec()
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum ExportFormat {
    Jpeg,
    Png,
    Png16,
    Tiff16,
    Tiff32,
    Webp,
}

#[derive(Clone, Copy, Debug)]
pub struct ExportOptions {
    pub format: ExportFormat,
    pub jpeg_quality: u8,
}

impl Default for ExportOptions {
    fn default() -> Self {
        Self {
            format: ExportFormat::Jpeg,
            jpeg_quality: 92,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportReport {
    pub out_path: String,
    pub format: ExportFormat,
    pub width: u32,
    pub height: u32,
    pub color_space: TargetColorSpace,
    pub bytes_written: u64,
    pub verification: Verification,
    pub mean_absolute_error: Option<f64>,
}

fn to_rgb8(rendered: &RenderedImage) -> RgbImage {
    let mut img = RgbImage::new(rendered.width, rendered.height);
    for (idx, px) in rendered.pixels.iter().enumerate() {
        let x = (idx as u32) % rendered.width;
        let y = (idx as u32) / rendered.width;
        let r = (px[0].clamp(0.0, 1.0) * 255.0).round() as u8;
        let g = (px[1].clamp(0.0, 1.0) * 255.0).round() as u8;
        let b = (px[2].clamp(0.0, 1.0) * 255.0).round() as u8;
        img.put_pixel(x, y, Rgb([r, g, b]));
    }
    img
}

fn write_profiled_rgb8(
    mut encoder: impl ImageEncoder,
    rendered: &RenderedImage,
    profile: Vec<u8>,
    metadata: Option<&ExifFields>,
    is_cancelled: &dyn Fn() -> bool,
) -> Result<(), ImagingError> {
    encoder
        .set_icc_profile(profile)
        .map_err(|e| ImagingError::Encode(e.to_string()))?;
    if let Some(fields) = metadata {
        let bytes = exif::encode(fields).map_err(|e| ImagingError::Encode(e.to_string()))?;
        encoder.set_exif_metadata(bytes).map_err(|e| ImagingError::Encode(e.to_string()))?;
    }
    let rgb8 = to_rgb8(rendered);
    check_cancelled(is_cancelled)?;
    encoder
        .write_image(
            rgb8.as_raw(),
            rendered.width,
            rendered.height,
            ExtendedColorType::Rgb8,
        )
        .map_err(|e| ImagingError::Encode(e.to_string()))
}

struct ExportWriter<'a, T> {
    inner: T,
    is_cancelled: &'a dyn Fn() -> bool,
}

impl<T: Write> Write for ExportWriter<'_, T> {
    fn write(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
        check_cancelled(self.is_cancelled).map_err(std::io::Error::other)?;
        self.inner.write(bytes)
    }

    fn flush(&mut self) -> std::io::Result<()> {
        check_cancelled(self.is_cancelled).map_err(std::io::Error::other)?;
        self.inner.flush()
    }
}

impl<T: Seek> Seek for ExportWriter<'_, T> {
    fn seek(&mut self, position: std::io::SeekFrom) -> std::io::Result<u64> {
        check_cancelled(self.is_cancelled).map_err(std::io::Error::other)?;
        self.inner.seek(position)
    }
}

pub fn export_image(
    rendered: &RenderedImage,
    out_path: &Path,
    options: ExportOptions,
) -> Result<ExportReport, ImagingError> {
    export_image_with_cancel(rendered, out_path, options, &|| false)
}

/// Encodes to a caller-owned destination. The caller cleans up partial output if cancelled.
pub fn export_image_with_cancel(
    rendered: &RenderedImage,
    out_path: &Path,
    options: ExportOptions,
    is_cancelled: &dyn Fn() -> bool,
) -> Result<ExportReport, ImagingError> {
    export_image_with_metadata(rendered, out_path, options, None, is_cancelled)
}

/// Render directly to the requested transfer function. TIFF32 keeps extended
/// linear samples private so they never enter UI/analysis as encoded SDR.
pub fn render_and_export(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    assets: Option<&RenderAssets>,
    render: RenderOptions,
    out_path: &Path,
    options: ExportOptions,
    is_cancelled: &dyn Fn() -> bool,
) -> Result<ExportReport, ImagingError> {
    render_and_export_checked(
        decoded,
        recipe,
        assets,
        render,
        out_path,
        options,
        Verification::Standard,
        is_cancelled,
    )
}

#[allow(clippy::too_many_arguments)]
pub fn render_and_export_checked(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    assets: Option<&RenderAssets>,
    render: RenderOptions,
    out_path: &Path,
    options: ExportOptions,
    verification: Verification,
    is_cancelled: &dyn Fn() -> bool,
) -> Result<ExportReport, ImagingError> {
    let extended = options.format == ExportFormat::Tiff32;
    let frame = render_pixels(
        decoded,
        recipe,
        assets,
        render,
        extended,
        None,
        is_cancelled,
    )?;
    write_rendered(
        &frame,
        out_path,
        options,
        recipe.metadata_exif.as_ref(),
        verification,
        is_cancelled,
    )
}

pub fn export_image_with_metadata(
    rendered: &RenderedImage,
    out_path: &Path,
    options: ExportOptions,
    metadata: Option<&ExifFields>,
    is_cancelled: &dyn Fn() -> bool,
) -> Result<ExportReport, ImagingError> {
    if options.format == ExportFormat::Tiff32 {
        // Existing callers supply display-encoded samples without headroom.
        check_cancelled(is_cancelled)?;
        let mut linear = rendered.clone();
        linear
            .pixels
            .par_iter_mut()
            .for_each(|p| *p = p.map(lumasway_color::srgb_to_linear));
        return write_rendered(
            &linear,
            out_path,
            options,
            metadata,
            Verification::Quick,
            is_cancelled,
        );
    }
    write_rendered(
        rendered,
        out_path,
        options,
        metadata,
        Verification::Quick,
        is_cancelled,
    )
}

fn write_rendered(
    rendered: &RenderedImage,
    out_path: &Path,
    options: ExportOptions,
    metadata: Option<&ExifFields>,
    verification: Verification,
    is_cancelled: &dyn Fn() -> bool,
) -> Result<ExportReport, ImagingError> {
    if let Some(fields) = metadata {
        fields
            .validate()
            .map_err(|e| ImagingError::Encode(e.to_string()))?;
    }
    check_cancelled(is_cancelled)?;
    let profile = icc::output_profile(
        rendered.target_color_space,
        options.format == ExportFormat::Tiff32,
    )?;
    if let Some(parent) = out_path.parent()
        && !parent.as_os_str().is_empty()
    {
        std::fs::create_dir_all(parent).map_err(|e| ImagingError::Io {
            path: parent.display().to_string(),
            source: e,
        })?;
    }

    let directory = out_path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    let staged = tempfile::NamedTempFile::new_in(directory)
        .map_err(|e| ImagingError::Encode(e.to_string()))?;
    let file = staged.as_file();
    let expected_profile = profile.clone();
    let mut writer = BufWriter::new(ExportWriter {
        inner: file,
        is_cancelled,
    });

    let encoded = match options.format {
        ExportFormat::Jpeg => {
            let encoder =
                JpegEncoder::new_with_quality(&mut writer, options.jpeg_quality.clamp(1, 100));
            write_profiled_rgb8(encoder, rendered, profile, metadata, is_cancelled)
        }
        ExportFormat::Png => write_profiled_rgb8(
            PngEncoder::new(&mut writer),
            rendered,
            profile,
            metadata,
            is_cancelled,
        ),
        ExportFormat::Png16 => {
            let mut encoder = PngEncoder::new(&mut writer);
            encoder
                .set_icc_profile(profile)
                .map_err(|e| ImagingError::Encode(e.to_string()))?;
            if let Some(fields) = metadata {
                encoder
                    .set_exif_metadata(
                        exif::encode(fields).map_err(|e| ImagingError::Encode(e.to_string()))?,
                    )
                    .map_err(|e| ImagingError::Encode(e.to_string()))?;
            }
            let bytes: Vec<u8> = rendered
                .pixels
                .iter()
                .flatten()
                .flat_map(|v| ((v.clamp(0., 1.) * 65535.).round() as u16).to_ne_bytes())
                .collect();
            encoder
                .write_image(
                    &bytes,
                    rendered.width,
                    rendered.height,
                    ExtendedColorType::Rgb16,
                )
                .map_err(|e| ImagingError::Encode(e.to_string()))
        }
        ExportFormat::Tiff16 => icc::write_tiff16(&mut writer, rendered, &profile, metadata)
            .map_err(|e| ImagingError::Encode(e.to_string())),
        ExportFormat::Tiff32 => icc::write_tiff32(&mut writer, rendered, &profile, metadata)
            .map_err(|e| ImagingError::Encode(e.to_string())),
        ExportFormat::Webp => write_profiled_rgb8(
            WebPEncoder::new_lossless(&mut writer),
            rendered,
            profile,
            metadata,
            is_cancelled,
        ),
    };

    check_cancelled(is_cancelled)?;
    encoded?;
    let flushed = writer.flush();
    check_cancelled(is_cancelled)?;
    flushed.map_err(|e| ImagingError::Encode(e.to_string()))?;
    drop(writer);
    let bytes_written = file
        .metadata()
        .map_err(|e| ImagingError::Encode(e.to_string()))?
        .len();
    if bytes_written == 0 {
        return Err(ImagingError::Encode("Empty export".into()));
    }
    let mean_absolute_error = verify::check(
        staged.path(),
        rendered,
        options.format,
        verification,
        &expected_profile,
        metadata,
    )
    .map_err(|e| ImagingError::Encode(format!("Export verification failed: {e}")))?;
    check_cancelled(is_cancelled)?;
    staged.persist(out_path).map_err(|e| ImagingError::Io {
        path: out_path.display().to_string(),
        source: e.error,
    })?;

    Ok(ExportReport {
        out_path: out_path.display().to_string(),
        format: options.format,
        width: rendered.width,
        height: rendered.height,
        color_space: rendered.target_color_space,
        bytes_written,
        verification,
        mean_absolute_error,
    })
}

pub fn encode_scrubbed_preview_jpeg(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    assets: Option<&RenderAssets>,
    max_edge: u32,
) -> Result<(Vec<u8>, u32, u32), ImagingError> {
    let rendered = render_cpu(
        decoded,
        recipe,
        assets,
        RenderOptions {
            target_color_space: TargetColorSpace::Srgb,
            max_edge: Some(max_edge.clamp(64, 1024)),
        },
    )?;
    let rgb8 = to_rgb8(&rendered);
    let mut buf = Cursor::new(Vec::new());
    let encoder = JpegEncoder::new_with_quality(&mut buf, 86);
    encoder
        .write_image(
            rgb8.as_raw(),
            rendered.width,
            rendered.height,
            ExtendedColorType::Rgb8,
        )
        .map_err(|e| ImagingError::Encode(e.to_string()))?;
    Ok((buf.into_inner(), rendered.width, rendered.height))
}

#[cfg(test)]
mod tests {
    use super::*;
    use lumasway_color::compare_srgb_buffers;
    use std::cell::Cell;
    use tempfile::tempdir;

    #[test]
    fn selected_luma_percentiles_match_sorting() {
        let values = [0.90, 0.23, 0.05, 0.72, 0.23, -0.0, 0.0, 0.42, 1.00];
        let quantiles = [0.05, 0.25, 0.50, 0.75, 0.95];
        for count in 0..=values.len() {
            let mut selected = values[..count].to_vec();
            let mut sorted = selected.clone();
            sorted.sort_by(f32::total_cmp);
            let expected = quantiles.map(|q| luma_percentile(&sorted, q).to_bits());
            assert_eq!(luma_percentiles(&mut selected).map(f32::to_bits), expected);
        }
    }

    #[test]
    fn frame_keeps_photo_inside_canvas_and_caps_long_edge() {
        use lumasway_contract::PhotoFrame;
        for style in 0..=7 {
            let frame = PhotoFrame { style, inset: 30.0, tone: 50.0 };
            for edge in [1, 2, 3, 97, 500] {
                let layout = frame_layout(100, 200, frame, Some(edge)).unwrap();
                let (w, h) = layout.canvas;
                assert_eq!(w.max(h), edge.min(200));
                assert!((1..=w).contains(&layout.photo.0));
                assert!((1..=h).contains(&layout.photo.1));
            }
        }
        let frame = PhotoFrame { style: 1, inset: 10.0, tone: 0.0 };
        let layout = frame_layout(400, 300, frame, None).unwrap();
        assert_eq!(layout.canvas, (400, 316));
        assert_eq!(layout.photo, (336, 252));
    }

    #[test]
    fn frame_is_applied_after_grading() {
        let image = synthetic_gradient_image(80, 100);
        let mut recipe = EditRecipe { light_exposure: -2.0, ..Default::default() };
        recipe.frame.style = 2;
        recipe.frame.inset = 10.0;
        recipe.frame.tone = 25.0;
        let output = render_cpu(&image, &recipe, None, RenderOptions::default()).unwrap();
        assert_eq!((output.width, output.height), (100, 100));
        assert_eq!(output.pixels[10 * 100 + 17], [0.75; 3]);
        assert_ne!(output.pixels[10 * 100 + 18], [0.75; 3]);
        assert_eq!(output.pixels[90 * 100 + 50], [0.75; 3]);
    }

    fn synthetic_gradient_image(w: u32, h: u32) -> DecodedImage {
        let mut pixels = Vec::with_capacity((w * h) as usize);
        for y in 0..h {
            for x in 0..w {
                let srgb = [
                    x as f32 / (w - 1).max(1) as f32,
                    y as f32 / (h - 1).max(1) as f32,
                    0.35,
                ];
                pixels.push(display_srgb_to_linear_rec2020(srgb));
            }
        }
        DecodedImage {
            width: w,
            height: h,
            pixels,
            classification: InputClassification::Raster,
            decoder: "synthetic".into(),
            scene_referred: false,
            source_icc_bytes: None,
        }
    }

    #[test]
    fn cancellation_stops_between_render_stages_and_during_tiff_write() {
        let image = synthetic_gradient_image(32, 24);
        let recipe = EditRecipe::default();
        let checks = Cell::new(0);
        let stopped_render = render_cpu_with_cancel(&image, &recipe, None, RenderOptions::default(), &|| {
            checks.set(checks.get() + 1);
            checks.get() >= 2
        });
        assert!(matches!(stopped_render, Err(ImagingError::Cancelled)));
        assert_eq!(checks.get(), 2);

        let rendered = render_cpu(&image, &recipe, None, RenderOptions::default()).unwrap();
        let directory = tempdir().unwrap();
        let output = directory.path().join("export.tiff");
        let options = ExportOptions { format: ExportFormat::Tiff16, ..Default::default() };
        checks.set(0);
        std::fs::write(&output, b"prior file").unwrap();
        let stopped_export = export_image_with_cancel(&rendered, &output, options, &|| {
            checks.set(checks.get() + 1);
            checks.get() >= 3
        });
        assert!(matches!(stopped_export, Err(ImagingError::Cancelled)));
        assert_eq!(std::fs::read(&output).unwrap(), b"prior file");
        assert!(export_image(&rendered, &output, options).unwrap().bytes_written > 0);
    }

    #[test]
    fn adjustment_mask_interpolates_before_geometry_and_requires_the_asset() {
        let img = synthetic_gradient_image(3, 1);
        let mut recipe = EditRecipe {
            light_exposure: -1.0,
            effects_fade: 12.0,
            geometry_rotate90: 90,
            ..Default::default()
        };
        let render = |r: &EditRecipe, assets: Option<&RenderAssets>| {
            render_cpu(&img, r, assets, RenderOptions::default())
        };
        let base = render(&EditRecipe::default(), None).unwrap();
        let graded = render(&recipe, None).unwrap();
        let mut bytes = Vec::new();
        PngEncoder::new(&mut bytes).write_image(&[0, 128, 255], 3, 1, ExtendedColorType::L8).unwrap();
        let assets = RenderAssets {
            mask: Some(Arc::new(mask::Mask::decode(&bytes).unwrap())),
            lut: None,
        };
        recipe.look_mask = Some(lumasway_contract::MaskRef {
            sha256: "0".repeat(64), inverted: false,
        });
        assert!(matches!(render(&recipe, None), Err(ImagingError::MissingRenderAsset("look.mask"))));
        let masked = render(&recipe, Some(&assets)).unwrap();
        assert_eq!((masked.width, masked.height), (1, 3));
        assert_eq!(masked.pixels[0], base.pixels[0]);
        assert_eq!(masked.pixels[2], graded.pixels[2]);
        for i in 0..3 {
            let expected = (base.pixels[1][i] * 127.0 + graded.pixels[1][i] * 128.0) / 255.0;
            assert!((masked.pixels[1][i] - expected).abs() < 1e-6);
        }
        recipe.look_mask.as_mut().unwrap().inverted = true;
        let inverse = render(&recipe, Some(&assets)).unwrap();
        assert_eq!(inverse.pixels[0], graded.pixels[0]);
        assert_eq!(inverse.pixels[2], base.pixels[2]);
    }

    #[test]
    fn identity_recipe_preserves_raster_pixels_and_exposure_brightens() {
        let img = synthetic_gradient_image(32, 24);
        let id = render_cpu(&img, &EditRecipe::default(), None, RenderOptions::default()).unwrap();
        let brighter_recipe = EditRecipe {
            light_exposure: 1.0,
            ..Default::default()
        };
        let bright = render_cpu(&img, &brighter_recipe, None, RenderOptions::default()).unwrap();
        let report = compare_srgb_buffers(&id.pixels, &bright.pixels).unwrap();
        assert!(report.mean_delta_e2000 > 5.0);
    }

    #[test]
    fn hsl_grading_fade_grain_and_straighten_modify_output_cleanly() {
        let img = synthetic_gradient_image(32, 24);
        let base = render_cpu(&img, &EditRecipe::default(), None, RenderOptions::default()).unwrap();

        let mut pro = EditRecipe {
            light_dehaze: 20.0,
            detail_clarity: 25.0,
            effects_vignette: -30.0,
            effects_fade: 20.0,
            effects_grain: 25.0,
            geometry_straighten: 4.5,
            ..Default::default()
        };
        pro.grading.shadows.hue = 200.0;
        pro.grading.shadows.sat = 35.0;
        pro.hsl.red.sat = -50.0;

        let graded = render_cpu(&img, &pro, None, RenderOptions::default()).unwrap();
        assert_eq!((graded.width, graded.height), (32, 24));
        let diff = compare_srgb_buffers(&base.pixels, &graded.pixels).unwrap();
        assert!(diff.mean_delta_e2000 > 4.0);
    }

    #[test]
    fn exports_and_reopens_jpeg_png_tiff16_and_webp() {
        let dir = tempdir().unwrap();
        let img = synthetic_gradient_image(48, 32);
        let rendered = render_cpu(&img, &EditRecipe::default(), None, RenderOptions::default()).unwrap();
        for (name, fmt) in [
            ("out.jpg", ExportFormat::Jpeg),
            ("out.png", ExportFormat::Png),
            ("out.tif", ExportFormat::Tiff16),
            ("out.webp", ExportFormat::Webp),
        ] {
            let p = dir.path().join(name);
            let report = export_image(&rendered, &p, ExportOptions { format: fmt, jpeg_quality: 94 }).unwrap();
            assert!(report.bytes_written > 0);
            let reopened = decode_file(&p, None).unwrap();
            assert_eq!((reopened.width, reopened.height), (48, 32));
        }
    }
}
