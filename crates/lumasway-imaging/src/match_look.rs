//! Offline cross-scene style matching. Compare distributions, never corresponding
//! pixels. All search steps pass through the regular renderer with the current
//! edits and assets. The only output is a set of editable absolute values.

use crate::{
    DecodedImage, RenderAssets, RenderOptions, RenderedImage,
    learn_look::{LearnedLook, linear_samples, read_reference},
    render_cpu,
};
use lumasway_color::{oklab_to_srgb, rgb_to_hsl, srgb_to_oklab};
use lumasway_contract::{EditOperation, EditRecipe, GradingWheel, blend_recipes, diff_recipes};
use std::path::Path;

fn local(zh: bool, cn: &str, en: &str) -> String {
    if zh { cn } else { en }.into()
}

// Stratified linear-light samples avoid copying a full camera frame and retain
// highlights above 1.0. Keep the aspect ratio for crop and rotation.
fn dimensions(w: u32, h: u32, edge: u32) -> (u32, u32, u32) {
    let scale = (edge as f64 / w.max(h) as f64).min(1.);
    let width = (w as f64 * scale).round().max(1.) as u32;
    let height = (h as f64 * scale).round().max(1.) as u32;
    (width, height, (w / width).min(h / height).clamp(1, 4))
}

fn proxy(src: &DecodedImage, edge: u32) -> DecodedImage {
    let (width, height, subdivisions) = dimensions(src.width, src.height, edge);
    let coord = |cell: u32, sub: u32, total: u32, grid: u32| {
        let center = (cell * subdivisions + sub) as f32 + 0.5;
        (center * (total as f32 / (grid * subdivisions) as f32)) as usize
    };
    let mut pixels = Vec::with_capacity((width * height) as usize);
    for y in 0..height {
        for x in 0..width {
            let mut sum = [0.; 3];
            for j in 0..subdivisions {
                let row = coord(y, j, src.height, height) * src.width as usize;
                for i in 0..subdivisions {
                    let px = src.pixels[row + coord(x, i, src.width, width)];
                    for c in 0..3 {
                        sum[c] += px[c];
                    }
                }
            }
            pixels.push(sum.map(|v| v / (subdivisions * subdivisions) as f32));
        }
    }
    DecodedImage {
        width,
        height,
        pixels,
        classification: src.classification,
        scene_referred: src.scene_referred,
        decoder: src.decoder.clone(),
        source_icc_bytes: None,
    }
}

struct Style {
    light: [f64; 9],
    // Mean a, b and chroma within each third of the lightness distribution.
    bands: [[f64; 3]; 3],
    clipped: f64,
}

impl Style {
    fn measure(frame: &RenderedImage) -> Self {
        let mut labs: Vec<_> = frame.pixels.iter().copied().map(srgb_to_oklab).collect();
        let n = labs.len();
        // Include a,b in tie-breaking to stay independent of spatial arrangement.
        labs.sort_unstable_by(|a, b| {
            a[0].total_cmp(&b[0])
                .then(a[1].total_cmp(&b[1]))
                .then(a[2].total_cmp(&b[2]))
        });
        let light = std::array::from_fn(|i| labs[(i + 1) * (n - 1) / 10][0]);
        let bands = std::array::from_fn(|i| {
            let group = &labs[i * n / 3..((i + 1) * n / 3).max(i * n / 3 + 1)];
            let mut sum = [0.; 3];
            for &[_, a, b] in group {
                sum[0] += a;
                sum[1] += b;
                sum[2] += a.hypot(b);
            }
            sum.map(|v| v / group.len() as f64)
        });
        let clipped = labs.iter().filter(|p| p[0] < 0.06 || p[0] > 0.985).count() as f64 / n as f64;
        Self {
            light,
            bands,
            clipped,
        }
    }

    fn distance(&self, target: &Self, mode: &str) -> f64 {
        let light = self
            .light
            .iter()
            .zip(target.light)
            .map(|(a, b)| (a - b).powi(2))
            .sum::<f64>()
            / 9.;
        let color = self
            .bands
            .iter()
            .flatten()
            .zip(target.bands.iter().flatten())
            .map(|(a, b)| (a - b).powi(2))
            .sum::<f64>()
            / 3.;
        100. * match mode {
            "tone" => light,
            "color" => color,
            _ => light + color,
        }
        .sqrt()
    }
}

// Skin-like warm colors are a conservative proxy, not face detection. Track
// the same positions through candidate renders so a hue shift cannot move a
// protected sample outside the detection gate.
struct Guard {
    baseline: Style,
    skin: Vec<(usize, [f64; 3])>,
}

