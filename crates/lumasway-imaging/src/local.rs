//! Evaluate masks on the same unmodified post-detail pixel for every layer.
//! Applying one local correction must not move another layer's color selection.

use lumasway_color::{
    TargetColorSpace, linear_rec2020_to_display, rec2020_luma, relative_wb_gains, rgb_to_hsl,
};
use lumasway_contract::local::{LocalLayer, LocalLayers, LocalMask};

struct Mask {
    shape: Shape,
    feather: f32,
    invert: bool,
    radius: f32,
}

enum Shape {
    Linear { x: f32, y: f32, sin: f32, cos: f32 },
    Area { x: f32, y: f32, sin: f32, cos: f32, stretch: f32, rectangle: bool },
    Luma(f32),
    Hue(f32),
}

impl From<LocalMask> for Mask {
    fn from(mask: LocalMask) -> Self {
        let (x, y) = (mask.x as f32, mask.y as f32);
        let shape = match mask.kind as u8 {
            0 => {
                let (sin, cos) = (mask.angle as f32).to_radians().sin_cos();
                Shape::Linear { x, y, sin, cos }
            }
            2 => Shape::Luma(mask.center as f32),
            3 => Shape::Hue(mask.center as f32),
            _ => {
                let (sin, cos) = (mask.angle as f32).to_radians().sin_cos();
                Shape::Area { x, y, sin, cos, stretch: mask.stretch as f32, rectangle: mask.kind == 4. }
            }
        };
        Self {
            shape,
            feather: mask.feather as f32,
            invert: mask.invert == 1.,
            radius: mask.radius as f32,
        }
    }
}

struct Sample {
    x: f32,
    y: f32,
    luma: f32,
    hue: Option<f32>,
}

fn smooth(lo: f32, hi: f32, x: f32) -> f32 {
    if hi <= lo {
        return if x >= hi { 1. } else { 0. };
    }
    let t = ((x - lo) / (hi - lo)).clamp(0., 1.);
    t * t * (3. - 2. * t)
}

impl Mask {
    fn coverage(&self, p: &Sample) -> f32 {
        let edge = self.radius * self.feather;
        let inside = |d: f32| 1. - smooth(self.radius - edge, self.radius, d);
        let alpha = match self.shape {
            Shape::Linear { x, y, sin, cos } => {
                smooth(-edge, edge, (p.x - x) * cos + (p.y - y) * sin)
            }
            Shape::Area { x, y, sin, cos, stretch, rectangle } => {
                let (dx, dy) = (p.x - x, p.y - y);
                let u = dx * cos + dy * sin;
                let v = (dy * cos - dx * sin) / stretch;
                inside(if rectangle { u.abs().max(v.abs()) } else { (u * u + v * v).sqrt() })
            }
            Shape::Luma(center) => inside((p.luma - center).abs()),
            Shape::Hue(center) => p.hue.map_or(0., |hue| {
                let delta = (hue - center).abs();
                inside(delta.min(1. - delta))
            }),
        };
        if self.invert { 1. - alpha } else { alpha }
    }
}

struct Layer {
    a: Mask,
    b: Option<(u8, Mask)>,
    opacity: f32,
    gains: [f32; 3],
    saturation: f32,
}

impl Layer {
    fn coverage(&self, p: &Sample) -> f32 {
        let a = self.a.coverage(p);
        if let Some((op, mask)) = &self.b {
            let b = mask.coverage(p);
            match op {
                1 => a + b * (1. - a),
                2 => a * (1. - b),
                _ => a * b,
            }
        } else {
            a
        }
    }

    fn apply(&self, p: &Sample, rgb: [f32; 3]) -> [f32; 3] {
        let alpha = self.opacity * self.coverage(p);
        if alpha == 0. {
            return rgb;
        }
        let adjusted = std::array::from_fn(|i| rgb[i] * self.gains[i]);
        let y = rec2020_luma(adjusted);
        std::array::from_fn(|i| {
            let channel = (adjusted[i] + (adjusted[i] - y) * self.saturation).max(0.);
            rgb[i] + (channel - rgb[i]) * alpha
        })
    }
}

pub(super) struct LocalPass {
    layers: Vec<Layer>,
    needs_hue: bool,
    scene: bool,
}

