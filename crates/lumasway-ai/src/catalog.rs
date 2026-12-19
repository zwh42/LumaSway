//! Supported connections and policy advisories for external hosts.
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
    /// Never trust a stale or caller-constructed preset for sign-in or transport.
    /// Named connections supply their endpoint separately from the catalog entry.
    pub fn is_supported(&self) -> bool {
        #[cfg(test)]
        if self.id == "huggingface"
            && let Some(oauth) = &self.oauth
            && [&oauth.token_url, oauth.device_code_url.as_ref().unwrap_or(&oauth.token_url)].iter()
                .all(|s| url::Url::parse(s).is_ok_and(|u| u.scheme() == "http" && u.host_str() == Some("127.0.0.1")))
            && let Some(mut fixture) = find_provider("huggingface")
            && let Some(config) = &mut fixture.oauth
        {
            config.device_code_url.clone_from(&oauth.device_code_url);
            config.token_url.clone_from(&oauth.token_url);
            return self == &fixture;
        }
        #[cfg(test)]
        if self.id == "openrouter"
            && let Some(oauth) = &self.oauth
            && url::Url::parse(&oauth.token_url)
                .is_ok_and(|url| url.scheme() == "http" && url.host_str() == Some("127.0.0.1"))
            && let Some(mut fixture) = find_provider("openrouter")
            && let Some(config) = &mut fixture.oauth
        {
            // The PKCE unit tests redeem a synthetic code against a local server.
            config.token_url.clone_from(&oauth.token_url);
            return self == &fixture;
        }
        provider_catalog().providers.contains(self)
    }

    pub fn interactive_plan(&self) -> bool {
        self.category == ProviderCategory::CodingPlan
    }

    pub fn public_model_list(&self) -> bool {
        matches!(self.id.as_str(), "huggingface" | "vercel" | "opencode") && self.is_supported()
    }

    pub fn supports_browser_oauth(&self) -> bool {
        self.auth_method == AuthMethod::ApiKeyOrPkceBrowser && self.is_supported()
    }

    pub fn supports_device_oauth(&self) -> bool {
        self.id == "huggingface" && self.auth_method == AuthMethod::ApiKeyOrDeviceCode && self.is_supported()
    }

    pub fn supports_oauth(&self) -> bool {
        self.supports_browser_oauth() || self.supports_device_oauth()
    }

    pub fn accepts_api_key(&self) -> bool {
        self.is_supported()
            && matches!(
                self.auth_method,
                AuthMethod::ApiKey | AuthMethod::ApiKeyOrPkceBrowser | AuthMethod::ApiKeyOrDeviceCode
            )
    }

    pub fn all_env_vars(&self) -> Vec<&str> {
        if !self.is_supported() {
            return Vec::new();
        }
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
    pub mainland_ios_profiles: Vec<String>,
    pub providers: Vec<ProviderPreset>,
    #[serde(default)]
    pub advisories: Vec<ProviderAdvisory>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct BundledCatalog {
    #[serde(flatten)]
    catalog: ProviderCatalog,
    // Denied endpoints must never appear as connection options in CLI or FFI JSON.
    restricted_base_urls: Vec<String>,
}

fn bundled_catalog() -> &'static BundledCatalog {
    static CATALOG: OnceLock<BundledCatalog> = OnceLock::new();
    CATALOG.get_or_init(|| {
        let mut data: BundledCatalog = serde_json::from_str(CATALOG_JSON)
            .expect("bundled knowledge/provider-catalog.json must match the provider schema");
        let catalog = &mut data.catalog;
        catalog.providers.retain(|p| {
            p.policy_status == PolicyStatus::Official
                && !catalog
                    .advisories
                    .iter()
                    .any(|a| a.id.eq_ignore_ascii_case(&p.id))
                && !data.restricted_base_urls.contains(&p.base_url)
                && matches!(
                    p.category,
                    ProviderCategory::OpenPlatformApi
                        | ProviderCategory::CodingPlan
                        | ProviderCategory::Offline
                        | ProviderCategory::Local
                )
                && (!p.interactive_plan()
                    || (p.auth_method == AuthMethod::ApiKey && p.env_var.is_empty()
                        && p.alt_env_vars.is_empty() && !p.offline && p.base_url.starts_with("https://")
                        && p.protocol == WireProtocol::OpenAiChatCompletions))
                && p.protocol != WireProtocol::OpenAiCodexResponses
                && match (&p.auth_method, &p.oauth) {
                    (AuthMethod::None | AuthMethod::ApiKey, None) => true,
                    (AuthMethod::ApiKeyOrDeviceCode, Some(config)) => {
                        p.id == "huggingface" && p.base_url == "https://router.huggingface.co/v1"
                            && config.client_id.is_empty()
                            && config.device_code_url.as_deref() == Some("https://huggingface.co/oauth/device")
                            && config.token_url == "https://huggingface.co/oauth/token"
                            && config.scopes == ["inference-api"]
                            && config.token_exchange_kind == TokenExchangeKind::StandardOAuth
                    }
                    (AuthMethod::ApiKeyOrPkceBrowser, Some(config)) => {
                        p.id == "openrouter"
                            && config.token_exchange_kind == TokenExchangeKind::OpenRouterPkceKey
                    }
                    _ => false,
                }
        });
        data
    })
}

pub(crate) fn restricted_base_urls() -> &'static [String] {
    &bundled_catalog().restricted_base_urls
}

pub fn provider_catalog() -> &'static ProviderCatalog {
    &bundled_catalog().catalog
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
