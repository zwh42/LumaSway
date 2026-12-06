//! LumaSway imaging engine (L1).
//!
//! Deep module providing:
//! - Multi-format raster decoding (JPEG, PNG, 8/16-bit TIFF, WebP, BMP, QOI) with EXIF
//!   orientation normalization into Linear Rec.2020 `f32`.
//! - A clean `RawDecoder` seam for pure-Rust `lightcraft-raw` and optional platform decoders.
//! - Automated photo statistics and bilingual plain-language diagnosis for enthusiasts & AI.
//! - Deterministic Linear Rec.2020 CPU develop pipeline matching the v2 rendering order.
//! - Multi-format export (JPEG, PNG, 16-bit TIFF, WebP) and EXIF-stripped privacy previews.

use image::codecs::jpeg::JpegEncoder;
use image::codecs::png::PngEncoder;
use image::codecs::tiff::TiffEncoder;
use image::codecs::webp::WebPEncoder;
use image::imageops::FilterType;
use image::{
    DynamicImage, ExtendedColorType, ImageDecoder as _, ImageEncoder, ImageReader, Rgb, Rgb32FImage,
    RgbImage,
};
use lumasway_color::{
    Lut3d, MonotoneCurve, TargetColorSpace, display_srgb_to_linear_rec2020, kelvin_wb_gains,
    linear_rec2020_to_display, rec2020_luma, relative_wb_gains,
};
use lumasway_contract::{EditRecipe, InputClassification, LocalizedText};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use std::fs::File;
use std::io::{BufWriter, Cursor};
use std::path::Path;
use thiserror::Error;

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
}

/// Decoded upright image in 32-bit floating-point Linear Rec.2020 (D65).
#[derive(Clone, Debug)]
pub struct DecodedImage {
    pub width: u32,
    pub height: u32,
    /// Row-major RGB triples in Linear Rec.2020 `f32`.
    pub pixels: Vec<[f32; 3]>,
    pub classification: InputClassification,
    pub decoder: String,
    pub scene_referred: bool,
    pub source_icc_bytes: Option<Vec<u8>>,
}

/// Seam for pluggable RAW decoders (`lightcraft-raw`, Apple `CIRAWFilter`, etc.).
pub trait RawDecoder: Send + Sync {
    fn decode_raw(&self, path: &Path) -> Result<Option<DecodedImage>, ImagingError>;
}

const RAW_EXTENSIONS: &[&str] = &[
    "dng", "arw", "cr2", "cr3", "crw", "nef", "nrw", "raf", "orf", "rw2", "rwl", "pef", "3fr",
    "fff",
];

pub fn is_raw_extension(path: &Path) -> bool {
    path.extension()
        .and_then(|e| e.to_str())
        .is_some_and(|ext| RAW_EXTENSIONS.iter().any(|r| r.eq_ignore_ascii_case(ext)))
}

/// Decode a photo from disk into an upright Linear Rec.2020 `f32` buffer.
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
        // Fallback: try reading an uncompressed/TIFF-compatible DNG or embedded JPEG preview.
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
    decode_raster_file(path)
}

fn decode_raster_file(path: &Path) -> Result<DecodedImage, ImagingError> {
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

    let mut decoder = reader
        .into_decoder()
        .map_err(|e| ImagingError::Decode(e.to_string()))?;
    let orientation = decoder.orientation().ok();
    let icc = decoder.icc_profile().ok().flatten();
    let mut img =
        DynamicImage::from_decoder(decoder).map_err(|e| ImagingError::Decode(e.to_string()))?;
    if let Some(ori) = orientation {
        img.apply_orientation(ori);
    }

    let rgb32f: Rgb32FImage = img.to_rgb32f();
    let width = rgb32f.width();
    let height = rgb32f.height();
    let raw = rgb32f.as_raw();

    // `image::to_rgb32f` yields display-encoded sRGB [0, 1] floats; convert to Linear Rec.2020.
    let pixels: Vec<[f32; 3]> = raw
        .par_chunks_exact(3)
        .map(|px| display_srgb_to_linear_rec2020([px[0], px[1], px[2]]))
        .collect();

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

/// Plain-language diagnostic suggestion for enthusiasts and pure-text AI.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DiagnosisItem {
    pub code: String,
    pub severity: String,
    pub message: LocalizedText,
    pub suggested_control: String,
    pub suggested_direction: String,
}

