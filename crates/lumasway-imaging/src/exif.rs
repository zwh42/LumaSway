//! Build the same EXIF directories for embedded TIFF streams and native 16-bit TIFF output.
use lumasway_contract::{ExifFields, exif::positive_rational};
use std::borrow::Cow;
use std::io::{Cursor, Seek, Write};
use tiff::TiffResult;
use tiff::encoder::{DirectoryEncoder, Rational, TiffEncoder, TiffKindStandard, TiffValue};
use tiff::tags::{Tag, Type};

// Metadata Working Group convention for interoperable Unicode in historical TIFF text tags.
struct TextTag<'a>(&'a str);
impl TiffValue for TextTag<'_> {
    const BYTE_LEN: u8 = 1;
    const FIELD_TYPE: Type = Type::ASCII;
    fn count(&self) -> usize {
        self.0.len() + 1
    }
    fn data(&self) -> Cow<'_, [u8]> {
        Cow::Owned([self.0.as_bytes(), &[0]].concat())
    }
}

pub(super) fn write_capture<W: Write + Seek>(
    encoder: &mut TiffEncoder<W>,
    fields: &ExifFields,
) -> TiffResult<Option<u32>> {
    let mut dir = encoder.extra_directory()?;
    let mut has_capture = false;
    for (name, value) in &fields.0 {
        match name.as_str() {
            "dateTimeOriginal" => dir.write_tag(Tag::Unknown(0x9003), value.as_str())?,
            "lensModel" => dir.write_tag(Tag::Unknown(0xa434), TextTag(value))?,
            "iso" => {
                if let Ok(iso) = value.parse::<u32>() {
                    dir.write_tag(Tag::Unknown(0x8827), iso.min(65535) as u16)?;
                    if iso >= 65535 {
                        dir.write_tag(Tag::Unknown(0x8830), 3u16)?;
                        dir.write_tag(Tag::Unknown(0x8833), iso)?;
                    }
                }
            }
            "exposureTime" | "fNumber" | "focalLength" => {
                let tag = match name.as_str() {
                    "exposureTime" => 0x829a,
                    "fNumber" => 0x829d,
                    _ => 0x920a,
                };
                if let Some((n, d)) = positive_rational(value) {
                    dir.write_tag(Tag::Unknown(tag), Rational { n, d })?;
                }
            }
            _ => continue,
        }
        has_capture = true;
    }
    has_capture
        .then(|| dir.finish_with_offsets().map(|d| d.offset))
        .transpose()
}

pub(super) fn write_root<W: Write + Seek>(
    dir: &mut DirectoryEncoder<'_, W, TiffKindStandard>,
    fields: &ExifFields,
    capture: Option<u32>,
) -> TiffResult<()> {
    // EXIF orientation has already been baked into the rendered pixels.
    dir.write_tag(Tag::Orientation, 1u16)?;
    for (key, tag) in [
        ("artist", Tag::Artist),
        ("copyright", Tag::Copyright),
        ("description", Tag::ImageDescription),
        ("make", Tag::Make),
        ("model", Tag::Model),
    ] {
        if let Some(text) = fields.0.get(key) {
            dir.write_tag(tag, TextTag(text))?;
        }
    }
    if let Some(offset) = capture {
        dir.write_tag(Tag::ExifDirectory, offset)?;
    }
    Ok(())
}

pub(super) fn encode(fields: &ExifFields) -> TiffResult<Vec<u8>> {
    let mut buffer = Cursor::new(Vec::new());
    {
        let mut encoder = TiffEncoder::new(&mut buffer)?;
        let capture = write_capture(&mut encoder, fields)?;
        let mut dir = encoder.image_directory()?;
        write_root(&mut dir, fields, capture)?;
        dir.finish()?;
    }
    Ok(buffer.into_inner())
}
