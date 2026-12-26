//! Copyright (c) 2026 ArtCraft Team and the craft-libs contributors.
//! Licensed under the Apache License, Version 2.0 (elected from MIT OR Apache-2.0).
//! Modified by LumaSway Contributors, 2026-12-06: added LumaSway v1 resource limits
//! (`MAX_LUT_3D_SIZE = 65`, `MAX_LUT_BYTES = 32 MiB`) via `parse_cube_checked` and
//! `apply_with_strength` with strict strength-0 bypass.
//! Modified by LumaSway Contributors, 2026-12-12: moved Cube parsing into a
//! bounded reader, added per-channel 1D sampling and format-specific readers.
//! Modified by LumaSway Contributors, 2026-12-21: locate irregular 3DL input
//! intervals before the existing trilinear interpolation.
//! Upstream: craft-libs@b2d2a1e948c43d95aa769d4f0a06fe6b869edc39/crates/develop/src/lut.rs.
//!
//! 3D LUT profiles: `.cube` files (the plain-text Cube LUT format: `LUT_3D_SIZE`, optional
//! `DOMAIN_MIN` / `DOMAIN_MAX`, then size³ "r g b" lines with red changing fastest), applied to
//! the display-encoded output colour and blended by the profile amount.

use std::collections::HashMap;
use std::sync::{Arc, OnceLock, RwLock};

pub const MAX_LUT_1D_SIZE: usize = 65_536;
pub const MAX_LUT_3D_SIZE: usize = 65;
pub const MAX_LUT_BYTES: usize = 32 * 1024 * 1024;

// Keep headroom for interpolation of signed values, including out-of-gamut entries.
pub(crate) fn parse_finite(s: &str) -> Option<f32> {
    s.parse::<f32>().ok().filter(|v| v.abs() <= f32::MAX / 4.0)
}

/// Display lookup. A 1D table has exactly `size` RGB entries, a 3D table has
/// `size³`. Keeping 1D entries at their original resolution avoids baking a
/// high-precision curve into a coarse cube. Both kinds use the same render API.
#[derive(Clone, Debug, PartialEq)]
pub struct Lut3d {
    pub size: usize,
    pub data: Vec<[f32; 3]>,
    pub domain_min: [f32; 3],
    pub domain_max: [f32; 3],
    pub title: Option<String>,
    /// Strictly increasing normalized 3DL knots, shared by all three axes.
    /// None retains the original uniform sampling path.
    pub input_mesh: Option<Box<[f32]>>,
}

impl Lut3d {
    /// Parse a Cube LUT with the upstream 3D size limit.
    pub fn parse_cube(text: &str) -> Result<Lut3d, String> {
        crate::cube::parse_cube(text, 256)
    }

    /// Check the file and grid limits before allocating the table.
    pub fn parse_cube_checked(text: &str) -> Result<Lut3d, String> {
        crate::cube::parse_cube(Self::checked_text(text)?, MAX_LUT_3D_SIZE)
    }

    pub fn parse_3dl_checked(text: &str) -> Result<Lut3d, String> {
        crate::three_dl::parse_3dl(Self::checked_text(text)?)
    }

    pub fn parse_csp_checked(text: &str) -> Result<Lut3d, String> {
        crate::csp::parse_csp(Self::checked_text(text)?)
    }

    fn checked_text(text: &str) -> Result<&str, String> {
        if text.len() > MAX_LUT_BYTES {
            return Err(format!("LUT file exceeds maximum size of {MAX_LUT_BYTES} bytes"));
        }
        Ok(text.trim_start_matches('\u{feff}'))
    }

    pub fn is_1d(&self) -> bool {
        self.data.len() == self.size
    }