impl LocalPass {
    pub(super) fn compile(layers: &LocalLayers, scene: bool) -> Option<Self> {
        Self::build(layers, scene, false)
    }
    fn build(layers: &[LocalLayer], scene: bool, preview: bool) -> Option<Self> {
        let mut needs_hue = false;
        let mut active = Vec::new();
        for layer in layers {
            if !preview
                && (layer.enabled == 0.
                    || layer.opacity == 0.
                    || (layer.exposure == 0. && layer.warmth == 0. && layer.saturation == 0.))
            {
                continue;
            }
            needs_hue |= layer.a.kind == 3. || (layer.combine != 0. && layer.b.kind == 3.);
            let ev = (layer.exposure as f32).exp2();
            active.push(Layer {
                a: layer.a.into(),
                b: (layer.combine != 0.).then(|| (layer.combine as u8, layer.b.into())),
                gains: relative_wb_gains(layer.warmth as f32, 0.).map(|g| g * ev),
                saturation: layer.saturation as f32 * 0.01,
                opacity: layer.opacity as f32,
            });
        }
        (!active.is_empty()).then_some(Self {
            layers: active,
            needs_hue,
            scene,
        })
    }

    fn sample(&self, x: f32, y: f32, rgb: [f32; 3]) -> Sample {
        let hue = if self.needs_hue {
            let display = linear_rec2020_to_display(rgb, self.scene, TargetColorSpace::Srgb);
            let [h, s, _] = rgb_to_hsl(display);
            (s > 0.002).then_some(h / 360.)
        } else {
            None
        };
        Sample {
            x,
            y,
            hue,
            luma: rec2020_luma(rgb),
        }
    }

    pub(super) fn apply(&self, x: f32, y: f32, rgb: [f32; 3]) -> [f32; 3] {
        let p = self.sample(x, y, rgb);
        self.layers
            .iter()
            .fold(rgb, |color, layer| layer.apply(&p, color))
    }
}

