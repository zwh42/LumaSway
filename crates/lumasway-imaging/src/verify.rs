//! Verify the encoded artifact after all tags are written, before publication.
use super::{ExifFields, ExportFormat, RenderedImage};
use image::{ColorType, ImageDecoder, ImageReader};
use serde::{Deserialize, Serialize};
use std::{fs::File, io::BufReader, path::Path};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Verification {
    Quick,
    #[default]
    Standard,
    Strict,
}

pub(super) fn check(
    path: &Path,
    frame: &RenderedImage,
    format: ExportFormat,
    level: Verification,
    profile: &[u8],
    fields: Option<&ExifFields>,
) -> Result<Option<f64>, Box<dyn std::error::Error>> {
    let reader = ImageReader::open(path)?.with_guessed_format()?;
    let (codec, depth) = match format {
        ExportFormat::Png16 => (image::ImageFormat::Png, ColorType::Rgb16),
        ExportFormat::Png => (image::ImageFormat::Png, ColorType::Rgb8),
        ExportFormat::Jpeg => (image::ImageFormat::Jpeg, ColorType::Rgb8),
        ExportFormat::Webp => (image::ImageFormat::WebP, ColorType::Rgb8),
        ExportFormat::Tiff16 => (image::ImageFormat::Tiff, ColorType::Rgb16),
        ExportFormat::Tiff32 => (image::ImageFormat::Tiff, ColorType::Rgb32F),
    };
    if reader.format() != Some(codec) {
        return Err("codec mismatch".into());
    }
    let mut decoder = reader.into_decoder()?;
    if decoder.dimensions() != (frame.width, frame.height) {
        return Err("image size mismatch".into());
    }
    if level == Verification::Quick {
        return Ok(None);
    }
    let embedded = if codec == image::ImageFormat::Tiff {
        super::icc::read_tiff_profile(BufReader::new(File::open(path)?))?
    } else {
        decoder.icc_profile()?
    };
    if decoder.color_type() != depth || embedded.as_deref() != Some(profile) {
        return Err("channel depth or ICC profile mismatch".into());
    }
    if decoder.orientation()? != image::metadata::Orientation::NoTransforms {
        return Err("unexpected orientation".into());
    }
    if let Some(fields) = fields {
        use ::exif::{In, Reader, Tag};
        let tags = Reader::new().read_from_container(&mut BufReader::new(File::open(path)?))?;
        if tags
            .get_field(Tag::Orientation, In::PRIMARY)
            .and_then(|f| f.value.get_uint(0))
            != Some(1)
        {
            return Err("missing EXIF orientation".into());
        }
        for (key, expected) in &fields.0 {
            let tag = match key.as_str() {
                "artist" => Tag::Artist,
                "copyright" => Tag::Copyright,
                "description" => Tag::ImageDescription,
                "make" => Tag::Make,
                "model" => Tag::Model,
                "iso" => Tag::PhotographicSensitivity,
                "lensModel" => Tag::LensModel,
                "dateTimeOriginal" => Tag::DateTimeOriginal,
                "exposureTime" => Tag::ExposureTime,
                "fNumber" => Tag::FNumber,
                "focalLength" => Tag::FocalLength,
                _ => return Err("unrecognized EXIF field".into()),
            };
            let field = tags
                .get_field(tag, In::PRIMARY)
                .ok_or_else(|| format!("missing EXIF {key}"))?;
            let valid = match (key.as_str(), &field.value) {
                ("iso", value) => {
                    let iso = expected.parse::<u32>()?;
                    value.get_uint(0) == Some(iso.min(65535))
                        && (iso < 65535
                            || tags
                                .get_field(Tag::ISOSpeed, In::PRIMARY)
                                .and_then(|f| f.value.get_uint(0))
                                == Some(iso))
                }
                (_, ::exif::Value::Ascii(parts)) => {
                    parts.len() == 1 && parts[0] == expected.as_bytes()
                }
                (_, ::exif::Value::Rational(values)) => {
                    values.len() == 1
                        && lumasway_contract::exif::positive_rational(expected)
                            == Some((values[0].num, values[0].denom))
                }
                _ => false,
            };
            if !valid {
                return Err(format!("EXIF value mismatch for {key}").into());
            }
        }
    }
    if level != Verification::Strict {
        return Ok(None);
    }
    let mut bytes = vec![0; usize::try_from(decoder.total_bytes())?];
    decoder.read_image(&mut bytes)?;
    let step = usize::from(depth.bytes_per_pixel()) / 3;
    let mut sum = 0f64;
    for (&v, b) in frame.pixels.iter().flatten().zip(bytes.chunks_exact(step)) {
        let err = match step {
            1 => ((v.clamp(0., 1.) * 255.).round() - b[0] as f32).abs() / 255.,
            2 => {
                ((v.clamp(0., 1.) * 65535.).round() - u16::from_ne_bytes(b.try_into()?) as f32)
                    .abs()
                    / 65535.
            }
            _ => (v - f32::from_ne_bytes(b.try_into()?)).abs(),
        };
        if !err.is_finite() || (err != 0. && format != ExportFormat::Jpeg) {
            return Err("lossless pixel mismatch".into());
        }
        sum += f64::from(err);
    }
    Ok(Some(sum / (frame.pixels.len() * 3) as f64))
}

#[test]
fn strict_reopens_all_codecs_after_tagging() {
    use super::*;
    let frame = RenderedImage {
        width: 10,
        height: 12,
        target_color_space: TargetColorSpace::DisplayP3,
        pixels: (0..120).map(|n| [0.125, n as f32 / 120., 0.7]).collect(),
    };
    let dir = tempfile::tempdir().unwrap();
    let fields = ExifFields(
        [
            ("artist".into(), "Studio".into()),
            ("iso".into(), "250".into()),
        ]
        .into(),
    );
    for format in [
        ExportFormat::Png16,
        ExportFormat::Tiff16,
        ExportFormat::Tiff32,
        ExportFormat::Webp,
        ExportFormat::Png,
        ExportFormat::Jpeg,
    ] {
        let result = write_rendered(
            &frame,
            &dir.path().join("check"),
            ExportOptions {
                format,
                ..Default::default()
            },
            Some(&fields),
            Verification::Strict,
            &|| false,
        )
        .unwrap_or_else(|err| panic!("{format:?}: {err}"));
        if format != ExportFormat::Jpeg {
            assert_eq!(result.mean_absolute_error, Some(0.))
        }
    }
}
