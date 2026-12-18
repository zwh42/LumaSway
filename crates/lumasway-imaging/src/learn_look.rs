//! Offline estimates of global, editable adjustments from two aligned raster exports.

use crate::{DecodedImage, RenderOptions, display_luma, icc, read_raster, render_cpu};
use image::{ImageReader, imageops::FilterType};
use lumasway_color::display_srgb_to_linear_rec2020;

use lumasway_contract::{EditOperation, EditRecipe, InputClassification, diff_recipes};
use serde::Serialize;
use std::path::Path;

/// Absolute slider values. For aligned pairs the errors are 8-bit sRGB mean
/// absolute channel differences. Cross-scene matching uses OKLab distribution
/// distances ×100 from the current edit to the chosen reference.
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LearnedLook {
    pub operations: Vec<EditOperation>,
    pub summary: String,
    pub warnings: Vec<String>,
    pub error_before: f32,
    pub error_after: f32,
}

type Pixels = Vec<[f32; 3]>;
const EDGE: u32 = 48;

fn local(zh: bool, cn: &str, en: &str) -> String {
    if zh { cn } else { en }.into()
}

pub(crate) fn read_reference(
    path: &Path,
    zh: bool,
) -> Result<(image::DynamicImage, Option<Vec<u8>>), String> {
    let unsupported = || {
        local(
            zh,
            "请使用可读取的 JPEG、PNG、TIFF、WebP、BMP 或 QOI 照片。",
            "Use a readable JPEG, PNG, TIFF, WebP, BMP or QOI photo.",
        )
    };
    let size_error = || {
        local(
            zh,
            "参考图短边至少 24 像素，最大 4800 万像素、96 MiB。",
            "Each reference needs a short edge of at least 24 pixels and must fit within 48 MP and 96 MiB.",
        )
    };
    let metadata = path.metadata().map_err(|_| unsupported())?;
    if !metadata.is_file() || metadata.len() > 96 * 1024 * 1024 {
        return Err(size_error());
    }
    let (w, h) = ImageReader::open(path)
        .and_then(ImageReader::with_guessed_format)
        .map_err(|_| unsupported())?
        .into_dimensions()
        .map_err(|_| unsupported())?;
    if w.min(h) < 24 || u64::from(w) * u64::from(h) > 48_000_000 {
        return Err(size_error());
    }
    read_raster(path, Some(1536 * 1024 * 1024)).map_err(|_| unsupported())
}

pub(crate) fn linear_samples(
    small: image::DynamicImage,
    profile: Option<&[u8]>,
    zh: bool,
) -> Result<DecodedImage, String> {
    let (width, height) = (small.width(), small.height());
    let unsupported = || {
        local(
            zh,
            "请使用可读取的 JPEG、PNG、TIFF、WebP、BMP 或 QOI 照片。",
            "Use a readable JPEG, PNG, TIFF, WebP, BMP or QOI photo.",
        )
    };
    let pixels: Pixels = if let Some(profile) = profile {
        icc::to_linear_rec2020(small, profile).map_err(|_| unsupported())?
    } else {
        small
            .into_rgb32f()
            .pixels()
            .map(|p| display_srgb_to_linear_rec2020(p.0))
            .collect()
    };
    if !pixels.iter().flatten().all(|v| v.is_finite()) {
        return Err(unsupported());
    }
    Ok(DecodedImage {
        width,
        height,
        pixels,
        classification: InputClassification::Raster,
        decoder: "reference-pair".into(),
        scene_referred: false,
        source_icc_bytes: None,
    })
}

// Both inputs use the same normalized grid. Resize before float conversion
// to avoid retaining two full-size RGB float buffers for a pair of exports.
fn sample(path: &Path, zh: bool) -> Result<(DecodedImage, f64), String> {
    let (img, profile) = read_reference(path, zh)?;
    let aspect = f64::from(img.width()) / f64::from(img.height());
    let small = img.resize_exact(EDGE, EDGE, FilterType::Triangle);
    Ok((linear_samples(small, profile.as_deref(), zh)?, aspect))
}

