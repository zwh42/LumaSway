//! Manual optical correction in oriented source coordinates. Keep sensor falloff
//! in linear light, then combine the projective and radial maps in one resample.
use lumasway_contract::LensCorrections;
use rayon::prelude::*;

#[derive(Clone, Copy)]
pub(crate) struct Frame {
    cx: f32,
    cy: f32,
    inv_radius_sq: f32,
    width: usize,
}

impl Frame {
    pub(crate) fn new(width: u32, height: u32) -> Self {
        let cx = width.saturating_sub(1) as f32 * 0.5;
        let cy = height.saturating_sub(1) as f32 * 0.5;
        Self {
            cx,
            cy,
            inv_radius_sq: 1.0 / (cx * cx + cy * cy).max(0.25),
            width: width as usize,
        }
    }

    #[inline]
    pub(crate) fn compensate(self, index: usize, px: [f32; 3], ev: f32) -> [f32; 3] {
        if ev == 0.0 {
            return px;
        }
        let x = (index % self.width) as f32 - self.cx;
        let y = (index / self.width) as f32 - self.cy;
        let gain = (ev * (x * x + y * y) * self.inv_radius_sq).exp2();
        px.map(|c| c * gain)
    }

    pub(crate) fn warp(self, pixels: Vec<[f32; 3]>, lens: LensCorrections) -> Vec<[f32; 3]> {
        if pixels.is_empty()
            || (lens.horizontal == 0.0 && lens.vertical == 0.0 && lens.distortion == 0.0)
        {
            return pixels;
        }
        let w = self.width;
        let h = pixels.len() / w;
        // Positive controls correct barrel distortion by sampling nearer the center.
        let k = -lens.distortion.clamp(-100.0, 100.0) as f32 * 0.0025;
        let px = lens.horizontal.clamp(-100.0, 100.0) as f32 * 0.003;
        let py = lens.vertical.clamp(-100.0, 100.0) as f32 * 0.003;
        // The denominator stays >= 1. Positive k is normalized at the corners.
        // For k >= -0.25, the radial derivative 1 + 3*k*r² is strictly positive.
        let offset = 1.0 + px.abs() + py.abs();
        let inv_fit = 1.0 / (1.0 + k.max(0.0));
        let dx = px / self.cx.max(0.5);
        let dy = py / self.cy.max(0.5);
        let mut out = vec![[0.0; 3]; pixels.len()];
        out.par_chunks_mut(w).enumerate().for_each(|(y, row)| {
            let v = y as f32 - self.cy;
            for (x, dst) in row.iter_mut().enumerate() {
                let u = x as f32 - self.cx;
                let denominator = offset + u * dx + v * dy;
                let r2 = (u * u + v * v) * self.inv_radius_sq / (denominator * denominator);
                let scale = (1.0 + k * r2) * inv_fit / denominator;
                let sx = (self.cx + u * scale).clamp(0.0, (w - 1) as f32);
                let sy = (self.cy + v * scale).clamp(0.0, (h - 1) as f32);
                let x0 = sx as usize;
                let y0 = sy as usize;
                let x1 = (x0 + 1).min(w - 1);
                let y1 = (y0 + 1).min(h - 1);
                let tx = sx - x0 as f32;
                let ty = sy - y0 as f32;
                *dst = std::array::from_fn(|c| {
                    let sample = |row: usize| {
                        let a = pixels[row * w + x0][c];
                        a + (pixels[row * w + x1][c] - a) * tx
                    };
                    let top = sample(y0);
                    top + (sample(y1) - top) * ty
                });
            }
        });
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn corner_compensation_is_linear_symmetric_and_independent_of_aspect() {
        let frame = Frame::new(5, 3);
        let sample = [0.25, 0.5, 1.0];
        for i in [0, 4, 10, 14] {
            assert_eq!(frame.compensate(i, sample, 1.0), [0.5, 1.0, 2.0]);
        }
        assert_eq!(frame.compensate(7, sample, 2.0), sample);
    }

    #[test]
    fn combined_map_keeps_centers_fixed_and_stays_inside_the_source() {
        for (w, h) in [(1, 1), (1, 7), (9, 1), (15, 9), (9, 15)] {
            let frame = Frame::new(w, h);
            let pixels: Vec<_> = (0..w * h)
                .map(|i| [(i % w) as f32, (i / w) as f32, 1.0])
                .collect();
            assert_eq!(
                frame.warp(pixels.clone(), LensCorrections::default()),
                pixels
            );
            for distortion in [-100.0, 100.0] {
                let result = frame.warp(
                    pixels.clone(),
                    LensCorrections {
                        horizontal: 100.0,
                        vertical: -100.0,
                        distortion,
                        ..Default::default()
                    },
                );
                assert_eq!(result[pixels.len() / 2], pixels[pixels.len() / 2]);
                assert!(result.iter().all(|&[x, y, c]| (0.0..w as f32).contains(&x)
                    && (0.0..h as f32).contains(&y)
                    && c == 1.0));
            }
        }
    }

    #[test]
    fn vertical_perspective_scales_top_and_bottom_differently() {
        let pixels = (0..25).map(|i| [(i % 5) as f32; 3]).collect();
        let result = Frame::new(5, 5).warp(
            pixels,
            LensCorrections {
                vertical: 100.0,
                ..Default::default()
            },
        );
        assert!((result[4][0] - 4.0).abs() < 1e-5);
        assert!((result[24][0] - 3.25).abs() < 1e-5);
    }
}
