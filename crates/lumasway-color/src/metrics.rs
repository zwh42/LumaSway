//! Quantitative image quality metrics: CIEDE2000 Delta E, PSNR, and global SSIM.
//!
//! Used for ColorChecker calibration verification, CPU vs. GPU parity checks, and
//! MIT-Adobe FiveK / PPR10K benchmark evaluation.

use crate::spaces::srgb_to_lab_d65;
use std::f64::consts::PI;

/// Compute perceptual color difference CIEDE2000 (ΔE00) between two CIE L*a*b* colors.
pub fn ciede2000_lab(lab1: [f64; 3], lab2: [f64; 3]) -> f64 {
    let (l1, a1, b1) = (lab1[0], lab1[1], lab1[2]);
    let (l2, a2, b2) = (lab2[0], lab2[1], lab2[2]);

    let c1 = (a1 * a1 + b1 * b1).sqrt();
    let c2 = (a2 * a2 + b2 * b2).sqrt();
    let c_bar = 0.5 * (c1 + c2);
    let c_bar7 = c_bar.powi(7);
    let g = 0.5 * (1.0 - (c_bar7 / (c_bar7 + 25.0_f64.powi(7))).sqrt());

    let a1_p = (1.0 + g) * a1;
    let a2_p = (1.0 + g) * a2;
    let c1_p = (a1_p * a1_p + b1 * b1).sqrt();
    let c2_p = (a2_p * a2_p + b2 * b2).sqrt();

    let h_prime = |b: f64, ap: f64| -> f64 {
        if b.abs() < 1e-12 && ap.abs() < 1e-12 {
            0.0
        } else {
            let deg = b.atan2(ap).to_degrees();
            if deg < 0.0 { deg + 360.0 } else { deg }
        }
    };
    let h1_p = h_prime(b1, a1_p);
    let h2_p = h_prime(b2, a2_p);

    let dl_p = l2 - l1;
    let dc_p = c2_p - c1_p;

    let dh_p = if c1_p * c2_p == 0.0 {
        0.0
    } else {
        let diff = h2_p - h1_p;
        if diff.abs() <= 180.0 {
            diff
        } else if diff > 180.0 {
            diff - 360.0
        } else {
            diff + 360.0
        }
    };
    let d_big_h_p = 2.0 * (c1_p * c2_p).sqrt() * (dh_p * PI / 360.0).sin();

    let l_bar_p = 0.5 * (l1 + l2);
    let c_bar_p = 0.5 * (c1_p + c2_p);
    let h_bar_p = if c1_p * c2_p == 0.0 {
        h1_p + h2_p
    } else if (h1_p - h2_p).abs() <= 180.0 {
        0.5 * (h1_p + h2_p)
    } else if h1_p + h2_p < 360.0 {
        0.5 * (h1_p + h2_p + 360.0)
    } else {
        0.5 * (h1_p + h2_p - 360.0)
    };

    let t = 1.0
        - 0.17 * ((h_bar_p - 30.0).to_radians()).cos()
        + 0.24 * ((2.0 * h_bar_p).to_radians()).cos()
        + 0.32 * ((3.0 * h_bar_p + 6.0).to_radians()).cos()
        - 0.20 * ((4.0 * h_bar_p - 63.0).to_radians()).cos();

    let d_theta = 30.0 * (-(((h_bar_p - 275.0) / 25.0).powi(2))).exp();
    let c_bar_p7 = c_bar_p.powi(7);
    let r_c = 2.0 * (c_bar_p7 / (c_bar_p7 + 25.0_f64.powi(7))).sqrt();

    let l_term = (l_bar_p - 50.0).powi(2);
    let s_l = 1.0 + (0.015 * l_term) / (20.0 + l_term).sqrt();
    let s_c = 1.0 + 0.045 * c_bar_p;
    let s_h = 1.0 + 0.015 * c_bar_p * t;
    let r_t = -(2.0 * d_theta).to_radians().sin() * r_c;

    let dl = dl_p / s_l;
    let dc = dc_p / s_c;
    let dh = d_big_h_p / s_h;

    (dl * dl + dc * dc + dh * dh + r_t * dc * dh).max(0.0).sqrt()
}

