//! Local atomic credential store (`auth.json`) for LumaSway OAuth sessions and optional API keys.
//!
//! Modeled after OpenCode's and pi-mono's `auth.json` design, isolated strictly to LumaSway:
//! - Path precedence: `LUMASWAY_AUTH_FILE` -> `$XDG_CONFIG_HOME/lumasway/auth.json` -> `~/.config/lumasway/auth.json`.
//! - Unix file permissions are restricted to `0600` (owner read/write only).
//! - Writes use temp-file + atomic rename so crashes never corrupt stored credentials.
//! - Status summaries NEVER include raw API keys, access tokens, or refresh tokens.

use crate::catalog::{ProviderPreset, find_provider, provider_presets};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

const AUTH_FILE_VERSION: u32 = 1;

pub fn now_unix_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "camelCase")]
pub enum StoredCredential {
    ApiKey {
        key: String,
        updated_at: u64,
    },
    OAuth {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        client_id: Option<String>,
        access_token: String,
        #[serde(default)]
        refresh_token: Option<String>,
        #[serde(default)]
        expires_at: Option<u64>,
        #[serde(default)]
        account_id: Option<String>,
        #[serde(default)]
        resource_url: Option<String>,
        #[serde(default)]
        token_type: Option<String>,
        updated_at: u64,
    },
    CopilotSession {
        github_token: String,
        #[serde(default)]
        copilot_token: Option<String>,
        #[serde(default)]
        copilot_expires_at: Option<u64>,
        #[serde(default)]
        api_endpoint: Option<String>,
        updated_at: u64,
    },
}

