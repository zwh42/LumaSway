//! Named bookmarks point to immutable history. Restoring always appends a
//! revision so the previous head remains accessible via ordinary undo.
use super::{ProjectStore, RevisionRecord, unix_now};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{collections::BTreeMap, fs::File, path::PathBuf};
use tempfile::NamedTempFile;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Request {
    project: PathBuf,
    action: Action,
    revision: Option<u64>,
    name: Option<String>,
    base_revision: Option<u64>,
    request_id: Option<String>,
}
#[derive(Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
enum Action {
    List,
    Name,
    Unname,
    Restore,
}

impl Request {
    pub fn run(self, confirm: bool) -> Result<Value, String> {
        self.execute(confirm).map_err(|e| e.to_string())
    }
    fn execute(self, confirm: bool) -> Result<Value, Box<dyn std::error::Error>> {
        let store = ProjectStore::open(&self.project)?;
        let write = self.action != Action::List;
        if write && !confirm {
            return Err("Explicit confirmation required".into());
        }
        let _lock = if write {
            Some(store.lock_exclusive()?)
        } else {
            None
        };
        let file = store.root().join("snapshot-names.json");
        let mut names: BTreeMap<u64, String> = if file.try_exists()? {
            serde_json::from_reader(File::open(&file)?)?
        } else {
            BTreeMap::new()
        };
        if !write {
            return Ok(json!({"names":names}));
        }
        let mut manifest = store.read_manifest_for_write()?;
        let revision = self.revision.ok_or("Missing revision")?;
        let current = manifest.current_revision;
        if revision > current {
            return Err("Unknown revision".into());
        }
        let saved = store
            .history_page(revision, 1)?
            .pop()
            .filter(|v| v.revision == revision)
            .ok_or("Missing history")?;
        if self.action == Action::Restore {
            let base = self.base_revision.ok_or("Missing baseRevision")?;
            let id = self
                .request_id
                .filter(|s| !s.trim().is_empty())
                .ok_or("Missing requestId")?;
            let digest = format!("restore/{base}/{revision}");
            let dir = store.root().join("history");
            let mut history = store.request_history_at(&dir, current)?;
            if let Some(name) = history.files_by_request.get(&id) {
                let prior: RevisionRecord = serde_json::from_reader(File::open(dir.join(name))?)?;
                if prior.kind != "restore" || prior.payload_hash != digest {
                    return Err("Request ID conflict".into());
                }
                return Ok(
                    json!({"names":names,"committedRevision":prior.revision,"replayed":true}),
                );
            }
            if base != current {
                return Err("Revision conflict".into());
            }
            store.render_assets(&saved.recipe)?;
            manifest.undo_stack.push(current);
            manifest.redo_stack.clear();
            manifest.current_revision = current.checked_add(1).ok_or("Revision overflow")?;
            manifest.recipe = saved.recipe;
            let record = RevisionRecord {
                revision: manifest.current_revision,
                parent_revision: Some(current),
                timestamp_unix: unix_now(),
                kind: "restore".into(),
                request_id: id,
                payload_hash: digest,
                summary: Some(format!("#{revision}")),
                recipe: manifest.recipe.clone(),
            };
            store.commit_revision(&dir, &manifest, record, &mut history)?;
            return Ok(
                json!({"names":names,"committedRevision":manifest.current_revision,"replayed":false}),
            );
        }
        if self.action == Action::Name {
            let name = self.name.as_deref().unwrap_or_default().trim();
            if name.is_empty() || name.chars().count() > 80 || name.chars().any(char::is_control) {
                return Err("Invalid name (1–80 characters)".into());
            }
            names.insert(revision, name.into());
        } else {
            names.remove(&revision);
        }
        let mut tmp = NamedTempFile::new_in(store.root())?;
        serde_json::to_writer(&mut tmp, &names)?;
        tmp.as_file().sync_all()?;
        tmp.persist(file)?;
        Ok(json!({"names":names}))
    }
}
