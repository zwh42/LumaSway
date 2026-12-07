//! Single-source declarative provider, Coding Plan, and OAuth catalog.
//!
//! Loaded at compile time from `knowledge/provider-catalog.json` so Rust core, CLI, FFI,
//! macOS/iOS apps, verification scripts, and bilingual docs share one authoritative registry.

use lumasway_contract::LocalizedText;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::sync::OnceLock;

const CATALOG_JSON: &str = include_str!("../../../knowledge/provider-catalog.json");

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ProviderCategory {
    Offline,
    OpenPlatformApi,
    CodingPlan,
    #[serde(rename = "webSubscriptionOAuth")]
    WebSubscriptionOAuth,
    Local,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WireProtocol {
    OfflineMock,
    OpenAiChatCompletions,
    OpenAiCodexResponses,
    AnthropicMessages,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AuthMethod {
    None,
    ApiKey,
    OauthPkceBrowser,
    OauthDeviceCode,
    ApiKeyOrDeviceCode,
    ApiKeyOrPkceBrowser,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum TokenExchangeKind {
    #[serde(rename = "standardOAuth")]
    StandardOAuth,
    OpenRouterPkceKey,
    GithubCopilotSession,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PolicyStatus {
    Official,
    #[serde(rename = "communityOAuth")]
    CommunityOAuth,
    ExternalAgentOnly,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OAuthConfig {
    pub client_id: String,
    #[serde(default)]
    pub authorize_url: Option<String>,
    #[serde(default)]
    pub device_code_url: Option<String>,
    pub token_url: String,
    #[serde(default)]
    pub session_exchange_url: Option<String>,
    #[serde(default)]
    pub redirect_uri: Option<String>,
    #[serde(default)]
    pub loopback_port: Option<u16>,
    #[serde(default)]
    pub scopes: Vec<String>,
    #[serde(default)]
    pub extra_authorize_params: BTreeMap<String, String>,
    #[serde(default)]
    pub use_pkce_in_device_flow: bool,
    #[serde(default)]
    pub send_device_telemetry_headers: bool,
    pub token_exchange_kind: TokenExchangeKind,
    #[serde(default)]
    pub jwt_account_claim_namespace: Option<String>,
    #[serde(default)]
    pub jwt_account_claim_key: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderPreset {
    pub id: String,
    pub vendor: String,
    pub display_name: LocalizedText,
    pub category: ProviderCategory,
    pub region: String,
    pub protocol: WireProtocol,
    #[serde(default)]
    pub anthropic_bearer_auth: bool,
    pub auth_method: AuthMethod,
    pub base_url: String,
    pub default_model: String,
    pub env_var: String,
    #[serde(default)]
    pub alt_env_vars: Vec<String>,
    pub supports_vision: bool,
    pub offline: bool,
    #[serde(default)]
    pub oauth: Option<OAuthConfig>,
    #[serde(default)]
    pub extra_headers: BTreeMap<String, String>,
    #[serde(default)]
    pub vision_headers: BTreeMap<String, String>,
    pub policy_status: PolicyStatus,
    pub policy_note: LocalizedText,
    pub docs_url: String,
    #[serde(default)]
    pub reference_implementations: Vec<String>,
    pub last_verified: String,
}

impl ProviderPreset {
    pub fn supports_browser_oauth(&self) -> bool {
        matches!(
            self.auth_method,
            AuthMethod::OauthPkceBrowser | AuthMethod::ApiKeyOrPkceBrowser
        )
    }

    pub fn supports_device_oauth(&self) -> bool {
        matches!(
            self.auth_method,
            AuthMethod::OauthDeviceCode | AuthMethod::ApiKeyOrDeviceCode
        )
    }

    pub fn supports_oauth(&self) -> bool {
        self.supports_browser_oauth() || self.supports_device_oauth()
    }

    pub fn accepts_api_key(&self) -> bool {
        matches!(
            self.auth_method,
            AuthMethod::ApiKey | AuthMethod::ApiKeyOrDeviceCode | AuthMethod::ApiKeyOrPkceBrowser
        )
    }

    pub fn all_env_vars(&self) -> Vec<&str> {
        let mut vars = Vec::new();
        if !self.env_var.is_empty() {
            vars.push(self.env_var.as_str());
        }
        for alt in &self.alt_env_vars {
            if !alt.is_empty() {
                vars.push(alt.as_str());
            }
        }
        vars
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderAdvisory {
    pub id: String,
    pub vendor: String,
    pub title: LocalizedText,
    pub policy_status: PolicyStatus,
    pub reason: LocalizedText,
    pub recommended_profile: String,
    pub recommended_mode: String,
    pub last_verified: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MaintenancePolicy {
    pub review_cadence_days: u32,
    pub single_source_of_truth: String,
    pub verification_script: String,
    pub guide_en: String,
    pub guide_zh_cn: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderCatalog {
    pub schema_version: u32,
    pub catalog_version: String,
    pub last_reviewed: String,
    pub maintenance_policy: MaintenancePolicy,
    pub providers: Vec<ProviderPreset>,
    #[serde(default)]
    pub advisories: Vec<ProviderAdvisory>,
}

static CATALOG: OnceLock<ProviderCatalog> = OnceLock::new();

pub fn provider_catalog() -> &'static ProviderCatalog {
    CATALOG.get_or_init(|| {
        serde_json::from_str(CATALOG_JSON)
            .expect("bundled knowledge/provider-catalog.json must be valid JSON matching ProviderCatalog")
    })
}

pub fn provider_presets() -> Vec<ProviderPreset> {
    provider_catalog().providers.clone()
}

pub fn provider_advisories() -> Vec<ProviderAdvisory> {
    provider_catalog().advisories.clone()
}

pub fn find_provider(id: &str) -> Option<ProviderPreset> {
    provider_catalog()
        .providers
        .iter()
        .find(|p| p.id.eq_ignore_ascii_case(id))
        .cloned()
}
