//! Local, read-only capture data shared by single-image inspection and batch culling.
//! Only explicitly listed fields are returned. No GPS, serial numbers, owner names,
//! comments, arbitrary MakerNote data, or image pixels go into the report.

use crate::ingest::{IngestPhotoMetadata, fallback_file_metadata, parse_exif_datetime};
use crate::maker_note::{
    apply_exif_orientation_to_point, ifd_entries, parse_maker_note, read_u16, read_u32,
};
use crate::{ImagingError, is_raw_extension, is_supported_photo_path};
use exif::{Context, Exif, In, Reader, Tag, Value};
use std::fs::File;
use std::io::{BufRead, BufReader, Read, Seek, SeekFrom};
use std::path::Path;

/// Read the original file without demosaicing or running any visual heuristics.
/// A supported container with no readable EXIF still has a file timestamp and
/// (for supported rasters) dimensions. `time_source` identifies that fallback.
pub fn read_photo_metadata(path: &Path) -> Result<IngestPhotoMetadata, ImagingError> {
    let io = |source| ImagingError::Io {
        path: path.display().to_string(),
        source,
    };
    if !path.metadata().map_err(io)?.is_file() || !is_supported_photo_path(path) {
        return Err(ImagingError::Decode(
            "expected a supported photo file".into(),
        ));
    }
    let file = File::open(path).map_err(io)?;
    let mut metadata = capture_data(path, file).unwrap_or_default();
    metadata.fill_file_time(path);
    Ok(metadata)
}

pub(crate) fn read_photo_exif(path: &Path) -> Option<IngestPhotoMetadata> {
    capture_data(path, File::open(path).ok()?)
}

impl IngestPhotoMetadata {
    pub(crate) fn fill_file_time(&mut self, path: &Path) {
        if self.capture_epoch_ms.is_none() {
            let fallback = fallback_file_metadata(path);
            self.capture_time_iso = fallback.capture_time_iso;
            self.capture_epoch_ms = fallback.capture_epoch_ms;
            self.time_source = fallback.time_source;
            self.offset_time = None;
        }
    }

    pub(crate) fn backfill_from_raw(&mut self, raw: Self) {
        if let (Some(a), Some(b)) = (&self.camera_model, &raw.camera_model)
            && !a.eq_ignore_ascii_case(b)
        {
            return;
        }
        if self.capture_time_iso.is_none() {
            self.capture_epoch_ms = raw.capture_epoch_ms;
            self.capture_time_iso = raw.capture_time_iso;
            self.time_source = raw.time_source;
            self.offset_time = raw.offset_time;
        }
        self.camera_make = self.camera_make.take().or(raw.camera_make);
        self.camera_model = self.camera_model.take().or(raw.camera_model);
        self.lens_make = self.lens_make.take().or(raw.lens_make);
        self.lens_model = self.lens_model.take().or(raw.lens_model);
        self.focal_length_mm = self.focal_length_mm.or(raw.focal_length_mm);
        self.focal_length_35mm = self.focal_length_35mm.or(raw.focal_length_35mm);
        self.f_number = self.f_number.or(raw.f_number);
        self.iso = self.iso.or(raw.iso);
        self.exposure_time = self.exposure_time.take().or(raw.exposure_time);
        self.exposure_time_secs = self.exposure_time_secs.or(raw.exposure_time_secs);
        self.exposure_bias_ev = self.exposure_bias_ev.or(raw.exposure_bias_ev);
        self.metering_mode = self.metering_mode.or(raw.metering_mode);
        self.sony_metering_mode = self.sony_metering_mode.or(raw.sony_metering_mode);
        self.exposure_program = self.exposure_program.or(raw.exposure_program);
        self.exposure_mode = self.exposure_mode.or(raw.exposure_mode);
        self.white_balance = self.white_balance.or(raw.white_balance);
        self.light_source = self.light_source.or(raw.light_source);
        self.flash = self.flash.or(raw.flash);
        self.scene_capture_type = self.scene_capture_type.or(raw.scene_capture_type);
        self.sensing_method = self.sensing_method.or(raw.sensing_method);
        self.digital_zoom_ratio = self.digital_zoom_ratio.or(raw.digital_zoom_ratio);
        self.subject_distance_m = self.subject_distance_m.or(raw.subject_distance_m);
        self.release_mode = self.release_mode.or(raw.release_mode);
        self.burst_sequence_number = self.burst_sequence_number.or(raw.burst_sequence_number);
        self.burst_id = self.burst_id.take().or(raw.burst_id);
        self.maker_note_vendor = self.maker_note_vendor.take().or(raw.maker_note_vendor);
        self.focus_mode = self.focus_mode.take().or(raw.focus_mode);
        if self.focus_point_norm.is_none()
            && self.focus_mode.as_deref() != Some("MF")
            && self.orientation.unwrap_or(1) == raw.orientation.unwrap_or(1)
        {
            self.focus_point_norm = raw.focus_point_norm;
            self.focus_frame_size = raw.focus_frame_size;
            self.focus_point_source = raw.focus_point_source;
        }
    }
}

