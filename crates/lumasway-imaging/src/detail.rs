//! Stage B. Both backends sample the same immutable luminance plane.
use super::{ImagingError, check_cancelled, rec2020_luma};
use rayon::prelude::*;

#[cfg(target_os = "macos")]
mod gpu;

#[derive(Clone, Copy)]
pub(super) struct Detail {
    edge: f32,
    fine: f32,
    clarity: f32,
    denoise: bool,
}

impl Detail {
    pub(super) fn new(sharpness: f32, texture: f32, denoise: f32, clarity: f32) -> Self {
        let edge = sharpness * 1.15 + texture * 0.75;
        Self {
            edge,
            fine: edge - denoise * 0.55,
            clarity: clarity * 0.55,
            denoise: denoise > 1e-5,
        }
    }

    pub(super) fn apply(
        self,
        w: usize,
        pixels: &mut [[f32; 3]],
        cancelled: &dyn Fn() -> bool,
    ) -> Result<(), ImagingError> {
        let lumas: Vec<f32> = pixels.par_iter().map(|&p| rec2020_luma(p)).collect();
        check_cancelled(cancelled)?;
        // Completed tiles are never reprocessed on fallback. Adjacent rows are
        // read from the original luminances, including across tile boundaries.
        #[cfg(target_os = "macos")]
        let completed =
            if std::env::var_os("LUMASWAY_GPU").as_deref() == Some(std::ffi::OsStr::new("1")) {
                gpu::apply(self, w, &lumas, pixels, cancelled)?
            } else {
                0
            };
        #[cfg(not(target_os = "macos"))]
        let completed = 0;
        if completed < pixels.len() / w {
            self.cpu(w, &lumas, pixels, completed);
        }
        Ok(())
    }

    fn cpu(self, w: usize, lumas: &[f32], linear_buf: &mut [[f32; 3]], completed: usize) {
        let h = linear_buf.len() / w;
        linear_buf
            .par_chunks_mut(w)
            .enumerate()
            .skip(completed)
            .for_each(|(y, row)| {
                for (x, px) in row.iter_mut().enumerate() {
                    let scale = self.scale(w, h, lumas, x, y);
                    px[0] *= scale;
                    px[1] *= scale;
                    px[2] *= scale;
                }
            });
    }

    #[inline]
    fn scale(self, w: usize, h: usize, lumas: &[f32], x: usize, y: usize) -> f32 {
        let y0 = y.saturating_sub(1);
        let y1 = (y + 1).min(h - 1);
        let cy0 = y.saturating_sub(3);
        let cy1 = (y + 3).min(h - 1);
        let center = lumas[y * w + x];
        if center <= 1e-6 {
            return 1.0;
        }
        let x0 = x.saturating_sub(1);
        let x1 = (x + 1).min(w - 1);
        let blur3 = (lumas[y0 * w + x0]
            + lumas[y0 * w + x]
            + lumas[y0 * w + x1]
            + lumas[y * w + x0]
            + center
            + lumas[y * w + x1]
            + lumas[y1 * w + x0]
            + lumas[y1 * w + x]
            + lumas[y1 * w + x1])
            * (1.0 / 9.0);

        let mut delta = 0.0_f32;
        if self.fine.abs() > 1e-5 {
            let diff = center - blur3;
            // Edge-preserving threshold for denoise so edges stay sharp.
            if self.denoise && diff.abs() > 0.08 {
                delta += diff * self.edge;
            } else {
                delta += diff * self.fine;
            }
        }
        if self.clarity.abs() > 1e-5 {
            let cx0 = x.saturating_sub(3);
            let cx1 = (x + 3).min(w - 1);
            let blur_wide = (lumas[cy0 * w + cx0]
                + lumas[cy0 * w + cx1]
                + lumas[cy1 * w + cx0]
                + lumas[cy1 * w + cx1]
                + blur3)
                * 0.2;
            // Midtone mask keeps clarity from crushing deep shadows or blowing highlights.
            let mid_mask = (4.0 * center.min(1.0) * (1.0 - center.min(1.0))).max(0.15);
            delta += (center - blur_wide) * self.clarity * mid_mask;
        }

        let new_luma = (center + delta).max(0.0);

        (new_luma / center).clamp(0.0, 4.0)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture(width: usize, height: usize) -> (Vec<[f32; 3]>, Vec<f32>) {
        let pixels: Vec<_> = (0..width * height)
            .map(|i| {
                if i % 23 == 0 {
                    return [0.0; 3];
                }
                let x = (i % width) as f32 / width as f32;
                let y = (i / width) as f32 / height as f32;
                [x * 0.1, y * 1.7, ((37 * i) % 255) as f32 / 255.0]
            })
            .collect();
        let lumas = pixels.iter().copied().map(rec2020_luma).collect();
        (pixels, lumas)
    }

    #[test]
    fn cpu_fallback_does_not_repeat_completed_rows() {
        let detail = Detail::new(0.9, -0.1, 0.3, 0.6);
        let (mut actual, lumas) = fixture(29, 19);
        let mut expected = actual.clone();
        detail.cpu(29, &lumas, &mut expected, 0);
        actual[..29 * 8].copy_from_slice(&expected[..29 * 8]);
        detail.cpu(29, &lumas, &mut actual, 8);
        assert_eq!(actual, expected);
        assert!(matches!(
            detail.apply(29, &mut actual, &|| true),
            Err(ImagingError::Cancelled)
        ));
    }

    #[cfg(target_os = "macos")]
    #[test]
    #[ignore = "requires a real Metal adapter, cannot silently pass on CPU"]
    fn metal_detail_matches_cpu() {
        use lumasway_color::{TargetColorSpace, linear_rec2020_to_display};
        for (w, h, detail) in [
            (3, 3, Detail::new(1.0, -1.0, 0.5, -1.0)),
            (77, 63, Detail::new(0.0, 0.0, 0.0, 1.0)),
            (257, 129, Detail::new(0.0, 0.0, 1.0, 0.0)),
            // Two strips including the halo. Dimensions intentionally not aligned to 8.
            (4099, 1031, Detail::new(0.75, 0.5, 0.8, 0.47)),
        ] {
            let (mut actual, lumas) = fixture(w, h);
            let mut expected = actual.clone();
            detail.cpu(w, &lumas, &mut expected, 0);
            assert_eq!(
                gpu::apply(detail, w, &lumas, &mut actual, &|| false).unwrap(),
                h
            );
            let display = |px| linear_rec2020_to_display(px, false, TargetColorSpace::Srgb);
            let max_error = expected
                .par_iter()
                .zip(&actual)
                .map(|(&a, &b)| {
                    let (a, b) = (display(a), display(b));
                    let mut max = 0f32;
                    for channel in 0..3 {
                        assert!(b[channel].is_finite());
                        max = max.max((a[channel] - b[channel]).abs());
                    }
                    max
                })
                .reduce(|| 0.0, f32::max);
            eprintln!("Metal detail {w}×{h}: max sRGB error {max_error:.8}");
            assert!(max_error <= 0.002);
        }
    }
}