impl StoredCredential {
    pub fn kind_name(&self) -> &'static str {
        match self {
            Self::ApiKey { .. } => "apiKey",
            Self::OAuth { .. } => "oauth",
            Self::CopilotSession { .. } => "copilotSession",
        }
    }

    pub fn expires_at(&self) -> Option<u64> {
        match self {
            Self::ApiKey { .. } => None,
            Self::OAuth { expires_at, .. } => *expires_at,
            Self::CopilotSession {
                copilot_expires_at, ..
            } => *copilot_expires_at,
        }
    }

    pub fn has_refresh(&self) -> bool {
        match self {
            Self::ApiKey { .. } => false,
            Self::OAuth { refresh_token, .. } => refresh_token
                .as_deref()
                .is_some_and(|t| !t.trim().is_empty()),
            Self::CopilotSession { github_token, .. } => !github_token.trim().is_empty(),
        }
    }

    pub fn masked_account_id(&self) -> Option<String> {
        match self {
            Self::OAuth {
                account_id: Some(acct),
                ..
            } if !acct.trim().is_empty() => Some(mask_identifier(acct)),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConnectionProfile {
    pub name: String,
    pub provider_id: String,
    #[serde(default)]
    pub model: Option<String>,
    #[serde(default)]
    pub base_url: Option<String>,
    #[serde(default)]
    pub supports_vision_override: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub credential_env: Option<String>,
    pub updated_at: u64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct AuthFilePayload {
    version: u32,
    #[serde(default)]
    device_id: Option<String>,
    #[serde(default)]
    credentials: BTreeMap<String, StoredCredential>,
    #[serde(default)]
    profiles: BTreeMap<String, ConnectionProfile>,
}

impl Default for AuthFilePayload {
    fn default() -> Self {
        Self {
            version: AUTH_FILE_VERSION,
            device_id: None,
            credentials: BTreeMap::new(),
            profiles: BTreeMap::new(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderAuthStatus {
    pub provider: String,
    pub authenticated: bool,
    #[serde(default)]
    pub credential_source: Option<String>,
    #[serde(default)]
    pub auth_kind: Option<String>,
    #[serde(default)]
    pub expires_at: Option<u64>,
    pub expired: bool,
    pub refreshable: bool,
    #[serde(default)]
    pub account_hint: Option<String>,
}

#[derive(Clone)]
pub struct AuthStore {
    path: PathBuf,
    payload: AuthFilePayload,
}

impl AuthStore {
    pub fn default_path() -> PathBuf {
        if let Ok(explicit) = std::env::var("LUMASWAY_AUTH_FILE")
            && !explicit.trim().is_empty()
        {
            return PathBuf::from(explicit);
        }
        if let Ok(xdg) = std::env::var("XDG_CONFIG_HOME")
            && !xdg.trim().is_empty()
        {
            return PathBuf::from(xdg).join("lumasway").join("auth.json");
        }
        if let Ok(home) = std::env::var("HOME")
            && !home.trim().is_empty()
        {
            return PathBuf::from(home)
                .join(".config")
                .join("lumasway")
                .join("auth.json");
        }
        if let Ok(appdata) = std::env::var("APPDATA")
            && !appdata.trim().is_empty()
        {
            return PathBuf::from(appdata).join("lumasway").join("auth.json");
        }
        std::env::temp_dir().join("lumasway-auth.json")
    }

    pub fn load_default() -> Result<Self, String> {
        Self::load_from(Self::default_path())
    }

    pub(crate) fn for_request(profile: &str, explicit_key: Option<&str>) -> Result<Self, String> {
        if find_provider(profile).is_some_and(|preset| {
            preset.auth_method == crate::AuthMethod::None
                || (explicit_key.is_some_and(|key| !key.trim().is_empty())
                    && !preset.oauth.is_some_and(|oauth| oauth.send_device_telemetry_headers))
        }) {
            return Ok(Self { path: Self::default_path(), payload: AuthFilePayload::default() });
        }
        Self::load_default()
    }

    pub fn load_from(path: impl Into<PathBuf>) -> Result<Self, String> {
        let path = path.into();
        if !path.exists() {
            return Ok(Self {
                path,
                payload: AuthFilePayload::default(),
            });
        }
        let raw = fs::read_to_string(&path)
            .map_err(|e| format!("failed to read auth store `{}`: {e}", path.display()))?;
        let payload: AuthFilePayload = serde_json::from_str(&raw)
            .map_err(|e| format!("invalid auth store at line {} column {}", e.line(), e.column()))?;
        Ok(Self { path, payload })
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn get(&self, provider: &str) -> Option<&StoredCredential> {
        self.payload.credentials.get(&provider.to_ascii_lowercase())
    }

    pub fn set(&mut self, provider: &str, credential: StoredCredential) -> Result<(), String> {
        self.payload
            .credentials
            .insert(provider.to_ascii_lowercase(), credential);
        self.save()
    }

    pub fn remove(&mut self, provider: &str) -> Result<bool, String> {
        let removed = self
            .payload
            .credentials
            .remove(&provider.to_ascii_lowercase())
            .is_some();
        if removed {
            self.save()?;
        }
        Ok(removed)
    }

    pub fn list_profiles(&self) -> Vec<ConnectionProfile> {
        self.payload.profiles.values().filter(|entry| {
            self.get_profile(&entry.name).is_some()
        }).cloned().collect()
    }

    pub fn get_profile(&self, name: &str) -> Option<&ConnectionProfile> {
        let entry = self.payload.profiles.get(&name.to_ascii_lowercase())?;
        if crate::security::reserved_slot(name) || !entry.name.eq_ignore_ascii_case(name) {
            return None;
        }
        let preset = find_provider(&entry.provider_id)?;
        crate::validate_provider_endpoint(&preset, entry.base_url.as_deref().unwrap_or(&preset.base_url)).ok()?;
        Some(entry)
    }

    pub fn save_profile(
        &mut self,
        mut profile: ConnectionProfile,
        api_key: Option<String>,
    ) -> Result<ConnectionProfile, String> {
        let key = profile.name.trim().to_ascii_lowercase();
        if key.is_empty() || find_provider(&key).is_some() || crate::security::reserved_slot(&key) {
            return Err("choose a nonempty connection name distinct from built-in providers".into());
        }
        let preset = find_provider(&profile.provider_id).ok_or("unknown provider")?;
        if preset.interactive_plan() { return Err(crate::AiError::InteractivePlanRequired.to_string()); }
        let endpoint = profile.base_url.as_deref().unwrap_or(&preset.base_url);
        crate::validate_provider_endpoint(&preset, endpoint).map_err(|e| e.to_string())?;
        if profile.credential_env.as_ref().is_some_and(|name| {
            let mut bytes = name.bytes();
            !bytes.next().is_some_and(|b| b.is_ascii_alphabetic() || b == b'_')
                || !bytes.all(|b| b.is_ascii_alphanumeric() || b == b'_')
        }) {
            return Err("credential reference must be an environment variable name".into());
        }
        if api_key.is_some() && profile.credential_env.is_some() {
            return Err("choose one credential source".into());
        }
        if (api_key.is_some() || profile.credential_env.is_some()) && !preset.accepts_api_key() {
            return Err("this provider does not accept API keys".into());
        }
        if let Some(secret) = api_key.as_deref()
            && (secret.is_empty() || !secret.bytes().all(|b| b.is_ascii_graphic())
                || profile.name.contains(secret) || endpoint.contains(secret)
                || profile.model.as_deref().is_some_and(|id| id.contains(secret)))
        {
            return Err("keep credentials in the designated key field".into());
        }
        if self.get_profile(&key).is_none() && self.get(&key).is_some()
            && api_key.is_none() && profile.credential_env.is_none()
        {
            return Err("cannot reuse a credential from an unbound or retired connection".into());
        }
        if let Some(old) = self.get_profile(&key) {
            let old_endpoint = old.base_url.as_deref().unwrap_or(&preset.base_url);
            let changed = old.provider_id != preset.id || !crate::same_endpoint(&preset, old_endpoint, endpoint);
            if changed && api_key.is_none()
                && (self.get(&key).is_some() && profile.credential_env.is_none()
                    || old.credential_env.is_some()
                        && (profile.credential_env.is_none() || old.credential_env == profile.credential_env))
            {
                return Err("the connection changed; supply a new credential or create a new profile".into());
            }
            if !changed && api_key.is_none() && profile.credential_env.is_none() {
                profile.credential_env.clone_from(&old.credential_env);
            }
        }
        profile.name = key.clone();
        profile.provider_id = preset.id;
        profile.updated_at = now_unix_secs();
        let old_payload = self.payload.clone();
        self.payload.profiles.insert(key.clone(), profile.clone());
        if let Some(api_key) = api_key {
            self.payload.credentials.insert(key, StoredCredential::ApiKey {
                key: api_key,
                updated_at: profile.updated_at,
            });
        } else if profile.credential_env.is_some() {
            self.payload.credentials.remove(&key);
        }
        if let Err(error) = self.save() {
            self.payload = old_payload;
            return Err(error);
        }
        Ok(profile)
    }

    pub fn delete_profile(&mut self, name: &str) -> Result<bool, String> {
        let key = name.trim().to_ascii_lowercase();
        if self.payload.profiles.remove(&key).is_some() {
            if find_provider(&key).is_none() {
                self.payload.credentials.remove(&key);
            }
            self.save()?;
            return Ok(true);
        }
        Ok(false)
    }

    pub fn ensure_device_id(&mut self) -> Result<String, String> {
        if let Some(ref existing) = self.payload.device_id
            && !existing.trim().is_empty()
        {
            return Ok(existing.clone());
        }
        let mut bytes = [0u8; 16];
        getrandom::fill(&mut bytes).map_err(|e| format!("OS randomness error: {e}"))?;
        let hex_id = hex::encode(bytes);
        let uuid = format!(
            "{}-{}-{}-{}-{}",
            &hex_id[0..8],
            &hex_id[8..12],
            &hex_id[12..16],
            &hex_id[16..20],
            &hex_id[20..32]
        );
        self.payload.device_id = Some(uuid.clone());
        self.save()?;
        Ok(uuid)
    }

    pub fn save(&self) -> Result<(), String> {
        if let Some(parent) = self.path.parent()
            && !parent.as_os_str().is_empty()
        {
            fs::create_dir_all(parent).map_err(|e| {
                format!(
                    "failed to create auth store directory `{}`: {e}",
                    parent.display()
                )
            })?;
        }
        let encoded = serde_json::to_vec_pretty(&self.payload)
            .map_err(|e| format!("failed to serialize auth store: {e}"))?;

        let mut rand_suffix = [0u8; 6];
        getrandom::fill(&mut rand_suffix).map_err(|e| format!("OS randomness error: {e}"))?;
        let tmp_name = format!(
            ".{}.{}.tmp",
            self.path
                .file_name()
                .and_then(|n| n.to_str())
                .unwrap_or("auth.json"),
            hex::encode(rand_suffix)
        );
        let tmp_path = self.path.with_file_name(tmp_name);

        let mut options = fs::OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o600);
        }
        let mut file = options.open(&tmp_path)
            .map_err(|e| format!("failed to create temp auth file: {e}"))?;
        let written = file.write_all(&encoded).and_then(|_| file.sync_all());
        drop(file);
        if let Err(e) = written {
            let _ = fs::remove_file(&tmp_path);
            return Err(format!("failed to write temp auth file: {e}"));
        }

        fs::rename(&tmp_path, &self.path).map_err(|e| {
            let _ = fs::remove_file(&tmp_path);
            format!(
                "failed to atomically replace auth store `{}`: {e}",
                self.path.display()
            )
        })?;
        Ok(())
    }

    pub fn status_for(&self, preset: &ProviderPreset) -> ProviderAuthStatus {
        let now = now_unix_secs();

        if preset.offline {
            return ProviderAuthStatus {
                provider: preset.id.clone(),
                authenticated: true,
                credential_source: Some("local".into()),
                auth_kind: Some("none".into()),
                expires_at: None,
                expired: false,
                refreshable: false,
                account_hint: None,
            };
        }

        // Check provider-specific environment variables first (never prints values).
        for var in preset.all_env_vars() {
            if std::env::var(var)
                .ok()
                .is_some_and(|v| !v.trim().is_empty())
            {
                return ProviderAuthStatus {
                    provider: preset.id.clone(),
                    authenticated: true,
                    credential_source: Some(format!("env:{var}")),
                    auth_kind: Some("apiKey".into()),
                    expires_at: None,
                    expired: false,
                    refreshable: false,
                    account_hint: None,
                };
            }
        }

        if let Some(cred) = self.get(&preset.id) {
            let expires_at = cred.expires_at();
            let expired = expires_at.is_some_and(|exp| exp <= now);
            return ProviderAuthStatus {
                provider: preset.id.clone(),
                authenticated: true,
                credential_source: Some("authStore".into()),
                auth_kind: Some(cred.kind_name().into()),
                expires_at,
                expired,
                refreshable: cred.has_refresh(),
                account_hint: cred.masked_account_id(),
            };
        }

        ProviderAuthStatus {
            provider: preset.id.clone(),
            authenticated: false,
            credential_source: None,
            auth_kind: None,
            expires_at: None,
            expired: false,
            refreshable: false,
            account_hint: None,
        }
    }

    pub fn all_statuses(&self) -> Vec<ProviderAuthStatus> {
        provider_presets()
            .iter()
            .map(|p| self.status_for(p))
            .collect()
    }
}

fn mask_identifier(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.len() <= 8 {
        return "****".into();
    }
    let prefix: String = trimmed.chars().take(4).collect();
    let suffix: String = trimmed
        .chars()
        .rev()
        .take(4)
        .collect::<Vec<_>>()
        .into_iter()
        .rev()
        .collect();
    format!("{prefix}...{suffix}")
}