fn capture_data(path: &Path, file: File) -> Option<IngestPhotoMetadata> {
    let raw = is_raw_extension(path);
    let mut metadata = read_exif(file, raw).map(|(tiff, capture)| extract(&tiff, capture.as_ref()));
    if !raw
        && metadata
            .as_ref()
            .is_none_or(|m| m.width.is_none() || m.height.is_none())
        && let Ok((width, height)) = image::image_dimensions(path)
    {
        let m = metadata.get_or_insert_default();
        m.width = Some(width);
        m.height = Some(height);
        m.update_subject_point();
    }
    metadata
}

// kamadak-exif otherwise reads an entire TIFF-based RAW into memory for every
// thumbnail. Limit these containers to metadata near the file header.
const RAW_HEADER_LIMIT: u64 = 2 * 1024 * 1024;

fn read_exif(file: File, raw: bool) -> Option<(Exif, Option<Exif>)> {
    let mut reader = BufReader::new(file);
    let head = reader.fill_buf().ok()?;
    let mut exif = Reader::new();
    exif.continue_on_error(true);
    let partial = |result: Result<Exif, exif::Error>| {
        result.or_else(|e| e.distill_partial_result(|_| {})).ok()
    };
    if head.starts_with(b"FUJIFILMCCD-RAW ") {
        // https://libopenraw.pages.freedesktop.org/formats/raf/
        let offset = read_u32(head.get(..92)?, 84, false);
        let length = read_u32(head, 88, false);
        if offset < 92 || length < 4 {
            return None;
        }
        reader.seek(SeekFrom::Start(offset.into())).ok()?;
        if !reader.fill_buf().ok()?.starts_with(b"\xff\xd8") {
            return None;
        }
        // JPEG APP1 is in the prefix of the embedded preview, before image data.
        let mut bytes = Vec::new();
        reader
            .take(u64::from(length).min(RAW_HEADER_LIMIT))
            .read_to_end(&mut bytes)
            .ok()?;
        return Some((
            partial(exif.read_from_container(&mut std::io::Cursor::new(bytes)))?,
            None,
        ));
    }
    if head.get(4..12) == Some(b"ftypcrx ") {
        let mut bytes = Vec::new();
        reader.take(RAW_HEADER_LIMIT).read_to_end(&mut bytes).ok()?;
        // Canon CR3 separates the TIFF root and EXIF IFD into distinct TIFF streams.
        // https://clanmills.com/exiv2/book/IMaEA.pdf#page=37
        let uuid = bmff_child(bmff_child(&bytes, b"moov")?, b"uuid")?;
        let boxes = uuid.strip_prefix(&[
            0x85, 0xc0, 0xb6, 0x87, 0x82, 0x0f, 0x11, 0xe0, 0x81, 0x11, 0xf4, 0xce, 0x46, 0x2b,
            0x6a, 0x48,
        ])?;
        let tiff = partial(exif.read_raw(bmff_child(boxes, b"CMT1")?.to_vec()))?;
        let capture = bmff_child(boxes, b"CMT2").and_then(|b| partial(exif.read_raw(b.to_vec())));
        return Some((tiff, capture));
    }
    if raw
        && matches!(
            head.get(..4)?,
            b"II*\0" | b"MM\0*" | b"IIRO" | b"IIRS" | b"MMOR"
        )
    {
        let mut bytes = Vec::new();
        reader.take(RAW_HEADER_LIMIT).read_to_end(&mut bytes).ok()?;
        // Olympus ORF uses the TIFF layout with a different magic. Normalize the in-memory copy only.
        // https://libopenraw.pages.freedesktop.org/formats/orf/
        match bytes.get(..4)? {
            b"IIRO" | b"IIRS" => bytes[2..4].copy_from_slice(b"*\0"),
            b"MMOR" => bytes[2..4].copy_from_slice(b"\0*"),
            _ => {}
        }
        return Some((partial(exif.read_raw(bytes))?, None));
    }
    Some((partial(exif.read_from_container(&mut reader))?, None))
}