    /// Per-channel linear or trilinear interpolation.
    pub fn apply(&self, c: [f32; 3]) -> [f32; 3] {
        let n = self.size;
        let s = (n - 1) as f32;
        let mut idx = [0usize; 3];
        let mut frac = [0.0f32; 3];
        for k in 0..3 {
            let span = self.domain_max[k] - self.domain_min[k];
            let u = ((c[k] - self.domain_min[k]) / span).clamp(0.0, 1.0);
            if let Some(mesh) = &self.input_mesh {
                let hi = mesh.partition_point(|&knot| knot <= u).clamp(1, n - 1);
                idx[k] = hi - 1;
                frac[k] = (u - mesh[hi - 1]) / (mesh[hi] - mesh[hi - 1]);
            } else {
                let x = u * s;
                let i = (x.floor() as usize).min(n - 2);
                idx[k] = i;
                frac[k] = x - i as f32;
            }
        }
        if self.is_1d() {
            return std::array::from_fn(|k| {
                let i = idx[k];
                let lo = self.data[i][k];
                lo + (self.data[i + 1][k] - lo) * frac[k]
            });
        }
        let at = |r: usize, g: usize, b: usize| self.data[r + n * (g + n * b)];
        let lerp = |a: [f32; 3], b: [f32; 3], t: f32| [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
        let (r, g, b) = (idx[0], idx[1], idx[2]);
        let c00 = lerp(at(r, g, b), at(r + 1, g, b), frac[0]);
        let c10 = lerp(at(r, g + 1, b), at(r + 1, g + 1, b), frac[0]);
        let c01 = lerp(at(r, g, b + 1), at(r + 1, g, b + 1), frac[0]);
        let c11 = lerp(at(r, g + 1, b + 1), at(r + 1, g + 1, b + 1), frac[0]);
        lerp(lerp(c00, c10, frac[1]), lerp(c01, c11, frac[1]), frac[2])
    }

    /// Apply the LUT blended by `strength` in `[0, 1]`. Strength 0 strictly bypasses.
    pub fn apply_with_strength(&self, c: [f32; 3], strength: f32) -> [f32; 3] {
        let s = strength.clamp(0.0, 1.0);
        if s == 0.0 {
            return c;
        }
        let mapped = self.apply(c);
        if s == 1.0 {
            return mapped;
        }
        [
            c[0] + (mapped[0] - c[0]) * s,
            c[1] + (mapped[1] - c[1]) * s,
            c[2] + (mapped[2] - c[2]) * s,
        ]
    }
}

fn registry() -> &'static RwLock<HashMap<String, Arc<Lut3d>>> {
    static R: OnceLock<RwLock<HashMap<String, Arc<Lut3d>>>> = OnceLock::new();
    R.get_or_init(Default::default)
}

/// Make a LUT available to renders under profile id `id` (`lut:…`).
pub fn register(id: &str, lut: Lut3d) {
    registry().write().unwrap_or_else(|e| e.into_inner()).insert(id.to_string(), Arc::new(lut));
}

/// The LUT registered for profile `id`.
pub fn get(id: &str) -> Option<Arc<Lut3d>> {
    if !id.starts_with("lut:") {
        return None;
    }
    registry().read().unwrap_or_else(|e| e.into_inner()).get(id).cloned()
}

/// Forget a LUT profile.
pub fn unregister(id: &str) {
    registry().write().unwrap_or_else(|e| e.into_inner()).remove(id);
}

/// Profile ids that render with a LUT.
pub fn is_lut_profile(id: &str) -> bool {
    id.starts_with("lut:")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cube(f: impl Fn([f32; 3]) -> [f32; 3], n: usize) -> String {
        let mut s = format!("TITLE \"test\"\nLUT_3D_SIZE {n}\n");
        for b in 0..n {
            for g in 0..n {
                for r in 0..n {
                    let c = f([r as f32 / (n - 1) as f32, g as f32 / (n - 1) as f32, b as f32 / (n - 1) as f32]);
                    s.push_str(&format!("{} {} {}\n", c[0], c[1], c[2]));
                }
            }
        }
        s
    }

    #[test]
    fn identity_and_swap() {
        let id = Lut3d::parse_cube(&cube(|c| c, 17)).unwrap();
        assert_eq!(id.title.as_deref(), Some("test"));
        let v = id.apply([0.2, 0.55, 0.9]);
        assert!(v.iter().zip([0.2, 0.55, 0.9]).all(|(a, b)| (a - b).abs() < 1e-5), "{v:?}");
        let swap = Lut3d::parse_cube(&cube(|c| [c[2], c[1], c[0]], 9)).unwrap();
        let v = swap.apply([0.1, 0.5, 0.8]);
        assert!((v[0] - 0.8).abs() < 1e-5 && (v[2] - 0.1).abs() < 1e-5, "{v:?}");
        assert!(Lut3d::parse_cube("LUT_1D_SIZE 4\n0 0 0").is_err());
        assert!(Lut3d::parse_cube("LUT_3D_SIZE 2\n0 0 0\n").is_err(), "too few entries");
    }

    #[test]
    fn non_finite_entries_rejected() {
        let bad_line = |body: &str| {
            let e = Lut3d::parse_cube(body).expect_err(body);
            assert!(e.starts_with("bad line"), "{e}");
        };
        bad_line(&format!("LUT_3D_SIZE 2\n{}", "-inf inf nan\n".repeat(8)));
        bad_line(&format!("LUT_3D_SIZE 2\n{}", "1e39 0 0\n".repeat(8)));
        bad_line(&format!("LUT_3D_SIZE 2\n-inf 0 0\n{}", "0 0 0\n".repeat(7)));
        bad_line(&format!("LUT_3D_SIZE 2\nnan 0 0\n{}", "0 0 0\n".repeat(8)));
        bad_line(&format!("LUT_3D_SIZE 2\ninf 0 0\n{}", "0 0 0\n".repeat(8)));
        let ok = cube(|c| c, 2);
        assert!(Lut3d::parse_cube(&ok).is_ok());
        assert!(Lut3d::parse_cube(&format!("DOMAIN_MIN nan 0 0\n{ok}")).is_err());
        assert!(Lut3d::parse_cube(&format!("DOMAIN_MAX inf 1 1\n{ok}")).is_err());
    }
}