pub(super) fn preview(
    decoded: &crate::DecodedImage,
    layer: &LocalLayer,
    max_edge: u32,
    linear: impl Fn(usize) -> [f32; 3] + Sync,
) -> crate::RenderedImage {
    use rayon::prelude::*;
    let pass = LocalPass::build(std::slice::from_ref(layer), decoded.scene_referred, true).unwrap();
    let w = decoded.width;
    let h = decoded.height;
    let sx = 1. / w as f32;
    let sy = 1. / h as f32;
    let mut pixels: Vec<_> = (0..decoded.pixels.len())
        .into_par_iter()
        .map(|idx| {
            let x = ((idx % w as usize) as f32 + 0.5) * sx;
            let y = ((idx / w as usize) as f32 + 0.5) * sy;
            let p = pass.sample(x, y, linear(idx));
            [pass.layers[0].coverage(&p); 3]
        })
        .collect();
    let scale = (max_edge as f64 / w.max(h) as f64).min(1.);
    let width = ((w as f64 * scale).round() as u32).max(1);
    let height = ((h as f64 * scale).round() as u32).max(1);
    if (width, height) != (w, h) {
        pixels = crate::resize_buffer(w, h, &pixels, width, height);
    }
    crate::RenderedImage {
        width,
        height,
        pixels,
        target_color_space: TargetColorSpace::Srgb,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{DecodedImage, EditRecipe, InputClassification, RenderOptions, render_cpu};
    use lumasway_color::display_srgb_to_linear_rec2020;

    fn layer() -> LocalLayer {
        LocalLayer {
            enabled: 1.,
            exposure: 1.,
            a: LocalMask {
                kind: 0.,
                feather: 0.,
                ..Default::default()
            },
            b: LocalMask {
                radius: 0.26,
                feather: 0.,
                ..Default::default()
            },
            ..Default::default()
        }
    }
    #[test]
    fn local_boolean_masks_match_expected_pixel_centers_before_geometry() {
        let img = DecodedImage {
            width: 5,
            height: 1,
            pixels: vec![[0.1; 3]; 5],
            classification: InputClassification::Raster,
            decoder: "test".into(),
            scene_referred: false,
            source_icc_bytes: None,
        };
        let mut recipe = EditRecipe {
            geometry_rotate90: 90,
            ..Default::default()
        };
        let render = |r: &EditRecipe| render_cpu(&img, r, None, RenderOptions::default()).unwrap();
        let base = render(&recipe);
        for (op, invert, want) in [
            (0., 0., [false, false, true, true, true]),
            (1., 0., [false, true, true, true, true]),
            (2., 0., [false, false, false, false, true]),
            (3., 0., [false, false, true, true, false]),
            (3., 1., [false, false, false, false, true]),
        ] {
            let mut l = layer();
            l.combine = op;
            l.b.invert = invert;
            recipe.local_layers[0] = l;
            let out = render(&recipe);
            assert_eq!((out.width, out.height), (1, 5));
            for (i, changed) in want.iter().enumerate() {
                assert_eq!(out.pixels[i][0] > base.pixels[i][0], *changed);
            }
        }
    }
    #[test]
    fn local_hue_wrap_neutral_protection_and_luminance_anchoring() {
        let mut l = layer();
        l.a.kind = 3.;
        l.a.center = 0.99;
        l.a.radius = 0.05;
        let mut layers = LocalLayers::default();
        layers[0] = l;
        let p = LocalPass::compile(&layers, false).unwrap();
        let red = display_srgb_to_linear_rec2020([0.6, 0.1, 0.1]);
        let blue = display_srgb_to_linear_rec2020([0.1, 0.1, 0.6]);
        assert!(p.apply(0., 0., red)[0] > red[0]);
        assert_eq!(p.apply(0., 0., blue), blue);
        assert_eq!(p.apply(0., 0., [0.3; 3]), [0.3; 3]);
        l.a.kind = 2.;
        l.a.center = 0.2;
        layers[0] = l;
        layers[1] = l;
        let p = LocalPass::compile(&layers, false).unwrap();
        assert!((p.apply(0., 0., [0.2; 3])[0] - 0.8).abs() < 1e-6);
        assert_eq!(p.apply(0., 0., [0.5; 3]), [0.5; 3]);
    }

    #[test]
    fn local_coverage_preview_uses_post_exposure_pixels_without_geometry_or_opacity() {
        let img = DecodedImage {
            width: 3,
            height: 1,
            pixels: vec![[0.1; 3], [0.2; 3], [0.4; 3]],
            classification: InputClassification::Raster,
            decoder: "test".into(),
            scene_referred: false,
            source_icc_bytes: None,
        };
        let mut recipe = EditRecipe {
            light_exposure: 1.,
            geometry_rotate90: 90,
            ..Default::default()
        };
        recipe.local_layers[2] = LocalLayer {
            enabled: 0.,
            opacity: 0.,
            a: LocalMask {
                kind: 2.,
                center: 0.4,
                radius: 0.02,
                ..Default::default()
            },
            ..Default::default()
        };
        let preview = |slot, edge| crate::render_local_mask(&img, &recipe, slot, edge);
        let frame = preview(3, 100).unwrap();
        assert_eq!((frame.width, frame.height), (3, 1));
        assert_eq!(frame.pixels, vec![[0.; 3], [1.; 3], [0.; 3]]);
        assert_eq!(preview(3, 2).unwrap().width, 2);
        assert!(preview(0, 100).is_err());
        assert!(preview(4, 100).is_err());
        assert!(preview(2, 0).is_err());
    }

    #[test]
    fn local_feather_and_opacity_multiply() {
        let mut layers = LocalLayers::default();
        assert!(LocalPass::compile(&layers, false).is_none());
        let mut l = layer();
        l.a.feather = 1.;
        l.opacity = 0.5;
        layers[2] = l;
        let p = LocalPass::compile(&layers, false).unwrap();
        assert!((p.apply(0.5, 0.5, [0.2; 3])[0] - 0.25).abs() < 1e-6);
    }
}

#[test]
fn rectangle_corners_and_rotated_ellipse() {
    let mut shape = LocalMask { kind: 4., stretch: 0.5, radius: 0.2, feather: 0., ..Default::default() };
    let point = |x, y| Sample { x, y, luma: 0., hue: None };
    let corner = point(0.68, 0.59);
    assert_eq!(Mask::from(shape).coverage(&corner), 1.);
    shape.kind = 1.;
    assert_eq!(Mask::from(shape).coverage(&corner), 0.);
    shape.angle = 90.;
    assert_eq!(Mask::from(shape).coverage(&point(0.5, 0.66)), 1.);
    assert_eq!(Mask::from(shape).coverage(&point(0.66, 0.5)), 0.);
}