fn bmff_child<'a>(mut bytes: &'a [u8], kind: &[u8; 4]) -> Option<&'a [u8]> {
    while bytes.len() >= 8 {
        let size = read_u32(bytes, 0, false) as usize;
        if size < 8 {
            return None;
        }
        if &bytes[4..8] == kind {
            return bytes.get(8..size);
        }
        bytes = bytes.get(size..)?;
    }
    None
}

// A TIFF/EP or DNG root IFD can describe a 160px thumbnail. Only use the main
// sub-IFD's image dimensions in that case, never dimensions from an embedded preview.
fn full_image_size(tiff: &Exif) -> Option<(u32, u32)> {
    let offsets = &tiff
        .get_field(Tag(Context::Tiff, 0x014a), In::PRIMARY)?
        .value;
    let le = tiff.little_endian();
    for pos in offsets.iter_uint()?.take(32) {
        let Some(entries) = ifd_entries(tiff.buf(), pos as usize, le) else {
            continue;
        };
        let (mut kind, mut width, mut height) = (None, None, None);
        for entry in entries {
            if read_u32(entry, 4, le) != 1 {
                continue;
            }
            let value = match read_u16(entry, 2, le) {
                3 => u32::from(read_u16(entry, 8, le)),
                4 => read_u32(entry, 8, le),
                _ => continue,
            };
            match read_u16(entry, 0, le) {
                0xfe => kind = Some(value),
                0x100 => width = Some(value),
                0x101 => height = Some(value),
                _ => {}
            }
        }
        if let (Some(0), Some(w), Some(h)) = (kind, width, height)
            && w > 0
            && h > 0
        {
            return Some((w, h));
        }
    }
    None
}

