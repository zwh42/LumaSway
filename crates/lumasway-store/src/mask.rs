//! Project-owned, content-addressed grayscale adjustment masks.

#[cfg(unix)]
use super::FileVersion;
use super::asset::{Asset, is_digest};
use super::{
    EXTENDED_ASSET_FORMAT_VERSION, LutRecord, ProjectInspect, ProjectStore, StoreError,
    write_atomic_json,
};
use lumasway_contract::EditRecipe;
use lumasway_imaging::{
    RenderAssets,
    mask::{MAX_MASK_BYTES, Mask},
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fs::File;
use std::io::Read;
use std::path::Path;
use std::sync::Arc;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MaskRecord {
    pub sha256: String,
    pub name: String,
    pub relative_path: String,
    pub width: u32,
    pub height: u32,
}

#[cfg(unix)]
#[derive(Debug)]
pub(super) struct CachedMask {
    sha256: String,
    version: FileVersion,
    mask: Arc<Mask>,
}

pub fn known_assets(luts: &[LutRecord], masks: &[MaskRecord]) -> Vec<String> {
    // LUT references use plain SHA-256. Keep them separate from mask references.
    luts.iter()
        .filter(|lut| is_digest(&lut.sha256))
        .map(|lut| lut.sha256.clone())
        .chain(masks.iter().map(|m| format!("mask:{}", m.sha256)))
        .collect()
}

impl ProjectInspect {
    pub fn known_assets(&self) -> Vec<String> {
        known_assets(&self.luts, &self.masks)
    }
}

fn read_mask(file: &File) -> Result<Vec<u8>, StoreError> {
    let metadata = file.metadata()?;
    if !metadata.is_file() || metadata.len() > MAX_MASK_BYTES {
        return Err(StoreError::InvalidMask(
            "Select a file up to 128 MiB".into(),
        ));
    }
    let mut bytes = Vec::with_capacity(metadata.len() as usize);
    file.take(MAX_MASK_BYTES + 1).read_to_end(&mut bytes)?;
    if bytes.len() as u64 > MAX_MASK_BYTES {
        return Err(StoreError::InvalidMask("Mask exceeds 128 MiB".into()));
    }
    Ok(bytes)
}

fn check_aspect((w, h): (u32, u32), width: u32, height: u32) -> Result<(), StoreError> {
    // Allow rounding during downsizing, but never silently stretch a cropped or rotated mask.
    let a = u64::from(w) * u64::from(height);
    let b = u64::from(h) * u64::from(width);
    if a == 0 || b == 0 || a.abs_diff(b) > a.max(b) / 100 {
        return Err(StoreError::InvalidMask(format!(
            "Mask ({w}×{h}) must match the aspect ratio of the uncropped photo ({width}×{height})"
        )));
    }
    Ok(())
}

impl ProjectStore {
    /// Import an oriented, metadata-free grayscale PNG. Reimporting the same coverage
    /// updates its display name and also repairs a missing or corrupt asset.
    pub fn import_mask(&self, path: &Path) -> Result<MaskRecord, StoreError> {
        if !path.is_file() {
            return Err(StoreError::InvalidMask("Select a PNG or TIFF file".into()));
        }
        let mask =
            Mask::decode(&read_mask(&File::open(path)?)?).map_err(StoreError::InvalidMask)?;
        let (width, height) = mask.dimensions();
        let info = self.inspect_manifest()?;
        check_aspect((width, height), info.width, info.height)?;
        let png = mask.png_bytes().map_err(StoreError::InvalidMask)?;
        let digest = hex::encode(Sha256::digest(&png));
        let record = MaskRecord {
            name: path
                .file_stem()
                .map(|s| s.to_string_lossy().into_owned())
                .unwrap_or_else(|| digest[..8].to_owned()),
            relative_path: format!("assets/masks/{digest}.png"),
            sha256: digest.clone(),
            width,
            height,
        };

        let _lock = self.lock_exclusive()?;
        let mut manifest = self.read_manifest_for_write()?;
        check_aspect((width, height), manifest.width, manifest.height)?;
        Asset::Mask.publish(&self.root, &record.relative_path, &digest, &png)?;
        manifest.format_version = manifest.format_version.max(EXTENDED_ASSET_FORMAT_VERSION);
        if let Some(entry) = manifest.masks.iter_mut().find(|m| m.sha256 == digest) {
            *entry = record.clone();
        } else {
            manifest.masks.push(record.clone());
        }
        write_atomic_json(&self.root.join("manifest.json"), &manifest)?;
        Ok(record)
    }

    fn load_shared_mask(&self, sha256: &str) -> Result<Arc<Mask>, StoreError> {
        if !is_digest(sha256) {
            return Err(StoreError::InvalidMask("Expected a SHA-256 digest".into()));
        }
        let info = self.inspect_manifest()?;
        let entry = info
            .masks
            .iter()
            .find(|m| m.sha256 == sha256)
            .ok_or_else(|| {
                StoreError::InvalidMask("Mask is not registered in this project".into())
            })?;
        check_aspect((entry.width, entry.height), info.width, info.height)?;
        let path = Asset::Mask.path(&self.root, &entry.relative_path, sha256)?;
        let file = File::open(&path)?;
        #[cfg(unix)]
        let version = FileVersion::read(&file)?;
        #[cfg(unix)]
        {
            let cached = self.recent_mask.lock().unwrap_or_else(|e| e.into_inner());
            if let Some(item) = cached.as_ref().filter(|item| {
                item.sha256 == sha256
                    && item.version == version
                    && item.mask.dimensions() == (entry.width, entry.height)
            }) {
                return Ok(Arc::clone(&item.mask));
            }
        }
        let bytes = read_mask(&file)?;
        if hex::encode(Sha256::digest(&bytes)) != sha256 {
            return Err(StoreError::InvalidMask(
                "Stored mask failed SHA-256 verification".into(),
            ));
        }
        let mask = Arc::new(Mask::decode(&bytes).map_err(StoreError::InvalidMask)?);
        if mask.dimensions() != (entry.width, entry.height) {
            return Err(StoreError::InvalidMask(
                "Stored mask dimensions do not match".into(),
            ));
        }
        #[cfg(unix)]
        if FileVersion::read(&file)? == version {
            *self.recent_mask.lock().unwrap_or_else(|e| e.into_inner()) = Some(CachedMask {
                sha256: sha256.to_owned(),
                version,
                mask: Arc::clone(&mask),
            });
        }
        Ok(mask)
    }

    /// Effective coverage at working resolution, including any existing inversion.
    pub fn working_mask(&self, recipe: &EditRecipe, w: u32, h: u32) -> Result<Vec<u8>, StoreError> {
        if w.min(h) == 0 || w.max(h) > 4096 {
            return Err(StoreError::InvalidMask("Invalid working size".into()));
        }
        let reference = recipe
            .look_mask
            .as_ref()
            .ok_or_else(|| StoreError::InvalidMask("No active mask".into()))?;
        let mask = self.load_shared_mask(&reference.sha256)?;
        Ok((0..(w * h) as usize)
            .map(|i| {
                let v = (mask.sample_pixel(i, w, h) * 255.).round() as u8;
                if reference.inverted { 255 - v } else { v }
            })
            .collect())
    }

    pub fn render_assets(&self, recipe: &EditRecipe) -> Result<RenderAssets, StoreError> {
        let lut = recipe
            .look_lut
            .as_ref()
            .map(|reference| self.load_shared_lut(&reference.sha256))
            .transpose()?;
        let mask = recipe
            .look_mask
            .as_ref()
            .map(|reference| self.load_shared_mask(&reference.sha256))
            .transpose()?;
        Ok(RenderAssets { lut, mask })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::GrayImage;
    use lumasway_contract::{EditOperation, EditPlan, InputClassification, SCHEMA_VERSION};
    use std::fs;
    use std::path::PathBuf;
    use tempfile::tempdir;

    fn project(root: &Path) -> (ProjectStore, PathBuf) {
        let original = root.join("photo.jpg");
        fs::write(&original, b"original photo").unwrap();
        let store = ProjectStore::create(
            &root.join("test.photoproj"),
            &original,
            true,
            InputClassification::Raster,
            "test",
            4000,
            2000,
        )
        .unwrap();
        let source = root.join("foreground.tiff");
        GrayImage::from_raw(2, 1, vec![0, 255])
            .unwrap()
            .save(&source)
            .unwrap();
        (store, source)
    }

    fn mask_plan(info: &ProjectInspect, digest: &str) -> EditPlan {
        EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: info.asset_id.clone(),
            base_revision: info.current_revision,
            request_id: "apply-mask".into(),
            summary: None,
            intent_understanding: None,
            operations: vec![EditOperation::Set {
                id: "look.mask".into(),
                value: serde_json::json!({"sha256": digest, "inverted": true}),
                reason: None,
            }],
        }
    }

    #[test]
    fn mask_import_is_portable_deduplicated_and_undoable() {
        let dir = tempdir().unwrap();
        let (store, source) = project(dir.path());
        // Old bundles do not contain the inventory field or directory.
        let path = store.root.join("manifest.json");
        let mut legacy: serde_json::Value =
            serde_json::from_slice(&fs::read(&path).unwrap()).unwrap();
        legacy.as_object_mut().unwrap().remove("masks");
        write_atomic_json(&path, &legacy).unwrap();
        let original = store.inspect().unwrap();
        assert!(original.masks.is_empty());
        assert_eq!(original.format_version, 1);
        let record = store.import_mask(&source).unwrap();
        assert_eq!(record.name, "foreground");
        assert_eq!((record.width, record.height), (2, 1));
        assert_eq!(
            record.relative_path,
            format!("assets/masks/{}.png", record.sha256)
        );
        assert_eq!(store.import_mask(&source).unwrap(), record);
        fs::remove_file(source).unwrap();
        let info = store.inspect().unwrap();
        assert_eq!(info.format_version, 2);
        assert!(!info.read_only);
        assert_eq!(info.masks, std::slice::from_ref(&record));
        assert_eq!(info.current_revision, 0);
        assert_eq!(info.known_assets(), [format!("mask:{}", record.sha256)]);
        assert!(
            store
                .apply_plan(&mask_plan(&info, &"a".repeat(64)), 1.0, false)
                .is_err()
        );
        let plan = mask_plan(&info, &record.sha256);
        let dry_run = store.apply_plan(&plan, 1.0, true).unwrap();
        assert_eq!(store.inspect().unwrap().current_revision, 0);
        let change = store.apply_plan(&plan, 1.0, false).unwrap();
        assert_eq!(change.recipe, dry_run.recipe);
        assert!(change.recipe.look_mask.as_ref().unwrap().inverted);
        let reopened = ProjectStore::open(store.root()).unwrap();
        let first = reopened
            .render_assets(&change.recipe)
            .unwrap()
            .mask
            .unwrap();
        assert_eq!(first.sample(0.75, 0.5), 1.);
        assert_eq!(first.sample(0.25, 0.5), 0.);
        let undone = reopened.undo().unwrap();
        assert_eq!(undone.recipe, original.recipe);
        assert_eq!(undone.format_version, 2);
        assert_eq!(reopened.redo().unwrap().recipe, change.recipe);
        #[cfg(unix)]
        assert!(Arc::ptr_eq(
            &first,
            &reopened.load_shared_mask(&record.sha256).unwrap()
        ));
        let asset = reopened.root.join(record.relative_path);
        fs::write(&asset, b"corrupt").unwrap();
        assert!(reopened.render_assets(&change.recipe).is_err());
        fs::remove_file(asset).unwrap();
        assert!(reopened.render_assets(&change.recipe).is_err());
        assert_eq!(
            super::super::sha256_file(&reopened.resolve_original_path().unwrap()).unwrap(),
            original.original_sha256
        );
    }

    #[test]
    fn damaged_mask_cannot_be_committed_or_restored_until_reimport() {
        let dir = tempdir().unwrap();
        let (store, source) = project(dir.path());
        let record = store.import_mask(&source).unwrap();
        let asset = store.root.join(&record.relative_path);
        let plan = mask_plan(&store.inspect().unwrap(), &record.sha256);
        fs::write(&asset, b"corrupt").unwrap();
        assert!(store.apply_plan(&plan, 1.0, false).is_err());
        assert_eq!(store.inspect().unwrap().current_revision, 0);
        assert_eq!(record, store.import_mask(&source).unwrap());
        let applied = store.apply_plan(&plan, 1.0, false).unwrap();
        let before = store.undo().unwrap();
        fs::remove_file(&asset).unwrap();
        assert!(store.redo().is_err());
        assert_eq!(
            store.inspect().unwrap().current_revision,
            before.current_revision
        );
        assert_eq!(record, store.import_mask(&source).unwrap());
        assert_eq!(store.redo().unwrap().recipe, applied.recipe);
    }

    #[test]
    fn rejects_wrong_aspect_oversized_and_unregistered_mask_files() {
        let dir = tempdir().unwrap();
        let (store, source) = project(dir.path());
        GrayImage::new(3, 2).save(&source).unwrap();
        assert!(store.import_mask(&source).is_err());
        File::create(&source)
            .unwrap()
            .set_len(MAX_MASK_BYTES + 1)
            .unwrap();
        assert!(store.import_mask(&source).is_err());
        assert!(store.load_shared_mask("../../untrusted").is_err());
        assert!(store.load_shared_mask(&"0".repeat(64)).is_err());
        assert!(store.inspect().unwrap().masks.is_empty());
        assert_eq!(store.inspect().unwrap().format_version, 1);
    }

    #[cfg(unix)]
    #[test]
    fn mask_directory_and_file_must_not_be_symlinks() {
        use std::os::unix::fs::symlink;
        let dir = tempdir().unwrap();
        let (store, source) = project(dir.path());
        let masks = store.root.join("assets/masks");
        symlink(dir.path(), &masks).unwrap();
        assert!(store.import_mask(&source).is_err());
        fs::remove_file(&masks).unwrap();
        let record = store.import_mask(&source).unwrap();
        let asset = store.root.join(&record.relative_path);
        fs::rename(&asset, &source).unwrap();
        symlink(&source, &asset).unwrap();
        assert!(store.load_shared_mask(&record.sha256).is_err());
    }
}
