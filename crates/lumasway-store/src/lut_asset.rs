//! Bounded, format-specific project LUT decoding. The original file is
//! preserved byte-for-byte, including integer samples and text metadata.

use crate::StoreError;
use image::{DynamicImage, ImageDecoder, Limits, codecs::png::PngDecoder};
use lumasway_color::{Lut3d, MAX_LUT_BYTES};
use sha2::{Digest, Sha256};
use std::fs::File;
use std::io::{Cursor, Read};
use std::path::Path;

pub(super) fn extension(path: &Path) -> Result<&'static str, StoreError> {
    let suffix = path.extension().and_then(|v| v.to_str()).unwrap_or("");
    ["cube", "3dl", "csp", "png"]
        .into_iter()
        .find(|&ext| suffix.eq_ignore_ascii_case(ext))
        .ok_or_else(|| {
            StoreError::InvalidLut("expected a .cube, .3dl, .csp or Hald CLUT .png file".into())
        })
}

/// A project must retain its source LUT bytes. A legacy reader only handles
/// conventional case-sensitive 3D Cube headers and ignores e.g. INPUT_RANGE.
pub(super) fn requires_v2(ext: &str, bytes: &[u8], table: &Lut3d) -> bool {
    if ext != "cube" || table.is_1d() {
        return true;
    }
    // v1 clamped very narrow domains to an epsilon.
    if (0..3).any(|i| table.domain_max[i] - table.domain_min[i] < 1e-6) {
        return true;
    }
    let Ok(text) = std::str::from_utf8(bytes) else {
        return true;
    };
    text.starts_with('\u{feff}')
        || text.lines().any(|line| {
            if line.contains('\r') {
                return true; // bare CR separators
            }
            let line = line.trim_start();
            if line.is_empty() || line.starts_with('#') || line.starts_with("TITLE") {
                return false;
            }
            // v1 parsed inline comments as data, including numbers in the comment.
            line.contains('#')
                || (line.starts_with(|c: char| c.is_ascii_alphabetic())
                    && !matches!(
                        line.split_whitespace().next(),
                        Some("LUT_3D_SIZE" | "DOMAIN_MIN" | "DOMAIN_MAX")
                    ))
        })
}

pub(super) fn read(
    file: &File,
    path: &Path,
    expected_sha256: Option<&str>,
) -> Result<(Vec<u8>, Lut3d), StoreError> {
    let ext = extension(path)?;
    let meta = file.metadata()?;
    let too_large = || StoreError::InvalidLut("LUT exceeds the 32 MiB limit".into());
    if !meta.is_file() {
        return Err(StoreError::InvalidLut("expected a regular LUT file".into()));
    }
    if meta.len() > MAX_LUT_BYTES as u64 {
        return Err(too_large());
    }
    let mut bytes = Vec::with_capacity(meta.len() as usize);
    file.take(MAX_LUT_BYTES as u64 + 1)
        .read_to_end(&mut bytes)?;
    if bytes.len() > MAX_LUT_BYTES {
        return Err(too_large());
    }
    if let Some(expected) = expected_sha256
        && !hex::encode(Sha256::digest(&bytes)).eq_ignore_ascii_case(expected)
    {
        return Err(StoreError::InvalidLut(
            "Stored LUT failed SHA-256 verification. Reimport the original LUT to repair it."
                .into(),
        ));
    }
    let table = if ext == "png" {
        hald_png(&bytes)
    } else {
        let text = std::str::from_utf8(&bytes)
            .map_err(|_| StoreError::InvalidLut("expected UTF-8 LUT data".into()))?;
        match ext {
            "3dl" => Lut3d::parse_3dl_checked(text),
            "csp" => Lut3d::parse_csp_checked(text),
            _ => Lut3d::parse_cube_checked(text),
        }
    }
    .map_err(StoreError::InvalidLut)?;
    Ok((bytes, table))
}

