//! Scene-referred Linear Rec.2020 color space transforms, Bradford white balance,
//! and RAW vs. raster display transforms.

use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum TargetColorSpace {
    Srgb,
    DisplayP3,
}

/// 3x3 matrix multiplication on an RGB/XYZ triple.
#[inline]
pub fn mul3(m: &[[f32; 3]; 3], v: [f32; 3]) -> [f32; 3] {
    [
        m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2],
        m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
        m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2],
    ]
}

/// sRGB EOTF (display sRGB `[0, 1]` -> linear sRGB).
#[inline]
pub fn srgb_to_linear(c: f32) -> f32 {
    if c <= 0.04045 {
        c / 12.92
    } else {
        ((c + 0.055) / 1.055).powf(2.4)
    }
}

/// sRGB OETF (linear `[0, 1]` -> display sRGB `[0, 1]`).
#[inline]
pub fn linear_to_srgb(c: f32) -> f32 {
    let c = c.clamp(0.0, 1.0);
    if c <= 0.003_130_8 {
        c * 12.92
    } else {
        1.055 * c.powf(1.0 / 2.4) - 0.055
    }
}

// Linear sRGB (D65) -> Linear Rec.2020 (D65)
const SRGB_TO_REC2020: [[f32; 3]; 3] = [
    [0.627_403_9, 0.329_283_0, 0.043_313_1],
    [0.069_097_3, 0.919_540_4, 0.011_362_3],
    [0.016_391_4, 0.088_013_3, 0.895_595_3],
];

// Linear Rec.2020 (D65) -> Linear sRGB (D65)
const REC2020_TO_SRGB: [[f32; 3]; 3] = [
    [1.660_491_0, -0.587_641_1, -0.072_849_9],
    [-0.124_550_5, 1.132_899_9, -0.008_349_4],
    [-0.018_150_8, -0.100_578_9, 1.118_729_7],
];

// Linear Rec.2020 (D65) -> Linear Display P3 (D65)
const REC2020_TO_P3: [[f32; 3]; 3] = [
    [1.343_578_2, -0.282_179_7, -0.061_398_5],
    [-0.065_297_4, 1.075_787_9, -0.010_490_5],
    [0.002_821_8, -0.019_598_5, 1.016_776_7],
];

// Linear Display P3 (D65) -> Linear Rec.2020 (D65)
const P3_TO_REC2020: [[f32; 3]; 3] = [
    [0.753_833_0, 0.198_597_4, 0.047_569_6],
    [0.045_743_8, 0.941_777_2, 0.012_479_0],
    [-0.001_210_3, 0.017_601_7, 0.983_608_6],
];

// Linear sRGB (D65) -> CIE XYZ (D65)
const SRGB_TO_XYZ_D65: [[f32; 3]; 3] = [
    [0.412_456_4, 0.357_576_1, 0.180_437_5],
    [0.212_672_9, 0.715_152_2, 0.072_175_0],
    [0.019_333_9, 0.119_192_0, 0.950_304_1],
];

#[inline]
pub fn linear_srgb_to_rec2020(rgb: [f32; 3]) -> [f32; 3] {
    mul3(&SRGB_TO_REC2020, rgb)
}

#[inline]
pub fn rec2020_to_linear_srgb(rgb: [f32; 3]) -> [f32; 3] {
    mul3(&REC2020_TO_SRGB, rgb)
}

#[inline]
pub fn linear_p3_to_rec2020(rgb: [f32; 3]) -> [f32; 3] {
    mul3(&P3_TO_REC2020, rgb)
}

#[inline]
pub fn rec2020_to_linear_p3(rgb: [f32; 3]) -> [f32; 3] {
    mul3(&REC2020_TO_P3, rgb)
}

#[inline]
pub fn display_srgb_to_linear_rec2020(srgb: [f32; 3]) -> [f32; 3] {
    linear_srgb_to_rec2020([
        srgb_to_linear(srgb[0]),
        srgb_to_linear(srgb[1]),
        srgb_to_linear(srgb[2]),
    ])
}

/// Rec.2020 luminance coefficients (D65).
#[inline]
pub fn rec2020_luma(rgb: [f32; 3]) -> f32 {
    0.2627 * rgb[0] + 0.6780 * rgb[1] + 0.0593 * rgb[2]
}

/// Compute channel gains in Linear Rec.2020 for relative warmth/tint (`-100..=100`).
pub fn relative_wb_gains(warmth: f32, tint: f32) -> [f32; 3] {
    let w = (warmth / 100.0).clamp(-1.0, 1.0);
    let t = (tint / 100.0).clamp(-1.0, 1.0);
    let r = (1.0 + 0.28 * w + 0.10 * t).max(0.2);
    let g = (1.0 - 0.18 * t).max(0.2);
    let b = (1.0 - 0.28 * w + 0.10 * t).max(0.2);
    let norm = rec2020_luma([r, g, b]).max(1e-5);
    [r / norm, g / norm, b / norm]
}

/// Compute channel gains in Linear Rec.2020 for RAW Kelvin (`2000..=12000`) and tint (`-100..=100`).
pub fn kelvin_wb_gains(kelvin: f32, tint: f32) -> [f32; 3] {
    // Smooth perceptual mired offset relative to D55 (5500 K) reference.
    let k = kelvin.clamp(2000.0, 12000.0);
    let mired_ref = 1_000_000.0 / 5500.0;
    let mired = 1_000_000.0 / k;
    // Higher Kelvin means warmer scene compensation in standard photography UI.
    let warmth = ((mired_ref - mired) / 140.0).clamp(-1.0, 1.0) * 100.0;
    relative_wb_gains(warmth, tint)
}