// A sky and a foreground can produce a high full-frame correlation even in
// unrelated shots. Also compare signed local gradients across both axes.
fn aligned(before: &[[f32; 3]], after: &[[f32; 3]]) -> bool {
    let features = |pixels: &[[f32; 3]]| {
        let mut luma: Vec<_> = pixels.iter().copied().map(display_luma).collect();
        let mean = luma.iter().sum::<f32>() / luma.len() as f32;
        let mut edges = Vec::with_capacity(luma.len() * 2);
        let w = EDGE as usize;
        for i in 0..luma.len() {
            if i % w != 0 {
                edges.push(luma[i] - luma[i - 1]);
            }
            if i >= w {
                edges.push(luma[i] - luma[i - w]);
            }
        }
        for y in &mut luma {
            *y -= mean;
        }
        (luma, edges)
    };
    let (a, ea) = features(before);
    let (b, eb) = features(after);
    let dot = |x: &[f32], y: &[f32]| x.iter().zip(y).map(|(s, t)| s * t).sum::<f32>();
    let cosine = |x: &[f32], y: &[f32]| dot(x, y) / (dot(x, x) * dot(y, y)).sqrt().max(1e-8);
    dot(&a, &a).min(dot(&b, &b)) > 0.0001 * a.len() as f32
        && cosine(&a, &b) > 0.76
        && cosine(&ea, &eb) > 0.48
}

fn render(source: &DecodedImage, recipe: &EditRecipe) -> Result<Pixels, String> {
    render_cpu(source, recipe, None, RenderOptions::default())
        .map(|img| img.pixels)
        .map_err(|e| e.to_string())
}

fn mae(a: &[[f32; 3]], b: &[[f32; 3]]) -> f32 {
    let total: f32 = a
        .iter()
        .flatten()
        .zip(b.iter().flatten())
        .map(|(x, y)| (x - y).abs())
        .sum();
    total * 255.0 / (a.len() * 3) as f32
}

type Slider = fn(&mut EditRecipe) -> &mut f64;

struct Fit<'a> {
    source: &'a DecodedImage,
    target: Pixels,
    recipe: EditRecipe,
    current: Pixels,
    error: f32,
}

