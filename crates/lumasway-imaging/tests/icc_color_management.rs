use image::codecs::png::PngEncoder;
use image::codecs::tiff::TiffEncoder;
use image::{ExtendedColorType, ImageDecoder, ImageEncoder, ImageReader};
use lumasway_color::{
    TargetColorSpace, display_srgb_to_linear_rec2020, linear_p3_to_rec2020, linear_srgb_to_rec2020,
    srgb_to_linear,
};
use lumasway_contract::EditRecipe;
use lumasway_imaging::{
    ExportFormat, ExportOptions, ImagingError, RenderOptions, decode_file, export_image, render_cpu,
};
use moxcms::{ColorProfile, ToneReprCurve};
use std::fs::File;
use std::io::{BufReader, BufWriter};
use std::path::Path;
use tempfile::tempdir;
use tiff::decoder::{Decoder, DecodingResult};
use tiff::tags::{Tag, Type};

const SAMPLES: [[u16; 3]; 3] = [[65535, 0, 0], [0, 65535, 0], [12345, 23456, 34567]];
// Allow for ICC's fixed-point D50 PCS matrices and rounding against the direct D65 reference.
const TOLERANCE: f32 = 0.0003;

fn check_display_profile(bytes: &[u8]) -> ColorProfile {
    // ICC.1:2022 §7.2.16. PNG readers check the encoded s15Fixed16 values.
    let d50 = [0, 0, 0xf6, 0xd6, 0, 1, 0, 0, 0, 0, 0xd3, 0x2d];
    assert_eq!(bytes[68..80], d50);
    let profile = ColorProfile::new_from_slice(bytes).unwrap();
    assert_eq!(profile.media_white_point, Some(profile.white_point));
    profile
}

fn write_rgb16_tiff(path: &Path, profile: Option<&[u8]>) {
    let samples: Vec<u8> = SAMPLES
        .into_iter()
        .flatten()
        .flat_map(u16::to_ne_bytes)
        .collect();
    let mut encoder = TiffEncoder::new(BufWriter::new(File::create(path).unwrap()));
    if let Some(profile) = profile {
        encoder.set_icc_profile(profile.to_vec()).unwrap();
    }
    encoder
        .write_image(&samples, 3, 1, ExtendedColorType::Rgb16)
        .unwrap();
}

fn assert_pixel_close(actual: [f32; 3], expected: [f32; 3]) {
    for (actual_channel, expected_channel) in actual.into_iter().zip(expected) {
        assert!(
            (actual_channel - expected_channel).abs() < TOLERANCE,
            "expected {expected:?}, got {actual:?}"
        );
    }
}

#[test]
fn tiff16_import_uses_embedded_primaries_and_tone_curve() {
    let dir = tempdir().unwrap();
    let p3_path = dir.path().join("p3.tif");
    let p3_profile = ColorProfile::new_display_p3().encode().unwrap();
    write_rgb16_tiff(&p3_path, Some(&p3_profile));
    let p3 = decode_file(&p3_path, None).unwrap();
    assert_eq!(p3.source_icc_bytes.as_deref(), Some(p3_profile.as_slice()));

    let untagged_path = dir.path().join("untagged.tif");
    write_rgb16_tiff(&untagged_path, None);
    let untagged = decode_file(&untagged_path, None).unwrap();
    assert!(untagged.source_icc_bytes.is_none());

    let linear_path = dir.path().join("linear.tif");
    let mut linear_profile = ColorProfile::new_srgb();
    linear_profile.cicp = None;
    let identity_curve = Some(ToneReprCurve::Parametric(vec![1.0]));
    linear_profile.red_trc = identity_curve.clone();
    linear_profile.green_trc = identity_curve.clone();
    linear_profile.blue_trc = identity_curve;
    write_rgb16_tiff(&linear_path, Some(&linear_profile.encode().unwrap()));
    let linear = decode_file(&linear_path, None).unwrap();

    for (index, samples) in SAMPLES.into_iter().enumerate() {
        let normalized = samples.map(|channel| f32::from(channel) / 65535.0);
        assert_pixel_close(
            p3.pixels[index],
            linear_p3_to_rec2020(normalized.map(srgb_to_linear)),
        );
        assert_pixel_close(
            untagged.pixels[index],
            display_srgb_to_linear_rec2020(normalized),
        );
        assert_pixel_close(linear.pixels[index], linear_srgb_to_rec2020(normalized));
    }
}

