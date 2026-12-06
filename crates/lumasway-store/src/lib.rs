//! LumaSway `.photoproj` bundle store (L2).
//!
//! Deep module encapsulating:
//! - Content-addressed LUT storage (`assets/luts/<sha256>.cube`)
//! - Optional portable original copy (`assets/original/`)
//! - Advisory cross-process locking (`.photoproj/.lock`) via Rust std `File::lock`
//! - Idempotent `requestId` replay from committed history before `baseRevision` CAS
//! - Atomic commit order: write immutable history blob + `sync_all`, then atomic rename `manifest.json`
//! - Full audit history with `undo`, `redo`, SHA-256 `relink`, and forward-compatible read-only guard.

use lumasway_color::Lut3d;
use lumasway_contract::{
    ContractError, EditPlan, EditRecipe, ErrorCode, InputClassification, RecipeChange,
    apply_plan_with_strength, canonical_plan_hash,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};
use thiserror::Error;

pub const SUPPORTED_FORMAT_VERSION: u32 = 1;

#[derive(Debug, Error)]
pub enum StoreError {
    #[error("project `{0}` already exists")]
    AlreadyExists(String),
    #[error("project `{0}` not found or missing manifest.json")]
    NotFound(String),
    #[error("project formatVersion {0} is newer than supported version {SUPPORTED_FORMAT_VERSION}; opened read-only")]
    ReadOnlyNewerFormat(u32),
    #[error("assetId mismatch: plan targets `{plan}`, project holds `{project}`")]
    AssetMismatch { plan: String, project: String },
    #[error("revision conflict: plan baseRevision {plan} does not match current revision {current}")]
    RevisionConflict { plan: u64, current: u64 },
    #[error("idempotency conflict: requestId `{0}` was already committed with a different payload")]
    IdempotencyConflict(String),
    #[error("nothing to undo")]
    NothingToUndo,
    #[error("nothing to redo")]
    NothingToRedo,
    #[error("original file hash mismatch on relink: expected {expected}, got {actual}")]
    RelinkHashMismatch { expected: String, actual: String },
    #[error("original file `{0}` is missing; run `lumasway project relink` to locate it")]
    OriginalMissing(String),
    #[error("invalid LUT: {0}")]
    InvalidLut(String),
    #[error(transparent)]
    Contract(#[from] ContractError),
    #[error("storage I/O error: {0}")]
    Io(#[from] std::io::Error),
    #[error("corrupt project metadata: {0}")]
    Serde(#[from] serde_json::Error),
}

impl StoreError {
    pub fn error_code(&self) -> ErrorCode {
        match self {
            Self::AlreadyExists(_) | Self::AssetMismatch { .. } | Self::InvalidLut(_) => {
                ErrorCode::ErrInvalidInput
            }
            Self::ReadOnlyNewerFormat(_) | Self::NothingToUndo | Self::NothingToRedo => {
                ErrorCode::ErrReadOnlyProject
            }
            Self::RevisionConflict { .. } => ErrorCode::ErrRevisionConflict,
            Self::IdempotencyConflict(_) => ErrorCode::ErrIdempotencyConflict,
            Self::Contract(e) => e.error_code(),
            Self::NotFound(_)
            | Self::RelinkHashMismatch { .. }
            | Self::OriginalMissing(_)
            | Self::Io(_)
            | Self::Serde(_) => ErrorCode::ErrIoOrRender,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LutRecord {
    pub sha256: String,
    pub name: String,
    pub title: Option<String>,
    pub size: usize,
    pub relative_path: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProjectManifest {
    pub format_version: u32,
    pub asset_id: String,
    pub original_path: String,
    pub original_sha256: String,
    pub portable: bool,
    pub classification: InputClassification,
    pub decoder: String,
    pub width: u32,
    pub height: u32,
    pub current_revision: u64,
    pub recipe: EditRecipe,
    pub luts: Vec<LutRecord>,
    /// Revision numbers available for undo (excludes initial rev 0).
    pub undo_stack: Vec<u64>,
    /// Recipe snapshots pushed by undo and available for redo.
    pub redo_stack: Vec<EditRecipe>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RevisionRecord {
    pub revision: u64,
    pub parent_revision: Option<u64>,
    pub timestamp_unix: u64,
    pub kind: String,
    pub request_id: String,
    pub payload_hash: String,
    pub summary: Option<String>,
    pub recipe: EditRecipe,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProjectInspect {
    pub project_path: String,
    pub format_version: u32,
    pub read_only: bool,
    pub asset_id: String,
    pub original_path: String,
    pub original_sha256: String,
    pub original_available: bool,
    pub portable: bool,
    pub classification: InputClassification,
    pub decoder: String,
    pub width: u32,
    pub height: u32,
    pub current_revision: u64,
    pub can_undo: bool,
    pub can_redo: bool,
    pub recipe: EditRecipe,
    pub luts: Vec<LutRecord>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ApplyResult {
    pub applied: bool,
    pub dry_run: bool,
    pub idempotent_replay: bool,
    pub committed_revision: u64,
    pub current_revision: u64,
    pub changes: Vec<RecipeChange>,
    pub recipe: EditRecipe,
}

#[derive(Clone, Debug)]
pub struct ProjectStore {
    root: PathBuf,
}

pub fn sha256_file(path: &Path) -> Result<String, std::io::Error> {
    let mut file = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 65536];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hex::encode(hasher.finalize()))
}

fn unix_now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn write_atomic_json<T: Serialize>(path: &Path, value: &T) -> Result<(), StoreError> {
    let bytes = serde_json::to_vec_pretty(value)?;
    let tmp = path.with_extension("json.tmp");
    {
        let mut f = File::create(&tmp)?;
        f.write_all(&bytes)?;
        f.sync_all()?;
    }
    fs::rename(&tmp, path)?;
    Ok(())
}

impl ProjectStore {
    pub fn create(
        project_dir: &Path,
        original_path: &Path,
        portable: bool,
        classification: InputClassification,
        decoder: impl Into<String>,
        width: u32,
        height: u32,
    ) -> Result<Self, StoreError> {
        if project_dir.join("manifest.json").exists() {
            return Err(StoreError::AlreadyExists(project_dir.display().to_string()));
        }
        let abs_original = fs::canonicalize(original_path)?;
        let original_sha256 = sha256_file(&abs_original)?;

        fs::create_dir_all(project_dir.join("history"))?;
        fs::create_dir_all(project_dir.join("assets").join("luts"))?;

        let stored_original = if portable {
            let orig_dir = project_dir.join("assets").join("original");
            fs::create_dir_all(&orig_dir)?;
            let fname = abs_original
                .file_name()
                .map(|s| s.to_string_lossy().to_string())
                .unwrap_or_else(|| "original.bin".into());
            let dest = orig_dir.join(&fname);
            fs::copy(&abs_original, &dest)?;
            format!("assets/original/{fname}")
        } else {
            abs_original.display().to_string()
        };

        let asset_id = format!("asset-{}", &original_sha256[..12]);
        let recipe = EditRecipe::default();
        let manifest = ProjectManifest {
            format_version: SUPPORTED_FORMAT_VERSION,
            asset_id,
            original_path: stored_original,
            original_sha256,
            portable,
            classification,
            decoder: decoder.into(),
            width,
            height,
            current_revision: 0,
            recipe: recipe.clone(),
            luts: Vec::new(),
            undo_stack: Vec::new(),
            redo_stack: Vec::new(),
        };

        let rev0 = RevisionRecord {
            revision: 0,
            parent_revision: None,
            timestamp_unix: unix_now(),
            kind: "create".into(),
            request_id: "init-0".into(),
            payload_hash: "0".repeat(64),
            summary: Some("Initial import".into()),
            recipe,
        };

        write_atomic_json(&project_dir.join("history").join("rev-000000.json"), &rev0)?;
        write_atomic_json(&project_dir.join("manifest.json"), &manifest)?;

        Ok(Self {
            root: project_dir.to_path_buf(),
        })
    }

    pub fn open(project_dir: &Path) -> Result<Self, StoreError> {
        let manifest_path = project_dir.join("manifest.json");
        if !manifest_path.exists() {
            return Err(StoreError::NotFound(project_dir.display().to_string()));
        }
        Ok(Self {
            root: project_dir.to_path_buf(),
        })
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    fn lock_exclusive(&self) -> Result<File, StoreError> {
        let lock_path = self.root.join(".lock");
        let file = OpenOptions::new()
            .create(true)
            .read(true)
            .write(true)
            .truncate(false)
            .open(lock_path)?;
        file.lock()?;
        Ok(file)
    }

    fn read_manifest_raw(&self) -> Result<(ProjectManifest, bool), StoreError> {
        let raw = fs::read_to_string(self.root.join("manifest.json"))?;
        let val: serde_json::Value = serde_json::from_str(&raw)?;
        let ver = val
            .get("formatVersion")
            .and_then(|v| v.as_u64())
            .unwrap_or(0) as u32;
        if ver > SUPPORTED_FORMAT_VERSION {
            // Parse known subset permissively or surface read-only newer format.
            let parsed: Result<ProjectManifest, _> = serde_json::from_value(val);
            match parsed {
                Ok(m) => return Ok((m, true)),
                Err(_) => return Err(StoreError::ReadOnlyNewerFormat(ver)),
            }
        }
        let manifest: ProjectManifest = serde_json::from_value(val)?;
        Ok((manifest, false))
    }

    fn read_manifest_for_write(&self) -> Result<ProjectManifest, StoreError> {
        let (manifest, read_only) = self.read_manifest_raw()?;
        if read_only {
            return Err(StoreError::ReadOnlyNewerFormat(manifest.format_version));
        }
        Ok(manifest)
    }

    pub fn resolve_original_path(&self) -> Result<PathBuf, StoreError> {
        let (manifest, _) = self.read_manifest_raw()?;
        let p = if manifest.portable {
            self.root.join(&manifest.original_path)
        } else {
            PathBuf::from(&manifest.original_path)
        };
        if !p.exists() {
            return Err(StoreError::OriginalMissing(p.display().to_string()));
        }
        Ok(p)
    }

    pub fn inspect(&self) -> Result<ProjectInspect, StoreError> {
        let (manifest, read_only) = self.read_manifest_raw()?;
        let orig = if manifest.portable {
            self.root.join(&manifest.original_path)
        } else {
            PathBuf::from(&manifest.original_path)
        };
        Ok(ProjectInspect {
            project_path: self.root.display().to_string(),
            format_version: manifest.format_version,
            read_only,
            asset_id: manifest.asset_id,
            original_path: manifest.original_path,
            original_sha256: manifest.original_sha256,
            original_available: orig.exists(),
            portable: manifest.portable,
            classification: manifest.classification,
            decoder: manifest.decoder,
            width: manifest.width,
            height: manifest.height,
            current_revision: manifest.current_revision,
            can_undo: !manifest.undo_stack.is_empty(),
            can_redo: !manifest.redo_stack.is_empty(),
            recipe: manifest.recipe,
            luts: manifest.luts,
        })
    }

    pub fn load_lut(&self, sha256: &str) -> Result<Lut3d, StoreError> {
        let path = self
            .root
            .join("assets")
            .join("luts")
            .join(format!("{}.cube", sha256.to_ascii_lowercase()));
        let text = fs::read_to_string(path)?;
        Lut3d::parse_cube_checked(&text).map_err(StoreError::InvalidLut)
    }

    pub fn import_lut(
        &self,
        cube_path: &Path,
        name: Option<String>,
    ) -> Result<LutRecord, StoreError> {
        let _lock = self.lock_exclusive()?;
        let mut manifest = self.read_manifest_for_write()?;

        let bytes = fs::read(cube_path)?;
        let text = std::str::from_utf8(&bytes)
            .map_err(|_| StoreError::InvalidLut("LUT file is not valid UTF-8".into()))?;
        let parsed = Lut3d::parse_cube_checked(text).map_err(StoreError::InvalidLut)?;
        let sha256 = hex::encode(Sha256::digest(&bytes));

        let rel = format!("assets/luts/{sha256}.cube");
        let dest = self.root.join(&rel);
        if !dest.exists() {
            let tmp = dest.with_extension("cube.tmp");
            {
                let mut f = File::create(&tmp)?;
                f.write_all(&bytes)?;
                f.sync_all()?;
            }
            fs::rename(&tmp, &dest)?;
        }

        let display_name = name
            .or_else(|| parsed.title.clone())
            .or_else(|| {
                cube_path
                    .file_stem()
                    .map(|s| s.to_string_lossy().to_string())
            })
            .unwrap_or_else(|| sha256[..8].to_string());

        let record = LutRecord {
            sha256: sha256.clone(),
            name: display_name,
            title: parsed.title,
            size: parsed.size,
            relative_path: rel,
        };

        if let Some(existing) = manifest.luts.iter_mut().find(|l| l.sha256 == sha256) {
            existing.name = record.name.clone();
        } else {
            manifest.luts.push(record.clone());
        }
        write_atomic_json(&self.root.join("manifest.json"), &manifest)?;
        Ok(record)
    }

    pub fn list_history(&self) -> Result<Vec<RevisionRecord>, StoreError> {
        let (manifest, _) = self.read_manifest_raw()?;
        self.history_through(manifest.current_revision)
    }

    fn history_through(&self, current_revision: u64) -> Result<Vec<RevisionRecord>, StoreError> {
        let mut entries = Vec::new();
        for item in fs::read_dir(self.root.join("history"))? {
            let path = item?.path();
            let revision = path
                .file_name()
                .and_then(|name| name.to_str())
                .and_then(|name| name.strip_prefix("rev-"))
                .and_then(|name| name.strip_suffix(".json"))
                .and_then(|revision| revision.parse::<u64>().ok());

            // A failed manifest write can leave a newer history file on disk.
            if revision.is_some_and(|revision| revision <= current_revision) {
                let text = fs::read_to_string(path)?;
                entries.push(serde_json::from_str::<RevisionRecord>(&text)?);
            }
        }
        entries.sort_by_key(|r| r.revision);
        Ok(entries)
    }

    pub fn apply_plan(
        &self,
        plan: &EditPlan,
        strength: f64,
        dry_run: bool,
    ) -> Result<ApplyResult, StoreError> {
        let _lock = self.lock_exclusive()?;
        let mut manifest = if dry_run {
            self.read_manifest_raw()?.0
        } else {
            self.read_manifest_for_write()?
        };

        if plan.asset_id != manifest.asset_id {
            return Err(StoreError::AssetMismatch {
                plan: plan.asset_id.clone(),
                project: manifest.asset_id,
            });
        }

        let payload_hash = canonical_plan_hash(plan, strength);

        // Check committed request IDs before comparing baseRevision.
        let history = self.history_through(manifest.current_revision)?;
        if let Some(prior) = history.iter().find(|r| r.request_id == plan.request_id) {
            if prior.payload_hash == payload_hash {
                return Ok(ApplyResult {
                    applied: false,
                    dry_run,
                    idempotent_replay: true,
                    committed_revision: prior.revision,
                    current_revision: manifest.current_revision,
                    changes: Vec::new(),
                    recipe: prior.recipe.clone(),
                });
            }
            return Err(StoreError::IdempotencyConflict(plan.request_id.clone()));
        }

        if plan.base_revision != manifest.current_revision {
            return Err(StoreError::RevisionConflict {
                plan: plan.base_revision,
                current: manifest.current_revision,
            });
        }

        let known_luts: Vec<String> = manifest.luts.iter().map(|l| l.sha256.clone()).collect();
        let (next_recipe, changes) = apply_plan_with_strength(
            &manifest.recipe,
            plan,
            manifest.classification,
            &known_luts,
            strength,
        )?;

        if dry_run {
            return Ok(ApplyResult {
                applied: false,
                dry_run: true,
                idempotent_replay: false,
                committed_revision: manifest.current_revision,
                current_revision: manifest.current_revision,
                changes,
                recipe: next_recipe,
            });
        }

        let next_rev = manifest.current_revision + 1;
        let record = RevisionRecord {
            revision: next_rev,
            parent_revision: Some(manifest.current_revision),
            timestamp_unix: unix_now(),
            kind: "apply".into(),
            request_id: plan.request_id.clone(),
            payload_hash,
            summary: plan.summary.clone(),
            recipe: next_recipe.clone(),
        };

        let rev_path = self
            .root
            .join("history")
            .join(format!("rev-{next_rev:06}.json"));
        write_atomic_json(&rev_path, &record)?;

        manifest.undo_stack.push(manifest.current_revision);
        manifest.redo_stack.clear();
        manifest.current_revision = next_rev;
        manifest.recipe = next_recipe.clone();
        write_atomic_json(&self.root.join("manifest.json"), &manifest)?;

        Ok(ApplyResult {
            applied: true,
            dry_run: false,
            idempotent_replay: false,
            committed_revision: next_rev,
            current_revision: next_rev,
            changes,
            recipe: next_recipe,
        })
    }

    pub fn undo(&self) -> Result<ProjectInspect, StoreError> {
        let _lock = self.lock_exclusive()?;
        let mut manifest = self.read_manifest_for_write()?;
        let target_rev = manifest.undo_stack.pop().ok_or(StoreError::NothingToUndo)?;
        let prev_path = self
            .root
            .join("history")
            .join(format!("rev-{target_rev:06}.json"));
        let prev_rec: RevisionRecord = serde_json::from_str(&fs::read_to_string(prev_path)?)?;

        let next_rev = manifest.current_revision + 1;
        let undo_rec = RevisionRecord {
            revision: next_rev,
            parent_revision: Some(manifest.current_revision),
            timestamp_unix: unix_now(),
            kind: "undo".into(),
            request_id: format!("undo-{next_rev}"),
            payload_hash: format!("undo-{target_rev}"),
            summary: Some(format!("Undo to revision {target_rev}")),
            recipe: prev_rec.recipe.clone(),
        };
        write_atomic_json(
            &self
                .root
                .join("history")
                .join(format!("rev-{next_rev:06}.json")),
            &undo_rec,
        )?;

        manifest.redo_stack.push(manifest.recipe.clone());
        manifest.current_revision = next_rev;
        manifest.recipe = prev_rec.recipe;
        write_atomic_json(&self.root.join("manifest.json"), &manifest)?;
        drop(_lock);
        self.inspect()
    }

    pub fn redo(&self) -> Result<ProjectInspect, StoreError> {
        let _lock = self.lock_exclusive()?;
        let mut manifest = self.read_manifest_for_write()?;
        let restored = manifest.redo_stack.pop().ok_or(StoreError::NothingToRedo)?;

        let next_rev = manifest.current_revision + 1;
        let redo_rec = RevisionRecord {
            revision: next_rev,
            parent_revision: Some(manifest.current_revision),
            timestamp_unix: unix_now(),
            kind: "redo".into(),
            request_id: format!("redo-{next_rev}"),
            payload_hash: format!("redo-{next_rev}"),
            summary: Some("Redo".into()),
            recipe: restored.clone(),
        };
        write_atomic_json(
            &self
                .root
                .join("history")
                .join(format!("rev-{next_rev:06}.json")),
            &redo_rec,
        )?;

        manifest.undo_stack.push(manifest.current_revision);
        manifest.current_revision = next_rev;
        manifest.recipe = restored;
        write_atomic_json(&self.root.join("manifest.json"), &manifest)?;
        drop(_lock);
        self.inspect()
    }

    pub fn relink(&self, new_original: &Path) -> Result<ProjectInspect, StoreError> {
        let _lock = self.lock_exclusive()?;
        let mut manifest = self.read_manifest_for_write()?;
        let abs = fs::canonicalize(new_original)?;
        let actual = sha256_file(&abs)?;
        if actual != manifest.original_sha256 {
            return Err(StoreError::RelinkHashMismatch {
                expected: manifest.original_sha256,
                actual,
            });
        }
        manifest.original_path = abs.display().to_string();
        manifest.portable = false;
        write_atomic_json(&self.root.join("manifest.json"), &manifest)?;
        drop(_lock);
        self.inspect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use lumasway_contract::{EditOperation, SCHEMA_VERSION};
    use tempfile::tempdir;

    #[test]
    fn retries_uncommitted_history_after_manifest_write_failure() {
        let dir = tempdir().unwrap();
        let orig = dir.path().join("orig.jpg");
        fs::write(&orig, b"original-photo-content").unwrap();
        let proj = dir.path().join("retry.photoproj");
        let store = ProjectStore::create(
            &proj,
            &orig,
            false,
            InputClassification::Raster,
            "test",
            64,
            64,
        )
        .unwrap();
        let plan = EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: store.inspect().unwrap().asset_id,
            base_revision: 0,
            request_id: "retry-after-io-error".into(),
            summary: None,
            intent_understanding: None,
            operations: vec![EditOperation::Set {
                id: "light.exposure".into(),
                value: serde_json::json!(0.4),
                reason: None,
            }],
        };

        // Block the manifest write after the new history file is written.
        let manifest_tmp = proj.join("manifest.json.tmp");
        fs::create_dir(&manifest_tmp).unwrap();
        let error = store.apply_plan(&plan, 1.0, false).unwrap_err();
        assert!(matches!(error, StoreError::Io(_)));
        assert!(proj.join("history/rev-000001.json").is_file());
        let failed = store.inspect().unwrap();
        assert_eq!(failed.current_revision, 0);
        assert_eq!(failed.recipe.light_exposure, 0.0);
        let history_after_failure = store.list_history().unwrap();

        fs::remove_dir(&manifest_tmp).unwrap();
        let store = ProjectStore::open(&proj).unwrap();
        let retry = store.apply_plan(&plan, 1.0, false).unwrap();
        assert!(retry.applied);
        assert!(!retry.idempotent_replay);
        assert_eq!(retry.committed_revision, 1);
        assert_eq!(retry.current_revision, 1);
        assert_eq!(history_after_failure.len(), 1);
        assert_eq!(history_after_failure[0].revision, 0);

        let persisted = store.inspect().unwrap();
        assert_eq!(persisted.current_revision, 1);
        assert_eq!(persisted.recipe.light_exposure, 0.4);

        let replay = store.apply_plan(&plan, 1.0, false).unwrap();
        assert!(!replay.applied);
        assert!(replay.idempotent_replay);
        assert_eq!(replay.committed_revision, 1);
        assert_eq!(replay.current_revision, 1);
        let history = store.list_history().unwrap();
        assert_eq!(history.len(), 2);
        assert_eq!(history[1].request_id, plan.request_id);
    }

    #[test]
    fn idempotent_replay_succeeds_even_after_head_advances_and_rejects_payload_change() {
        let dir = tempdir().unwrap();
        let orig = dir.path().join("photo.jpg");
        fs::write(&orig, b"fake-jpeg-bytes-for-hash").unwrap();
        let proj_dir = dir.path().join("scene.photoproj");

        let store = ProjectStore::create(
            &proj_dir,
            &orig,
            false,
            InputClassification::Raster,
            "test",
            100,
            80,
        )
        .unwrap();
        let info = store.inspect().unwrap();

        let plan1 = EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: info.asset_id.clone(),
            base_revision: 0,
            request_id: "req-1".into(),
            summary: Some("brighten".into()),
            intent_understanding: None,
            operations: vec![EditOperation::Set {
                id: "light.exposure".into(),
                value: serde_json::json!(0.5),
                reason: None,
            }],
        };
        let r1 = store.apply_plan(&plan1, 1.0, false).unwrap();
        assert!(r1.applied && !r1.idempotent_replay && r1.committed_revision == 1);

        // Advance head to rev 2.
        let plan2 = EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: info.asset_id.clone(),
            base_revision: 1,
            request_id: "req-2".into(),
            summary: Some("contrast".into()),
            intent_understanding: None,
            operations: vec![EditOperation::Set {
                id: "light.contrast".into(),
                value: serde_json::json!(20.0),
                reason: None,
            }],
        };
        let r2 = store.apply_plan(&plan2, 1.0, false).unwrap();
        assert_eq!(r2.committed_revision, 2);

        // Replay req-1 (baseRevision 0) even though head is now 2 -> must replay cleanly!
        let replay = store.apply_plan(&plan1, 1.0, false).unwrap();
        assert!(!replay.applied && replay.idempotent_replay);
        assert_eq!(replay.committed_revision, 1);
        assert_eq!(replay.current_revision, 2);

        // Same requestId with different payload -> conflict (exit 6).
        let mut mutated = plan1.clone();
        mutated.operations[0] = EditOperation::Set {
            id: "light.exposure".into(),
            value: serde_json::json!(1.5),
            reason: None,
        };
        let err = store.apply_plan(&mutated, 1.0, false).unwrap_err();
        assert_eq!(err.error_code(), ErrorCode::ErrIdempotencyConflict);
    }

    #[test]
    fn undo_redo_relink_and_future_version_readonly_work() {
        let dir = tempdir().unwrap();
        let orig = dir.path().join("orig.jpg");
        fs::write(&orig, b"original-photo-content").unwrap();
        let proj = dir.path().join("p.photoproj");

        let store = ProjectStore::create(
            &proj,
            &orig,
            false,
            InputClassification::Raster,
            "test",
            64,
            64,
        )
        .unwrap();
        let asset_id = store.inspect().unwrap().asset_id;

        let plan = EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: asset_id.clone(),
            base_revision: 0,
            request_id: "r1".into(),
            summary: None,
            intent_understanding: None,
            operations: vec![EditOperation::Set {
                id: "light.exposure".into(),
                value: serde_json::json!(1.2),
                reason: None,
            }],
        };
        store.apply_plan(&plan, 1.0, false).unwrap();
        assert_eq!(store.inspect().unwrap().recipe.light_exposure, 1.2);

        let after_undo = store.undo().unwrap();
        assert_eq!(after_undo.current_revision, 2);
        assert_eq!(after_undo.recipe.light_exposure, 0.0);
        assert!(after_undo.can_redo);

        let after_redo = store.redo().unwrap();
        assert_eq!(after_redo.current_revision, 3);
        assert_eq!(after_redo.recipe.light_exposure, 1.2);

        // Move original and relink by SHA-256.
        let moved = dir.path().join("moved.jpg");
        fs::rename(&orig, &moved).unwrap();
        assert!(!store.inspect().unwrap().original_available);
        let relinked = store.relink(&moved).unwrap();
        assert!(relinked.original_available);

        // Simulate newer formatVersion -> inspect succeeds read-only, mutation fails exit 3.
        let manifest_path = proj.join("manifest.json");
        let mut m: serde_json::Value =
            serde_json::from_str(&fs::read_to_string(&manifest_path).unwrap()).unwrap();
        m["formatVersion"] = serde_json::json!(99);
        fs::write(&manifest_path, serde_json::to_vec_pretty(&m).unwrap()).unwrap();

        let ro = store.inspect().unwrap();
        assert!(ro.read_only);
        let err = store.undo().unwrap_err();
        assert_eq!(err.error_code(), ErrorCode::ErrReadOnlyProject);
    }
}
