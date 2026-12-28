//! LumaSway `.photoproj` bundle store (L2).
//!
//! Deep module encapsulating:
//! - Content-addressed LUT storage (`assets/luts/<sha256>.<format>`)
//! - Content-addressed adjustment masks (`assets/masks/<sha256>.png`)
//! - Optional portable original copy (`assets/original/`)
//! - Advisory cross-process locking (`.photoproj/.lock`) via Rust std `File::lock`
//! - Idempotent `requestId` replay from committed history before `baseRevision` CAS
//! - Atomic commit order: write immutable history blob + `sync_all`, then atomic rename `manifest.json`
//! - Full audit history with `undo`, `redo`, SHA-256 `relink`, and forward-compatible read-only guard.

mod asset;
pub mod series;
pub mod delivery;
pub mod probe;
pub mod review;
pub mod snapshot;
mod lut_asset;
mod mask;
pub use mask::{MaskRecord, known_assets};

use lumasway_color::Lut3d;
use lumasway_contract::{
    ContractError, EditPlan, EditRecipe, ErrorCode, InputClassification, RecipeChange,
    apply_plan_with_strength, canonical_plan_hash,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::ffi::OsString;
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::{SystemTime, UNIX_EPOCH};
use thiserror::Error;

// Upgrade only on first use. v2 stores extended assets, v3 adds multiscale detail.
const BASE_FORMAT_VERSION: u32 = 1;
const EXTENDED_ASSET_FORMAT_VERSION: u32 = 2;
pub const SUPPORTED_FORMAT_VERSION: u32 = 3;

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
    #[error("invalid adjustment mask: {0}")]
    InvalidMask(String),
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
            Self::AlreadyExists(_) | Self::AssetMismatch { .. }
            | Self::InvalidLut(_) | Self::InvalidMask(_) => {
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
    #[serde(default)]
    pub masks: Vec<MaskRecord>,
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
    #[serde(default)]
    pub masks: Vec<MaskRecord>,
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
    request_history: Arc<Mutex<RequestHistory>>,
    #[cfg(unix)]
    recent_inspection: Arc<Mutex<Option<CachedInspection>>>,
    #[cfg(unix)]
    recent_lut: Arc<Mutex<Option<CachedLut>>>,
    #[cfg(unix)]
    recent_mask: Arc<Mutex<Option<mask::CachedMask>>>,
}

#[cfg(unix)]
#[derive(Debug)]
struct CachedInspection {
    version: FileVersion,
    info: ProjectInspect,
}

#[cfg(unix)]
#[derive(Debug)]
struct CachedLut {
    path: PathBuf,
    version: FileVersion,
    lut: Arc<Lut3d>,
}

#[cfg(unix)]
#[derive(Debug, PartialEq, Eq)]
struct FileVersion {
    device: u64,
    inode: u64,
    len: u64,
    modified: (i64, i64),
    changed: (i64, i64),
}

#[cfg(unix)]
impl FileVersion {
    fn read(file: &File) -> std::io::Result<Self> {
        Ok(Self::from_metadata(&file.metadata()?))
    }

    fn from_metadata(metadata: &fs::Metadata) -> Self {
        use std::os::unix::fs::MetadataExt;

        Self {
            device: metadata.dev(),
            inode: metadata.ino(),
            len: metadata.len(),
            modified: (metadata.mtime(), metadata.mtime_nsec()),
            changed: (metadata.ctime(), metadata.ctime_nsec()),
        }
    }
}

#[derive(Debug, Default)]
struct RequestHistory {
    through: u64,
    directory_modified: Option<SystemTime>,
    files_by_request: HashMap<String, OsString>,
}

impl RequestHistory {
    fn is_current(&self, revision: u64, modified: Option<SystemTime>) -> bool {
        modified.is_some() && self.directory_modified == modified && self.through == revision
    }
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
        Self::create_original(
            project_dir, original_path, portable, None, classification, decoder.into(), (width, height),
        )
    }

    /// The receiver has hashed the complete, immutable file while writing it. Its owner
    /// must keep that file unchanged until the portable copy has been created.
    pub fn create_received(
        project_dir: &Path, original_path: &Path, digest: [u8; 32],
        classification: InputClassification, decoder: &str, dimensions: (u32, u32),
    ) -> Result<Self, StoreError> {
        Self::create_original(
            project_dir, original_path, true, Some(digest), classification, decoder.into(), dimensions,
        )
    }

    fn create_original(
        project_dir: &Path, original_path: &Path, portable: bool, received_digest: Option<[u8; 32]>,
        classification: InputClassification, decoder: String, (width, height): (u32, u32),
    ) -> Result<Self, StoreError> {
        if project_dir.join("manifest.json").exists() {
            return Err(StoreError::AlreadyExists(project_dir.display().to_string()));
        }
        let abs_original = fs::canonicalize(original_path)?;
        let original_sha256 = match received_digest {
            Some(digest) => hex::encode(digest),
            None => sha256_file(&abs_original)?,
        };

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
            format_version: BASE_FORMAT_VERSION,
            asset_id,
            original_path: stored_original,
            original_sha256,
            portable,
            classification,
            decoder,
            width,
            height,
            current_revision: 0,
            recipe: recipe.clone(),
            luts: Vec::new(),
            masks: Vec::new(),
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
            request_history: Default::default(),
            #[cfg(unix)]
            recent_inspection: Default::default(),
            #[cfg(unix)]
            recent_lut: Default::default(),
            #[cfg(unix)]
            recent_mask: Default::default(),
        })
    }

    pub fn open(project_dir: &Path) -> Result<Self, StoreError> {
        let manifest_path = project_dir.join("manifest.json");
        if !manifest_path.exists() {
            return Err(StoreError::NotFound(project_dir.display().to_string()));
        }
        Ok(Self {
            root: project_dir.to_path_buf(),
            request_history: Default::default(),
            #[cfg(unix)]
            recent_inspection: Default::default(),
            #[cfg(unix)]
            recent_lut: Default::default(),
            #[cfg(unix)]
            recent_mask: Default::default(),
        })
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    /// Publishes a validated staging directory without invalidating its open store.
    /// The caller owns the staging store exclusively and supplies a unique library destination.
    pub fn publish_staged_project(&mut self, destination: &Path) -> Result<(), StoreError> {
        match fs::symlink_metadata(destination) {
            Ok(_) => return Err(StoreError::AlreadyExists(destination.display().to_string())),
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => (),
            Err(error) => return Err(error.into()),
        }
        let destination = destination.to_path_buf();
        fs::rename(&self.root, &destination)?;
        self.root = destination;
        Ok(())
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
        Self::parse_manifest(&raw)
    }

    fn parse_manifest(raw: &str) -> Result<(ProjectManifest, bool), StoreError> {
        // The normal path can deserialize directly, including a compatible subset of a newer format.
        if let Ok(manifest) = serde_json::from_str::<ProjectManifest>(raw) {
            let read_only = manifest.format_version > SUPPORTED_FORMAT_VERSION;
            return Ok((manifest, read_only));
        }
        // Keep the version-specific error and legacy parsing for incompatible manifests.
        let val: serde_json::Value = serde_json::from_str(raw)?;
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

    pub fn decode_source(&self, path: &Path) -> Result<lumasway_imaging::DecodedImage, lumasway_imaging::ImagingError> {
        let info = self.inspect_manifest().map_err(|e| lumasway_imaging::ImagingError::Decode(e.to_string()))?;
        lumasway_imaging::decode_saved_source(path, &info.decoder, info.classification, (info.width, info.height))
    }

    pub fn resolve_original_path(&self) -> Result<PathBuf, StoreError> {
        let (manifest, _) = self.read_manifest_raw()?;
        let p = if manifest.portable {
            let invalid = || std::io::Error::new(std::io::ErrorKind::InvalidData, "invalid portable original path");
            let mut parts = Path::new(&manifest.original_path).components();
            use std::path::Component::Normal;
            let (Some(Normal(assets)), Some(Normal(original)), Some(Normal(name)), None) =
                (parts.next(), parts.next(), parts.next(), parts.next()) else { return Err(invalid().into()) };
            if assets != "assets" || original != "original" { return Err(invalid().into()); }
            let mut path = self.root.clone();
            for part in [assets, original, name] {
                path.push(part);
                if path.is_symlink() { return Err(invalid().into()); }
            }
            path
        } else {
            PathBuf::from(&manifest.original_path)
        };
        if !p.is_file() {
            return Err(StoreError::OriginalMissing(p.display().to_string()));
        }
        Ok(p)
    }

    pub fn inspect(&self) -> Result<ProjectInspect, StoreError> {
        let mut info = self.inspect_manifest()?;
        let orig = if info.portable {
            self.root.join(&info.original_path)
        } else {
            PathBuf::from(&info.original_path)
        };
        info.project_path = self.root.display().to_string();
        info.original_available = orig.exists();
        Ok(info)
    }

    #[cfg(unix)]
    fn inspect_manifest(&self) -> Result<ProjectInspect, StoreError> {
        let path = self.root.join("manifest.json");
        let mut cached = self.recent_inspection.lock().unwrap_or_else(|poisoned| {
            let mut cache = poisoned.into_inner();
            *cache = None;
            self.recent_inspection.clear_poison();
            cache
        });
        let metadata = fs::metadata(&path)?;
        if !metadata.is_file() {
            return Err(std::io::Error::new(std::io::ErrorKind::InvalidData, "manifest must be a file").into());
        }
        let version = FileVersion::from_metadata(&metadata);
        if let Some(entry) = cached.as_ref().filter(|entry| entry.version == version) {
            return Ok(entry.info.clone());
        }

        // Read and check the same file descriptor. A concurrent atomic replacement leaves
        // it readable, and the replacement's identity invalidates this entry on the next call.
        let mut file = File::open(path)?;
        let version = FileVersion::read(&file)?;
        let mut raw = String::new();
        file.read_to_string(&mut raw)?;
        let (manifest, read_only) = Self::parse_manifest(&raw)?;
        let info = Self::summarize_manifest(manifest, read_only);
        *cached = if FileVersion::read(&file)? == version {
            Some(CachedInspection { version, info: info.clone() })
        } else {
            None
        };
        Ok(info)
    }

    #[cfg(not(unix))]
    fn inspect_manifest(&self) -> Result<ProjectInspect, StoreError> {
        let (manifest, read_only) = self.read_manifest_raw()?;
        Ok(Self::summarize_manifest(manifest, read_only))
    }

    fn summarize_manifest(manifest: ProjectManifest, read_only: bool) -> ProjectInspect {
        ProjectInspect {
            project_path: String::new(),
            format_version: manifest.format_version,
            read_only,
            asset_id: manifest.asset_id,
            original_path: manifest.original_path,
            original_sha256: manifest.original_sha256,
            original_available: false,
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
            masks: manifest.masks,
        }
    }

    fn lut_path(&self, sha256: &str) -> Result<PathBuf, StoreError> {
        let manifest = self.inspect_manifest()?;
        let record = manifest
            .luts
            .iter()
            .find(|r| r.sha256.eq_ignore_ascii_case(sha256))
            .ok_or_else(|| StoreError::InvalidLut("LUT is not in this project".into()))?;
        asset::Asset::Lut.path(&self.root, &record.relative_path, &record.sha256)
    }

    pub fn load_lut(&self, sha256: &str) -> Result<Lut3d, StoreError> {
        let path = self.lut_path(sha256)?;
        Ok(lut_asset::read(&File::open(&path)?, &path, Some(sha256))?.1)
    }

    /// Reuses the last parsed LUT for interactive renders while its file version matches.
    #[cfg(unix)]
    pub fn load_shared_lut(&self, sha256: &str) -> Result<Arc<Lut3d>, StoreError> {
        let path = self.lut_path(sha256)?;
        let file = File::open(&path)?;
        let version = FileVersion::read(&file)?;
        {
            let cached = self
                .recent_lut
                .lock()
                .unwrap_or_else(|error| error.into_inner());
            if let Some(entry) = cached
                .as_ref()
                .filter(|entry| entry.path == path && entry.version == version)
            {
                return Ok(Arc::clone(&entry.lut));
            }
        }

        let lut = Arc::new(lut_asset::read(&file, &path, Some(sha256))?.1);
        if FileVersion::read(&file)? == version {
            let mut cached = self
                .recent_lut
                .lock()
                .unwrap_or_else(|error| error.into_inner());
            *cached = Some(CachedLut {
                path,
                version,
                lut: Arc::clone(&lut),
            });
        }
        Ok(lut)
    }

    #[cfg(not(unix))]
    pub fn load_shared_lut(&self, sha256: &str) -> Result<Arc<Lut3d>, StoreError> {
        self.load_lut(sha256).map(Arc::new)
    }

    pub fn import_lut(
        &self,
        source_path: &Path,
        name: Option<String>,
    ) -> Result<LutRecord, StoreError> {
        if !source_path.is_file() {
            return Err(StoreError::InvalidLut("Select a regular LUT file".into()));
        }
        let ext = lut_asset::extension(source_path)?;
        let (bytes, parsed) = lut_asset::read(&File::open(source_path)?, source_path, None)?;
        self.register_lut(source_path, name, ext, bytes, parsed)
    }

    /// FilmSim by Sébastien Guyader, CC0 1.0. See scripts/build_filmsim.py.
    pub fn import_film(&self, id: &str) -> Result<LutRecord, StoreError> {
        let (name, bytes): (&str, &[u8]) = match id {
            "provia" => ("Provia Std", include_bytes!("../film/Provia_Std.png")),
            "classic-chrome" => ("Classic Chrome", include_bytes!("../film/Classic_Chrome.png")),
            "velvia" => ("Velvia Vivid v2", include_bytes!("../film/Velvia_Vivid_v2.png")),
            "acros" => ("Acros", include_bytes!("../film/Acros.png")),
            _ => return Err(StoreError::InvalidLut("Unknown FilmSim look".into())),
        };
        let grid = lut_asset::hald_png(bytes).map_err(StoreError::InvalidLut)?;
        self.register_lut(Path::new("FilmSim.png"), Some(format!("FilmSim · {name}")), "png", bytes.to_vec(), grid)
    }

    fn register_lut(&self, source_path: &Path, name: Option<String>, ext: &str,
                    bytes: Vec<u8>, parsed: Lut3d) -> Result<LutRecord, StoreError> {
        let requires_v2 = lut_asset::requires_v2(ext, &bytes, &parsed);
        let sha256 = hex::encode(Sha256::digest(&bytes));
        let rel = format!("assets/luts/{sha256}.{ext}");

        let display_name = name
            .or_else(|| parsed.title.clone())
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                source_path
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

        let _lock = self.lock_exclusive()?;
        let mut manifest = self.read_manifest_for_write()?;
        asset::Asset::Lut.publish(&self.root, &record.relative_path, &sha256, &bytes)?;
        if requires_v2 {
            manifest.format_version = manifest.format_version.max(EXTENDED_ASSET_FORMAT_VERSION);
        }
        if let Some(existing) = manifest.luts.iter_mut().find(|l| l.sha256 == sha256) {
            *existing = record.clone();
        } else {
            manifest.luts.push(record.clone());
        }
        write_atomic_json(&self.root.join("manifest.json"), &manifest)?;
        Ok(record)
    }

    pub fn list_history(&self) -> Result<Vec<RevisionRecord>, StoreError> {
        self.history_through(self.inspect_manifest()?.current_revision)
    }

    /// Reads up to `limit` committed revisions in ascending order, ending at `newest`.
    pub fn history_page(&self, newest: u64, limit: u32) -> Result<Vec<RevisionRecord>, StoreError> {
        if limit == 0 {
            return Ok(Vec::new());
        }
        let newest = newest.min(self.inspect_manifest()?.current_revision);
        let oldest = newest.saturating_sub(u64::from(limit - 1));
        let directory = self.root.join("history");
        let page = (oldest..=newest)
            .map(|number| {
                let bytes = fs::read(directory.join(format!("rev-{number:06}.json")))?;
                let record: RevisionRecord = serde_json::from_slice(&bytes)?;
                if record.revision != number {
                    return Err(std::io::Error::new(
                        std::io::ErrorKind::InvalidData,
                        format!("history record does not match revision {number}"),
                    )
                    .into());
                }
                Ok(record)
            })
            .collect::<Result<Vec<_>, StoreError>>();
        match page {
            // Earlier or read-only projects can contain revision names without canonical padding.
            Err(StoreError::Io(error)) if error.kind() == std::io::ErrorKind::NotFound => {
                let mut existing = self.history_through(newest)?;
                existing.retain(|entry| entry.revision <= newest);
                existing.dedup_by_key(|entry| entry.revision);
                let start = existing.len().saturating_sub(limit as usize);
                Ok(existing.split_off(start))
            }
            result => result,
        }
    }

    fn history_through(&self, current_revision: u64) -> Result<Vec<RevisionRecord>, StoreError> {
        Ok(self
            .history_files_through(current_revision)?
            .into_iter()
            .map(|(_, record)| record)
            .collect())
    }

    fn history_files_through(
        &self,
        current_revision: u64,
    ) -> Result<Vec<(OsString, RevisionRecord)>, StoreError> {
        let mut entries = Vec::new();
        for item in fs::read_dir(self.root.join("history"))? {
            let item = item?;
            let name = item.file_name();
            let revision = name
                .to_str()
                .and_then(|name| name.strip_prefix("rev-"))
                .and_then(|name| name.strip_suffix(".json"))
                .and_then(|revision| revision.parse::<u64>().ok());

            // A failed manifest write can leave a newer history file on disk.
            if revision.is_some_and(|revision| revision <= current_revision) {
                let bytes = fs::read(item.path())?;
                entries.push((name, serde_json::from_slice::<RevisionRecord>(&bytes)?));
            }
        }
        entries.sort_by_key(|(_, record)| record.revision);
        Ok(entries)
    }

    /// Prepares replay lookups for an editor that already has a writable project open.
    pub fn prepare_edit_history(&self) -> Result<(), StoreError> {
        let _lock = self.lock_exclusive()?;
        let manifest = self.read_manifest_for_write()?;
        drop(self.request_history_at(&self.root.join("history"), manifest.current_revision)?);
        Ok(())
    }

    fn request_history_at(
        &self,
        directory: &Path,
        revision: u64,
    ) -> Result<MutexGuard<'_, RequestHistory>, StoreError> {
        // History files are immutable after commit. The project lock serializes writes
        // across handles and processes. A changed head or directory invalidates this index.
        let modified = fs::metadata(directory)?.modified().ok();
        let mut history = self.lock_request_history();
        if !history.is_current(revision, modified) {
            let mut index = HashMap::new();
            for (name, record) in self.history_files_through(revision)? {
                index.entry(record.request_id).or_insert(name);
            }
            *history = RequestHistory {
                through: revision,
                directory_modified: modified,
                files_by_request: index,
            };
        }
        Ok(history)
    }

    fn lock_request_history(&self) -> MutexGuard<'_, RequestHistory> {
        self.request_history.lock().unwrap_or_else(|poisoned| {
            let mut history = poisoned.into_inner();
            *history = RequestHistory::default();
            self.request_history.clear_poison();
            history
        })
    }

    // The caller holds the project lock. Keep a warm index across any committed revision;
    // leave a cold or externally invalidated index for the next request lookup to rebuild.
    fn commit_revision(
        &self,
        directory: &Path,
        manifest: &ProjectManifest,
        record: RevisionRecord,
        history: &mut RequestHistory,
    ) -> Result<(), StoreError> {
        let directory_modified = || fs::metadata(directory).and_then(|entry| entry.modified()).ok();
        let advance_index = record
            .parent_revision
            .is_some_and(|parent| history.is_current(parent, directory_modified()));
        let file = OsString::from(format!("rev-{:06}.json", record.revision));
        write_atomic_json(&directory.join(&file), &record)?;
        write_atomic_json(&self.root.join("manifest.json"), manifest)?;
        if advance_index {
            history
                .files_by_request
                .entry(record.request_id)
                .or_insert(file);
            history.through = record.revision;
            history.directory_modified = directory_modified();
        }
        Ok(())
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
        let directory = self.root.join("history");
        let mut history = self.request_history_at(&directory, manifest.current_revision)?;
        // Check committed request IDs before comparing baseRevision, even on a dry run.
        if let Some(file) = history.files_by_request.get(&plan.request_id) {
            let prior: RevisionRecord = serde_json::from_slice(&fs::read(directory.join(file))?)?;
            if prior.payload_hash == payload_hash {
                return Ok(ApplyResult {
                    applied: false,
                    dry_run,
                    idempotent_replay: true,
                    committed_revision: prior.revision,
                    current_revision: manifest.current_revision,
                    changes: Vec::new(),
                    recipe: prior.recipe,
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

        let known_assets = mask::known_assets(&manifest.luts, &manifest.masks);
        let (next_recipe, changes) = apply_plan_with_strength(
            &manifest.recipe,
            plan,
            manifest.classification,
            &known_assets,
            strength,
        )?;
        self.render_assets(&next_recipe)?;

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

        manifest.undo_stack.push(manifest.current_revision);
        manifest.redo_stack.clear();
        manifest.current_revision = next_rev;
        if next_recipe.detail_wavelet_denoise != 0. || next_recipe.detail_band_texture != 0. {
            manifest.format_version = manifest.format_version.max(3);
        }
        manifest.recipe = next_recipe.clone();
        self.commit_revision(&directory, &manifest, record, &mut history)?;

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
        self.undo_checked(None)
    }

    // Check the exact applied request while holding the same lock as the undo.
    fn undo_checked(&self, expected: Option<&EditPlan>) -> Result<ProjectInspect, StoreError> {
        let _lock = self.lock_exclusive()?;
        let mut manifest = self.read_manifest_for_write()?;
        if let Some(plan) = expected {
            let rev = plan.base_revision.saturating_add(1);
            if manifest.current_revision != rev {
                return Err(StoreError::RevisionConflict { plan: rev, current: manifest.current_revision });
            }
            let path = self.root.join("history").join(format!("rev-{rev:06}.json"));
            let head: RevisionRecord = serde_json::from_slice(&fs::read(path)?)?;
            if manifest.asset_id != plan.asset_id || head.kind != "apply" || head.revision != rev
                || head.request_id != plan.request_id || head.payload_hash != canonical_plan_hash(plan, 1.0)
                || manifest.undo_stack.last() != Some(&plan.base_revision) {
                return Err(StoreError::IdempotencyConflict(plan.request_id.clone()));
            }
        }
        let target_rev = manifest.undo_stack.pop().ok_or(StoreError::NothingToUndo)?;
        let directory = self.root.join("history");
        let prev_path = directory.join(format!("rev-{target_rev:06}.json"));
        let prev_rec: RevisionRecord = serde_json::from_str(&fs::read_to_string(prev_path)?)?;
        self.render_assets(&prev_rec.recipe)?;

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
        manifest.redo_stack.push(manifest.recipe.clone());
        manifest.current_revision = next_rev;
        manifest.recipe = prev_rec.recipe;
        self.commit_revision(
            &directory,
            &manifest,
            undo_rec,
            &mut self.lock_request_history(),
        )?;
        drop(_lock);
        self.inspect()
    }

    pub fn redo(&self) -> Result<ProjectInspect, StoreError> {
        let _lock = self.lock_exclusive()?;
        let mut manifest = self.read_manifest_for_write()?;
        let restored = manifest.redo_stack.pop().ok_or(StoreError::NothingToRedo)?;
        self.render_assets(&restored)?;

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
        manifest.undo_stack.push(manifest.current_revision);
        manifest.current_revision = next_rev;
        manifest.recipe = restored;
        self.commit_revision(
            &self.root.join("history"),
            &manifest,
            redo_rec,
            &mut self.lock_request_history(),
        )?;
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

    #[cfg(unix)]
    #[test]
    fn inspection_refreshes_after_other_handles_write_or_original_disappears() {
        let dir = tempdir().unwrap();
        let original = dir.path().join("original.jpg");
        fs::write(&original, b"test photo").unwrap();
        let store = ProjectStore::create(
            &dir.path().join("cache.photoproj"), &original, true,
            InputClassification::Raster, "test", 64, 64,
        ).unwrap();
        let initial = store.inspect().unwrap();
        let writer = ProjectStore::open(store.root()).unwrap();
        let plan = EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: initial.asset_id,
            base_revision: initial.current_revision,
            request_id: "external-edit".into(),
            summary: None,
            intent_understanding: None,
            operations: vec![EditOperation::Set {
                id: "light.exposure".into(),
                value: serde_json::json!(0.5),
                reason: None,
            }],
        };
        writer.apply_plan(&plan, 1.0, false).unwrap();
        let updated = store.inspect().unwrap();
        assert_eq!(updated.current_revision, 1);
        assert_eq!(updated.recipe.light_exposure, 0.5);
        assert_eq!(store.history_page(u64::MAX, 1).unwrap()[0].revision, 1);

        let manifest = store.root().join("manifest.json");
        let previous = fs::read_to_string(&manifest).unwrap();
        let replacement = previous.replace("\"lightExposure\": 0.5", "\"lightExposure\": 0.7");
        assert_ne!(previous, replacement);
        let modified = fs::metadata(&manifest).unwrap().modified().unwrap();
        let mut file = OpenOptions::new().write(true).open(&manifest).unwrap();
        file.write_all(replacement.as_bytes()).unwrap();
        file.set_modified(modified).unwrap();
        assert_eq!(store.inspect().unwrap().recipe.light_exposure, 0.7);

        let saved_original = store.resolve_original_path().unwrap();
        fs::remove_file(&saved_original).unwrap();
        assert!(!store.inspect().unwrap().original_available);
        fs::copy(&original, saved_original).unwrap();
        assert!(store.inspect().unwrap().original_available);

        // Damage must be surfaced even when a previous file was successfully cached.
        fs::write(&manifest, b"{").unwrap();
        assert!(store.inspect().is_err());
        fs::write(&manifest, previous).unwrap();
        assert_eq!(store.inspect().unwrap().recipe.light_exposure, 0.5);
        writer.undo().unwrap();
        let after_undo = store.inspect().unwrap();
        assert!(after_undo.can_redo);
        assert_eq!(after_undo.recipe.light_exposure, 0.0);
    }

    #[cfg(unix)]
    #[test]
    fn shared_lut_reuses_the_parsed_table_and_detects_in_place_edits() {
        let dir = tempdir().unwrap();
        let original = dir.path().join("original.jpg");
        fs::write(&original, b"test photo").unwrap();
        let store = ProjectStore::create(
            &dir.path().join("lut.photoproj"),
            &original,
            true,
            InputClassification::Raster,
            "test",
            64,
            64,
        )
        .unwrap();
        let source = dir.path().join("identity.cube");
        let contents = "LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n";
        fs::write(&source, contents).unwrap();
        let record = store.import_lut(&source, None).unwrap();
        assert_eq!(store.inspect().unwrap().format_version, 1);
        let first = store.load_shared_lut(&record.sha256).unwrap();
        assert!(Arc::ptr_eq(&first, &store.load_shared_lut(&record.sha256).unwrap()));

        let asset = store.lut_path(&record.sha256).unwrap();
        let previous_mtime = fs::metadata(&asset).unwrap().modified().unwrap();
        let mut file = OpenOptions::new().write(true).open(&asset).unwrap();
        file.write_all(contents.replace('1', "0").as_bytes()).unwrap();
        file.set_modified(previous_mtime).unwrap();
        assert_eq!(fs::metadata(&asset).unwrap().modified().unwrap(), previous_mtime);
        // Even a valid Cube with the same size and mtime must not silently
        // change colors for every history entry referencing the old digest.
        let error = store.load_shared_lut(&record.sha256).unwrap_err();
        assert!(error.to_string().contains("SHA-256"));
        assert!(store.load_lut(&record.sha256).is_err());
        assert_eq!(store.import_lut(&source, None).unwrap(), record);
        let repaired = store.load_shared_lut(&record.sha256).unwrap();
        assert_eq!(*first, *repaired);
        assert!(!Arc::ptr_eq(&first, &repaired));
    }

    #[test]
    fn publishing_keeps_the_validated_store_open_at_its_new_path() {
        let dir = tempdir().unwrap();
        let original = dir.path().join("original.jpg");
        fs::write(&original, b"test photo").unwrap();
        let staging = dir.path().join("staging");
        let mut store = ProjectStore::create(
            &staging, &original, true, InputClassification::Raster, "test", 64, 64,
        ).unwrap();
        let occupied = dir.path().join("occupied.photoproj");
        fs::create_dir(&occupied).unwrap();
        assert!(matches!(store.publish_staged_project(&occupied), Err(StoreError::AlreadyExists(_))));
        assert_eq!(store.root(), staging);
        assert!(occupied.is_dir());

        let missing_parent = dir.path().join("missing").join("project.photoproj");
        assert!(matches!(store.publish_staged_project(&missing_parent), Err(StoreError::Io(_))));
        assert_eq!(store.root(), staging);
        let ready = dir.path().join("ready.photoproj");
        store.publish_staged_project(&ready).unwrap();
        assert!(!staging.exists());
        assert_eq!(store.root(), ready);
        let copied_original = store.resolve_original_path().unwrap();
        assert!(copied_original.starts_with(&ready));
        assert_eq!(sha256_file(&copied_original).unwrap(), store.inspect().unwrap().original_sha256);
    }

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
        let page_after_failure = store.history_page(1, 64).unwrap();
        assert_eq!(page_after_failure.len(), 1);
        assert_eq!(page_after_failure[0].revision, 0);

        fs::remove_dir(&manifest_tmp).unwrap();
        // Retry on the same handle so the failed write cannot populate its request index.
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
        assert_eq!(store.history_page(1, 1).unwrap()[0].revision, 1);
        fs::rename(proj.join("history/rev-000001.json"), proj.join("history/rev-1.json")).unwrap();
        let older_names = store.history_page(1, 64).unwrap();
        assert_eq!(older_names.iter().map(|entry| entry.revision).collect::<Vec<_>>(), vec![0, 1]);

        let replay = store.apply_plan(&plan, 1.0, false).unwrap();
        assert!(!replay.applied);
        assert!(replay.idempotent_replay);
        assert_eq!(replay.committed_revision, 1);
        assert_eq!(replay.current_revision, 1);
        let history = store.list_history().unwrap();
        assert_eq!(history.len(), 2);
        assert_eq!(history[1].request_id, plan.request_id);

        let reopened = ProjectStore::open(&proj).unwrap();
        assert!(reopened.apply_plan(&plan, 1.0, true).unwrap().idempotent_replay);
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
        let other_writer = ProjectStore::open(&proj_dir).unwrap();
        let r2 = other_writer.apply_plan(&plan2, 1.0, false).unwrap();
        assert_eq!(r2.committed_revision, 2);

        // The first handle still has revision 1 cached. The other handle's commit
        // must be found before checking the now-stale baseRevision.
        let foreign = store.apply_plan(&plan2, 1.0, true).unwrap();
        assert!(foreign.idempotent_replay && foreign.dry_run);
        assert_eq!(foreign.committed_revision, 2);
        assert_eq!(foreign.current_revision, 2);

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
    fn undo_redo_advance_only_a_current_request_index_after_commit() {
        let dir = tempdir().unwrap();
        let original = dir.path().join("original.jpg");
        fs::write(&original, b"test-original").unwrap();
        let project = dir.path().join("history.photoproj");
        let store = ProjectStore::create(&project, &original, true, InputClassification::Raster, "test", 64, 64).unwrap();
        let first = EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: store.inspect().unwrap().asset_id,
            base_revision: 0,
            request_id: "undo-2".into(),
            summary: None,
            intent_understanding: None,
            operations: vec![EditOperation::Set {
                id: "light.exposure".into(),
                value: serde_json::json!(0.5),
                reason: None,
            }],
        };
        assert_eq!(store.apply_plan(&first, 1.0, false).unwrap().committed_revision, 1);
        assert_eq!(store.undo().unwrap().current_revision, 2);
        assert_eq!(store.redo().unwrap().current_revision, 3);
        {
            let history = store.lock_request_history();
            assert_eq!(history.through, 3);
            assert_eq!(history.files_by_request["undo-2"], "rev-000001.json");
            assert_eq!(history.files_by_request["redo-3"], "rev-000003.json");
        }
        let replay = store.apply_plan(&first, 1.0, false).unwrap();
        assert!(replay.idempotent_replay);
        assert_eq!(replay.committed_revision, 1);

        let manifest_tmp = project.join("manifest.json.tmp");
        fs::create_dir(&manifest_tmp).unwrap();
        assert!(matches!(store.undo(), Err(StoreError::Io(_))));
        assert_eq!(store.inspect().unwrap().current_revision, 3);
        assert!(!store.lock_request_history().files_by_request.contains_key("undo-4"));
        fs::remove_dir(&manifest_tmp).unwrap();

        let other = ProjectStore::open(&project).unwrap();
        assert_eq!(other.undo().unwrap().current_revision, 4);
        assert_eq!(other.redo().unwrap().current_revision, 5);
        assert!(other.lock_request_history().files_by_request.is_empty());
        let mut foreign = first;
        foreign.base_revision = 5;
        foreign.request_id = "other-handle".into();
        assert_eq!(other.apply_plan(&foreign, 0.5, false).unwrap().committed_revision, 6);

        assert_eq!(store.undo().unwrap().current_revision, 7);
        assert_eq!(store.lock_request_history().through, 3);
        let recovered = store.apply_plan(&foreign, 0.5, false).unwrap();
        assert!(recovered.idempotent_replay);
        assert_eq!(recovered.committed_revision, 6);
        assert_eq!(recovered.current_revision, 7);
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
        m["formatVersion"] = serde_json::json!(SUPPORTED_FORMAT_VERSION + 1);
        fs::write(&manifest_path, serde_json::to_vec_pretty(&m).unwrap()).unwrap();

        let ro = store.inspect().unwrap();
        assert!(ro.read_only);
        let err = store.undo().unwrap_err();
        assert_eq!(err.error_code(), ErrorCode::ErrReadOnlyProject);
        let source = dir.path().join("unsupported.cube");
        fs::write(&source, "LUT_1D_SIZE 2\n0 0 0\n1 1 1\n").unwrap();
        assert_eq!(store.import_lut(&source, None).unwrap_err().error_code(), ErrorCode::ErrReadOnlyProject);
        assert_eq!(fs::read(&manifest_path).unwrap(), serde_json::to_vec_pretty(&m).unwrap());
    }
}