/// Compute CIEDE2000 ΔE between two display sRGB `[0, 1]` pixels.
pub fn ciede2000_srgb(a: [f32; 3], b: [f32; 3]) -> f64 {
    ciede2000_lab(srgb_to_lab_d65(a), srgb_to_lab_d65(b))
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ImageQualityReport {
    pub mean_delta_e2000: f64,
    pub max_abs_channel_diff: f32,
    pub psnr_db: f64,
    pub ssim_luma: f64,
}

/// Compare two equal-length display sRGB `[0, 1]` images across ΔE00, max abs diff, PSNR, and SSIM.
pub fn compare_srgb_buffers(a: &[[f32; 3]], b: &[[f32; 3]]) -> Option<ImageQualityReport> {
    if a.is_empty() || a.len() != b.len() {
        return None;
    }
    let n = a.len() as f64;
    let mut sum_de = 0.0;
    let mut max_diff = 0.0_f32;
    let mut mse = 0.0_f64;

    let mut mean_a = 0.0_f64;
    let mut mean_b = 0.0_f64;
    let mut luma_a = Vec::with_capacity(a.len());
    let mut luma_b = Vec::with_capacity(b.len());

    for (&pa, &pb) in a.iter().zip(b.iter()) {
        sum_de += ciede2000_srgb(pa, pb);
        for k in 0..3 {
            let d = (pa[k] - pb[k]).abs();
            if d > max_diff {
                max_diff = d;
            }
            mse += f64::from(d) * f64::from(d);
        }
        let la = 0.2126 * f64::from(pa[0]) + 0.7152 * f64::from(pa[1]) + 0.0722 * f64::from(pa[2]);
        let lb = 0.2126 * f64::from(pb[0]) + 0.7152 * f64::from(pb[1]) + 0.0722 * f64::from(pb[2]);
        mean_a += la;
        mean_b += lb;
        luma_a.push(la);
        luma_b.push(lb);
    }

    mse /= n * 3.0;
    let psnr_db = if mse <= 1e-12 {
        f64::INFINITY
    } else {
        10.0 * (1.0 / mse).log10()
    };

    mean_a /= n;
    mean_b /= n;
    let mut var_a = 0.0_f64;
    let mut var_b = 0.0_f64;
    let mut cov = 0.0_f64;
    for (&la, &lb) in luma_a.iter().zip(luma_b.iter()) {
        let da = la - mean_a;
        let db = lb - mean_b;
        var_a += da * da;
        var_b += db * db;
        cov += da * db;
    }
    let denom_n = (n - 1.0).max(1.0);
    var_a /= denom_n;
    var_b /= denom_n;
    cov /= denom_n;

    let c1 = (0.01_f64).powi(2);
    let c2 = (0.03_f64).powi(2);
    let ssim_luma = ((2.0 * mean_a * mean_b + c1) * (2.0 * cov + c2))
        / ((mean_a * mean_a + mean_b * mean_b + c1) * (var_a + var_b + c2));

    Some(ImageQualityReport {
        mean_delta_e2000: sum_de / n,
        max_abs_channel_diff: max_diff,
        psnr_db,
        ssim_luma,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ciede2000_matches_sharma_reference_pair() {
        // Sharma, Wu, Dalal (2005) Table 1 pair #1: (50, 2.6772, -79.7751) vs (50, 0, -82.7485) -> 2.0425
        let de = ciede2000_lab([50.0, 2.6772, -79.7751], [50.0, 0.0, -82.7485]);
        assert!((de - 2.0425).abs() < 1e-3, "got {de}");
    }

    #[test]
    fn identical_buffers_report_zero_delta_and_unit_ssim() {
        let buf = vec![[0.2, 0.4, 0.6], [0.8, 0.5, 0.1], [0.1, 0.9, 0.3]];
        let report = compare_srgb_buffers(&buf, &buf).unwrap();
        assert!(report.mean_delta_e2000 < 1e-9);
        assert_eq!(report.max_abs_channel_diff, 0.0);
        assert!(report.psnr_db.is_infinite());
        assert!((report.ssim_luma - 1.0).abs() < 1e-9);
    }
}
