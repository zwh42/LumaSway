use exif::{In, Reader, Tag, Value};
use serde::Serialize;
use std::collections::BTreeMap;
use std::fs::File;
use std::io::BufReader;
use std::path::Path;

#[derive(Serialize)]
pub(crate) struct SourceExif {
    fields: BTreeMap<&'static str, String>,
    tags: Vec<SourceExifTag>,
}

#[derive(Serialize)]
struct SourceExifTag {
    group: String,
    tag: String,
    ifd: u16,
    value: String,
}

pub(crate) fn read(path: &Path) -> Result<Option<SourceExif>, exif::Error> {
    let file = File::open(path)?;
    let metadata = match Reader::new()
        .continue_on_error(true)
        .read_from_container(&mut BufReader::new(file))
        .or_else(|error| error.distill_partial_result(|_| {}))
    {
        Ok(metadata) => metadata,
        Err(exif::Error::NotFound(_)) => return Ok(None),
        Err(error) => return Err(error),
    };

    let mut fields = BTreeMap::new();
    for (name, tag) in [
        ("artist", Tag::Artist),
        ("copyright", Tag::Copyright),
        ("description", Tag::ImageDescription),
        ("dateTimeOriginal", Tag::DateTimeOriginal),
        ("make", Tag::Make),
        ("model", Tag::Model),
        ("lensModel", Tag::LensModel),
        ("exposureTime", Tag::ExposureTime),
        ("fNumber", Tag::FNumber),
        ("focalLength", Tag::FocalLength),
    ] {
        if let Some(field) = metadata.get_field(tag, In::PRIMARY)
            && let Some(value) = editable_value(&field.value)
        {
            fields.insert(name, value);
        }
    }
    if let Some(iso) = [Tag::ISOSpeed, Tag::PhotographicSensitivity]
        .iter()
        .filter_map(|tag| metadata.get_field(*tag, In::PRIMARY))
        .find_map(|field| field.value.get_uint(0))
    {
        fields.insert("iso", iso.to_string());
    }

    let tags = metadata
        .fields()
        .filter(|field| !matches!(field.value, Value::Undefined(..) | Value::Unknown(..)))
        .map(|field| SourceExifTag {
            group: format!("{:?}", field.tag.context()),
            tag: field.tag.to_string(),
            ifd: field.ifd_num.index(),
            value: field.display_value().with_unit(&metadata).to_string(),
        })
        .collect();
    Ok(Some(SourceExif { fields, tags }))
}

fn editable_value(value: &Value) -> Option<String> {
    match value {
        Value::Ascii(values) => values
            .first()
            .map(|bytes| String::from_utf8_lossy(bytes).into_owned()),
        Value::Rational(values) => values
            .first()
            .map(|value| format!("{}/{}", value.num, value.denom)),
        _ => None,
    }
}