fn extract(tiff: &Exif, capture: Option<&Exif>) -> IngestPhotoMetadata {
    let field = |tag: Tag| {
        if let Some(cmt2) = capture
            && tag.0 == Context::Exif
        {
            cmt2.get_field(Tag(Context::Tiff, tag.1), In::PRIMARY)
        } else {
            tiff.get_field(tag, In::PRIMARY)
        }
        .map(|field| &field.value)
    };
    let ascii = |tag| {
        let Value::Ascii(vals) = field(tag)? else {
            return None;
        };
        let bytes = vals.first()?;
        if bytes.len() > 256 {
            return None;
        }
        let text = String::from_utf8_lossy(bytes);
        let text = text.trim_matches(|c: char| c.is_whitespace() || c == '\0');
        (!text.is_empty() && !text.chars().any(char::is_control)).then(|| text.to_string())
    };
    let uint = |tag| field(tag)?.get_uint(0);
    let short = |tag| u16::try_from(uint(tag)?).ok();
    let positive = |tag| {
        let Value::Rational(values) = field(tag)? else {
            return None;
        };
        let r = values.first()?;
        if r.num == 0 || r.num == u32::MAX || r.denom == 0 {
            return None;
        }
        Some(r.to_f32())
    };
    let exposure_bias_ev = match field(Tag::ExposureBiasValue) {
        Some(Value::SRational(v)) => v.first().filter(|r| r.denom != 0).map(|r| r.to_f32()),
        Some(Value::Rational(v)) => v.first().filter(|r| r.denom != 0).map(|r| r.to_f32()),
        _ => None,
    };
    let exposure_time = match field(Tag::ExposureTime) {
        Some(Value::Rational(values)) => values.first().and_then(|r| shutter_label(r.num, r.denom)),
        _ => None,
    };
    let capture_time = [
        (
            Tag::DateTimeOriginal,
            Tag::SubSecTimeOriginal,
            Tag::OffsetTimeOriginal,
            "exif-original",
        ),
        (
            Tag::DateTimeDigitized,
            Tag::SubSecTimeDigitized,
            Tag::OffsetTimeDigitized,
            "exif-digitized",
        ),
        (
            Tag::DateTime,
            Tag::SubSecTime,
            Tag::OffsetTime,
            "exif-datetime",
        ),
    ]
    .into_iter()
    .find_map(|(date, sub, offset, source)| {
        let (ms, iso) = parse_exif_datetime(&ascii(date)?, ascii(sub).as_deref())?;
        Some((
            Some(ms),
            Some(iso),
            ascii(offset).filter(|s| valid_offset(s)),
            source,
        ))
    });
    let (capture_epoch_ms, capture_time_iso, offset_time, time_source) =
        capture_time.unwrap_or((None, None, None, "file-mtime"));
    let camera_make = ascii(Tag::Make);
    let orientation = short(Tag::Orientation).filter(|v| (1..=8).contains(v));
    let maker = parse_maker_note(tiff, camera_make.as_deref(), orientation).unwrap_or_default();
    let dims = |w, h| uint(w).zip(uint(h)).filter(|&(x, y)| x > 0 && y > 0);
    let size = dims(Tag::PixelXDimension, Tag::PixelYDimension).or_else(|| {
        if uint(Tag(Context::Tiff, 0xfe)).is_some_and(|kind| kind & 1 == 1) {
            full_image_size(tiff)
        } else {
            dims(Tag::ImageWidth, Tag::ImageLength)
        }
    });
    let (width, height) = size.unzip();
    let subject_area = [Tag::SubjectArea, Tag::SubjectLocation]
        .into_iter()
        .find_map(|tag| {
            let Value::Short(v) = field(tag)? else {
                return None;
            };
            let max = if tag == Tag::SubjectLocation { 2 } else { 4 };
            ((2..=max).contains(&v.len()) && !v[2..].contains(&0)).then(|| v.clone())
        });

    let mut result = IngestPhotoMetadata {
        clock_offset_ms: None,
        capture_time_iso,
        capture_epoch_ms,
        offset_time,
        time_source: time_source.into(),
        camera_make,
        camera_model: ascii(Tag::Model),
        lens_make: ascii(Tag::LensMake),
        lens_model: ascii(Tag::LensModel),
        focal_length_mm: positive(Tag::FocalLength),
        focal_length_35mm: short(Tag::FocalLengthIn35mmFilm).filter(|&n| n != 0),
        f_number: positive(Tag::FNumber),
        exposure_time,
        exposure_time_secs: positive(Tag::ExposureTime),
        exposure_bias_ev,
        iso: [Tag::ISOSpeed, Tag::PhotographicSensitivity]
            .into_iter()
            .filter_map(uint)
            .find(|&v| v > 0 && v != 65535),
        width,
        height,
        orientation,
        metering_mode: short(Tag::MeteringMode),
        sony_metering_mode: maker.sony_metering_mode,
        exposure_program: short(Tag::ExposureProgram),
        exposure_mode: short(Tag::ExposureMode),
        white_balance: short(Tag::WhiteBalance),
        light_source: short(Tag::LightSource),
        flash: short(Tag::Flash),
        color_space: short(Tag::ColorSpace),
        scene_capture_type: short(Tag::SceneCaptureType),
        sensing_method: short(Tag::SensingMethod),
        subject_distance_m: positive(Tag::SubjectDistance),
        digital_zoom_ratio: positive(Tag::DigitalZoomRatio),
        release_mode: maker.release_mode,
        burst_sequence_number: maker.burst_sequence_number,
        burst_id: maker.burst_id,
        focus_mode: maker.focus_mode,
        focus_point_norm: maker.focus_point_norm,
        focus_frame_size: maker.focus_frame_size,
        focus_point_source: maker.focus_point_source,
        maker_note_vendor: maker.vendor,
        subject_area,
        subject_point_norm: None,
    };
    result.update_subject_point();
    result
}

impl IngestPhotoMetadata {
    fn update_subject_point(&mut self) {
        // CIPA DC-008 SubjectArea is center x,y followed by an optional diameter or width,height.
        // It does not indicate which AF point was selected.
        if let (Some(area), Some(width), Some(height)) =
            (&self.subject_area, self.width, self.height)
            && let [x, y, ..] = area.as_slice()
            && u32::from(*x) < width
            && u32::from(*y) < height
        {
            self.subject_point_norm = Some(apply_exif_orientation_to_point(
                [f32::from(*x) / width as f32, f32::from(*y) / height as f32],
                self.orientation,
            ));
        }
    }
}

fn shutter_label(num: u32, denom: u32) -> Option<String> {
    if num == 0 || denom == 0 || num == u32::MAX {
        return None;
    }
    if num < denom && denom.is_multiple_of(num) {
        return Some(format!("1/{}s", denom / num));
    }
    let seconds = f64::from(num) / f64::from(denom);
    if seconds < 0.001 {
        return Some(format!("{num}/{denom}s"));
    }
    let label = format!("{seconds:.4}");
    Some(format!(
        "{}s",
        label.trim_end_matches('0').trim_end_matches('.')
    ))
}

fn valid_offset(offset: &str) -> bool {
    matches!(
        offset.as_bytes(),
        [
            b'+' | b'-',
            b'0'..=b'2',
            b'0'..=b'9',
            b':',
            b'0'..=b'5',
            b'0'..=b'9'
        ]
    ) && &offset[1..3] <= "23"
}