pub(super) fn hald_png(bytes: &[u8]) -> Result<Lut3d, String> {
    // Level L is L³ by L³ pixels. L=8 is the largest level that fits a
    // 65-point grid. Check dimensions in the decoder before pixel allocation.
    let mut limits = Limits::default();
    limits.max_image_width = Some(512);
    limits.max_image_height = Some(512);
    limits.max_alloc = Some(MAX_LUT_BYTES as u64);
    let err = |e: image::ImageError| format!("invalid Hald CLUT PNG (levels 2–8): {e}");
    let decoder = PngDecoder::with_limits(Cursor::new(bytes), limits).map_err(err)?;
    let (w, h) = decoder.dimensions();
    let level = (2u32..=8)
        .find(|n| n.pow(3) == w && w == h)
        .ok_or("expected a square Hald CLUT PNG (levels 2–8)")?;
    if decoder.is_apng().map_err(err)? {
        return Err("animated PNG cannot be used as a Hald CLUT".into());
    }

    // Hald stores raw channel codes, red fastest, in raster order.
    // Never apply a display profile, EXIF orientation or alpha compositing.
    let pixels = DynamicImage::from_decoder(decoder)
        .map_err(err)?
        .into_rgba16();
    let mut data = Vec::with_capacity((w * h) as usize);
    for pixel in pixels.pixels() {
        let [r, g, b, alpha] = pixel.0;
        if alpha != u16::MAX {
            return Err("Hald CLUT PNG must be fully opaque".into());
        }
        data.push([r, g, b].map(|v| f32::from(v) / 65535.0));
    }
    Ok(Lut3d {
        input_mesh: None,
        size: level.pow(2) as usize,
        data,
        domain_min: [0.0; 3],
        domain_max: [1.0; 3],
        title: None,
    })
}

