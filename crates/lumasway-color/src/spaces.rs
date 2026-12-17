//! Scene-referred Linear Rec.2020 color space transforms, precomputed fast sRGB LUT,
//! Bradford-inspired white balance, 8-band HSL mixer, 3-way color grading, and display transforms.

use serde::{Deserialize, Serialize};
use std::sync::OnceLock;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum TargetColorSpace {
    Srgb,
    DisplayP3,
}

#[inline]
pub fn mul3(m: &[[f32; 3]; 3], v: [f32; 3]) -> [f32; 3] {
    [
        m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2],
        m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
        m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2],
    ]
}

/// Exact sRGB EOTF (display sRGB `[0, 1]` -> linear sRGB).
#[inline]
pub fn srgb_to_linear(c: f32) -> f32 {
    if c <= 0.04045 {
        c / 12.92
    } else {
        ((c + 0.055) / 1.055).powf(2.4)
    }
}

/// Exact sRGB OETF (linear `[0, 1]` -> display sRGB `[0, 1]`).
#[inline]
pub fn linear_to_srgb_exact(c: f32) -> f32 {
    let c = c.clamp(0.0, 1.0);
    if c <= 0.003_130_8 {
        c * 12.92
    } else {
        1.055 * c.powf(1.0 / 2.4) - 0.055
    }
}

/// Ultra-fast 4096-entry LUT sRGB OETF (max error < 5e-5, ~6x faster than `powf(1/2.4)`).
#[inline]
pub fn linear_to_srgb(c: f32) -> f32 {
    const N: usize = 4096;
    static LUT: OnceLock<[f32; N + 1]> = OnceLock::new();
    let table = LUT.get_or_init(|| {
        let mut arr = [0.0f32; N + 1];
        for (i, slot) in arr.iter_mut().enumerate() {
            *slot = linear_to_srgb_exact(i as f32 / N as f32);
        }
        arr
    });
    if c <= 0.0 {
        return 0.0;
    }
    if c >= 1.0 {
        return 1.0;
    }
    if c <= 0.003_130_8 {
        return c * 12.92;
    }
    let pos = c * N as f32;
    let idx = (pos as usize).min(N - 1);
    let frac = pos - idx as f32;
    table[idx] + (table[idx + 1] - table[idx]) * frac
}

// Linear sRGB (D65) -> Linear Rec.2020 (D65)
const SRGB_TO_REC2020: [[f32; 3]; 3] = [
    [0.627_403_9, 0.329_283, 0.043_313_1],
    [0.069_097_3, 0.919_540_4, 0.011_362_3],
    [0.016_391_4, 0.088_013_3, 0.895_595_3],
];

// Linear Rec.2020 (D65) -> Linear sRGB (D65)
const REC2020_TO_SRGB: [[f32; 3]; 3] = [
    [1.660_491, -0.587_641_1, -0.072_849_9],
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
    [0.753_833, 0.198_597_4, 0.047_569_6],
    [0.045_743_8, 0.941_777_2, 0.012_479_0],
    [-0.001_210_3, 0.017_601_7, 0.983_608_6],
];

