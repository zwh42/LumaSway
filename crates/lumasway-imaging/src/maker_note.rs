//! Pure-Rust EXIF MakerNote parser for hardware burst sequencing and autofocus location.
//!
//! Supports Nikon AFInfo2 0400/0401, Fujifilm FocusPixel, and Sony Alpha / ILCE
//! (including Sony A7C II / `ILCE-7CM2`)
//! reading unencrypted Sony MakerNote IFD tags directly from `.ARW`, `.JPG`, and `.HIF`
//! EXIF blocks without external tools:
//! - `0xB049` (`ReleaseMode`): Normal, Continuous, Exposure/WB/DRO Bracketing
//! - `0xB04A` (`SequenceNumber`): 1-based shot index inside a continuous burst press (`0` = single)
//! - `0x2027` (`FocusLocation`): `[frame_w, frame_h, focus_x, focus_y]` mapped into display-oriented `[0, 1]`

use exif::{Exif, In, Tag as ExifTag, Value as ExifValue};
use serde::{Deserialize, Serialize};

const SONY_TAG_FOCUS_LOCATION: u16 = 0x2027;
const SONY_TAG_FOCUS_MODE: u16 = 0x201b;
const SONY_TAG_METERING_MODE: u16 = 0x202c;
const SONY_TAG_RELEASE_MODE: u16 = 0xB049;
const SONY_TAG_SEQUENCE_NUMBER: u16 = 0xB04A;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum CameraReleaseMode {
    Normal,
    Continuous,
    ExposureBracketing,
    WbBracketing,
    DroBracketing,
    Other,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct CameraMakerNoteInfo {
    /// Parsed vendor family, e.g. `"sony"`.
    #[serde(default)]
    pub vendor: Option<String>,
    /// Camera drive / shutter release mode (e.g. Sony `0xB049`).
    #[serde(default)]
    pub release_mode: Option<CameraReleaseMode>,
    /// 1-based frame index inside a single continuous shutter press (Sony `0xB04A`; `0` = single).
    #[serde(default)]
    pub burst_sequence_number: Option<u32>,
    /// Optional explicit burst UUID (for future Apple / cross-vendor burst identifiers).
    #[serde(default)]
    pub burst_id: Option<String>,
    /// Camera AF coordinate in oriented image space. This alone does not prove sharp focus.
    #[serde(default)]
    pub focus_point_norm: Option<[f32; 2]>,
    /// Raw focus reference frame dimensions `[w, h]` reported by the camera.
    #[serde(default)]
    pub focus_frame_size: Option<[u32; 2]>,
    pub focus_mode: Option<String>,
    pub focus_point_source: Option<String>,
    pub sony_metering_mode: Option<u16>,
}

impl CameraMakerNoteInfo {
    fn set_focus(
        &mut self,
        [width, height, x, y]: [u16; 4],
        source: &str,
        orientation: Option<u16>,
    ) {
        if !is_plausible_focus_location([width, height, x, y]) {
            return;
        }
        let point = [
            f32::from(x) / f32::from(width),
            f32::from(y) / f32::from(height),
        ];
        self.focus_point_norm = Some(apply_exif_orientation_to_point(point, orientation));
        self.focus_frame_size = Some([width.into(), height.into()]);
        self.focus_point_source = Some(source.into());
    }
}

/// Extract supported camera MakerNote fields (burst sequencing & AF lock coordinates)
/// from an already-parsed `kamadak-exif` container.
pub fn parse_maker_note(
    meta: &Exif,
    camera_make: Option<&str>,
    orientation: Option<u16>,
) -> Option<CameraMakerNoteInfo> {
    let field = meta.get_field(ExifTag::MakerNote, In::PRIMARY)?;
    let raw: &[u8] = match &field.value {
        ExifValue::Undefined(bytes, _) => bytes.as_slice(),
        ExifValue::Byte(bytes) => bytes.as_slice(),
        _ => return None,
    };
    if raw.len() < 14 {
        return None;
    }

    if raw.starts_with(b"Nikon\0\x02") {
        return parse_nikon_maker_note(raw.get(10..)?, orientation);
    }
    if raw.starts_with(b"FUJIFILM") {
        let dimension =
            |tag| u16::try_from(meta.get_field(tag, In::PRIMARY)?.value.get_uint(0)?).ok();
        return parse_fujifilm_maker_note(
            raw,
            dimension(ExifTag::PixelXDimension).zip(dimension(ExifTag::PixelYDimension)),
            orientation,
        );
    }

    let is_sony_make = camera_make
        .map(|m| m.to_ascii_lowercase().contains("sony"))
        .unwrap_or(false);
    let has_sony_header = raw.starts_with(b"SONY DSC ") || raw.starts_with(b"SONY CAM ");

    if is_sony_make || has_sony_header {
        return parse_sony_maker_note(raw, meta.buf(), meta.little_endian(), orientation);
    }

    None
}

/// Nikon has a nested TIFF with its own byte order. Only interpret the documented
/// AFInfo2 layout for Expeed 7. Other versions and multi-point bitmaps have different offsets.
/// https://exiftool.sourceforge.net/TagNames/Nikon.html#AFInfo2V0400
fn parse_nikon_maker_note(tiff: &[u8], orientation: Option<u16>) -> Option<CameraMakerNoteInfo> {
    let le = match tiff.get(..4)? {
        b"II*\0" => true,
        b"MM\0*" => false,
        _ => return None,
    };
    let offset = read_u32(tiff.get(..8)?, 4, le) as usize;
    let mut info = CameraMakerNoteInfo {
        vendor: Some("nikon".into()),
        ..Default::default()
    };
    let mut location = None;
    for entry in ifd_entries(tiff, offset, le)? {
        let count = read_u32(entry, 4, le) as usize;
        let pos = read_u32(entry, 8, le) as usize;
        let Some(data) = tiff.get(pos..).and_then(|bytes| bytes.get(..count)) else {
            continue;
        };
        match (read_u16(entry, 0, le), read_u16(entry, 2, le)) {
            (0x0007, 2) if (5..=16).contains(&count) => {
                let mode = std::str::from_utf8(data)
                    .unwrap_or_default()
                    .trim_end_matches([' ', '\0']);
                info.focus_mode = match mode {
                    "MANUAL" | "MF" => Some("MF".into()),
                    "AF-S" | "AF-C" | "AF-A" | "AF-F" | "AF" => Some(mode.to_owned()),
                    _ => None,
                };
            }
            (0x00b7, 7)
                if count >= 75 && matches!(&data[..4], b"0400" | b"0401") && data[7] == 1 =>
            {
                location = read_u16x4_at(data, 62, le);
            }
            _ => {}
        }
    }
    if let Some(coords) = location
        && info.focus_mode.as_deref() != Some("MF")
    {
        info.set_focus(coords, "nikon-af-info-2", orientation);
    }
    Some(info)
}

/// Fujifilm MakerNotes use little-endian IFD entries and the *JPEG* pixel coordinates,
/// even when that JPEG is embedded in a RAF. The RAW sensor dimensions can differ.
/// https://exiftool.sourceforge.net/TagNames/FujiFilm.html
fn parse_fujifilm_maker_note(
    raw: &[u8],
    dimensions: Option<(u16, u16)>,
    orientation: Option<u16>,
) -> Option<CameraMakerNoteInfo> {
    let offset = read_u32(raw.get(..12)?, 8, true) as usize;
    let mut info = CameraMakerNoteInfo {
        vendor: Some("fujifilm".into()),
        ..Default::default()
    };
    let mut pixel = None;
    for entry in ifd_entries(raw, offset, true)? {
        if read_u16(entry, 2, true) != 3 {
            continue;
        }
        match (read_u16(entry, 0, true), read_u32(entry, 4, true)) {
            (0x1021, 1) => {
                info.focus_mode = match read_u16(entry, 8, true) {
                    0 => Some("AF".into()),
                    1 => Some("MF".into()),
                    _ => None,
                }
            }
            (0x1023, 2) => pixel = Some((read_u16(entry, 8, true), read_u16(entry, 10, true))),
            _ => {}
        }
    }
    if let (Some("AF"), Some((w, h)), Some((x, y))) =
        (info.focus_mode.as_deref(), dimensions, pixel)
    {
        info.set_focus([w, h, x, y], "fujifilm-focus-pixel", orientation);
    }
    Some(info)
}

pub(crate) fn ifd_entries(data: &[u8], offset: usize, le: bool) -> Option<&[[u8; 12]]> {
    let ifd = data.get(offset..)?;
    let count = usize::from(read_u16(ifd.get(..2)?, 0, le));
    ifd.get(2..)?.as_chunks::<12>().0.get(..count)
}

/// Parse an unencrypted Sony MakerNote TIFF IFD (both modern ILCE headerless IFDs
/// and legacy 12-byte `"SONY DSC \0\0\0"` prefixed IFDs).
pub(crate) fn parse_sony_maker_note(
    maker_note: &[u8],
    tiff_buf: &[u8],
    tiff_little_endian: bool,
    orientation: Option<u16>,
) -> Option<CameraMakerNoteInfo> {
    let ifd_start = if maker_note.len() >= 14
        && (maker_note.starts_with(b"SONY DSC \0\0\0")
            || maker_note.starts_with(b"SONY CAM \0\0\0"))
    {
        12usize
    } else {
        0usize
    };

    let ifd_slice = maker_note.get(ifd_start..)?;
    if ifd_slice.len() < 14 {
        return None;
    }

    // Read entry count using EXIF TIFF byte order; fall back to opposite endianness if implausible.
    let (le, entry_count) = pick_ifd_endianness(ifd_slice, tiff_little_endian)?;
    let max_entries = ((ifd_slice.len().saturating_sub(2)) / 12).min(entry_count);

    let mut info = CameraMakerNoteInfo {
        vendor: Some("sony".into()),
        ..CameraMakerNoteInfo::default()
    };
    let mut found_any = false;
    let mut location = None;

    for idx in 0..max_entries {
        let base = 2 + idx * 12;
        let entry = &ifd_slice[base..base + 12];
        let tag = read_u16(entry, 0, le);
        let field_type = read_u16(entry, 2, le);
        let count = read_u32(entry, 4, le);
        let val_bytes = &entry[8..12];

        match tag {
            // https://exiftool.sourceforge.net/TagNames/Sony.html
            SONY_TAG_FOCUS_MODE if count == 1 && field_type == 1 => {
                info.focus_mode = match val_bytes[0] {
                    0 => Some("MF".into()),
                    2 => Some("AF-S".into()),
                    3 => Some("AF-C".into()),
                    4 => Some("AF-A".into()),
                    6 => Some("DMF".into()),
                    7 => Some("AF-D".into()),
                    _ => None,
                };
                found_any |= info.focus_mode.is_some();
            }
            SONY_TAG_METERING_MODE if count == 1 && field_type == 3 => {
                let mode = read_u16(val_bytes, 0, le);
                if matches!(mode, 0x100 | 0x200 | 0x301 | 0x302 | 0x400 | 0x500) {
                    info.sony_metering_mode = Some(mode);
                    found_any = true;
                }
            }
            SONY_TAG_RELEASE_MODE if count == 1 && (field_type == 3 || field_type == 4) => {
                let raw_val = if field_type == 3 {
                    u32::from(read_u16(val_bytes, 0, le))
                } else {
                    read_u32(val_bytes, 0, le)
                };
                if raw_val != 0xFFFF {
                    info.release_mode = Some(match raw_val {
                        0 => CameraReleaseMode::Normal,
                        2 => CameraReleaseMode::Continuous,
                        5 => CameraReleaseMode::ExposureBracketing,
                        6 => CameraReleaseMode::WbBracketing,
                        8 => CameraReleaseMode::DroBracketing,
                        _ => CameraReleaseMode::Other,
                    });
                    found_any = true;
                }
            }
            SONY_TAG_SEQUENCE_NUMBER if count == 1 && (field_type == 3 || field_type == 4) => {
                let raw_val = if field_type == 3 {
                    u32::from(read_u16(val_bytes, 0, le))
                } else {
                    read_u32(val_bytes, 0, le)
                };
                if raw_val != 0xFFFF {
                    info.burst_sequence_number = Some(raw_val);
                    found_any = true;
                }
            }
            SONY_TAG_FOCUS_LOCATION if count == 4 && field_type == 3 => {
                let offset = read_u32(val_bytes, 0, le) as usize;
                location = read_sony_focus_location(offset, tiff_buf, maker_note, ifd_slice, le);
            }
            _ => {}
        }
    }

    if let Some(coords) = location
        && info.focus_mode.as_deref() != Some("MF")
    {
        info.set_focus(coords, "sony-focus-location", orientation);
    }
    (found_any || info.focus_point_norm.is_some()).then_some(info)
}

fn pick_ifd_endianness(ifd_slice: &[u8], preferred_le: bool) -> Option<(bool, usize)> {
    let max_fit = (ifd_slice.len().saturating_sub(2)) / 12;
    if max_fit == 0 {
        return None;
    }
    let c_pref = read_u16(ifd_slice, 0, preferred_le) as usize;
    if (1..=512).contains(&c_pref) && c_pref <= max_fit + 8 {
        return Some((preferred_le, c_pref));
    }
    let c_alt = read_u16(ifd_slice, 0, !preferred_le) as usize;
    if (1..=512).contains(&c_alt) && c_alt <= max_fit + 8 {
        return Some((!preferred_le, c_alt));
    }
    None
}

fn read_sony_focus_location(
    offset: usize,
    tiff_buf: &[u8],
    maker_note: &[u8],
    ifd_slice: &[u8],
    le: bool,
) -> Option<[u16; 4]> {
    // Sony ILCE ARW & JPEG MakerNotes store value offsets relative to the EXIF TIFF header,
    // while some legacy/re-encoded files store offsets relative to the MakerNote or IFD start.
    // Validate against plausible sensor frame dimensions and in-bounds focus coordinates.
    for buf in [tiff_buf, maker_note, ifd_slice] {
        if let Some(vals) = read_u16x4_at(buf, offset, le)
            && is_plausible_focus_location(vals)
        {
            return Some(vals);
        }
    }
    None
}

fn read_u16x4_at(buf: &[u8], offset: usize, le: bool) -> Option<[u16; 4]> {
    let end = offset.checked_add(8)?;
    let slice = buf.get(offset..end)?;
    Some([
        read_u16(slice, 0, le),
        read_u16(slice, 2, le),
        read_u16(slice, 4, le),
        read_u16(slice, 6, le),
    ])
}

fn is_plausible_focus_location([fw, fh, fx, fy]: [u16; 4]) -> bool {
    if !(320..=24_000).contains(&fw) || !(240..=24_000).contains(&fh) {
        return false;
    }
    if (fx == 0 && fy == 0) || fx >= fw || fy >= fh {
        return false;
    }
    let aspect = f32::from(fw) / f32::from(fh);
    (0.45..=2.6).contains(&aspect)
}

/// Transform a normalized `(x, y)` coordinate in unrotated sensor space into display-oriented
/// image coordinates according to EXIF Orientation (`1..=8`).
pub(crate) fn apply_exif_orientation_to_point(
    [x, y]: [f32; 2],
    orientation: Option<u16>,
) -> [f32; 2] {
    let (nx, ny) = match orientation.unwrap_or(1) {
        2 => (1.0 - x, y),       // FlipH
        3 => (1.0 - x, 1.0 - y), // Rotate180
        4 => (x, 1.0 - y),       // FlipV
        5 => (y, x),             // Transpose
        6 => (1.0 - y, x),       // Rotate90 CW
        7 => (1.0 - y, 1.0 - x), // Transverse
        8 => (y, 1.0 - x),       // Rotate270 CW (90 CCW)
        _ => (x, y),             // Normal
    };
    [nx.clamp(0.0, 1.0), ny.clamp(0.0, 1.0)]
}

#[inline]
pub(crate) fn read_u16(bytes: &[u8], offset: usize, le: bool) -> u16 {
    let pair = [bytes[offset], bytes[offset + 1]];
    if le {
        u16::from_le_bytes(pair)
    } else {
        u16::from_be_bytes(pair)
    }
}

#[inline]
pub(crate) fn read_u32(bytes: &[u8], offset: usize, le: bool) -> u32 {
    let quad = [
        bytes[offset],
        bytes[offset + 1],
        bytes[offset + 2],
        bytes[offset + 3],
    ];
    if le {
        u32::from_le_bytes(quad)
    } else {
        u32::from_be_bytes(quad)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn push_ifd_entry(buf: &mut Vec<u8>, tag: u16, field_type: u16, count: u32, val: [u8; 4]) {
        buf.extend_from_slice(&tag.to_le_bytes());
        buf.extend_from_slice(&field_type.to_le_bytes());
        buf.extend_from_slice(&count.to_le_bytes());
        buf.extend_from_slice(&val);
    }

    #[test]
    fn parses_modern_sony_ilce_headerless_maker_note() {
        // Simulate a Sony A7C II (ILCE-7CM2) TIFF buffer where MakerNote starts at offset 32
        // and FocusLocation (0x2027) points to TIFF-relative offset 120.
        let mut tiff = vec![0u8; 32];
        let focus_offset: u32 = 120;

        let mut mn = Vec::new();
        mn.extend_from_slice(&3u16.to_le_bytes()); // 3 entries
        push_ifd_entry(
            &mut mn,
            SONY_TAG_FOCUS_LOCATION,
            3,
            4,
            focus_offset.to_le_bytes(),
        );
        push_ifd_entry(&mut mn, SONY_TAG_RELEASE_MODE, 3, 1, [2, 0, 0, 0]); // Continuous
        push_ifd_entry(&mut mn, SONY_TAG_SEQUENCE_NUMBER, 3, 1, [7, 0, 0, 0]); // 7th frame
        tiff.extend_from_slice(&mn);
        tiff.resize(focus_offset as usize, 0);
        // 7008 x 4672 A7C II frame, focus at (1752, 2336) => (0.25, 0.50)
        for v in [7008u16, 4672, 1752, 2336] {
            tiff.extend_from_slice(&v.to_le_bytes());
        }

        let parsed = parse_sony_maker_note(&mn, &tiff, true, Some(1)).expect("parsed");
        assert_eq!(parsed.vendor.as_deref(), Some("sony"));
        assert_eq!(parsed.release_mode, Some(CameraReleaseMode::Continuous));
        assert_eq!(parsed.burst_sequence_number, Some(7));
        let pt = parsed.focus_point_norm.expect("focus point");
        assert!((pt[0] - 0.25).abs() < 1e-4);
        assert!((pt[1] - 0.50).abs() < 1e-4);
        assert_eq!(parsed.focus_frame_size, Some([7008, 4672]));

        // Verify EXIF Orientation 6 (90° CW portrait) rotates (0.25, 0.50) -> (0.50, 0.25)
        let portrait = parse_sony_maker_note(&mn, &tiff, true, Some(6)).expect("portrait");
        let ppt = portrait.focus_point_norm.expect("portrait focus");
        assert!((ppt[0] - 0.50).abs() < 1e-4);
        assert!((ppt[1] - 0.25).abs() < 1e-4);

        // A manual focus report takes precedence over stale coordinates, irrespective of tag order.
        mn[..2].copy_from_slice(&4u16.to_le_bytes());
        push_ifd_entry(&mut mn, SONY_TAG_FOCUS_MODE, 1, 1, [0; 4]);
        let mf = parse_sony_maker_note(&mn, &tiff, true, Some(1)).unwrap();
        assert_eq!(mf.focus_mode.as_deref(), Some("MF"));
        assert_eq!(mf.focus_point_norm, None);
        assert_eq!(mf.focus_point_source, None);
    }

    #[test]
    fn nikon_requires_explicit_coordinates_and_known_layout() {
        let mut tiff = b"II*\0\x08\0\0\0\x01\0".to_vec();
        push_ifd_entry(&mut tiff, 0x00b7, 7, 80, 26u32.to_le_bytes());
        tiff.resize(26 + 80, 0);
        tiff[26..30].copy_from_slice(b"0401");
        tiff[26 + 7] = 1;
        for (i, value) in [6000u16, 4000, 4500, 800].into_iter().enumerate() {
            let pos = 26 + 62 + i * 2;
            tiff[pos..pos + 2].copy_from_slice(&value.to_le_bytes());
        }
        let point =
            |bytes: &[u8]| parse_nikon_maker_note(bytes, Some(8)).and_then(|m| m.focus_point_norm);
        assert_eq!(point(&tiff), Some([0.2, 0.25]));
        assert_eq!(point(&tiff[..100]), None);
        tiff[26 + 7] = 0;
        assert_eq!(point(&tiff), None);
        tiff[26 + 7] = 1;
        tiff[26..30].copy_from_slice(b"0300");
        assert_eq!(point(&tiff), None);
    }

    #[test]
    fn fuji_requires_af_and_valid_reference_dimensions() {
        let mut note = b"FUJIFILM\x0c\0\0\0\x02\0".to_vec();
        push_ifd_entry(&mut note, 0x1021, 3, 1, [0; 4]);
        push_ifd_entry(&mut note, 0x1023, 3, 2, [100, 0, 150, 0]);
        let point = |bytes: &[u8], dims| {
            parse_fujifilm_maker_note(bytes, dims, Some(2)).and_then(|m| m.focus_point_norm)
        };
        assert_eq!(point(&note, Some((400, 300))), Some([0.75, 0.5]));
        assert_eq!(point(&note, None), None);
        assert_eq!(point(&note, Some((0, 0))), None);
        note[14 + 8] = 1;
        assert_eq!(point(&note, Some((400, 300))), None);
        note[8..12].copy_from_slice(&u32::MAX.to_le_bytes());
        assert_eq!(point(&note, Some((400, 300))), None);
    }

    #[test]
    fn parses_legacy_sony_dsc_prefixed_maker_note() {
        let mut mn = Vec::new();
        mn.extend_from_slice(b"SONY DSC \0\0\0");
        mn.extend_from_slice(&2u16.to_le_bytes());
        push_ifd_entry(&mut mn, SONY_TAG_RELEASE_MODE, 3, 1, [0, 0, 0, 0]); // Normal
        push_ifd_entry(&mut mn, SONY_TAG_SEQUENCE_NUMBER, 3, 1, [0, 0, 0, 0]); // Single

        let parsed = parse_sony_maker_note(&mn, &[], true, Some(1)).expect("parsed");
        assert_eq!(parsed.release_mode, Some(CameraReleaseMode::Normal));
        assert_eq!(parsed.burst_sequence_number, Some(0));
        assert_eq!(parsed.focus_point_norm, None);
    }
}