impl crate::ProjectStore {
    /// Only publish new files. Include a manifest of active, non-default controls.
    pub fn export_cube(
        &self,
        out: &Path,
        size: usize,
        strength: f32,
    ) -> Result<serde_json::Value, String> {
        use std::io::Write;
        let dir = out
            .parent()
            .filter(|d| !d.as_os_str().is_empty())
            .unwrap_or(Path::new("."))
            .canonicalize()
            .map_err(|e| e.to_string())?;
        if !out
            .extension()
            .is_some_and(|s| s.eq_ignore_ascii_case("cube"))
            || dir.starts_with(self.root().canonicalize().map_err(|e| e.to_string())?)
        {
            return Err("Choose a new .cube file outside the project".into());
        }
        let info = self.inspect().map_err(|e| e.to_string())?;
        let mut recipe = info.recipe;
        let neutral = lumasway_contract::EditRecipe::default();
        let (included, skipped): (Vec<_>, Vec<_>) = lumasway_contract::control_catalog()
            .into_iter()
            .map(|spec| spec.id)
            .filter(|id| recipe.get(id) != neutral.get(id))
            .partition(|id| {
                ["hsl.", "grading.", "point.", "curve."]
                    .iter()
                    .any(|prefix| id.starts_with(prefix))
                    || matches!(id.as_str(), "look.lut" | "effects.fade")
                    || (id.starts_with("film.")
                        && !matches!(id.as_str(), "film.bloom" | "film.halation"))
            });
        recipe.look_mask = None;
        let assets = self.render_assets(&recipe).map_err(|e| e.to_string())?;
        let (data, report) = lumasway_imaging::look::bake(&recipe, &assets, size, strength)
            .map_err(|e| e.to_string())?;
        let mut temp = tempfile::NamedTempFile::new_in(&dir).map_err(|e| e.to_string())?;
        temp.write_all(data.as_bytes())
            .and_then(|()| temp.as_file().sync_all())
            .map_err(|e| e.to_string())?;
        temp.persist_noclobber(out).map_err(|e| e.to_string())?;
        Ok(
            serde_json::json!({"out":out,"revision":info.current_revision,"included":included,
            "skipped":skipped,"roundTrip":report,"bytesWritten":data.len()}),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ProjectStore;
    use image::{ImageBuffer, Rgb, Rgba};
    use lumasway_contract::{EditOperation, EditPlan, InputClassification, SCHEMA_VERSION};
    use std::fs;
    use tempfile::tempdir;

    #[test]
    fn project_upgrades_only_for_cube_features_the_legacy_reader_cannot_reproduce() {
        let dir = tempdir().unwrap();
        let photo = dir.path().join("photo.jpg");
        fs::write(&photo, b"original").unwrap();
        let path = dir.path().join("look.cube");
        let data = "0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n";
        let legacy = format!(
            "# LUT_3D_INPUT_RANGE in a comment\nTITLE \"Film #1\"\nLUT_3D_SIZE 2\nDOMAIN_MIN -1 0 0\nDOMAIN_MAX 1 2 3\n{data}"
        );
        for (i, header) in [
            "LUT_3D_SIZE 2\nLUT_3D_INPUT_RANGE 0.25 0.75\n",
            "lut_3d_size 2\n",
            "LUT_3D_SIZE 2\ndomain_min -1 0 0\n",
            "LUT_3D_SIZE 2 # revised\n",
            "\u{feff}LUT_3D_SIZE 2\n",
            "LUT_3D_SIZE 2\rDOMAIN_MAX 1 2 3\r",
            "LUT_3D_SIZE 2\nDOMAIN_MAX 0.0000001 1 1\n",
        ]
        .iter()
        .enumerate()
        {
            let store = ProjectStore::create(
                &dir.path().join(format!("{i}.photoproj")),
                &photo,
                false,
                InputClassification::Raster,
                "test",
                40,
                30,
            )
            .unwrap();
            assert_eq!(store.inspect().unwrap().format_version, 1);
            fs::write(&path, &legacy).unwrap();
            store.import_lut(&path, None).unwrap();
            assert_eq!(store.inspect().unwrap().format_version, 1);
            fs::write(&path, format!("{header}{data}")).unwrap();
            store.import_lut(&path, None).unwrap();
            assert_eq!(store.inspect().unwrap().format_version, 2, "{header}");
            fs::write(&path, &legacy).unwrap();
            store.import_lut(&path, None).unwrap();
            let info = ProjectStore::open(store.root()).unwrap().inspect().unwrap();
            assert_eq!(info.format_version, 2);
            assert_eq!(info.current_revision, 0);
            assert!(!info.read_only);
        }
    }

    #[test]
    fn stored_luts_reopen_without_the_source_and_share_one_sampler() {
        let dir = tempdir().unwrap();
        let path = dir.path();
        let photo = path.join("original.jpg");
        fs::write(&photo, b"test photo").unwrap();
        let store = ProjectStore::create(
            &path.join("reopen.photoproj"),
            &photo,
            true,
            InputClassification::Raster,
            "test",
            64,
            64,
        )
        .unwrap();
        fs::write(path.join("invert.CUBE"), "LUT_1D_SIZE 2\n1 1 1\n0 0 0\n").unwrap();
        fs::write(
            path.join("invert.csp"),
            format!(
                "CSPLUTV100\n1D\n{}2\n1 1 1\n0 0 0\n",
                "2\n0 1\n0 1\n".repeat(3)
            ),
        )
        .unwrap();
        fs::write(path.join("swap.3dl"),
            "0 1023\n0 0 0\n1023 0 0\n0 1023 0\n1023 1023 0\n0 0 1023\n1023 0 1023\n0 1023 1023\n1023 1023 1023\n").unwrap();
        ImageBuffer::from_fn(8, 8, |x, y| {
            let i = (y * 8 + x) as u16;
            Rgb([i / 16, i / 4 % 4, i % 4].map(|v| v * 21845u16))
        })
        .save(path.join("swap.png"))
        .unwrap();
        ImageBuffer::from_fn(8, 8, |x, y| {
            let i = (y * 8 + x) as u8;
            Rgb([i % 4, i / 4 % 4, i / 16].map(|v| v * 85u8))
        })
        .save(path.join("identity.png"))
        .unwrap();

        let input = [0.125, 0.25, 0.75];
        for (i, filename) in [
            "invert.CUBE",
            "invert.csp",
            "swap.3dl",
            "swap.png",
            "identity.png",
        ]
        .iter()
        .enumerate()
        {
            let source = path.join(filename);
            let record = store.import_lut(&source, None).unwrap();
            let replay = store.import_lut(&source, Some("Renamed".into())).unwrap();
            assert_eq!(record.sha256, replay.sha256);
            assert_eq!(
                fs::read(store.root().join(&record.relative_path)).unwrap(),
                fs::read(&source).unwrap()
            );
            fs::remove_file(&source).unwrap();
            let reopened = ProjectStore::open(store.root()).unwrap();
            assert_eq!(reopened.inspect().unwrap().format_version, 2);
            let inventory = reopened.inspect().unwrap().luts;
            assert_eq!(inventory.len(), i + 1);
            assert_eq!(inventory[i], replay);
            let lut = reopened.load_shared_lut(&record.sha256).unwrap();
            assert_eq!(*lut, reopened.load_lut(&record.sha256).unwrap());
            let expected = match i {
                0 | 1 => [0.875, 0.75, 0.25],
                2 | 3 => [0.75, 0.25, 0.125],
                _ => input,
            };
            for (value, wanted) in lut.apply(input).into_iter().zip(expected) {
                assert!(
                    (value - wanted).abs() < 1e-6,
                    "{filename}: {value} != {wanted}"
                );
            }
        }
        assert_eq!(store.inspect().unwrap().current_revision, 0);
    }

    #[test]
    fn invalid_luts_do_not_change_the_project() {
        let dir = tempdir().unwrap();
        let path = dir.path();
        let photo = path.join("test.jpg");
        fs::write(&photo, b"test").unwrap();
        let store = ProjectStore::create(
            &path.join("invalid.photoproj"),
            &photo,
            true,
            InputClassification::Raster,
            "test",
            32,
            32,
        )
        .unwrap();
        let source = path.join("image.png");
        for (w, h, alpha) in [(8, 9, 255u8), (8, 8, 254), (1024, 1024, 255)] {
            ImageBuffer::from_pixel(w, h, Rgba([1, 2, 3, alpha]))
                .save(&source)
                .unwrap();
            assert!(matches!(
                store.import_lut(&source, None),
                Err(StoreError::InvalidLut(_))
            ));
        }
        let sparse = path.join("oversized.cube");
        File::create(&sparse)
            .unwrap()
            .set_len(MAX_LUT_BYTES as u64 + 1)
            .unwrap();
        assert!(matches!(
            store.import_lut(&sparse, None),
            Err(StoreError::InvalidLut(_))
        ));
        assert!(store.inspect().unwrap().luts.is_empty());
        assert_eq!(store.inspect().unwrap().format_version, 1);
        assert_eq!(
            fs::read_dir(store.root().join("assets/luts"))
                .unwrap()
                .count(),
            0
        );
    }

    #[cfg(unix)]
    #[test]
    fn reimport_repairs_a_regular_file_without_following_asset_links() {
        use std::os::unix::fs::symlink;
        let dir = tempdir().unwrap();
        let photo = dir.path().join("photo.jpg");
        fs::write(&photo, b"original").unwrap();
        let store = ProjectStore::create(
            &dir.path().join("links.photoproj"),
            &photo,
            false,
            InputClassification::Raster,
            "test",
            64,
            64,
        )
        .unwrap();
        let source = dir.path().join("identity.cube");
        fs::write(&source, "LUT_1D_SIZE 2\n0 0 0\n1 1 1").unwrap();
        let record = store.import_lut(&source, None).unwrap();
        let asset = store.root().join(&record.relative_path);
        let plan = EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: store.inspect().unwrap().asset_id,
            base_revision: 0,
            request_id: "select-lut".into(),
            summary: None,
            intent_understanding: None,
            operations: vec![EditOperation::Set {
                id: "look.lut".into(),
                value: serde_json::json!({"sha256": record.sha256, "strength": 1.0}),
                reason: None,
            }],
        };
        fs::write(&asset, "LUT_1D_SIZE 2\n1 1 1\n0 0 0").unwrap();
        assert!(
            store
                .load_lut(&record.sha256)
                .unwrap_err()
                .to_string()
                .contains("SHA-256")
        );
        assert!(store.apply_plan(&plan, 1.0, false).is_err());
        assert_eq!(store.inspect().unwrap().current_revision, 0);
        assert_eq!(store.import_lut(&source, None).unwrap(), record);
        store.apply_plan(&plan, 1.0, false).unwrap();
        store.undo().unwrap();
        fs::remove_file(&asset).unwrap();
        assert!(store.redo().is_err());
        assert_eq!(store.inspect().unwrap().current_revision, 2);
        store.import_lut(&source, None).unwrap();
        store.redo().unwrap();
        fs::remove_file(&asset).unwrap();
        symlink(&photo, &asset).unwrap();
        assert!(store.load_shared_lut(&record.sha256).is_err());
        assert!(store.import_lut(&source, None).is_err());
        assert_eq!(fs::read(&photo).unwrap(), b"original");
    }
}
