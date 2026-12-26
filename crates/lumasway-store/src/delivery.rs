//! An export folder owns one journal. Each entry references immutable project
//! history; retry never follows a project's moving current revision.
use super::{ProjectStore, sha256_file};
use lumasway_color::TargetColorSpace;
use lumasway_contract::InputClassification;
use lumasway_imaging::{ExportFormat, ExportOptions, RenderOptions, render_and_export_checked};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    collections::HashSet,
    fs::{self, File},
    path::{Path, PathBuf},
};
use tempfile::NamedTempFile;

const JOURNAL: &str = ".lumasway-export.json";
const ENGINE: &str = concat!("studio-1/", env!("CARGO_PKG_VERSION"));
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

#[derive(Deserialize)]
#[serde(
    tag = "action",
    rename_all = "camelCase",
    rename_all_fields = "camelCase",
    deny_unknown_fields
)]
pub enum Request {
    Create {
        job: PathBuf,
        projects: Vec<PathBuf>,
        format: ExportFormat,
        color_space: TargetColorSpace,
        #[serde(default)]
        verification: lumasway_imaging::Verification,
        quality: Option<u8>,
        max_edge: Option<u32>,
    },
    Status {
        job: PathBuf,
    },
    Run {
        job: PathBuf,
        index: Option<usize>,
    },
    Retry {
        job: PathBuf,
        index: Option<usize>,
    },
}

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Job {
    engine: String,
    format: ExportFormat,
    color_space: TargetColorSpace,
    #[serde(default)]
    verification: lumasway_imaging::Verification,
    quality: u8,
    max_edge: Option<u32>,
    rows: Vec<Row>,
}
#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Row {
    project: PathBuf,
    revision: u64,
    source: String,
    recipe_hash: String,
    classification: InputClassification,
    decoder: String,
    status: Status,
    output_sha256: Option<String>,
    error: Option<String>,
}
#[derive(Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
enum Status {
    Pending,
    Publishing,
    Done,
    Failed,
}

fn check_folder(dir: &Path) -> Result<()> {
    if !dir.is_dir()
        || dir.ancestors().any(|p| {
            (p.join("manifest.json").exists() && p.join("history").is_dir())
                || p.extension()
                    .is_some_and(|e| e.eq_ignore_ascii_case("photoproj"))
        })
    {
        return Err("Choose a directory outside project bundles".into());
    }
    Ok(())
}
fn recipe_hash(recipe: &lumasway_contract::EditRecipe) -> Result<String> {
    Ok(hex::encode(Sha256::digest(serde_json::to_vec(recipe)?)))
}

impl Job {
    fn check(&self) -> Result<()> {
        if self.engine != ENGINE
            || !(1..=100).contains(&self.quality)
            || self.max_edge.is_some_and(|n| !(16..=65535).contains(&n))
            || !(1..=10000).contains(&self.rows.len())
        {
            return Err("Unsupported export version, count, size or quality".into());
        }
        Ok(())
    }

    fn save(&self, dir: &Path) -> Result<()> {
        let mut tmp = NamedTempFile::new_in(dir)?;
        serde_json::to_writer(&mut tmp, self)?;
        tmp.as_file().sync_all()?;
        tmp.persist(dir.join(JOURNAL))?;
        #[cfg(unix)]
        File::open(dir)?.sync_all()?;
        Ok(())
    }

    fn output(&self, dir: &Path, i: usize) -> PathBuf {
        let ext = match self.format {
            ExportFormat::Jpeg => "jpg",
            ExportFormat::Png | ExportFormat::Png16 => "png",
            ExportFormat::Webp => "webp",
            ExportFormat::Tiff16 | ExportFormat::Tiff32 => "tif",
        };
        dir.join(format!("{:04}.{}", i + 1, ext))
    }

