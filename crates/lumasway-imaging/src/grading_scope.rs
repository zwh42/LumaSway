use super::{
    DecodedImage, ImagingError, RenderOptions, RenderedImage, crop_buffer, display_luma,
    luma_percentile, render_cpu,
};
use lumasway_color::{
    TargetColorSpace, linear_to_srgb_exact, rgb_to_hsl, srgb_to_lab_d65, srgb_to_linear,
};
use lumasway_contract::{CropRect, EditRecipe, InputClassification};
use serde::Serialize;

const MAX_EDGE: u32 = 512;
const NEUTRAL_RGB_SPREAD: f32 = 0.08;
const HUE_BIN_COUNT: usize = 12;

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GradingScope {
    pub classification: InputClassification,
    pub decoder: String,
    pub width: u32,
    pub height: u32,
    pub luma_p05: f32,
    pub luma_p50: f32,
    pub luma_p95: f32,
    pub luma_span: f32,
    pub near_black_ratio: f32,
    pub near_white_ratio: f32,
    pub shadows: ToneBand,
    pub midtones: ToneBand,
    pub highlights: ToneBand,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub samples: Vec<GradingSample>,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GradingSample {
    pub label: String,
    pub region: CropRect,
    pub pixel_count: usize,
    pub mean_srgb: [f32; 3],
    pub lab_d65: [f64; 3],
    pub chroma: f64,
    pub hue_degrees: Option<f64>,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ToneBand {
    pub pixel_ratio: f32,
    pub neutral_ratio: f32,
    /// Fraction of all pixels in this tone band, from [0°, 30°) through [330°, 360°).
    pub hue_ratios: [f32; HUE_BIN_COUNT],
}

#[derive(Default)]
struct BandCounts {
    total: u32,
    neutral: u32,
    hues: [u32; HUE_BIN_COUNT],
}

impl BandCounts {
    fn add(&mut self, rgb: [f32; 3]) {
        self.total += 1;
        let [r, g, b] = rgb;
        if r.max(g).max(b) - r.min(g).min(b) < NEUTRAL_RGB_SPREAD {
            self.neutral += 1;
        } else {
            let [hue, _, _] = rgb_to_hsl(rgb);
            let bin = ((hue / 30.0) as usize).min(HUE_BIN_COUNT - 1);
            self.hues[bin] += 1;
        }
    }

    fn summarize(self, image_total: f32) -> ToneBand {
        let band_total = self.total.max(1) as f32;
        ToneBand {
            pixel_ratio: self.total as f32 / image_total,
            neutral_ratio: self.neutral as f32 / band_total,
            hue_ratios: self.hues.map(|count| count as f32 / band_total),
        }
    }
}

/// Measure the sRGB render, including recipe geometry and finishing, at up to 512 px.
pub fn render_grading_scope(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    assets: Option<&crate::RenderAssets>,
) -> Result<GradingScope, ImagingError> {
    render_grading_scope_with_samples(decoded, recipe, assets, &[])
}

/// Measure the rendered frame and colors from named regions in its output coordinates.
pub fn render_grading_scope_with_samples(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    assets: Option<&crate::RenderAssets>,
    regions: &[(&str, CropRect)],
) -> Result<GradingScope, ImagingError> {
    let rendered = render_cpu(
        decoded,
        recipe,
        assets,
        RenderOptions {
            target_color_space: TargetColorSpace::Srgb,
            max_edge: Some(MAX_EDGE),
        },
    )?;
    scope_for_render(decoded, &rendered, regions)
}

pub fn scope_for_render(decoded: &DecodedImage, rendered: &RenderedImage,
                        regions: &[(&str, CropRect)]) -> Result<GradingScope, ImagingError> {
    let mut lumas = Vec::with_capacity(rendered.pixels.len());
    let (mut shadows, mut midtones, mut highlights) = (
        BandCounts::default(),
        BandCounts::default(),
        BandCounts::default(),
    );
    for &rgb in &rendered.pixels {
        let luma = display_luma(rgb);
        if !luma.is_finite() {
            return Err(ImagingError::Decode(
                "non-finite sample in grading scope".into(),
            ));
        }
        lumas.push(luma);
        let band = match luma {
            ..0.25 => &mut shadows,
            0.70.. => &mut highlights,
            _ => &mut midtones,
        };
        band.add(rgb);
    }
    lumas.sort_unstable_by(f32::total_cmp);
    let total = lumas.len().max(1) as f32;
    let luma_p05 = luma_percentile(&lumas, 0.05);
    let luma_p95 = luma_percentile(&lumas, 0.95);

    Ok(GradingScope {
        classification: decoded.classification,
        decoder: decoded.decoder.clone(),
        width: rendered.width,
        height: rendered.height,
        luma_p05,
        luma_p50: luma_percentile(&lumas, 0.50),
        luma_p95,
        luma_span: luma_p95 - luma_p05,
        near_black_ratio: lumas.partition_point(|&y| y < 0.02) as f32 / total,
        near_white_ratio: (lumas.len() - lumas.partition_point(|&y| y <= 0.97)) as f32 / total,
        shadows: shadows.summarize(total),
        midtones: midtones.summarize(total),
        highlights: highlights.summarize(total),
        samples: regions
            .iter()
            .map(|&(label, region)| region_color(rendered, label, region))
            .collect::<Result<_, _>>()?,
    })
}

fn region_color(
    rendered: &RenderedImage,
    label: &str,
    region: CropRect,
) -> Result<GradingSample, ImagingError> {
    region
        .validate()
        .map_err(|_| ImagingError::InvalidDimensions)?;
    let (_, _, pixels) = crop_buffer(rendered.width, rendered.height, &rendered.pixels, region)?;
    let mut sum_linear = [0.0; 3];
    for pixel in &pixels {
        for (total, channel) in sum_linear.iter_mut().zip(pixel) {
            *total += f64::from(srgb_to_linear(*channel));
        }
    }
    let mean_srgb = sum_linear.map(|sum| linear_to_srgb_exact((sum / pixels.len() as f64) as f32));
    let lab_d65 = srgb_to_lab_d65(mean_srgb);
    let [_, a, b] = lab_d65;
    let chroma = a.hypot(b);
    let hue_degrees = (chroma >= 1.0).then(|| b.atan2(a).to_degrees().rem_euclid(360.0));
    Ok(GradingSample {
        label: label.into(),
        region,
        pixel_count: pixels.len(),
        mean_srgb,
        lab_d65,
        chroma,
        hue_degrees,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use lumasway_color::display_srgb_to_linear_rec2020;

    #[test]
    fn scope_counts_neutrals_and_hue_as_shares_within_each_tone_band() {
        let patches = [[0.1; 3], [0.55; 3], [0.8, 0.27, 0.1], [0.55, 0.91, 1.0]];
        let image = DecodedImage {
            width: patches.len() as u32,
            height: 1,
            pixels: patches.map(display_srgb_to_linear_rec2020).into(),
            classification: InputClassification::Raster,
            decoder: "synthetic-srgb".into(),
            scene_referred: false,
            source_icc_bytes: None,
        };
        let scope = render_grading_scope(&image, &EditRecipe::default(), None).unwrap();
        assert_eq!(scope.shadows.pixel_ratio, 0.25);
        assert_eq!(scope.shadows.neutral_ratio, 1.0);
        assert_eq!(scope.midtones.pixel_ratio, 0.5);
        assert_eq!(scope.midtones.neutral_ratio, 0.5);
        assert_eq!(scope.midtones.hue_ratios[0], 0.5);
        assert_eq!(scope.highlights.hue_ratios[6], 1.0);
    }

    #[test]
    fn region_averages_in_linear_light_before_conversion_to_lab() {
        let rendered = RenderedImage {
            width: 2,
            height: 1,
            target_color_space: TargetColorSpace::Srgb,
            pixels: vec![[0.0; 3], [1.0; 3]],
        };
        let sample = region_color(&rendered, "neutral", CropRect::default()).unwrap();
        assert_eq!(sample.pixel_count, 2);
        assert!((sample.mean_srgb[0] - 0.735_357).abs() < 1e-5);
        assert!((sample.lab_d65[0] - 76.069).abs() < 0.01);
        assert_eq!(sample.hue_degrees, None);
    }
}