impl Fit<'_> {
    fn try_recipe(&mut self, candidate: EditRecipe, threshold: f32) -> Result<bool, String> {
        let output = render(self.source, &candidate)?;
        let error = mae(&output, &self.target);
        if error + threshold < self.error {
            self.recipe = candidate;
            self.current = output;
            self.error = error;
            return Ok(true);
        }
        Ok(false)
    }

    // Finite differences through the actual renderer give a local direction
    // in RGB space for each slider. Downweight outliers (e.g. annotations,
    // clipping and local retouching), then verify each step by re-rendering.
    fn adjust(
        &mut self,
        slider: Slider,
        step: f64,
        limit: f64,
        threshold: f32,
    ) -> Result<bool, String> {
        let mut probe = self.recipe.clone();
        let old = *slider(&mut probe);
        let delta = if old >= 0.0 { -step } else { step };
        *slider(&mut probe) += delta;
        let pixels = render(self.source, &probe)?;
        let mut slope = 0.0;
        let mut curvature = 0.0;
        for ((v, t), p) in self
            .current
            .iter()
            .flatten()
            .zip(self.target.iter().flatten())
            .zip(pixels.iter().flatten())
        {
            let residual = t - v;
            let direction = p - v;
            let weight = 1.0 / (0.018 + residual.abs());
            slope += weight * direction * residual;
            curvature += weight * direction * direction;
        }
        if curvature < 1e-6 {
            return Ok(false);
        }
        let estimate = old + delta * f64::from(slope / curvature);
        let rounded = ((estimate / step).round() * step).clamp(-limit, limit);
        if rounded == old {
            return Ok(false);
        }
        *slider(&mut probe) = rounded;
        self.try_recipe(probe, threshold)
    }

    fn solve(&mut self, raw: bool) -> Result<(), String> {
        for pass in 0..7 {
            let mut changed = self.adjust(|r| &mut r.light_exposure, 0.05, 3.0, 0.02)?;
            changed |= self.adjust(|r| &mut r.light_contrast, 1.0, 75.0, 0.035)?;
            changed |= self.adjust(|r| &mut r.color_saturation, 1.0, 100.0, 0.035)?;
            // RAW white balance is absolute. Never infer a capture Kelvin
            // value from a rendered JPEG. RGB curves remain available.
            if !raw {
                changed |= self.adjust(|r| &mut r.color_warmth, 1.0, 75.0, 0.035)?;
                changed |= self.adjust(|r| &mut r.color_tint, 1.0, 75.0, 0.035)?;
            }
            // Give the global sliders one pass before allowing tonal ranges
            // to compete for the same overall exposure change.
            if pass > 0 {
                changed |= self.adjust(|r| &mut r.light_shadows, 1.0, 75.0, 0.035)?;
                changed |= self.adjust(|r| &mut r.light_highlights, 1.0, 75.0, 0.035)?;
                changed |= self.adjust(|r| &mut r.light_blacks, 1.0, 75.0, 0.035)?;
            }
            if self.error < 0.35 || (!changed && pass > 0) {
                break;
            }
        }
        if self.error > 0.9 {
            // Only keep selective corrections that measurably improve the
            // entire image. Sparse hue bands cannot justify an adjustment.
            let bands: &[Slider] = &[
                |r| &mut r.hsl.red.hue,
                |r| &mut r.hsl.orange.hue,
                |r| &mut r.hsl.yellow.hue,
                |r| &mut r.hsl.green.hue,
                |r| &mut r.hsl.aqua.hue,
                |r| &mut r.hsl.blue.hue,
                |r| &mut r.hsl.purple.hue,
                |r| &mut r.hsl.magenta.hue,
                |r| &mut r.hsl.red.sat,
                |r| &mut r.hsl.orange.sat,
                |r| &mut r.hsl.yellow.sat,
                |r| &mut r.hsl.green.sat,
                |r| &mut r.hsl.aqua.sat,
                |r| &mut r.hsl.blue.sat,
                |r| &mut r.hsl.purple.sat,
                |r| &mut r.hsl.magenta.sat,
                |r| &mut r.hsl.red.lum,
                |r| &mut r.hsl.orange.lum,
                |r| &mut r.hsl.yellow.lum,
                |r| &mut r.hsl.green.lum,
                |r| &mut r.hsl.aqua.lum,
                |r| &mut r.hsl.blue.lum,
                |r| &mut r.hsl.purple.lum,
                |r| &mut r.hsl.magenta.lum,
            ];
            for &slider in bands {
                self.adjust(slider, 2.0, 50.0, 0.15)?;
            }
        }
        for channel in 0..3 {
            if self.error < 0.65 {
                break;
            }
            // Median residuals suppress local changes. Unsupported knots
            // fall back to identity and bounds preserve monotonicity.
            let mut knots = Vec::new();
            for i in 0..=4 {
                let x = i as f32 * 0.25;
                let mut residuals: Vec<_> = self
                    .current
                    .iter()
                    .zip(&self.target)
                    .filter(|(v, _)| (v[channel] - x).abs() < 0.125)
                    .map(|(v, t)| t[channel] - v[channel])
                    .collect();
                let n = residuals.len();
                let correction = if n < 24 {
                    0.0
                } else {
                    *residuals.select_nth_unstable_by(n / 2, f32::total_cmp).1
                };
                let y = (x + correction.clamp(-0.11, 0.11)).clamp(0.0, 1.0);
                knots.push([x as f64, (y as f64 * 1000.0).round() / 1000.0]);
            }
            let mut candidate = self.recipe.clone();
            *match channel {
                0 => &mut candidate.curve_red,
                1 => &mut candidate.curve_green,
                _ => &mut candidate.curve_blue,
            } = knots;
            self.try_recipe(candidate, 0.10)?;
        }
        Ok(())
    }
}

/// Infer a portable approximation of global adjustments from a pair of
/// aligned raster exports. `classification` describes the *destination* photo.
/// No pixels, filenames or source metadata leave the local process.
pub fn learn_look(
    before: &Path,
    after: &Path,
    classification: InputClassification,
    zh: bool,
) -> Result<LearnedLook, String> {
    fit_samples(sample(before, zh)?, sample(after, zh)?, classification, zh)
}