#[test]
fn tagged_grayscale_uses_its_tone_curve() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("gray.png");
    let mut encoder = PngEncoder::new(File::create(&path).unwrap());
    let profile = ColorProfile::new_gray_with_gamma(1.0).encode().unwrap();
    encoder.set_icc_profile(profile).unwrap();
    encoder
        .write_image(&[64, 128, 192], 3, 1, ExtendedColorType::L8)
        .unwrap();

    let decoded = decode_file(&path, None).unwrap();
    for (actual, sample) in decoded.pixels.into_iter().zip([64u8, 128, 192]) {
        assert_pixel_close(actual, [f32::from(sample) / 255.0; 3]);
    }
}

#[test]
fn malformed_embedded_profile_reports_a_decode_error() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("invalid-profile.tif");
    write_rgb16_tiff(&path, Some(b"not an ICC profile"));
    let error = decode_file(&path, None).unwrap_err();
    assert!(
        matches!(error, ImagingError::Decode(message) if message.contains("invalid ICC profile"))
    );
}

#[test]
fn tiff16_export_writes_exact_samples_and_the_destination_profile() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("input.tif");
    write_rgb16_tiff(&input, None);
    let mut source = decode_file(&input, None).unwrap();
    source.width = 257;
    source.height = 667;
    source.pixels = source
        .pixels
        .into_iter()
        .cycle()
        .take((source.width * source.height) as usize)
        .collect();

    for (space, name, red_x) in [
        (TargetColorSpace::Srgb, "srgb.tif", 0.4361),
        (TargetColorSpace::DisplayP3, "p3.tif", 0.5151),
    ] {
        let output = dir.path().join(name);
        let rendered = render_cpu(
            &source,
            &EditRecipe::default(),
            None,
            RenderOptions {
                target_color_space: space,
                max_edge: None,
            },
        )
        .unwrap();
        export_image(
            &rendered,
            &output,
            ExportOptions {
                format: ExportFormat::Tiff16,
                ..Default::default()
            },
        )
        .unwrap();

        let mut tiff = Decoder::new(BufReader::new(File::open(&output).unwrap())).unwrap();
        assert_eq!(tiff.colortype().unwrap(), tiff::ColorType::RGB(16));
        assert_eq!(tiff.get_tag_u16_vec(Tag::BitsPerSample).unwrap(), [16; 3]);
        let strip_sizes = tiff.get_tag_u32_vec(Tag::StripByteCounts).unwrap();
        assert_eq!(strip_sizes.len(), 2);
        assert!(strip_sizes[1] < strip_sizes[0]);
        let icc_entry = tiff.image_ifd().find_entry(Tag::IccProfile).unwrap();
        assert_eq!(icc_entry.field_type(), Type::UNDEFINED);
        let icc_bytes = tiff.get_tag_u8_vec(Tag::IccProfile).unwrap();
        assert_eq!(icc_entry.count(), icc_bytes.len() as u64);
        let profile = check_display_profile(&icc_bytes);
        assert!((profile.red_colorant.x - red_x).abs() < 0.001);
        let DecodingResult::U16(samples) = tiff.read_image().unwrap() else {
            panic!("expected unsigned 16-bit TIFF samples");
        };
        let expected: Vec<_> = rendered
            .pixels
            .iter()
            .flatten()
            .map(|channel| (channel * 65535.0).round() as u16)
            .collect();
        assert_eq!(samples, expected);

        let reopened = decode_file(&output, None).unwrap();
        for (actual, expected) in reopened.pixels.into_iter().zip(&source.pixels) {
            assert_pixel_close(actual, *expected);
        }
    }
}

#[test]
fn display_p3_profile_is_embedded_in_jpeg_png_and_webp() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("input.tif");
    write_rgb16_tiff(&input, None);
    let source = decode_file(&input, None).unwrap();
    let rendered = render_cpu(
        &source,
        &EditRecipe::default(),
        None,
        RenderOptions {
            target_color_space: TargetColorSpace::DisplayP3,
            max_edge: None,
        },
    )
    .unwrap();

    for (format, name) in [
        (ExportFormat::Jpeg, "p3.jpg"),
        (ExportFormat::Png, "p3.png"),
        (ExportFormat::Webp, "p3.webp"),
    ] {
        let path = dir.path().join(name);
        export_image(
            &rendered,
            &path,
            ExportOptions {
                format,
                ..Default::default()
            },
        )
        .unwrap();
        let mut reader = ImageReader::open(path).unwrap().into_decoder().unwrap();
        let icc = reader.icc_profile().unwrap().unwrap();
        let profile = check_display_profile(&icc);
        assert!((profile.red_colorant.x - 0.5151).abs() < 0.001, "{name}");
    }
}
