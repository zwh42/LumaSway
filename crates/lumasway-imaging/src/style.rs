//! Display-referred measurements. No semantic labels or focus predictions.
use crate::RenderedImage;
use lumasway_color::srgb_to_oklab;
use serde::Serialize;

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Detail {
    pub shadows: Option<f64>,
    pub highlights: Option<f64>,
    pub inside: Option<f64>,
    pub outside: Option<f64>,
}
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Measure {
    pub median: f64,
    pub spread: f64,
    pub chroma: f64,
    pub warm: f64,
    pub cool: f64,
    pub white: f64,
    pub black: f64,
    pub saturated: f64,
    pub detail: Detail,
}
#[derive(Default, Clone, Copy)]
struct Region {
    weight: f64,
    sum: f64,
}
impl Region {
    fn add(&mut self, weight: f64, value: f64) {
        self.weight += weight;
        self.sum += weight * value;
    }
    fn mean(self) -> Option<f64> {
        if self.weight >= 16. {
            Some(self.sum / self.weight)
        } else {
            None
        }
    }
}

/// Only pass a mask registered to this exact display frame, never a source-space
/// mask after cropping, lens correction or framing.
pub fn measure(frame: &RenderedImage, mask: Option<&[u8]>) -> Result<Measure, String> {
    let (w, h) = (frame.width as usize, frame.height as usize);
    let n = frame.pixels.len();
    if w.min(h) < 8 || w.checked_mul(h) != Some(n) || mask.is_some_and(|m| m.len() != n) {
        return Err("Style review needs an aligned image at least 8 × 8".into());
    }
    let mut luma = Vec::with_capacity(n);
    let mut hist = [0usize; 1024];
    let (mut chroma, mut warm, mut cool, mut white, mut black, mut saturated) =
        (0., 0., 0., 0., 0., 0.);
    for &[r, g, b] in &frame.pixels {
        let y = crate::display_luma([r, g, b]) as f64;
        let [_, a, t] = srgb_to_oklab([r, g, b]);
        chroma += a.hypot(t);
        if t > 0.03 {
            warm += 1.
        } else if t < -0.03 {
            cool += 1.
        }
        if y > 0.97 {
            white += 1.
        } else if y < 0.02 {
            black += 1.
        }
        let max = r.max(g).max(b);
        if max > 0.35 && r.min(g).min(b) < max * 0.15 {
            saturated += 1.
        }
        hist[(y * 1023.).round() as usize] += 1;
        luma.push(y);
    }
    let count = n as f64;
    let q = |fraction: f64| {
        let mut sum = 0;
        hist.iter()
            .position(|&v| {
                sum += v;
                sum as f64 >= count * fraction
            })
            .unwrap_or(1023) as f64
            / 1023.
    };
    let [mut shadows, mut highlights, mut inside, mut outside] = [Region::default(); 4];
    // Compare adjacent 3x3 means instead of individual noisy pixels.
    let mut smooth = vec![0.; n];
    for y in 1..h - 1 {
        for x in 1..w - 1 {
            let i = y * w + x;
            smooth[i] = [i - w, i, i + w]
                .iter()
                .map(|&k| luma[k - 1] + luma[k] + luma[k + 1])
                .sum::<f64>()
                / 9.;
        }
    }
    for y in 2..h - 2 {
        for x in 2..w - 2 {
            let i = y * w + x;
            let energy = (smooth[i - 1] - smooth[i + 1]).hypot(smooth[i - w] - smooth[i + w]) * 0.5;
            if smooth[i] < 0.3 {
                shadows.add(1., energy)
            }
            if smooth[i] > 0.7 {
                highlights.add(1., energy)
            }
            if let Some(m) = mask {
                let a = m[i] as f64 / 255.;
                inside.add(a, energy);
                outside.add(1. - a, energy)
            }
        }
    }
    Ok(Measure {
        median: q(0.5),
        spread: q(0.95) - q(0.05),
        chroma: chroma / count,
        warm: warm / count,
        cool: cool / count,
        white: white / count,
        black: black / count,
        saturated: saturated / count,
        detail: Detail {
            shadows: shadows.mean(),
            highlights: highlights.mean(),
            inside: inside.mean(),
            outside: outside.mean(),
        },
    })
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MaskQuality {
    pub coverage: f64,
    pub ambiguous: f64,
    pub skip: Option<&'static str>,
}
/// Suitability for automatic use only. Uncertain coverage is not model confidence.
pub fn mask_quality(bytes: &[u8]) -> Result<MaskQuality, String> {
    if bytes.is_empty() {
        return Err("Empty selection".into());
    }
    let n = bytes.len() as f64;
    let coverage = bytes.iter().map(|&x| x as f64).sum::<f64>() / (255. * n);
    let ambiguous = bytes.iter().filter(|&&v| (64..=191).contains(&v)).count() as f64 / n;
    let skip = if coverage < 0.005 {
        Some("tooSmall")
    } else if coverage > 0.97 {
        Some("tooLarge")
    } else if ambiguous > 0.35 {
        Some("uncertain")
    } else {
        None
    };
    Ok(MaskQuality {
        coverage,
        ambiguous,
        skip,
    })
}

pub fn reference(path: &std::path::Path) -> Result<RenderedImage, String> {
    use crate::{
        RenderOptions,
        learn_look::{linear_samples, read_reference},
        photo_analysis::analysis_input,
        render_cpu,
    };
    let (image, profile) = read_reference(path, false)?;
    let input = linear_samples(image, profile.as_deref(), false)?;
    render_cpu(
        &analysis_input(&input),
        &Default::default(),
        None,
        RenderOptions {
            max_edge: Some(512),
            ..Default::default()
        },
    )
    .map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn region_mean_requires_sixteen_effective_pixels() {
        let mut region = Region::default();
        assert_eq!(region.mean(), None);
        region.add(15.5, 0.25);
        assert_eq!(region.mean(), None);
        region.add(0.5, 0.75);
        assert_eq!(region.mean(), Some(4.25 / 16.));
    }

    #[test]
    fn masks_and_region_evidence() {
        for (v, s) in [(0, "tooSmall"), (255, "tooLarge"), (128, "uncertain")] {
            assert_eq!(mask_quality(&[v; 100]).unwrap().skip, Some(s));
        }
        let mut mask = vec![0; 1024];
        mask[..512].fill(255);
        assert!(mask_quality(&mask).unwrap().skip.is_none());
        let frame = RenderedImage {
            width: 32,
            height: 32,
            target_color_space: lumasway_color::TargetColorSpace::Srgb,
            pixels: (0..1024)
                .map(|i| [if i < 512 && i % 8 < 4 { 0.25 } else { 0.05 }; 3])
                .collect(),
        };
        let m = measure(&frame, Some(&mask)).unwrap();
        assert!(m.detail.inside.unwrap() > m.detail.outside.unwrap());
        assert!(m.detail.shadows.is_some() && m.detail.highlights.is_none());
        assert!(measure(&frame, None).unwrap().detail.inside.is_none());
    }
}