impl Guard {
    fn new(frame: &RenderedImage, protect_skin: bool) -> Self {
        let mut skin = Vec::new();
        if protect_skin {
            for (i, &px) in frame.pixels.iter().enumerate() {
                let [l, a, b] = srgb_to_oklab(px);
                if (0.22..=0.96).contains(&l)
                    && (0.018..=0.19).contains(&a.hypot(b))
                    && (15.0..=80.0).contains(&b.atan2(a).to_degrees())
                {
                    skin.push((i, [l, a, b]));
                }
            }
        }
        Self {
            baseline: Style::measure(frame),
            skin,
        }
    }

    fn permits(&self, frame: &RenderedImage, style: &Style, mode: &str) -> bool {
        if style.clipped > self.baseline.clipped + 0.012 {
            return false;
        }
        if mode == "color"
            && self
                .baseline
                .light
                .iter()
                .zip(style.light)
                .any(|(a, b)| (a - b).abs() > 0.035)
        {
            return false;
        }
        let mut drift = 0.;
        for &(index, [_, a, b]) in &self.skin {
            let [_, x, y] = srgb_to_oklab(frame.pixels[index]);
            let delta = (x - a).hypot(y - b);
            if delta > 0.025 {
                return false;
            }
            drift += delta;
        }
        drift <= 0.009 * self.skin.len() as f64
    }
}

fn render(
    src: &DecodedImage,
    recipe: &EditRecipe,
    assets: Option<&RenderAssets>,
) -> Result<RenderedImage, String> {
    render_cpu(src, recipe, assets, RenderOptions::default()).map_err(|e| e.to_string())
}

struct Search<'a> {
    src: &'a DecodedImage,
    base: &'a EditRecipe,
    assets: Option<&'a RenderAssets>,
    target: &'a Style,
    mode: &'a str,
    guard: Guard,
    recipe: EditRecipe,
    current: Style,
    error: f64,
}

type Slider = fn(&mut EditRecipe) -> &mut f64;
type Wheel = fn(&mut EditRecipe) -> &mut GradingWheel;

impl Search<'_> {
    fn test(&mut self, candidate: EditRecipe) -> Result<(), String> {
        let frame = render(self.src, &candidate, self.assets)?;
        let style = Style::measure(&frame);
        let error = style.distance(self.target, self.mode);
        if error + 0.008 < self.error && self.guard.permits(&frame, &style, self.mode) {
            self.error = error;
            self.recipe = candidate;
            self.current = style;
        }
        Ok(())
    }

    fn step(
        &mut self,
        slider: Slider,
        delta: f64,
        max_shift: f64,
        limit: f64,
    ) -> Result<(), String> {
        let start = *slider(&mut self.base.clone());
        let old = *slider(&mut self.recipe);
        for offset in [delta, -delta] {
            let new = (old + offset)
                .clamp(start - max_shift, start + max_shift)
                .clamp(-limit, limit);
            if new != old {
                let mut candidate = self.recipe.clone();
                *slider(&mut candidate) = new;
                self.test(candidate)?;
            }
        }
        Ok(())
    }

    fn solve(&mut self) -> Result<(), String> {
        // Establish light first. Search bounds are changes from the current edit,
        // not absolute slider resets. Never derive capture Kelvin from a JPEG.
        for scale in [1., 0.5, 0.25, 0.125, 0.0625] {
            if self.mode != "color" {
                self.step(|r| &mut r.light_exposure, 0.8 * scale, 1.55, 5.)?;
                self.step(|r| &mut r.light_contrast, 16. * scale, 30., 100.)?;
                self.step(|r| &mut r.light_shadows, 16. * scale, 30., 100.)?;
                self.step(|r| &mut r.light_highlights, 16. * scale, 30., 100.)?;
            }
            if self.mode != "tone" {
                if !self.src.classification.is_raw() {
                    self.step(|r| &mut r.color_warmth, 16. * scale, 26., 100.)?;
                    self.step(|r| &mut r.color_tint, (8. * scale).max(1.), 12., 100.)?;
                }
                self.step(|r| &mut r.color_saturation, 16. * scale, 30., 100.)?;
            }
        }
        if self.mode == "tone" {
            return Ok(());
        }

        // For neutral wheels, project each residual in the OKLab a/b plane
        // onto the renderer's HSL wheel, then verify the grade at several gains.
        let wheels: [Wheel; 3] = [
            |r| &mut r.grading.shadows,
            |r| &mut r.grading.midtones,
            |r| &mut r.grading.highlights,
        ];
        for (i, wheel) in wheels.into_iter().enumerate() {
            if wheel(&mut self.recipe).sat > 0. {
                continue;
            }
            let [a, b, _] =
                std::array::from_fn(|k| self.target.bands[i][k] - self.current.bands[i][k]);
            if a.hypot(b) < 0.004 {
                continue;
            }
            let hue = f64::from(rgb_to_hsl(oklab_to_srgb([0.65, a, b]))[0]).round();
            for sat in [4., 9., 16., 24.] {
                let mut candidate = self.recipe.clone();
                *wheel(&mut candidate) = GradingWheel { hue, sat };
                self.test(candidate)?;
            }
        }
        Ok(())
    }
}