// Linear sRGB (D65) -> CIE XYZ (D65)
const SRGB_TO_XYZ_D65: [[f32; 3]; 3] = [
    [0.412_456_4, 0.357_576_1, 0.180_437_5],
    [0.212_672_9, 0.715_152_2, 0.072_175_0],
    [0.019_333_9, 0.119_192, 0.950_304_1],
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

#[inline]
pub fn rec2020_luma(rgb: [f32; 3]) -> f32 {
    0.2627 * rgb[0] + 0.6780 * rgb[1] + 0.0593 * rgb[2]
}

pub fn relative_wb_gains(warmth: f32, tint: f32) -> [f32; 3] {
    let w = (warmth / 100.0).clamp(-1.0, 1.0);
    let t = (tint / 100.0).clamp(-1.0, 1.0);
    let r = (1.0 + 0.28 * w + 0.10 * t).max(0.2);
    let g = (1.0 - 0.18 * t).max(0.2);
    let b = (1.0 - 0.28 * w + 0.10 * t).max(0.2);
    let norm = rec2020_luma([r, g, b]).max(1e-5);
    [r / norm, g / norm, b / norm]
}

pub fn kelvin_wb_gains(kelvin: f32, tint: f32) -> [f32; 3] {
    let k = kelvin.clamp(2000.0, 12000.0);
    let mired_ref = 1_000_000.0 / 5500.0;
    let mired = 1_000_000.0 / k;
    let warmth = ((mired_ref - mired) / 140.0).clamp(-1.0, 1.0) * 100.0;
    relative_wb_gains(warmth, tint)
}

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

pub fn linear_rec2020_to_display(
    rec2020: [f32; 3],
    scene_referred: bool,
    target: TargetColorSpace,
) -> [f32; 3] {
    let mapped_rec2020 = if scene_referred {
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

    [
        linear_to_srgb(linear_target[0]),
        linear_to_srgb(linear_target[1]),
        linear_to_srgb(linear_target[2]),
    ]
}

/// Convert display RGB `[0, 1]` to HSL `(h: 0..360, s: 0..1, l: 0..1)`.
#[inline]
pub fn rgb_to_hsl(rgb: [f32; 3]) -> [f32; 3] {
    let (r, g, b) = (rgb[0], rgb[1], rgb[2]);
    let max = r.max(g).max(b);
    let min = r.min(g).min(b);
    let l = 0.5 * (max + min);
    let d = max - min;
    if d < 1e-6 {
        return [0.0, 0.0, l];
    }
    let s = if l > 0.5 {
        d / (2.0 - max - min).max(1e-6)
    } else {
        d / (max + min).max(1e-6)
    };
    let mut h = if (max - r).abs() < 1e-6 {
        (g - b) / d + if g < b { 6.0 } else { 0.0 }
    } else if (max - g).abs() < 1e-6 {
        (b - r) / d + 2.0
    } else {
        (r - g) / d + 4.0
    };
    h *= 60.0;
    [h.rem_euclid(360.0), s.clamp(0.0, 1.0), l.clamp(0.0, 1.0)]
}

/// Convert HSL `(h: 0..360, s: 0..1, l: 0..1)` back to display RGB `[0, 1]`.
#[inline]
pub fn hsl_to_rgb(hsl: [f32; 3]) -> [f32; 3] {
    let (h, s, l) = (hsl[0].rem_euclid(360.0), hsl[1].clamp(0.0, 1.0), hsl[2].clamp(0.0, 1.0));
    if s < 1e-6 {
        return [l, l, l];
    }
    let q = if l < 0.5 {
        l * (1.0 + s)
    } else {
        l + s - l * s
    };
    let p = 2.0 * l - q;
    let hk = h / 360.0;
    let hue_to_rgb = |mut t: f32| -> f32 {
        if t < 0.0 {
            t += 1.0;
        }
        if t > 1.0 {
            t -= 1.0;
        }
        if t < 1.0 / 6.0 {
            p + (q - p) * 6.0 * t
        } else if t < 0.5 {
            q
        } else if t < 2.0 / 3.0 {
            p + (q - p) * (2.0 / 3.0 - t) * 6.0
        } else {
            p
        }
    };
    [
        hue_to_rgb(hk + 1.0 / 3.0),
        hue_to_rgb(hk),
        hue_to_rgb(hk - 1.0 / 3.0),
    ]
}

/// Band center angles (degrees) matching Lightroom / Pixelmator Pro 8-band HSL mixer.
const HSL_CENTERS: [f32; 8] = [0.0, 30.0, 60.0, 120.0, 180.0, 225.0, 280.0, 325.0];
const HSL_WIDTHS: [f32; 8] = [32.0, 32.0, 42.0, 56.0, 52.0, 54.0, 44.0, 38.0];

#[inline]
fn band_weight(h: f32, i: usize) -> f32 {
    let d = (h - HSL_CENTERS[i]).abs();
    let x = (1.0 - d.min(360.0 - d) / HSL_WIDTHS[i]).max(0.0);
    x * x * (3.0 - 2.0 * x)
}

/// Relative contribution at the mixer input. A grey patch has no target hue.
pub fn target_weights(rgb: [f32; 3]) -> Option<[f32; 8]> {
    let [h, s, l] = rgb_to_hsl(rgb);
    if s < 0.06 || !(0.02..=0.98).contains(&l) {
        return None;
    }
    mixer_weights(h)
}

/// Relative contribution of each band for a hue, including near-neutral colors.
pub fn mixer_weights(h: f32) -> Option<[f32; 8]> {
    let weights: [f32; 8] = std::array::from_fn(|i| band_weight(h, i));
    let total = weights.iter().sum::<f32>();
    (total > 0.0).then(|| weights.map(|w| w / total))
}

/// Apply smooth overlapping 8-band HSL shifts (`[hue, sat, lum]` in `-1..=1`) to display RGB.
#[inline]
pub fn apply_hsl_mixer(rgb: [f32; 3], bands: &[[f32; 3]; 8]) -> [f32; 3] {
    let [mut h, mut s, mut l] = rgb_to_hsl(rgb);
    if s < 1e-4 {
        return rgb;
    }
    let mut dh = 0.0f32;
    let mut ds = 0.0f32;
    let mut dl = 0.0f32;

    for (i, b) in bands.iter().enumerate() {
        if b[0].abs() < 1e-5 && b[1].abs() < 1e-5 && b[2].abs() < 1e-5 {
            continue;
        }
        let weight = band_weight(h, i);
        if weight > 0.0 {
            dh += b[0] * 35.0 * weight;
            ds += b[1] * weight;
            dl += b[2] * 0.35 * weight;
        }
    }

    h = (h + dh).rem_euclid(360.0);
    s = (s * (1.0 + ds)).clamp(0.0, 1.0);
    // Scale luminance shift by saturation so neutral whites/greys are never contaminated.
    l = (l + dl * s.sqrt() * (1.0 - (2.0 * l - 1.0).abs() * 0.6)).clamp(0.0, 1.0);
    hsl_to_rgb([h, s, l])
}

/// Apply 3-way Color Grading / Split Toning in display `[0, 1]` space.
/// Each wheel is `(hue_deg: 0..360, sat: 0..1)`, `balance` in `-1..=1`.
#[inline]
pub fn apply_color_grading(
    rgb: [f32; 3],
    shadows: [f32; 2],
    midtones: [f32; 2],
    highlights: [f32; 2],
    balance: f32,
) -> [f32; 3] {
    let luma = (0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]).clamp(0.0, 1.0);
    let pivot = (0.5 - balance * 0.25).clamp(0.15, 0.85);

    let sh_w = ((1.0 - luma / pivot).clamp(0.0, 1.0)).powi(2);
    let hi_w = (((luma - pivot) / (1.0 - pivot)).clamp(0.0, 1.0)).powi(2);
    let mid_w = (4.0 * luma * (1.0 - luma)).clamp(0.0, 1.0);

    let mut tint = [0.0f32; 3];
    for &(wheel, weight, gain) in &[
        (shadows, sh_w, 0.32f32),
        (midtones, mid_w, 0.22f32),
        (highlights, hi_w, 0.30f32),
    ] {
        if wheel[1] > 1e-4 && weight > 1e-4 {
            let tint_rgb = hsl_to_rgb([wheel[0], 1.0, 0.5]);
            let strength = wheel[1] * weight * gain;
            for k in 0..3 {
                tint[k] += (tint_rgb[k] - 0.5) * strength;
            }
        }
    }

    [
        (rgb[0] + tint[0]).clamp(0.0, 1.0),
        (rgb[1] + tint[1]).clamp(0.0, 1.0),
        (rgb[2] + tint[2]).clamp(0.0, 1.0),
    ]
}

pub fn srgb_to_xyz_d65(srgb: [f32; 3]) -> [f64; 3] {
    let lin = [
        srgb_to_linear(srgb[0]),
        srgb_to_linear(srgb[1]),
        srgb_to_linear(srgb[2]),
    ];
    linear_srgb_to_xyz_d65(lin)
}

#[inline]
pub fn linear_srgb_to_xyz_d65(lin: [f32; 3]) -> [f64; 3] {
    let xyz = mul3(&SRGB_TO_XYZ_D65, lin);
    [f64::from(xyz[0]), f64::from(xyz[1]), f64::from(xyz[2])]
}

pub fn xyz_d65_to_lab(xyz: [f64; 3]) -> [f64; 3] {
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
    let fx = f(xyz[0] / xn);
    let fy = f(xyz[1] / yn);
    let fz = f(xyz[2] / zn);

    let l = 116.0 * fy - 16.0;
    let a = 500.0 * (fx - fy);
    let b = 200.0 * (fy - fz);
    [l, a, b]
}

pub fn srgb_to_lab_d65(srgb: [f32; 3]) -> [f64; 3] {
    xyz_d65_to_lab(srgb_to_xyz_d65(srgb))
}

/// Convert display sRGB `[0, 1]` to Björn Ottosson's perceptual OKLab `[L, a, b]`.
#[inline]
pub fn srgb_to_oklab(srgb: [f32; 3]) -> [f64; 3] {
    linear_srgb_to_oklab(srgb.map(|v| srgb_to_linear(v.clamp(0.0, 1.0))))
}

/// Preserve negative and above-unity components when converting Display P3 via sRGB primaries.
#[inline]
pub fn linear_srgb_to_oklab(rgb: [f32; 3]) -> [f64; 3] {
    let [r, g, b] = rgb.map(f64::from);
    let l = (0.412_221_470_8 * r + 0.536_332_536_3 * g + 0.051_445_992_9 * b).cbrt();
    let m = (0.211_903_498_2 * r + 0.680_699_545_1 * g + 0.107_396_956_6 * b).cbrt();
    let s = (0.088_302_461_9 * r + 0.281_718_837_6 * g + 0.629_978_700_5 * b).cbrt();

    [
        0.210_454_255_3 * l + 0.793_617_785_0 * m - 0.004_072_046_8 * s,
        1.977_998_495_1 * l - 2.428_592_205_0 * m + 0.450_593_709_9 * s,
        0.025_904_037_1 * l + 0.782_771_766_2 * m - 0.808_675_766_0 * s,
    ]
}

/// Convert perceptual OKLab `[L, a, b]` back to clamped display sRGB `[0, 1]`.
#[inline]
pub fn oklab_to_srgb(lab: [f64; 3]) -> [f32; 3] {
    oklab_to_linear_srgb(lab).map(linear_to_srgb_exact)
}

/// Unclipped linear sRGB. Convert to destination primaries before applying the transfer curve.
#[inline]
pub fn oklab_to_linear_srgb(lab: [f64; 3]) -> [f32; 3] {
    let (big_l, a, b) = (lab[0], lab[1], lab[2]);
    let l_ = big_l + 0.396_337_777_4 * a + 0.215_803_757_3 * b;
    let m_ = big_l - 0.105_561_345_8 * a - 0.063_854_172_8 * b;
    let s_ = big_l - 0.089_484_177_5 * a - 1.291_485_548_0 * b;

    let l = l_ * l_ * l_;
    let m = m_ * m_ * m_;
    let s = s_ * s_ * s_;

    [
        (4.076_741_662_1 * l - 3.307_711_591_3 * m + 0.230_969_929_2 * s) as f32,
        (-1.268_438_004_6 * l + 2.609_757_401_1 * m - 0.341_319_396_5 * s) as f32,
        (-0.004_196_086_3 * l - 0.703_418_614_7 * m + 1.707_614_701_0 * s) as f32,
    ]
}

/// Perceptual chroma magnitude in OKLab (`hypot(a, b)`).
#[inline]
pub fn oklab_chroma(lab: [f64; 3]) -> f64 {
    lab[1].hypot(lab[2])
}

/// Approximate Correlated Color Temperature (Kelvin) from CIE XYZ via McCamy's cubic formula.
/// Returns `None` outside the valid photographic domain (`1500..=15000 K`).
pub fn approx_cct_from_xyz(xyz: [f64; 3]) -> Option<u32> {
    let sum = xyz[0] + xyz[1] + xyz[2];
    if !sum.is_finite() || sum <= 1e-9 {
        return None;
    }
    let x = xyz[0] / sum;
    let y = xyz[1] / sum;
    let denom = 0.1858 - y;
    if denom.abs() < 1e-6 {
        return None;
    }
    let n = (x - 0.3320) / denom;
    if !n.is_finite() || n.abs() > 0.55 {
        return None;
    }
    let cct = 449.0 * n * n * n + 3525.0 * n * n + 6823.3 * n + 5520.33;
    if !(1500.0..=15000.0).contains(&cct) {
        return None;
    }
    Some(cct.round() as u32)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fast_srgb_lut_matches_exact_oetf_within_5e5() {
        for i in 0..=1000 {
            let x = i as f32 / 1000.0;
            let fast = linear_to_srgb(x);
            let exact = linear_to_srgb_exact(x);
            assert!((fast - exact).abs() < 5e-5, "at {x}: fast={fast} exact={exact}");
        }
    }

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
                assert!((out[k] - s[k]).abs() < 2e-4, "mismatch for {s:?}: got {out:?}");
            }
        }
    }

    #[test]
    fn hsl_roundtrip_and_selective_blue_desaturation_work() {
        let sky = [0.2, 0.5, 0.9];
        let back = hsl_to_rgb(rgb_to_hsl(sky));
        for k in 0..3 {
            assert!((sky[k] - back[k]).abs() < 1e-4);
        }
        let mut bands = [[0.0f32; 3]; 8];
        bands[5][1] = -1.0; // Desaturate blue
        let muted = apply_hsl_mixer(sky, &bands);
        let spread_orig = sky[2] - sky[0];
        let spread_muted = muted[2] - muted[0];
        assert!(spread_muted < spread_orig * 0.3);
    }

    #[test]
    fn raw_display_transform_rolls_off_highlights_without_hard_clip_collapse() {
        let a = linear_rec2020_to_display([1.2, 1.2, 1.2], true, TargetColorSpace::Srgb);
        let b = linear_rec2020_to_display([3.0, 3.0, 3.0], true, TargetColorSpace::Srgb);
        assert!(b[0] > a[0]);
        assert!(b[0] <= 1.0);
    }

    #[test]
    fn oklab_roundtrip_and_mccamy_cct_match_references() {
        let samples = [
            [0.0, 0.0, 0.0],
            [0.5, 0.5, 0.5],
            [0.92, 0.42, 0.18],
            [0.14, 0.52, 0.84],
            [1.0, 1.0, 1.0],
        ];
        for s in samples {
            let lab = srgb_to_oklab(s);
            let back = oklab_to_srgb(lab);
            for k in 0..3 {
                assert!((s[k] - back[k]).abs() < 1e-4, "oklab mismatch for {s:?}: {back:?}");
            }
        }
        assert!(oklab_chroma(srgb_to_oklab([0.5, 0.5, 0.5])) < 1e-6);
        let d65_cct = approx_cct_from_xyz(srgb_to_xyz_d65([1.0, 1.0, 1.0])).unwrap();
        assert!((6450..=6560).contains(&d65_cct), "expected ~6504K, got {d65_cct}");
    }
}
