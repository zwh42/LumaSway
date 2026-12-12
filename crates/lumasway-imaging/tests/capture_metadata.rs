use lumasway_imaging::{ScanOptions, read_photo_metadata, scan_and_group_directory};
use std::{fs, io::Cursor, path::Path};
use tiff::encoder::{Rational, SRational, TiffEncoder};
use tiff::tags::Tag;

// Generate directories rather than shipping a camera file or real location data.
fn capture_tiff() -> Vec<u8> {
    let mut bytes = Cursor::new(Vec::new());
    {
        let mut encoder = TiffEncoder::new(&mut bytes).unwrap();
        let mut capture = encoder.extra_directory().unwrap();
        for (tag, value) in [
            (0x8822, 3u16),
            (0x8827, 400),
            (0x9207, 3),
            (0x9208, 1),
            (0x9209, 0x19),
            (0xa402, 2),
            (0xa403, 1),
            (0xa405, 75),
            (0xa406, 2),
            (0xa217, 2),
        ] {
            capture.write_tag(Tag::Unknown(tag), value).unwrap();
        }
        for (tag, value) in [
            (0x9003, "2026:12:12 12:45:00"),
            (0x9291, "056"),
            (0x9011, "+08:00"),
            (0xa433, "Manufacturer"),
            (0xa434, "50 mm f/1.4"),
            (0xa430, "Private Name"),
            (0xa431, "Private Serial"),
            (0xa435, "Private Lens"),
        ] {
            capture.write_tag(Tag::Unknown(tag), value).unwrap();
        }
        capture
            .write_tag(Tag::Unknown(0x9214), &[100u16, 150, 80, 100][..])
            .unwrap();
        capture
            .write_tag(Tag::Unknown(0x9204), SRational { n: -1, d: 3 })
            .unwrap();
        for (tag, n, d) in [
            (0x829a, 4, 5),
            (0x920a, 50, 1),
            (0x829d, 14, 10),
            (0x9206, 15, 10),
            (0xa404, 0, 0),
        ] {
            capture
                .write_tag(Tag::Unknown(tag), Rational { n, d })
                .unwrap();
        }
        let offset = capture.finish_with_offsets().unwrap().offset;
        let mut root = encoder.image_directory().unwrap();
        root.write_tag(Tag::Orientation, 6u16).unwrap();
        root.write_tag(Tag::Make, "Camera Maker").unwrap();
        root.write_tag(Tag::Model, "Camera Model").unwrap();
        root.write_tag(Tag::ImageWidth, 400u32).unwrap();
        root.write_tag(Tag::ImageLength, 300u32).unwrap();
        root.write_tag(Tag::ExifDirectory, offset).unwrap();
        root.finish().unwrap();
    }
    bytes.into_inner()
}

#[test]
fn camera_fields_are_private_consistent_and_subject_is_not_autofocus() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("photo.tif");
    let input = capture_tiff();
    fs::write(&path, &input).unwrap();
    let item = read_photo_metadata(&path).unwrap();
    assert_eq!(item.time_source, "exif-original");
    assert_eq!(
        item.capture_time_iso.as_deref(),
        Some("2026-12-12T12:45:00.056")
    );
    assert_eq!(item.offset_time.as_deref(), Some("+08:00"));
    assert_eq!(item.exposure_time.as_deref(), Some("0.8s"));
    assert_eq!(item.exposure_bias_ev, Some(-1.0 / 3.0));
    assert_eq!(item.subject_distance_m, Some(1.5));
    assert_eq!(item.digital_zoom_ratio, None);
    assert_eq!(item.focus_point_norm, None);
    assert_eq!(item.subject_point_norm, Some([0.5, 0.25]));
    let value = serde_json::to_value(&item).unwrap();
    assert_eq!(value["subjectArea"], serde_json::json!([100, 150, 80, 100]));
    assert_eq!(value["lensMake"], "Manufacturer");
    for (key, value_expected) in [
        ("meteringMode", 3),
        ("exposureProgram", 3),
        ("exposureMode", 2),
        ("iso", 400),
        ("whiteBalance", 1),
        ("lightSource", 1),
        ("flash", 0x19),
        ("focalLength35mm", 75),
    ] {
        assert_eq!(value[key], value_expected, "{key}");
    }
    assert!(!value.to_string().contains("Private"));
    let catalog = scan_and_group_directory(
        dir.path(),
        &ScanOptions {
            metadata_only: true,
            ..Default::default()
        },
    )
    .unwrap();
    assert_eq!(catalog.items[0].metadata, item);
    assert_eq!(fs::read(path).unwrap(), input);
}

