//! Overlapping samples are evaluated against the same post-HSL pixel. Their
//! weighted deltas add, so choosing another slot does not change the selection.
use lumasway_color::{
    TargetColorSpace, linear_p3_to_rec2020, linear_srgb_to_rec2020, linear_to_srgb_exact,
    rec2020_to_linear_p3, rec2020_to_linear_srgb,
    spaces::{linear_srgb_to_oklab, oklab_to_linear_srgb},
    srgb_to_linear, srgb_to_oklab,
};
use lumasway_contract::PointColors;
use std::f64::consts::TAU;

pub(super) struct Selection {
    center: [f64; 3],
    inverse_range: [f64; 3],
    delta: [f64; 3],
}

fn lch([l, a, b]: [f64; 3]) -> [f64; 3] {
    [l, a.hypot(b), b.atan2(a)]
}

pub(super) fn compile(samples: &PointColors) -> Vec<Selection> {
    samples
        .iter()
        .filter(|s| !s.is_neutral())
        .map(|s| Selection {
            center: lch(srgb_to_oklab(
                [s.red, s.green, s.blue].map(|v| (v / 255.0) as f32),
            )),
            inverse_range: [
                s.lightness_range.recip(),
                s.chroma_range.recip(),
                s.hue_range.to_radians().recip(),
            ],
            delta: [s.lightness / 100.0, s.chroma / 100.0, s.hue.to_radians()],
        })
        .collect()
}

impl Selection {
    fn weight(&self, [l, c, h]: [f64; 3]) -> f64 {
        let [tl, tc, th] = self.center;
        let [il, ic, ih] = self.inverse_range;
        let angle = (h - th).abs();
        // Near-neutral targets have no reliable hue. For coloured samples,
        // suppress hue noise and leave genuinely neutral pixels untouched.
        let (hue, gate) = if tc < 0.005 {
            (0.0, 1.0)
        } else {
            (
                angle.min(TAU - angle) * ih,
                ((c - 0.001) / (tc.min(0.02) - 0.001)).clamp(0.0, 1.0),
            )
        };
        let d2 = ((l - tl) * il).powi(2) + ((c - tc) * ic).powi(2) + hue * hue;
        // Compact support: exact zero and a smooth first derivative at the edge.
        gate * (1.0 - d2).max(0.0).powi(2)
    }
}

pub(super) fn apply(
    pixel: [f32; 3],
    space: TargetColorSpace,
    selections: &[Selection],
) -> [f32; 3] {
    let linear = pixel.map(srgb_to_linear);
    let rgb = match space {
        TargetColorSpace::Srgb => linear,
        TargetColorSpace::DisplayP3 => rec2020_to_linear_srgb(linear_p3_to_rec2020(linear)),
    };
    let original = lch(linear_srgb_to_oklab(rgb));
    let mut delta = [0.0; 3];
    for sample in selections {
        let weight = sample.weight(original);
        for (component, adjustment) in delta.iter_mut().zip(sample.delta) {
            *component += weight * adjustment;
        }
    }
    if delta == [0.0; 3] {
        return pixel;
    }
    let l = (original[0] + delta[0]).clamp(0.0, 1.0);
    let c = original[1] * (1.0 + delta[1]).max(0.0);
    let (sin, cos) = (original[2] + delta[2]).sin_cos();
    let linear = oklab_to_linear_srgb([l, c * cos, c * sin]);
    let target = match space {
        TargetColorSpace::Srgb => linear,
        TargetColorSpace::DisplayP3 => rec2020_to_linear_p3(linear_srgb_to_rec2020(linear)),
    };
    target.map(linear_to_srgb_exact)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{DecodedImage, RenderOptions, render_cpu};
    use lumasway_color::display_srgb_to_linear_rec2020;
    use lumasway_contract::{EditRecipe, InputClassification, PointColor};

    #[test]
    fn selectively_desaturates_both_srgb_and_p3_and_respects_disable() {
        let source = DecodedImage {
            width: 4,
            height: 1,
            pixels: [[1., 0., 0.], [0., 1., 0.], [0.5; 3], [0.15, 0., 0.]]
                .map(display_srgb_to_linear_rec2020)
                .to_vec(),
            classification: InputClassification::Raster,
            decoder: "test".into(),
            scene_referred: false,
            source_icc_bytes: None,
        };
        for space in [TargetColorSpace::Srgb, TargetColorSpace::DisplayP3] {
            let render = |r: &EditRecipe| {
                render_cpu(
                    &source,
                    r,
                    None,
                    RenderOptions {
                        target_color_space: space,
                        ..Default::default()
                    },
                )
                .unwrap()
                .pixels
            };
            let mut recipe = EditRecipe::default();
            let before = render(&recipe);
            recipe.point_colors[0].chroma = -100.;
            let after = render(&recipe);
            assert_ne!(before[0], after[0]);
            assert!((after[0][0] - after[0][1]).abs() < 0.001);
            assert!((after[0][1] - after[0][2]).abs() < 0.001);
            assert_eq!(before[1..], after[1..]);
            recipe.point_colors[0].enabled = 0.;
            assert_eq!(before, render(&recipe));
        }
    }

    #[test]
    fn hue_wraps_and_neutrals_are_protected() {
        let sample = Selection {
            center: [0.5, 0.1, 179f64.to_radians()],
            inverse_range: [1., 1., 10f64.to_radians().recip()],
            delta: [0.; 3],
        };
        assert!(sample.weight([0.5, 0.1, (-179f64).to_radians()]) > 0.9);
        assert_eq!(sample.weight([0.5, 0.1, 0.]), 0.);
        assert_eq!(sample.weight([0.5, 0., 179f64.to_radians()]), 0.);
    }

    #[test]
    fn overlapping_points_use_the_same_original_and_cancel_opposite_shifts() {
        let mut points = PointColors::default();
        points[0] = PointColor {
            hue: 90.,
            ..Default::default()
        };
        points[1] = PointColor {
            hue: -90.,
            ..Default::default()
        };
        let red = [1., 0., 0.];
        assert_eq!(apply(red, TargetColorSpace::Srgb, &compile(&points)), red);
    }
}