// Camera mode only consumes a bounded embedded JPEG. Never render the RAW
// into its own reference and never accept an EXIF thumbnail as a style sample.
fn camera_reference(path: &Path, zh: bool) -> Result<(image::DynamicImage, Option<Vec<u8>>), String> {
    use image::ImageDecoder;
    use std::io::{Cursor, Read};
    let unavailable = || local(zh, "找不到可用的机内 JPEG（短边至少 480 像素）。请另选参考图。",
        "No usable camera JPEG (minimum short edge 480 px). Choose a reference photo instead.");
    let mut header = Vec::new();
    std::fs::File::open(path).map_err(|_| unavailable())?
        .take(crate::ingest::PREVIEW_PREFIX_LIMIT as u64)
        .read_to_end(&mut header).map_err(|_| unavailable())?;
    let range = crate::ingest::embedded_preview_range(&header).ok_or_else(unavailable)?;
    let mut decoder = image::codecs::jpeg::JpegDecoder::new(Cursor::new(&header[range]))
        .map_err(|_| unavailable())?;
    let (w, h) = decoder.dimensions();
    if w.min(h) < 480 || u64::from(w) * u64::from(h) > 48_000_000 {
        return Err(unavailable());
    }
    let profile = decoder.icc_profile().map_err(|_| unavailable())?;
    let orientation = decoder.orientation().ok();
    let mut photo = image::DynamicImage::from_decoder(decoder).map_err(|_| unavailable())?;
    if let Some(orientation) = orientation {
        photo.apply_orientation(orientation);
    }
    Ok((photo, profile))
}

