use crate::{ImagingError, RenderedImage};
use image::DynamicImage;
use lumasway_color::TargetColorSpace;
use moxcms::{
    ColorProfile, DataColorSpace, Layout, ProfileText, RenderingIntent, ToneReprCurve,
    TransformOptions, Xyzd,
};
use rayon::prelude::*;
use std::borrow::Cow;
use std::io::{Read, Seek, Write};
use tiff::decoder::Decoder;
use tiff::encoder::{TiffEncoder, TiffValue, colortype::RGB16};
use tiff::tags::{Tag, Type, ValueBuffer};

pub(super) fn read_tiff_profile(reader: impl Read + Seek) -> Result<Option<Vec<u8>>, ImagingError> {
    let mut decoder =
        Decoder::new(reader).map_err(|error| ImagingError::Decode(error.to_string()))?;
    let mut profile = ValueBuffer::empty(Type::UNDEFINED);
    // The image decoder's TIFF metadata limit depends on the pixel buffer size.
    // Read the IFD bytes directly so small images can also carry a full profile.
    let entry = decoder
        .image_ifd()
        .find_tag_buf(Tag::IccProfile, &mut profile)
        .map_err(|error| ImagingError::Decode(format!("cannot read TIFF ICC profile: {error}")))?;
    match entry.map(|entry| entry.field_type()) {
        Some(Type::UNDEFINED | Type::BYTE) => Ok(Some(profile.as_bytes().to_vec())),
        Some(_) => Err(ImagingError::Decode("invalid TIFF ICC field type".into())),
        None => Ok(None),
    }
}

pub(super) fn to_linear_rec2020(
    image: DynamicImage,
    profile_bytes: &[u8],
) -> Result<Vec<[f32; 3]>, ImagingError> {
    let mut profile = ColorProfile::new_from_slice(profile_bytes)
        .map_err(|error| ImagingError::Decode(format!("invalid ICC profile: {error}")))?;
    // Use the embedded ICC tone curves even when the profile also carries CICP metadata.
    profile.cicp = None;
    let (layout, samples) = match (profile.color_space, image.color().has_color()) {
        (DataColorSpace::Rgb, true) => (Layout::Rgb, image.into_rgb32f().into_raw()),
        (DataColorSpace::Gray, false) => (Layout::Gray, image.to_luma32f().into_raw()),
        (space, _) => {
            return Err(ImagingError::Decode(format!(
                "{space:?} ICC profile does not match a supported decoded pixel layout"
            )));
        }
    };

    let mut working = ColorProfile::new_bt2020();
    let linear = Some(ToneReprCurve::Parametric(vec![1.0]));
    working.red_trc = linear.clone();
    working.green_trc = linear.clone();
    working.blue_trc = linear;
    let transform = profile
        .create_transform_f32(
            layout,
            &working,
            Layout::Rgb,
            TransformOptions {
                rendering_intent: RenderingIntent::RelativeColorimetric,
                allow_use_cicp_transfer: false,
                prefer_fixed_point: false,
                allow_extended_range_rgb_xyz: true,
                ..Default::default()
            },
        )
        .map_err(|error| ImagingError::Decode(format!("cannot build ICC transform: {error}")))?;

    const CHUNK_PIXELS: usize = 4096;
    let channels = layout.channels();
    let mut pixels = vec![[0.0; 3]; samples.len() / channels];
    samples
        .par_chunks(CHUNK_PIXELS * channels)
        .zip(pixels.par_chunks_mut(CHUNK_PIXELS))
        .try_for_each(|(src, dst)| transform.transform(src, dst.as_flattened_mut()))
        .map_err(|error| ImagingError::Decode(format!("ICC transform failed: {error}")))?;
    Ok(pixels)
}

