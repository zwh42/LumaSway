//! Deterministic creative effects. The diffusion field is computed before
//! display conversion. Only the final monochrome mixer uses display RGB.
use lumasway_color::{rec2020_luma, rgb_to_hsl, spaces::mixer_weights};
use lumasway_contract::film::Film;
use rayon::prelude::*;

// Sliding box filter. Double accumulation avoids drifting values on long rows.
fn smooth(source: &[f32], target: &mut [f32], width: usize, radius: usize) {
    let height = source.len() / width;
    target
        .par_chunks_mut(height)
        .enumerate()
        .for_each(|(x, dst)| {
            let mut sum = 0.0f64;
            for i in 0..radius.min(height) {
                sum += source[i * width + x] as f64;
            }
            for (y, out) in dst.iter_mut().enumerate() {
                if y + radius < height {
                    sum += source[(y + radius) * width + x] as f64;
                }
                if y > radius {
                    sum -= source[(y - radius - 1) * width + x] as f64;
                }
                let count = (y + radius + 1).min(height) - y.saturating_sub(radius);
                *out = (sum / count as f64) as f32;
            }
        });
}

pub(super) fn diffuse(pixels: &mut [[f32; 3]], w: usize, film: Film) {
    if pixels.is_empty() || film.bloom == 0. && film.halation == 0. {
        return;
    }
    let h = pixels.len() / w;
    let strength = (film.bloom / 100.) as f32;
    let warm = (film.halation / 100.) as f32;
    let radius = ((w.max(h) as f32 * 0.004).round() as usize).max(1);
    let bright = |p| ((rec2020_luma(p) - 0.45) / 0.55).clamp(0., 1.).powi(2);
    let mut field: Vec<_> = pixels.par_iter().map(|p| bright(*p)).collect();
    let mut tmp = vec![0.; field.len()];
    for r in [radius, (radius / 2).max(1)] {
        smooth(&field, &mut tmp, w, r);
        smooth(&tmp, &mut field, h, r);
    }
    pixels.par_iter_mut().zip(field).for_each(|(p, glow)| {
        let edge = (glow - bright(*p)).max(0.);
        for (c, tint) in p.iter_mut().zip([0.34, 0.075, 0.015]) {
            *c += edge * (strength * 0.28 + warm * tint);
        }
    });
}

pub(super) fn monochrome(c: [f32; 3], film: &Film) -> [f32; 3] {
    if film.mono <= 0. {
        return c;
    }
    let y = 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
    let [hue, saturation, _] = rgb_to_hsl(c);
    let mix = mixer_weights(hue).map_or(0., |weights| {
        weights
            .iter()
            .zip(film.bands)
            .map(|(w, b)| w * b as f32 / 100.)
            .sum::<f32>()
    });
    let gray = (y + mix * saturation * y * (1. - y) * 1.6).clamp(0., 1.);
    if film.mono >= 100. {
        return [gray; 3];
    }
    c.map(|channel| channel + (gray - channel) * film.mono as f32 / 100.)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn diffusion_spreads_highlights_and_preserves_flat_fields() {
        let mut film = Film {
            halation: 100.,
            ..Film::default()
        };
        let mut p = vec![[0.8; 3]; 121];
        diffuse(&mut p, 11, film);
        assert!(p.iter().all(|v| *v == [0.8; 3]));
        p.fill([0.; 3]);
        p[60] = [1.; 3];
        diffuse(&mut p, 11, film);
        assert!(p[61][0] > p[61][1] && p[61][1] > p[61][2] && p[61][2] > 0.);
        assert_eq!(p[0], [0.; 3]);
        film.mono = 100.;
        film.bands[0] = 100.;
        let m = monochrome([1., 0., 0.], &film);
        assert!(m[0] > 0.2126);
        assert_eq!(m, [m[0]; 3]);
        assert_eq!(monochrome([0.5; 3], &film), [0.5; 3]);
    }
}