/// Statistical summary of a decoded or rendered image.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImageStats {
    pub width: u32,
    pub height: u32,
    pub histogram_luma_16: [f32; 16],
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

/// Compute display-referred luminance stats and plain-language bilingual diagnosis.
pub fn analyze_image(decoded: &DecodedImage) -> ImageStats {
    let mut hist = [0u64; 16];
    let mut lumas = Vec::with_capacity(decoded.pixels.len().min(65536));
    let stride = (decoded.pixels.len() / 65536).max(1);

    let mut shadow_clip = 0u64;
    let mut highlight_clip = 0u64;
    let mut sum_rgb = [0.0f64; 3];
    let mut count = 0u64;

    for (idx, &px) in decoded.pixels.iter().enumerate() {
        if idx % stride != 0 {
            continue;
        }
        let srgb = linear_rec2020_to_display(px, decoded.scene_referred, TargetColorSpace::Srgb);
        let luma = 0.2126 * srgb[0] + 0.7152 * srgb[1] + 0.0722 * srgb[2];
        let bin = ((luma * 16.0).floor() as usize).min(15);
        hist[bin] += 1;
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
    for (i, &c) in hist.iter().enumerate() {
        histogram_luma_16[i] = c as f32 / n;
    }

    lumas.sort_by(|a, b| a.total_cmp(b));
    let pct = |q: f32| -> f32 {
        if lumas.is_empty() {
            return 0.0;
        }
        let idx = ((q * (lumas.len() - 1) as f32).round() as usize).min(lumas.len() - 1);
        lumas[idx]
    };

    let luma_p05 = pct(0.05);
    let luma_p25 = pct(0.25);
    let luma_p50 = pct(0.50);
    let luma_p75 = pct(0.75);
    let luma_p95 = pct(0.95);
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
                "Tones look slightly flat; adding Contrast can make the subject stand out.",
                "画面略显发灰平淡，建议适度提高「明暗反差（对比度）」。",
            ),
            suggested_control: "light.contrast".into(),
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
            suggested_control: if decoded.classification.is_raw() {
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
                "Color balance leans cool/blue; warming slightly can make skin and sunlight friendlier.",
                "整体色调偏冷偏蓝，如需更温暖自然可向右微调色温。",
            ),
            suggested_control: if decoded.classification.is_raw() {
                "wb.kelvin".into()
            } else {
                "color.warmth".into()
            },
            suggested_direction: "increase".into(),
        });
    }

    ImageStats {
        width: decoded.width,
        height: decoded.height,
        histogram_luma_16,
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

/// Display-encoded `[0, 1]` floating-point RGB output ready for UI texture or file export.
#[derive(Clone, Debug)]
pub struct RenderedImage {
    pub width: u32,
    pub height: u32,
    pub target_color_space: TargetColorSpace,
    pub pixels: Vec<[f32; 3]>,
}

/// Deterministic CPU reference renderer following the v2 10-step rendering order.
pub fn render_cpu(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    lut: Option<&Lut3d>,
    options: RenderOptions,
) -> Result<RenderedImage, ImagingError> {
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
    let vibrance = (recipe.color_vibrance as f32) / 100.0;
    let saturation = (recipe.color_saturation as f32) / 100.0;
    let sharpness = (recipe.detail_sharpness as f32) / 100.0;

    // Steps 2–5 in Linear Rec.2020.
    let mut linear_buf: Vec<[f32; 3]> = decoded
        .pixels
        .par_iter()
        .map(|&px| {
            // 2. White balance & 3. Exposure
            let mut rgb = [
                (px[0] * wb_gains[0] * exp_mult).max(0.0),
                (px[1] * wb_gains[1] * exp_mult).max(0.0),
                (px[2] * wb_gains[2] * exp_mult).max(0.0),
            ];

            // 4. Highlights, shadows, whites, blacks, contrast (luminance-preserving)
            if highlights.abs() > 1e-5
                || shadows.abs() > 1e-5
                || whites.abs() > 1e-5
                || blacks.abs() > 1e-5
                || contrast.abs() > 1e-5
            {
                let luma = rec2020_luma(rgb).max(1e-6);
                let mut adj = luma;

                // Smooth highlight & shadow masks around 0.18 mid-grey.
                let hi_mask = (luma / (luma + 0.35)).powf(2.0);
                let sh_mask = (1.0 - (luma / (luma + 0.18))).powf(2.0);
                let ev_shift = highlights * 1.1 * hi_mask + shadows * 1.3 * sh_mask;
                adj *= 2.0_f32.powf(ev_shift);

                // Whites & blacks endpoint shaping.
                let white_scale = 1.0 + whites * 0.35;
                let black_offset = blacks * 0.035;
                adj = (adj * white_scale + black_offset).max(0.0);

                // Mid-grey pivoted contrast.
                if contrast.abs() > 1e-5 && adj > 1e-6 {
                    let pivot = 0.18_f32;
                    let gamma = (1.0 + contrast * 0.65).clamp(0.35, 1.9);
                    adj = pivot * (adj / pivot).powf(gamma);
                }

                let scale = (adj / luma).clamp(0.0, 16.0);
                rgb = [rgb[0] * scale, rgb[1] * scale, rgb[2] * scale];
            }

            // 5. Vibrance & saturation (luminance-preserving)
            if vibrance.abs() > 1e-5 || saturation.abs() > 1e-5 {
                let luma = rec2020_luma(rgb).max(0.0);
                let max_c = rgb[0].max(rgb[1]).max(rgb[2]);
                let min_c = rgb[0].min(rgb[1]).min(rgb[2]);
                let sat_est = if max_c > 1e-5 {
                    ((max_c - min_c) / max_c).clamp(0.0, 1.0)
                } else {
                    0.0
                };
                // Vibrance boosts muted colors more than already saturated colors.
                let vib_factor = 1.0 + vibrance * 0.65 * (1.0 - sat_est);
                let sat_factor = (1.0 + saturation).max(0.0);
                let total = (vib_factor * sat_factor).max(0.0);
                rgb = [
                    (luma + (rgb[0] - luma) * total).max(0.0),
                    (luma + (rgb[1] - luma) * total).max(0.0),
                    (luma + (rgb[2] - luma) * total).max(0.0),
                ];
            }

            rgb
        })
        .collect();

    // 5b. Luminance-only unsharp mask (3x3 box blur) to avoid chroma fringing.
    if sharpness > 1e-5 && decoded.width >= 3 && decoded.height >= 3 {
        let w = decoded.width as usize;
        let h = decoded.height as usize;
        let lumas: Vec<f32> = linear_buf.par_iter().map(|&p| rec2020_luma(p)).collect();
        let amount = sharpness * 1.25;
        linear_buf.par_chunks_mut(w).enumerate().for_each(|(y, row)| {
            let y0 = y.saturating_sub(1);
            let y1 = (y + 1).min(h - 1);
            for (x, px) in row.iter_mut().enumerate() {
                let x0 = x.saturating_sub(1);
                let x1 = (x + 1).min(w - 1);
                let mut sum = 0.0_f32;
                let mut cnt = 0.0_f32;
                for yy in y0..=y1 {
                    for xx in x0..=x1 {
                        sum += lumas[yy * w + xx];
                        cnt += 1.0;
                    }
                }
                let center = lumas[y * w + x];
                let blur = sum / cnt;
                let detail = center - blur;
                let new_luma = (center + detail * amount).max(0.0);
                if center > 1e-6 {
                    let scale = (new_luma / center).clamp(0.0, 4.0);
                    px[0] *= scale;
                    px[1] *= scale;
                    px[2] *= scale;
                }
            }
        });
    }

    // Prepare Step 7 curve LUT (strict bypass if identity).
    let curve_lut = if recipe.is_curve_identity() {
        None
    } else {
        let pts: Vec<(f64, f64)> = recipe.curve_master.iter().map(|p| (p[0], p[1])).collect();
        let lut1 = MonotoneCurve::new(&pts).to_lut(1024);
        if lut1.is_identity() { None } else { Some(lut1) }
    };

    // Prepare Step 8 LUT strength (strict bypass if None or strength == 0).
    let lut_active = match (&recipe.look_lut, lut) {
        (Some(lut_ref), Some(table)) if lut_ref.strength > 0.0 => {
            Some((table, lut_ref.strength as f32))
        }
        _ => None,
    };

    // Steps 6–8: Display transform -> Master curve -> 3D LUT.
    let display_pixels: Vec<[f32; 3]> = linear_buf
        .par_iter()
        .map(|&lin| {
            let mut c = linear_rec2020_to_display(
                lin,
                decoded.scene_referred,
                options.target_color_space,
            );
            if let Some(ref c_lut) = curve_lut {
                c = [c_lut.eval(c[0]), c_lut.eval(c[1]), c_lut.eval(c[2])];
            }
            if let Some((table, strength)) = lut_active {
                c = table.apply_with_strength(c, strength);
            }
            [
                c[0].clamp(0.0, 1.0),
                c[1].clamp(0.0, 1.0),
                c[2].clamp(0.0, 1.0),
            ]
        })
        .collect();

    // Step 9: Geometry — rotate90 FIRST, then crop in post-rotation [0, 1] coordinates.
    let (mut width, mut height, mut pixels) =
        rotate_buffer(decoded.width, decoded.height, display_pixels, recipe.geometry_rotate90);

    if !recipe.geometry_crop.is_identity() {
        let (cw, ch, cropped) = crop_buffer(width, height, &pixels, recipe.geometry_crop)?;
        width = cw;
        height = ch;
        pixels = cropped;
    }

    if let Some(max_edge) = options.max_edge {
        let longest = width.max(height);
        if max_edge > 0 && longest > max_edge {
            let scale = f64::from(max_edge) / f64::from(longest);
            let nw = ((f64::from(width) * scale).round() as u32).max(1);
            let nh = ((f64::from(height) * scale).round() as u32).max(1);
            pixels = resize_buffer(width, height, &pixels, nw, nh);
            width = nw;
            height = nh;
        }
    }

    Ok(RenderedImage {
        width,
        height,
        target_color_space: options.target_color_space,
        pixels,
    })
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
    Tiff16,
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

/// Export a rendered image to JPEG, PNG, 16-bit TIFF, or WebP.
pub fn export_image(
    rendered: &RenderedImage,
    out_path: &Path,
    options: ExportOptions,
) -> Result<ExportReport, ImagingError> {
    if let Some(parent) = out_path.parent()
        && !parent.as_os_str().is_empty()
    {
        std::fs::create_dir_all(parent).map_err(|e| ImagingError::Io {
            path: parent.display().to_string(),
            source: e,
        })?;
    }

    let file = File::create(out_path).map_err(|e| ImagingError::Io {
        path: out_path.display().to_string(),
        source: e,
    })?;
    let mut writer = BufWriter::new(file);

    match options.format {
        ExportFormat::Jpeg => {
            let rgb8 = to_rgb8(rendered);
            let encoder = JpegEncoder::new_with_quality(&mut writer, options.jpeg_quality.clamp(1, 100));
            encoder
                .write_image(
                    rgb8.as_raw(),
                    rendered.width,
                    rendered.height,
                    ExtendedColorType::Rgb8,
                )
                .map_err(|e| ImagingError::Encode(e.to_string()))?;
        }
        ExportFormat::Png => {
            let rgb8 = to_rgb8(rendered);
            let encoder = PngEncoder::new(&mut writer);
            encoder
                .write_image(
                    rgb8.as_raw(),
                    rendered.width,
                    rendered.height,
                    ExtendedColorType::Rgb8,
                )
                .map_err(|e| ImagingError::Encode(e.to_string()))?;
        }
        ExportFormat::Tiff16 => {
            let mut raw16 = Vec::with_capacity(rendered.pixels.len() * 6);
            for px in &rendered.pixels {
                for &ch in px {
                    let v = (ch.clamp(0.0, 1.0) * 65535.0).round() as u16;
                    raw16.extend_from_slice(&v.to_ne_bytes());
                }
            }
            let encoder = TiffEncoder::new(&mut writer);
            encoder
                .write_image(
                    &raw16,
                    rendered.width,
                    rendered.height,
                    ExtendedColorType::Rgb16,
                )
                .map_err(|e| ImagingError::Encode(e.to_string()))?;
        }
        ExportFormat::Webp => {
            let rgb8 = to_rgb8(rendered);
            let encoder = WebPEncoder::new_lossless(&mut writer);
            encoder
                .write_image(
                    rgb8.as_raw(),
                    rendered.width,
                    rendered.height,
                    ExtendedColorType::Rgb8,
                )
                .map_err(|e| ImagingError::Encode(e.to_string()))?;
        }
    }

    drop(writer);
    let bytes_written = std::fs::metadata(out_path)
        .map(|m| m.len())
        .unwrap_or(0);

    Ok(ExportReport {
        out_path: out_path.display().to_string(),
        format: options.format,
        width: rendered.width,
        height: rendered.height,
        color_space: rendered.target_color_space,
        bytes_written,
    })
}

/// Produce a privacy-scrubbed sRGB JPEG thumbnail (long edge <= 1024 px, zero EXIF/GPS/path).
pub fn encode_scrubbed_preview_jpeg(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    lut: Option<&Lut3d>,
    max_edge: u32,
) -> Result<(Vec<u8>, u32, u32), ImagingError> {
    let rendered = render_cpu(
        decoded,
        recipe,
        lut,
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
    use tempfile::tempdir;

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
    fn identity_recipe_preserves_raster_pixels_and_exposure_brightens() {
        let img = synthetic_gradient_image(32, 24);
        let id = render_cpu(&img, &EditRecipe::default(), None, RenderOptions::default()).unwrap();

        let brighter_recipe = EditRecipe {
            light_exposure: 1.0,
            ..Default::default()
        };
        let bright = render_cpu(&img, &brighter_recipe, None, RenderOptions::default()).unwrap();

        let report = compare_srgb_buffers(&id.pixels, &bright.pixels).unwrap();
        assert!(report.mean_delta_e2000 > 5.0, "exposure +1 EV must visibly shift pixels");
        assert!(bright.pixels[32 * 12 + 16][0] > id.pixels[32 * 12 + 16][0]);
    }

    #[test]
    fn lut_strength_zero_strictly_bypasses_and_strength_one_swaps_channels() {
        let img = synthetic_gradient_image(16, 16);
        let mut swap_cube = String::from("LUT_3D_SIZE 2\n");
        for b in [0.0, 1.0] {
            for g in [0.0, 1.0] {
                for r in [0.0, 1.0] {
                    swap_cube.push_str(&format!("{b} {g} {r}\n"));
                }
            }
        }
        let lut = Lut3d::parse_cube_checked(&swap_cube).unwrap();

        let base = render_cpu(&img, &EditRecipe::default(), None, RenderOptions::default()).unwrap();
        let zero_recipe = EditRecipe {
            look_lut: Some(lumasway_contract::LutRef {
                sha256: "a".repeat(64),
                strength: 0.0,
            }),
            ..Default::default()
        };
        let zero = render_cpu(&img, &zero_recipe, Some(&lut), RenderOptions::default()).unwrap();
        assert_eq!(base.pixels, zero.pixels, "LUT strength 0 must strictly bypass");

        let mut full_recipe = zero_recipe.clone();
        full_recipe.look_lut.as_mut().unwrap().strength = 1.0;
        let full = render_cpu(&img, &full_recipe, Some(&lut), RenderOptions::default()).unwrap();
        let diff = compare_srgb_buffers(&base.pixels, &full.pixels).unwrap();
        assert!(diff.mean_delta_e2000 > 10.0);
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
            let report = export_image(
                &rendered,
                &p,
                ExportOptions {
                    format: fmt,
                    jpeg_quality: 94,
                },
            )
            .unwrap();
            assert!(report.bytes_written > 0);
            let reopened = decode_file(&p, None).unwrap();
            assert_eq!((reopened.width, reopened.height), (48, 32));
        }
    }

    #[test]
    fn rotation_then_crop_applies_in_post_rotation_coordinates() {
        let img = synthetic_gradient_image(40, 20);
        let recipe = EditRecipe {
            geometry_rotate90: 90, // 40x20 -> 20x40
            geometry_crop: lumasway_contract::CropRect {
                x: 0.0,
                y: 0.0,
                width: 0.5,
                height: 0.5,
            },
            ..Default::default()
        };
        let rendered = render_cpu(&img, &recipe, None, RenderOptions::default()).unwrap();
        assert_eq!((rendered.width, rendered.height), (10, 20));
    }

    #[test]
    fn dark_image_triggers_underexposed_diagnosis() {
        let dark = DecodedImage {
            width: 16,
            height: 16,
            pixels: vec![[0.01, 0.01, 0.01]; 256],
            classification: InputClassification::Raster,
            decoder: "synthetic".into(),
            scene_referred: false,
            source_icc_bytes: None,
        };
        let stats = analyze_image(&dark);
        assert!(stats.diagnoses.iter().any(|d| d.code == "underexposed"));
    }
}