#[test]
fn untagged_raster_reports_dimensions_without_inventing_capture_or_camera_data() {
    let dir = tempfile::tempdir().unwrap();
    let file = dir.path().join("plain.png");
    assert!(read_photo_metadata(&file).is_err());
    assert!(read_photo_metadata(dir.path()).is_err());
    image::RgbImage::new(40, 30).save(&file).unwrap();
    let m = read_photo_metadata(&file).unwrap();
    assert_eq!((m.width, m.height), (Some(40), Some(30)));
    assert_eq!(m.time_source, "file-mtime");
    assert!(
        m.focus_point_norm.is_none() && m.subject_point_norm.is_none() && m.metering_mode.is_none()
    );
}

#[test]
#[ignore = "requires downloaded CC0 RAW corpus, set LUMASWAY_RAW_CORPUS"]
fn raw_corpus_metadata_and_focus() {
    let dir = std::env::var_os("LUMASWAY_RAW_CORPUS").unwrap();
    let dir = Path::new(&dir);
    let catalog = scan_and_group_directory(
        dir,
        &ScanOptions {
            metadata_only: true,
            ..Default::default()
        },
    )
    .unwrap();
    for item in &catalog.items {
        let m = read_photo_metadata(Path::new(&item.primary_path)).unwrap();
        assert_eq!(item.metadata, m);
        eprintln!(
            "{} {:?} {:?} {:?} {:?} {:?} {:?} {:?} {:?} {:?}",
            item.display_name,
            m.camera_model,
            m.metering_mode,
            m.width,
            m.height,
            m.focus_mode,
            m.focus_point_source,
            m.focus_frame_size,
            m.focus_point_norm,
            m.subject_point_norm
        );
    }
    for (file, source, x, y) in [
        ("arw-sony-a7c2-aps-c.arw", "sony-focus-location", 0.5, 0.5),
        (
            "arw-sony-a7m4-lossless-m.arw",
            "sony-focus-location",
            3482. / 7008.,
            2306. / 4672.,
        ),
        ("nef-nikon-zf-he.nef", "nikon-af-info-2", 3023. / 6048., 0.5),
        (
            "nef-nikon-zf-lossless.nef",
            "nikon-af-info-2",
            3023. / 6048.,
            0.5,
        ),
        (
            "raf-fuji-xt5-6122.raf",
            "fujifilm-focus-pixel",
            2207. / 4416.,
            0.5,
        ),
    ] {
        let m = read_photo_metadata(&dir.join(file)).unwrap();
        assert_eq!(m.focus_point_source.as_deref(), Some(source), "{file}");
        assert_eq!(m.focus_point_norm, Some([x, y]), "{file}");
        assert_eq!(m.metering_mode, Some(5), "{file}");
    }
    let apple = read_photo_metadata(&dir.join("dng-apple-iphone12pro-proraw.dng")).unwrap();
    assert!(apple.subject_point_norm.is_some() && apple.focus_point_norm.is_none());
    let canon = read_photo_metadata(&dir.join("cr3-canon-r6m2-craw.cr3")).unwrap();
    assert_eq!(canon.metering_mode, Some(5));
    let olympus = read_photo_metadata(&dir.join("orf-olympus-em10iii.orf")).unwrap();
    assert_eq!(olympus.metering_mode, Some(3));
}