    fn export(&mut self, dir: &Path, i: usize) -> Result<()> {
        let row = &self.rows[i];
        let out = self.output(dir, i);
        if out.try_exists()? {
            if !out.is_symlink()
                && out.is_file()
                && row
                    .output_sha256
                    .as_ref()
                    .is_some_and(|sha| sha256_file(&out).is_ok_and(|actual| actual == *sha))
            {
                return Ok(());
            }
            return Err("Output already exists or was changed".into());
        }
        let store = ProjectStore::open(&row.project)?;
        let info = store.inspect()?;
        let src = store.resolve_original_path()?;
        if info.read_only
            || info.original_sha256 != row.source
            || sha256_file(&src)? != row.source
            || info.decoder != row.decoder
            || info.classification != row.classification
        {
            return Err("Project, source or decoder changed".into());
        }
        let saved = store
            .history_page(row.revision, 1)?
            .pop()
            .ok_or("Missing frozen revision")?;
        if saved.revision != row.revision || recipe_hash(&saved.recipe)? != row.recipe_hash {
            return Err("Changed frozen revision".into());
        }
        let assets = store.render_assets(&saved.recipe)?;
        let decoded = store.decode_source(&src)?;
        if decoded.classification != row.classification || decoded.decoder != row.decoder {
            return Err("Decoder mismatch".into());
        }
        let tmp = NamedTempFile::new_in(dir)?;
        render_and_export_checked(
            &decoded,
            &saved.recipe,
            Some(&assets),
            RenderOptions {
                target_color_space: self.color_space,
                max_edge: self.max_edge,
            },
            tmp.path(),
            ExportOptions {
                format: self.format,
                jpeg_quality: self.quality,
            },
            self.verification,
            &|| false,
        )?;
        // Encoding replaced the staging inode. Sync the verified file by name.
        File::open(tmp.path())?.sync_all()?;
        // A crash after publication but before 'done' can be reconciled by digest.
        self.rows[i].output_sha256 = Some(sha256_file(tmp.path())?);
        self.rows[i].status = Status::Publishing;
        self.save(dir)?;
        tmp.persist_noclobber(out)?;
        Ok(())
    }
    fn report(&self, dir: &Path) -> Value {
        let rows: Vec<_> = self
            .rows
            .iter()
            .enumerate()
            .map(|(i, r)| {
                let mut v = json!(r);
                v["out"] = json!(self.output(dir, i));
                v["index"] = json!(i);
                v
            })
            .collect();
        json!({"job":dir,"format":self.format,"verification":self.verification,"quality":self.quality,"colorSpace":self.color_space,"maxEdge":self.max_edge,"engine":self.engine,"rows":rows})
    }
}
impl Request {
    pub fn run(self, confirm: bool) -> std::result::Result<Value, String> {
        self.execute(confirm).map_err(|e| e.to_string())
    }
    fn execute(self, confirm: bool) -> Result<Value> {
        if !confirm && !matches!(self, Self::Status { .. }) {
            return Err("Explicit confirmation required".into());
        }
        let status = matches!(self, Self::Status { .. });
        let (dir, retry, index) = match self {
            Self::Create {
                job,
                projects,
                format,
                color_space,
                verification,
                quality,
                max_edge,
            } => {
                let parent = job
                    .parent()
                    .filter(|p| !p.as_os_str().is_empty())
                    .unwrap_or(Path::new("."))
                    .canonicalize()?;
                check_folder(&parent)?;
                let dir = parent.join(job.file_name().ok_or("Expected a new job folder")?);
                if dir
                    .extension()
                    .is_some_and(|e| e.eq_ignore_ascii_case("photoproj"))
                {
                    return Err("Invalid export folder name".into());
                }
                let mut seen = HashSet::new();
                let mut rows = Vec::new();
                for path in projects {
                    let project = path.canonicalize()?;
                    if !seen.insert(project.clone()) {
                        return Err("Duplicate project".into());
                    }
                    let info = ProjectStore::open(&project)?.inspect()?;
                    if info.read_only {
                        return Err("Unsupported project version".into());
                    }
                    rows.push(Row {
                        project,
                        revision: info.current_revision,
                        source: info.original_sha256,
                        classification: info.classification,
                        decoder: info.decoder,
                        recipe_hash: recipe_hash(&info.recipe)?,
                        status: Status::Pending,
                        output_sha256: None,
                        error: None,
                    });
                }
                let state = Job {
                    engine: ENGINE.into(),
                    format,
                    color_space,
                    verification,
                    quality: quality.unwrap_or(92),
                    max_edge,
                    rows,
                };
                state.check()?;
                fs::create_dir(&dir)?;
                File::create_new(dir.join(".lumasway-lock"))?;
                state.save(&dir)?;
                return Ok(state.report(&dir));
            }
            Self::Run { job, index } => (job, false, index),
            Self::Retry { job, index } => (job, true, index),
            Self::Status { job } => (job, false, None),
        };
        let dir = dir.canonicalize()?;
        check_folder(&dir)?;
        let lock = File::options()
            .read(true)
            .write(true)
            .open(dir.join(".lumasway-lock"))?;

        if !status {
            lock.try_lock().map_err(|_| "Export already running")?;
        }
        let mut state: Job = serde_json::from_reader(File::open(dir.join(JOURNAL))?)?;
        state.check()?;
        if status {
            return Ok(state.report(&dir));
        }
        if index.is_some_and(|i| i >= state.rows.len()) {
            return Err("Invalid row index".into());
        }
        for i in 0..state.rows.len() {
            let s = &state.rows[i].status;
            if index.is_some_and(|n| i != n)
                || *s == Status::Done
                || retry != (*s == Status::Failed)
            {
                continue;
            }
            let error = state.export(&dir, i).err().map(|e| e.to_string());
            state.rows[i].status = if error.is_some() {
                Status::Failed
            } else {
                Status::Done
            };
            state.rows[i].error = error;
            state.save(&dir)?;
        }
        Ok(state.report(&dir))
    }
}