/// Soft highlight roll-off (AgX/ACES-inspired rational curve) for scene-referred RAW inputs.
/// Maps `[0, +inf)` smoothly into `[0, 1)` while preserving mid-grey (`0.18`) contrast.
#[inline]
fn filmic_tonemap_channel(x: f32) -> f32 {
    let x = x.max(0.0);
    let a = 2.51;
    let b = 0.03;
    let c = 2.43;
    let d = 0.59;
    let e = 0.14;
    ((x * (a * x + b)) / (x * (c * x + d) + e)).clamp(0.0, 1.0)
}

/// Gamut-aware display transform from Linear Rec.2020 to display-encoded `[0, 1]` sRGB or P3.
///
/// Crucially splits `scene_referred == true` (RAW, applies filmic highlight roll-off) from
/// `scene_referred == false` (JPEG/PNG/WebP/TIFF, skips double tone-mapping and preserves midtones).
pub fn linear_rec2020_to_display(
    rec2020: [f32; 3],
    scene_referred: bool,
    target: TargetColorSpace,
) -> [f32; 3] {
    let mapped_rec2020 = if scene_referred {
        // Luminance-preserving soft shoulder prevents severe hue skew in bright skies.
        let luma = rec2020_luma(rec2020).max(0.0);
        if luma <= 1e-6 {
            [0.0, 0.0, 0.0]
        } else {
            let mapped_luma = filmic_tonemap_channel(luma);
            let scale = mapped_luma / luma;
            let desat = (mapped_luma * mapped_luma).clamp(0.0, 0.45);
            [
                (rec2020[0] * scale * (1.0 - desat) + mapped_luma * desat).clamp(0.0, 1.0),
                (rec2020[1] * scale * (1.0 - desat) + mapped_luma * desat).clamp(0.0, 1.0),
                (rec2020[2] * scale * (1.0 - desat) + mapped_luma * desat).clamp(0.0, 1.0),
            ]
        }
    } else {
        rec2020
    };

    let mut linear_target = match target {
        TargetColorSpace::Srgb => rec2020_to_linear_srgb(mapped_rec2020),
        TargetColorSpace::DisplayP3 => rec2020_to_linear_p3(mapped_rec2020),
    };

    // Soft gamut compression if any channel falls below 0 due to wide-gamut saturation.
    let min_ch = linear_target[0].min(linear_target[1]).min(linear_target[2]);
    if min_ch < 0.0 {
        let luma = (0.2126 * linear_target[0]
            + 0.7152 * linear_target[1]
            + 0.0722 * linear_target[2])
            .max(0.0);
        let denom = (luma - min_ch).max(1e-6);
        let alpha = (luma / denom).clamp(0.0, 1.0);
        for c in &mut linear_target {
            *c = luma + (*c - luma) * alpha;
        }
    }

    // Both sRGB and Display P3 share the sRGB transfer function.
    [
        linear_to_srgb(linear_target[0]),
        linear_to_srgb(linear_target[1]),
        linear_to_srgb(linear_target[2]),
    ]
}

/// Convert display sRGB `[0, 1]` to CIE L*a*b* (D65) for CIEDE2000 perceptual evaluation.
pub fn srgb_to_lab_d65(srgb: [f32; 3]) -> [f64; 3] {
    let lin = [
        srgb_to_linear(srgb[0]),
        srgb_to_linear(srgb[1]),
        srgb_to_linear(srgb[2]),
    ];
    let xyz = mul3(&SRGB_TO_XYZ_D65, lin);
    let xn = 0.950_47_f64;
    let yn = 1.000_00_f64;
    let zn = 1.088_83_f64;

    let f = |t: f64| {
        if t > 0.008_856_451_679 {
            t.cbrt()
        } else {
            7.787_037_037 * t + 16.0 / 116.0
        }
    };
    let fx = f(f64::from(xyz[0]) / xn);
    let fy = f(f64::from(xyz[1]) / yn);
    let fz = f(f64::from(xyz[2]) / zn);

    let l = 116.0 * fy - 16.0;
    let a = 500.0 * (fx - fy);
    let b = 200.0 * (fy - fz);
    [l, a, b]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn srgb_rec2020_roundtrip_is_identity_for_raster() {
        let samples = [
            [0.0, 0.0, 0.0],
            [0.18, 0.5, 0.85],
            [0.9, 0.2, 0.3],
            [1.0, 1.0, 1.0],
        ];
        for s in samples {
            let rec = display_srgb_to_linear_rec2020(s);
            let out = linear_rec2020_to_display(rec, false, TargetColorSpace::Srgb);
            for k in 0..3 {
                assert!(
                    (out[k] - s[k]).abs() < 1e-4,
                    "mismatch for {s:?}: got {out:?}"
                );
            }
        }
    }

    #[test]
    fn raw_display_transform_rolls_off_highlights_without_hard_clip_collapse() {
        let a = linear_rec2020_to_display([1.2, 1.2, 1.2], true, TargetColorSpace::Srgb);
        let b = linear_rec2020_to_display([3.0, 3.0, 3.0], true, TargetColorSpace::Srgb);
        assert!(b[0] > a[0], "filmic transform must retain highlight ordering above 1.0");
        assert!(b[0] <= 1.0);
    }
}