/// Fit a rendered reference from a different scene. Errors are OKLab style
/// distances ×100 on a separate verification grid. Strength is applied once.
#[allow(clippy::too_many_arguments)]
pub fn match_look(
    source: &DecodedImage,
    base: &EditRecipe,
    assets: Option<&RenderAssets>,
    reference: &Path,
    mode: &str,
    strength: f64,
    protect_skin: bool,
    zh: bool,
) -> Result<LearnedLook, String> {
    if !matches!(mode, "tone" | "color" | "full" | "camera") || !(0.0..=1.0).contains(&strength) {
        return Err(local(
            zh,
            "模式应为 tone、color 或 full，强度范围为 0 至 1。",
            "Choose tone, color or full and a strength from 0 to 1.",
        ));
    }
    if source.width.min(source.height) < 24
        || source.width as u64 * source.height as u64 != source.pixels.len() as u64
    {
        return Err(local(
            zh,
            "原片短边至少需要 24 像素。",
            "The source needs a short edge of at least 24 pixels.",
        ));
    }
    // Sample the reference on the same pixel centers as the original.
    // Mixing display-resized references and linear-light sources would create
    // spurious corrections even for two identical photographs.
    let (reference, profile, mode) = if mode == "camera" {
        if !source.classification.is_raw() {
            return Err(local(zh, "需要完整 RAW 解码。", "A full RAW decode is required."));
        }
        let (photo, profile) = camera_reference(reference, zh)?;
        (photo, profile, "full")
    } else {
        let (photo, profile) = read_reference(reference, zh)?;
        (photo, profile, mode)
    };
    let measure = |edge| {
        let (w, h, n) = dimensions(reference.width(), reference.height(), edge);
        let grid = reference.resize_exact(w * n, h * n, image::imageops::FilterType::Nearest);
        let sampled = linear_samples(grid, profile.as_deref(), zh)?;
        let frame = render(&proxy(&sampled, edge), &EditRecipe::default(), None)?;
        Ok::<_, String>(Style::measure(&frame))
    };
    let target = measure(48)?;
    let verification_target = measure(144)?;
    drop(reference);
    let small = proxy(source, 48);
    let initial = render(&small, base, assets)?;
    let guard = Guard::new(&initial, protect_skin);
    let mut search = Search {
        src: &small,
        base,
        assets,
        target: &target,
        mode,
        recipe: base.clone(),
        current: Style::measure(&initial),
        error: guard.baseline.distance(&target, mode),
        guard,
    };
    if strength > 0. && search.error > 0.01 {
        search.solve()?;
    }
    let verification = proxy(source, 144);
    let check = Guard::new(&render(&verification, base, assets)?, protect_skin);
    let error_before = check.baseline.distance(&verification_target, mode);
    let mut result = base.clone();
    let mut error_after = error_before;
    if strength > 0. && search.recipe != *base {
        for fraction in [1., 0.75, 0.5, 0.25, 0.125] {
            let candidate = blend_recipes(base, &search.recipe, strength * fraction);
            let frame = render(&verification, &candidate, assets)?;
            let style = Style::measure(&frame);
            let error = style.distance(&verification_target, mode);
            if error < error_before && check.permits(&frame, &style, mode) {
                result = candidate;
                error_after = error;
                break;
            }
        }
    }

    let operations: Vec<_> = diff_recipes(base, &result)
        .into_iter()
        .map(|change| {
            let reason = if change.id.starts_with("light.") {
                local(
                    zh,
                    "使明度分布接近参考图。",
                    "Bring lightness percentiles closer to the reference.",
                )
            } else {
                local(
                    zh,
                    "使分区色偏和色度接近参考图。",
                    "Match color cast and chroma across tonal ranges.",
                )
            };
            EditOperation::Set {
                id: change.id,
                value: serde_json::json!(change.after),
                reason: Some(reason),
            }
        })
        .collect();
    let n = operations.len();
    let summary = if n == 0 {
        local(
            zh,
            "保留当前调整，未找到满足限制且改善匹配的变化。",
            "Kept current settings. No improvement within the selected limits.",
        )
    } else if zh {
        format!(
            "参考图匹配生成 {n} 项可调参数，OKLab 分布差距从 {error_before:.2} 降至 {error_after:.2}。"
        )
    } else {
        format!(
            "Matched the reference with {n} editable settings. OKLab distribution distance fell from {error_before:.2} to {error_after:.2}."
        )
    };
    let mut warnings = vec![local(
        zh,
        "不同场景的色彩分布受物体和光线影响，请对照原片微调。",
        "Subjects and lighting affect the distribution. Review the result against your original.",
    )];
    if protect_skin {
        warnings.push(local(
            zh,
            "肤色保护限制采样中类肤色的色偏，未识别人脸。",
            "Skin protection limits color shifts in skin-like samples without identifying faces.",
        ));
    }
    Ok(LearnedLook {
        operations,
        summary,
        warnings,
        error_before: error_before as f32,
        error_after: error_after as f32,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::decode_file;
    use image::{Rgb, RgbImage};
    use lumasway_contract::{
        EditPlan, InputClassification, SCHEMA_VERSION, apply_plan_with_strength,
    };

    fn scenes(dir: &Path) -> (DecodedImage, std::path::PathBuf) {
        let src = dir.join("horizontal.png");
        let reference = dir.join("vertical.png");
        RgbImage::from_fn(192, 144, |x, _| Rgb([x as u8 + 20; 3]))
            .save(&src)
            .unwrap();
        RgbImage::from_fn(96, 132, |_, y| {
            Rgb([y as u8 + 100, y as u8 + 75, y as u8 + 60])
        })
        .save(&reference)
        .unwrap();
        (decode_file(&src, None).unwrap(), reference)
    }

    fn replay(base: &EditRecipe, fit: LearnedLook, class: InputClassification) -> EditRecipe {
        let plan = EditPlan {
            asset_id: "match-test".into(),
            base_revision: 0,
            request_id: "fit".into(),
            schema_version: SCHEMA_VERSION,
            summary: Some(fit.summary),
            intent_understanding: None,
            operations: fit.operations,
        };
        apply_plan_with_strength(base, &plan, class, &[], 1.)
            .unwrap()
            .0
    }

    #[test]
    fn camera_jpeg_must_be_complete_and_large_enough() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("test.nef");
        for edge in [160, 512] {
            let mut bytes = b"II*\0".to_vec();
            let img = RgbImage::from_fn(edge, edge, |x, y| Rgb([x as u8, y as u8, (x ^ y) as u8]));
            image::codecs::jpeg::JpegEncoder::new(&mut bytes).encode_image(&img).unwrap();
            std::fs::write(&path, &bytes).unwrap();
            assert_eq!(camera_reference(&path, false).is_ok(), edge == 512);
            std::fs::write(&path, &bytes[..bytes.len()-1]).unwrap();
            assert!(camera_reference(&path, true).is_err());
        }
    }

    #[test]
    fn match_look_cross_scene_modes_replay_and_preserve_existing_edits() {
        let dir = tempfile::tempdir().unwrap();
        let (src, reference) = scenes(dir.path());
        let base = EditRecipe {
            light_exposure: -0.25,
            color_tint: 2.,
            geometry_rotate90: 90,
            ..Default::default()
        };
        for mode in ["tone", "color", "full"] {
            let fit = match_look(&src, &base, None, &reference, mode, 1., true, false).unwrap();
            assert!(fit.error_after < fit.error_before, "{mode}: {fit:?}");
            assert!(fit.operations.iter().all(|op| op.reason().is_some()
                && match mode {
                    "tone" => op.control_id().starts_with("light."),
                    "color" =>
                        op.control_id().starts_with("color.")
                            || op.control_id().starts_with("grading."),
                    _ => true,
                }));
            let applied = replay(&base, fit, src.classification);
            assert_eq!(applied.geometry_rotate90, 90);
            if mode != "color" {
                assert!(applied.light_exposure > base.light_exposure);
            }
            if mode == "tone" {
                assert_eq!(applied.color_tint, 2.);
            }
            if mode == "color" {
                assert_eq!(applied.light_exposure, base.light_exposure);
            }
        }
    }

    #[test]
    fn match_look_fractional_strength_is_applied_once() {
        let dir = tempfile::tempdir().unwrap();
        let (src, reference) = scenes(dir.path());
        let base = EditRecipe {
            light_exposure: -0.4,
            ..Default::default()
        };
        let fit = |strength| {
            match_look(
                &src, &base, None, &reference, "tone", strength, false, false,
            )
            .unwrap()
        };
        let full = replay(&base, fit(1.), src.classification);
        let half = replay(&base, fit(0.5), src.classification);
        assert!(full.light_exposure > base.light_exposure);
        assert!(
            (half.light_exposure - (base.light_exposure + full.light_exposure) * 0.5).abs() < 1e-7
        );
        assert!(fit(0.).operations.is_empty());
    }

    #[test]
    fn match_look_protects_warm_samples_and_preserves_raw_white_balance() {
        let dir = tempfile::tempdir().unwrap();
        let (mut src, reference) = scenes(dir.path());
        src.classification = InputClassification::MosaicRaw;
        src.pixels
            .fill(lumasway_color::display_srgb_to_linear_rec2020([
                0.74, 0.49, 0.38,
            ]));
        let base = EditRecipe::default();
        let before = render(&src, &base, None).unwrap();
        let guard = Guard::new(&before, true);
        assert_eq!(guard.skin.len(), src.pixels.len());
        let fit = match_look(&src, &base, None, &reference, "color", 1., true, true).unwrap();
        let applied = replay(&base, fit, src.classification);
        assert_eq!(applied.wb_kelvin, None);
        assert_eq!(applied.wb_tint, None);
        let after = render(&src, &applied, None).unwrap();
        assert!(guard.permits(&after, &Style::measure(&after), "color"));
        let fit = match_look(&src, &base, None, &reference, "color", 1., false, true).unwrap();
        let unprotected = render(&src, &replay(&base, fit, src.classification), None).unwrap();
        assert!(!guard.permits(&unprotected, &Style::measure(&unprotected), "color"));
    }

    #[test]
    fn match_look_rejects_invalid_options_or_references() {
        let dir = tempfile::tempdir().unwrap();
        let (src, reference) = scenes(dir.path());
        for (mode, strength) in [
            ("all", 1.),
            ("full", f64::NAN),
            ("tone", -0.01),
            ("color", 1.1),
        ] {
            assert!(
                match_look(
                    &src,
                    &Default::default(),
                    None,
                    &reference,
                    mode,
                    strength,
                    false,
                    false
                )
                .is_err()
            );
        }
        std::fs::write(&reference, b"corrupt").unwrap();
        assert!(
            match_look(
                &src,
                &Default::default(),
                None,
                &reference,
                "full",
                1.,
                false,
                false
            )
            .is_err()
        );
    }

    #[test]
    fn match_look_real_photo() {
        let docs = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../docs");
        let street = docs.join("planning/ios-prototype/rainy-street.jpg");
        let other = docs.join("guides/assets/grading-reference.png");
        let src = decode_file(&street, None).unwrap();
        for reference in [&street, &other] {
            let fit = match_look(
                &src,
                &Default::default(),
                None,
                reference,
                "full",
                1.,
                true,
                false,
            )
            .unwrap();
            if reference == &street {
                assert!(fit.operations.is_empty(), "{fit:?}");
            } else {
                assert!(fit.error_after < fit.error_before, "{fit:?}");
            }
        }
    }
}