/// Keep the JPEG and fit tied to the same decoded pixels. A failed fit is
/// advisory for vision models (e.g. an edit with a crop or a local mask).
pub struct PairReference {
    pub image: DecodedImage,
    sample: (DecodedImage, f64),
}

impl PairReference {
    pub fn load(path: &Path, zh: bool) -> Result<Self, String> {
        let (image, profile) = read_reference(path, zh)?;
        let aspect = f64::from(image.width()) / f64::from(image.height());
        let grid = image.resize_exact(EDGE, EDGE, FilterType::Triangle);
        let small = if image.width().max(image.height()) > 1024 {
            image.resize(1024, 1024, FilterType::Triangle)
        } else {
            image
        };
        Ok(Self {
            image: linear_samples(small, profile.as_deref(), zh)?,
            sample: (linear_samples(grid, profile.as_deref(), zh)?, aspect),
        })
    }

    pub fn estimate(self, after: Self, classification: InputClassification) -> Result<LearnedLook, String> {
        fit_samples(self.sample, after.sample, classification, false)
    }
}

fn fit_samples(
    (source, a): (DecodedImage, f64),
    (destination, b): (DecodedImage, f64),
    classification: InputClassification,
    zh: bool,
) -> Result<LearnedLook, String> {
    let neutral = EditRecipe::default();
    let current = render(&source, &neutral)?;
    let target = render(&destination, &neutral)?;
    if a.max(b) / a.min(b) > 1.015 || !aligned(&current, &target) {
        return Err(local(
            zh,
            "无法匹配画面。请选同一照片的修前、修后版本，保留相同构图和可辨的明暗细节。",
            "Could not align the pair. Choose two versions of the same photo with matching framing and visible tonal detail.",
        ));
    }
    let error_before = mae(&current, &target);
    let mut fit = Fit {
        source: &source,
        target,
        recipe: neutral.clone(),
        current,
        error: error_before,
    };
    if error_before >= 0.75 {
        fit.solve(classification.is_raw())?;
    }
    let error_after = fit.error;
    if error_after >= error_before * 0.90 || error_before - error_after < 0.5 {
        return Err(local(
            zh,
            "未发现能可靠复现的全局调色差异。请检查两图顺序、压缩和局部调整。",
            "No reliable global color or tone change found. Check the image order, compression and local edits.",
        ));
    }
    let operations: Vec<_> = diff_recipes(&neutral, &fit.recipe)
        .into_iter()
        .map(|change| {
            let (cn, en) = match change.id.as_str() {
                "light.exposure" => (
                    "匹配整幅画面的明暗变化。",
                    "Match the overall brightness shift.",
                ),
                "light.contrast" => (
                    "匹配中灰两侧的明暗反差。",
                    "Match the separation of tones around middle gray.",
                ),
                "light.shadows" => (
                    "使暗部层次更接近修后图。",
                    "Match the remaining difference in shadow detail.",
                ),
                "light.highlights" => ("使亮部过渡更接近修后图。", "Match the highlight roll-off."),
                "light.blacks" => ("匹配最深暗部的黑位。", "Match the deepest black levels."),
                "color.saturation" => ("匹配整体色彩浓度。", "Match overall color intensity."),
                "color.warmth" => ("匹配画面的冷暖倾向。", "Match the blue-to-amber shift."),
                "color.tint" => (
                    "匹配绿色与品红之间的偏移。",
                    "Match the green-to-magenta shift.",
                ),
                id if id.ends_with(".hue") => (
                    "匹配此色段的色相偏移。",
                    "Match the observed hue shift in this color range.",
                ),
                id if id.ends_with(".lum") => (
                    "匹配此色段的明暗变化。",
                    "Match the remaining brightness shift in this color range.",
                ),
                id if id.ends_with(".sat") => (
                    "匹配此色段的浓淡变化。",
                    "Match the remaining saturation shift in this color range.",
                ),
                _ => (
                    "用分段曲线补偿此通道各亮度区间的剩余偏差。",
                    "Reduce residual channel differences across tonal ranges.",
                ),
            };
            EditOperation::Set {
                id: change.id,
                value: serde_json::json!(change.after),
                reason: Some(local(zh, cn, en)),
            }
        })
        .collect();
    let count = operations.len();
    let summary = if zh {
        format!(
            "从修前修后估算出 {count} 项可调参数。参考图采样的 sRGB 平均绝对误差从 {error_before:.1} 降至 {error_after:.1}（满刻度 255）。"
        )
    } else {
        format!(
            "Estimated {count} editable adjustments. Mean absolute sRGB error on the sampled pair fell from {error_before:.1} to {error_after:.1} on a 0–255 scale."
        )
    };
    let mut warnings = vec![local(
        zh,
        "仅估算全局调色，无法还原原始操作、局部蒙版或修饰。参数从中性起点估算，应用后会覆盖对应控件。",
        "Global approximation only. The original steps, masks and retouching cannot be recovered. Values estimated from neutral replace the corresponding controls.",
    )];
    if error_after > 7.0 || error_after > 0.5 * error_before {
        warnings.push(local(zh, "剩余偏差较大，建议降低强度并对照原片微调。","Significant differences remain. Try a lower strength and compare against the original."));
    }
    if classification.is_raw() {
        warnings.push(local(
            zh,
            "参考图已显影，未估算 RAW 白平衡。请在当前照片上复核色温与曝光。",
            "The references are rendered images. Check exposure and RAW white balance manually.",
        ));
    }
    Ok(LearnedLook {
        operations,
        summary,
        warnings,
        error_before,
        error_after,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{ExportOptions, decode_file, export_image, to_rgb8};
    use image::{Rgb, RgbImage};
    use lumasway_contract::{EditPlan, SCHEMA_VERSION, apply_plan_with_strength};

    fn gradient() -> RgbImage {
        RgbImage::from_fn(192, 144, |x, y| {
            Rgb([
                (20 + x) as u8,
                (30 + y) as u8,
                (45 + (192 - x + y) / 2) as u8,
            ])
        })
    }
    fn graded(before: &Path, after: &Path, recipe: EditRecipe) {
        let frame = render_cpu(
            &decode_file(before, None).unwrap(),
            &recipe,
            None,
            RenderOptions::default(),
        )
        .unwrap();
        to_rgb8(&frame).save(after).unwrap();
    }
    fn apply(result: &LearnedLook, class: InputClassification) -> EditRecipe {
        let plan = EditPlan {
            asset_id: "pair-test".into(),
            base_revision: 0,
            request_id: "fit".into(),
            schema_version: SCHEMA_VERSION,
            summary: None,
            intent_understanding: None,
            operations: result.operations.clone(),
        };
        assert!(
            plan.operations
                .iter()
                .all(|op| op.reason().is_some_and(|s| !s.is_empty()))
        );
        apply_plan_with_strength(&EditRecipe::default(), &plan, class, &[], 1.0)
            .unwrap()
            .0
    }

    #[test]
    fn learns_exposure_as_an_editable_absolute_value_and_preserves_inputs() {
        let dir = tempfile::tempdir().unwrap();
        let before = dir.path().join("before.png");
        let after = dir.path().join("after.png");
        gradient().save(&before).unwrap();
        graded(
            &before,
            &after,
            EditRecipe {
                light_exposure: 0.6,
                ..Default::default()
            },
        );
        let bytes = std::fs::read(&before).unwrap();
        let result = learn_look(&before, &after, InputClassification::Raster, true).unwrap();
        let fitted = apply(&result, InputClassification::Raster);
        assert!((fitted.light_exposure - 0.60).abs() <= 0.06, "{result:?}");
        assert!(result.error_after < 0.1 * result.error_before, "{result:?}");
        assert!(result.summary.contains("估算"));
        assert!(
            !serde_json::to_string(&result)
                .unwrap()
                .contains("before.png")
        );
        assert_eq!(std::fs::read(&before).unwrap(), bytes);
    }
    #[test]
    fn supports_real_photo_resized_jpeg_and_multiple_color_changes() {
        let dir = tempfile::tempdir().unwrap();
        let before = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../docs/planning/ios-prototype/rainy-street.jpg");
        let after = dir.path().join("after.jpg");
        let recipe = EditRecipe {
            light_exposure: 0.5,
            light_contrast: 18.0,
            color_warmth: 24.0,
            color_saturation: -36.0,
            ..Default::default()
        };
        let img = decode_file(&before, None).unwrap();
        let frame = render_cpu(
            &img,
            &recipe,
            None,
            RenderOptions {
                max_edge: Some(720),
                ..Default::default()
            },
        )
        .unwrap();
        export_image(&frame, &after, ExportOptions::default()).unwrap();
        let result = learn_look(&before, &after, InputClassification::Raster, false).unwrap();
        let fitted = apply(&result, InputClassification::Raster);
        eprintln!("Real photo fit: {result:?}");
        assert!(result.error_after < result.error_before * 0.5, "{result:?}");
        assert!(
            fitted.light_exposure > 0.0
                && fitted.color_saturation < 0.0
                && fitted.color_warmth > 0.0
        );
        assert!(result.summary.contains("Estimated"));
    }
    #[test]
    fn selective_edits_replay_on_the_same_hsl_controls() {
        let dir = tempfile::tempdir().unwrap();
        let before = dir.path().join("before.png");
        let after = dir.path().join("after.png");
        RgbImage::from_fn(256, 192, |x, y| {
            let rgb = lumasway_color::hsl_to_rgb([
                x as f32 / 256.0 * 360.0,
                0.68,
                0.15 + y as f32 / 288.0,
            ]);
            Rgb(rgb.map(|v| (255.0 * v).round() as u8))
        })
        .save(&before)
        .unwrap();
        let mut recipe = EditRecipe::default();
        recipe.hsl.blue.hue = -44.0;
        recipe.hsl.green.sat = -42.0;
        graded(&before, &after, recipe);
        let result = learn_look(&before, &after, InputClassification::Raster, false).unwrap();
        let fitted = apply(&result, InputClassification::Raster);
        assert!(
            fitted.hsl.blue.hue < 0.0 && fitted.hsl.green.sat < 0.0,
            "{result:?}"
        );
        let (source, _) = sample(&before, false).unwrap();
        let (target, _) = sample(&after, false).unwrap();
        let replayed = render(&source, &fitted).unwrap();
        let expected = render(&target, &EditRecipe::default()).unwrap();
        assert!((mae(&replayed, &expected) - result.error_after).abs() < 0.001);
        assert!(
            result.error_after < 0.55 * result.error_before,
            "{result:?}"
        );
    }

    #[test]
    fn raw_destination_uses_adjustable_curves_instead_of_guessing_kelvin() {
        let dir = tempfile::tempdir().unwrap();
        let before = dir.path().join("before.png");
        let after = dir.path().join("after.png");
        gradient().save(&before).unwrap();
        graded(
            &before,
            &after,
            EditRecipe {
                color_warmth: 56.0,
                ..Default::default()
            },
        );
        let result = learn_look(&before, &after, InputClassification::MosaicRaw, false).unwrap();
        let fitted = apply(&result, InputClassification::MosaicRaw);
        assert!(fitted.has_rgb_curves(), "{result:?}");
        assert_eq!(fitted.wb_kelvin, None);
        assert_eq!(fitted.color_warmth, 0.0);
        assert!(result.warnings.iter().any(|w| w.contains("RAW")));
    }
    #[test]
    fn rejects_unrelated_tiny_flat_identical_and_corrupt_inputs() {
        let dir = tempfile::tempdir().unwrap();
        let before = dir.path().join("before.png");
        let after = dir.path().join("after.png");
        let frame = gradient();
        frame.save(&before).unwrap();
        assert!(learn_look(&before, &before, InputClassification::Raster, false).is_err());
        for image in [
            image::imageops::rotate180(&frame),
            image::imageops::resize(&frame, 120, 120, FilterType::Triangle),
            RgbImage::new(192, 144),
            RgbImage::new(12, 9),
        ] {
            image.save(&after).unwrap();
            assert!(learn_look(&before, &after, InputClassification::Raster, true).is_err());
        }
        std::fs::write(&after, b"bad image").unwrap();
        let error = learn_look(&before, &after, InputClassification::Raster, true).unwrap_err();
        assert!(error.contains("照片") && !error.contains("after.png"));
    }
}
