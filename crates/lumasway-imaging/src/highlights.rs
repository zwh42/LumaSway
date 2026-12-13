//! The floating export branch retains scene peaks before any SDR clamping.
//! A common RGB gain carries headroom through bounded grading tools.
use lumasway_color::{
    TargetColorSpace, linear_rec2020_to_display, linear_to_srgb_exact, rec2020_to_linear_p3,
    rec2020_to_linear_srgb, srgb_to_linear,
};

#[derive(Clone, Copy)]
pub(super) struct DisplayTransform {
    pub target: TargetColorSpace,
    pub scene: bool,
    pub extended: bool,
    pub rolloff: f32,
}

impl DisplayTransform {
    #[inline]
    pub fn prepare(self, pixel: [f32; 3]) -> ([f32; 3], f32) {
        if !self.extended && self.rolloff == 0.0 {
            return (
                linear_rec2020_to_display(pixel, self.scene, self.target),
                1.0,
            );
        }
        let linear = match self.target {
            TargetColorSpace::Srgb => rec2020_to_linear_srgb(pixel),
            TargetColorSpace::DisplayP3 => rec2020_to_linear_p3(pixel),
        };
        let peak = linear.into_iter().fold(0.0, f32::max);
        if self.extended {
            // Preserve all values above diffuse white when off. At full roll-off
            // the asymptotic ceiling is four stops above diffuse white.
            let white = peak.max(1.0);
            let excess = white - 1.0;
            let gain = 1.0 + excess / (1.0 + self.rolloff * excess / 15.0);
            return (linear.map(|v| linear_to_srgb_exact(v / white)), gain);
        }

        // Shared peak scaling preserves positive channel ratios and avoids
        // changing neutral mid-grey. The derivative at the knee is one.
        let knee = 0.45;
        let scale = if peak <= knee {
            1.0
        } else {
            (knee + (peak - knee) / (1.0 + (peak - knee) / (1.0 - knee))) / peak
        };
        let soft = linear.map(|v| linear_to_srgb_exact(v * scale));
        if self.rolloff >= 1.0 {
            return (soft, 1.0);
        }
        let base = linear_rec2020_to_display(pixel, self.scene, self.target);
        (
            std::array::from_fn(|i| base[i] + (soft[i] - base[i]) * self.rolloff),
            1.0,
        )
    }

    #[inline]
    pub fn finish(self, graded: [f32; 3], gain: f32) -> [f32; 3] {
        let c = graded.map(|v| v.clamp(0.0, 1.0));
        if self.extended {
            c.map(|v| srgb_to_linear(v) * gain)
        } else {
            c
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        DecodedImage, EditRecipe, ExportFormat, ExportOptions, InputClassification, RenderOptions,
        decode_file, render_and_export,
    };
    use tiff::decoder::{Decoder, DecodingResult};

    #[test]
    fn shoulder_preserves_midgrey_and_distinguishes_six_stops_above_white() {
        for target in [TargetColorSpace::Srgb, TargetColorSpace::DisplayP3] {
            let display = DisplayTransform {
                target,
                scene: true,
                extended: false,
                rolloff: 1.0,
            };
            let mut previous = 0.0;
            for y in [0.18, 0.45, 0.5, 1.0, 2.0, 4.0, 8.0, 16.0, 32.0, 64.0] {
                let (rgb, _) = display.prepare([y; 3]);
                assert!(rgb[0] > previous && rgb[0] < 1.0);
                assert!((rgb[1] - rgb[0]).abs() < 2e-6);
                if y <= 0.45 {
                    assert!((srgb_to_linear(rgb[0]) - y).abs() < 2e-6);
                }
                previous = rgb[0];
                let off = DisplayTransform {
                    rolloff: 0.0,
                    ..display
                };
                assert_eq!(
                    off.prepare([y; 3]).0,
                    linear_rec2020_to_display([y; 3], true, target)
                );
            }
        }
    }

    #[test]
    fn tiff32_keeps_superwhite_through_resize_and_linear_icc_roundtrip() {
        let input = DecodedImage {
            width: 32,
            height: 16,
            pixels: vec![[4.0; 3]; 512],
            classification: InputClassification::MosaicRaw,
            decoder: "synthetic".into(),
            scene_referred: true,
            source_icc_bytes: None,
        };
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("extended.tif");
        for target_color_space in [TargetColorSpace::Srgb, TargetColorSpace::DisplayP3] {
            let report = render_and_export(
                &input,
                &EditRecipe::default(),
                None,
                RenderOptions {
                    target_color_space,
                    max_edge: Some(16),
                },
                &path,
                ExportOptions {
                    format: ExportFormat::Tiff32,
                    jpeg_quality: 90,
                },
                &|| false,
            )
            .unwrap();
            assert_eq!((report.width, report.height), (16, 8));
            let mut decoder = Decoder::new(std::fs::File::open(&path).unwrap()).unwrap();
            let DecodingResult::F32(samples) = decoder.read_image().unwrap() else {
                panic!("Expected a floating-point image")
            };
            assert!(samples.iter().all(|v| (*v - 4.0).abs() < 1e-4));
            let reopened = decode_file(&path, None).unwrap();
            assert!(reopened.source_icc_bytes.is_some());
            assert!(
                (reopened.pixels[0][0] - 4.0).abs() < 0.01,
                "{:?}",
                reopened.pixels[0]
            );
        }
    }
}