pub(super) fn output_profile(space: TargetColorSpace, linear: bool) -> Result<Vec<u8>, ImagingError> {
    let (mut profile, name) = match space {
        TargetColorSpace::Srgb => (ColorProfile::new_srgb(), "sRGB"),
        TargetColorSpace::DisplayP3 => (ColorProfile::new_display_p3(), "Display P3"),
    };
    // The RGB colorants and TRCs define both spaces. Omit the optional CICP metadata.
    profile.cicp = None;
    // ICC.1:2022 §7.2.16 specifies D50 directly in XYZ. The stock xy-derived
    // approximation differs in fixed point, causing libpng to flag the profile.
    profile.white_point = Xyzd::new(0.9642, 1.0, 0.8249);
    profile.media_white_point = Some(profile.white_point);
    let name = if linear {
        let identity = Some(ToneReprCurve::Parametric(vec![1.0]));
        profile.red_trc = identity.clone();
        profile.green_trc = identity.clone();
        profile.blue_trc = identity;
        format!("Linear {name}")
    } else {
        name.to_owned()
    };
    profile.description = Some(ProfileText::PlainString(name));
    profile.copyright = Some(ProfileText::PlainString("Public domain.".into()));
    let mut bytes = profile
        .encode()
        .map_err(|error| ImagingError::Encode(format!("cannot encode ICC profile: {error}")))?;
    // ICC header dateTimeNumber. moxcms inserts the current time even for stock profiles.
    const PROFILE_DATE: [u8; 12] = [0x07, 0xea, 0, 12, 0, 6, 0, 0, 0, 0, 0, 0];
    bytes[24..36].copy_from_slice(&PROFILE_DATE);
    Ok(bytes)
}

struct IccTag<'a>(&'a [u8]);

impl TiffValue for IccTag<'_> {
    const BYTE_LEN: u8 = 1;
    const FIELD_TYPE: Type = Type::UNDEFINED;

    fn count(&self) -> usize {
        self.0.len()
    }

    fn data(&self) -> Cow<'_, [u8]> {
        Cow::Borrowed(self.0)
    }
}

pub(super) fn write_tiff16(
    writer: impl Write + Seek,
    rendered: &RenderedImage,
    profile: &[u8],
    metadata: Option<&lumasway_contract::ExifFields>,
) -> tiff::TiffResult<()> {
    let mut encoder = TiffEncoder::new(writer)?;
    let capture = metadata.map(|fields| super::exif::write_capture(&mut encoder, fields)).transpose()?.flatten();
    let mut image = encoder.new_image::<RGB16>(rendered.width, rendered.height)?;
    if let Some(fields) = metadata {
        super::exif::write_root(image.encoder(), fields, capture)?;
    }
    image
        .encoder()
        .write_tag(Tag::IccProfile, IccTag(profile))?;

    let mut pixels = rendered.pixels.iter();
    let mut strip = Vec::new();
    loop {
        let sample_count = usize::try_from(image.next_strip_sample_count())?;
        if sample_count == 0 {
            return image.finish();
        }

        strip.clear();
        strip.extend(
            pixels
                .by_ref()
                .take(sample_count / 3)
                .flatten()
                .map(|sample| (sample.clamp(0.0, 1.0) * 65535.0).round() as u16),
        );
        image.write_strip(&strip)?;
    }
}

pub(super) fn write_tiff32(
    writer: impl Write + Seek,
    rendered: &RenderedImage,
    profile: &[u8],
    metadata: Option<&lumasway_contract::ExifFields>,
) -> tiff::TiffResult<()> {
    use tiff::encoder::colortype::RGB32Float;
    let mut encoder = TiffEncoder::new(writer)?;
    let capture = metadata.map(|fields| super::exif::write_capture(&mut encoder, fields)).transpose()?.flatten();
    let mut image = encoder.new_image::<RGB32Float>(rendered.width, rendered.height)?;
    if let Some(fields) = metadata {
        super::exif::write_root(image.encoder(), fields, capture)?;
    }
    image.encoder().write_tag(Tag::IccProfile, IccTag(profile))?;
    image.write_data(rendered.pixels.as_flattened())
}
