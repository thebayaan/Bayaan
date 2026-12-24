//! Pure-Rust runtime catalog synchronization planners (`F-CT-01`):
//! - Remote backend killswitch evaluation (`services/dataService.ts:31-50`)
//! - Catalog version polling & watermark comparison (`services/catalogVersionPoll.ts`)
//! - Paginated `/v1/reciters` API refresh & foreground cadence planning (`services/dataService.ts`)
//!
//! Zero platform HTTP/TLS dependencies: Rust owns 100% of JSON parsing, fail-open semantics,
//! foreground debounce/retry intervals, pagination URL building, and bundled-fallback decisions,
//! while thin native platform clients (`URLSession` / `OkHttp`) perform strictly byte transport.

use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};

use crate::reciters::ReciterCatalog;

/// Timeout for the optional remote killswitch CDN check (`services/dataService.ts:41`).
pub const KILLSWITCH_TIMEOUT_MS: u64 = 3_000;

/// Timeout for the optional catalog version poll (`services/catalogVersionPoll.ts:26`).
pub const CATALOG_POLL_TIMEOUT_MS: u64 = 1_500;

/// Minimum elapsed time before re-polling the catalog version endpoint on foreground resume
/// (`services/catalogVersionPoll.ts:27`, 5 minutes).
pub const CATALOG_POLL_FOREGROUND_DEBOUNCE_MS: i64 = 5 * 60 * 1_000;

/// Foreground catalog API refresh interval when healthy (`services/dataService.ts:78`, 5 minutes).
pub const CATALOG_FOREGROUND_REFRESH_MS: i64 = 5 * 60 * 1_000;

/// Foreground catalog API retry interval while API is disrupted (`services/dataService.ts:79`, 60 s).
pub const CATALOG_FOREGROUND_RETRY_MS: i64 = 60 * 1_000;

/// First-launch catalog API timeout (`services/dataService.ts:64`, 8 s).
pub const CATALOG_FIRST_LOAD_TIMEOUT_MS: u64 = 8_000;

/// Background catalog API refresh timeout (`services/dataService.ts:70`, 2 minutes).
pub const CATALOG_REFRESH_TIMEOUT_MS: u64 = 2 * 60 * 1_000;

/// Reciter catalog API page size (`services/dataService.ts:138`).
pub const CATALOG_API_PAGE_SIZE: u32 = 200;

/// Persistent watermark key for `catalogVersionPoll` (`services/catalogVersionPoll.ts:25`).
pub const CATALOG_LAST_SEEN_VERSION_META_KEY: &str = "bayaan:lastSeenCatalogVersion";

/// Normalizes an optional Info.plist / environment configuration string, treating blank values
/// and unresolved Xcode build-setting placeholders (`$(VAR_NAME)`) as unconfigured (`None`).
#[must_use]
pub fn sanitize_configured_endpoint(raw: Option<&str>) -> Option<String> {
    let trimmed = raw?.trim();
    if trimmed.is_empty() {
        return None;
    }
    if trimmed.starts_with("$(") && trimmed.ends_with(')') {
        return None;
    }
    Some(trimmed.to_owned())
}

// ── Remote Backend Killswitch (`services/dataService.ts:31-50`) ─────────────

/// Result of evaluating the remote backend killswitch response.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct BackendKillswitchDecision {
    /// `false` ONLY when a 2xx response explicitly declares `{"useBackendApi": false}`.
    pub use_backend_api: bool,
    /// `true` when the client must serve the bundled 224-reciter fallback catalog instead of API.
    pub fallback_to_bundled: bool,
}

impl BackendKillswitchDecision {
    /// Fail-open default (`useBackendApi !== false`): proceed normally with backend.
    #[must_use]
    pub const fn allow_backend() -> Self {
        Self {
            use_backend_api: true,
            fallback_to_bundled: false,
        }
    }

    /// Active killswitch (`useBackendApi === false`): serve bundled 224-reciter fallback.
    #[must_use]
    pub const fn use_bundled_fallback() -> Self {
        Self {
            use_backend_api: false,
            fallback_to_bundled: true,
        }
    }
}

/// Evaluates the JSON payload from the optional remote killswitch URL (`dataService.ts:45-46`).
///
/// Mirrors `config.useBackendApi !== false`:
/// - `{"useBackendApi": false}` -> `use_backend_api = false, fallback_to_bundled = true`.
/// - Missing field, `true`, `null`, non-boolean, or malformed JSON -> fail-open (`true`).
#[must_use]
pub fn parse_backend_killswitch_json(raw_json: &str) -> BackendKillswitchDecision {
    let Ok(value) = serde_json::from_str::<serde_json::Value>(raw_json) else {
        return BackendKillswitchDecision::allow_backend();
    };
    let explicitly_disabled = value
        .as_object()
        .and_then(|obj| obj.get("useBackendApi"))
        .and_then(serde_json::Value::as_bool)
        == Some(false);
    if explicitly_disabled {
        BackendKillswitchDecision::use_bundled_fallback()
    } else {
        BackendKillswitchDecision::allow_backend()
    }
}

/// Evaluates an HTTP status + body from the optional remote killswitch URL (`dataService.ts:44-49`).
///
/// Non-2xx status codes fail open (`use_backend_api = true`) so CDN errors never disrupt catalog loads.
#[must_use]
pub fn parse_backend_killswitch_http_response(
    http_status: u16,
    body: &str,
) -> BackendKillswitchDecision {
    if !(200..300).contains(&http_status) {
        return BackendKillswitchDecision::allow_backend();
    }
    parse_backend_killswitch_json(body)
}

// ── Catalog Version Poll (`services/catalogVersionPoll.ts`) ─────────────────

/// Planned execution for one catalog version poll check.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CatalogPollPlan {
    pub should_poll: bool,
    pub endpoint_url: Option<String>,
    pub timeout_ms: u64,
}

/// Returns `true` when cold-start (`last_polled_at_ms == None`) or strictly more than
/// `FOREGROUND_DEBOUNCE_MS` (5 min) has elapsed (`services/catalogVersionPoll.ts:49`).
#[must_use]
pub const fn should_poll_catalog_foreground(last_polled_at_ms: Option<i64>, now_ms: i64) -> bool {
    match last_polled_at_ms {
        None => true,
        Some(prev) => now_ms.saturating_sub(prev) > CATALOG_POLL_FOREGROUND_DEBOUNCE_MS,
    }
}

/// Computes whether the client should poll the optional catalog version endpoint now.
///
/// Unconfigured / blank / unresolved `endpoint_url` produces a strict no-op (`should_poll = false`),
/// preserving `origin/develop`'s `branding.catalogVersionEndpoint = undefined` default.
#[must_use]
pub fn catalog_poll_plan(
    endpoint_url: Option<&str>,
    last_polled_at_ms: Option<i64>,
    now_ms: i64,
) -> CatalogPollPlan {
    let Some(clean_endpoint) = sanitize_configured_endpoint(endpoint_url) else {
        return CatalogPollPlan {
            should_poll: false,
            endpoint_url: None,
            timeout_ms: CATALOG_POLL_TIMEOUT_MS,
        };
    };
    CatalogPollPlan {
        should_poll: should_poll_catalog_foreground(last_polled_at_ms, now_ms),
        endpoint_url: Some(clean_endpoint),
        timeout_ms: CATALOG_POLL_TIMEOUT_MS,
    }
}

/// Parsed payload from `catalogVersionEndpoint` (`services/catalogVersionPoll.ts:19-23`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CatalogVersionPayload {
    pub version: String,
    pub numeric_version: f64,
    pub updated_at: Option<String>,
    pub url: Option<String>,
}

/// Parses a `catalogVersionEndpoint` JSON response (`{"version": <number>, "updated_at"?, "url"?}`).
///
/// Returns `None` (fail-open) if JSON is invalid or `version` is missing / not a finite JSON number.
#[must_use]
pub fn parse_catalog_version_response_json(raw_json: &str) -> Option<CatalogVersionPayload> {
    let value = serde_json::from_str::<serde_json::Value>(raw_json).ok()?;
    let obj = value.as_object()?;
    let num_val = obj.get("version")?.as_number()?;
    let numeric_version = num_val.as_f64()?;
    if !numeric_version.is_finite() {
        return None;
    }
    let version = if let Some(i) = num_val.as_i64() {
        i.to_string()
    } else if let Some(u) = num_val.as_u64() {
        u.to_string()
    } else {
        numeric_version.to_string()
    };
    let updated_at = obj
        .get("updated_at")
        .and_then(serde_json::Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned);
    let url = obj
        .get("url")
        .and_then(serde_json::Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned);
    Some(CatalogVersionPayload {
        version,
        numeric_version,
        updated_at,
        url,
    })
}

/// Mirrors `catalogVersionPoll.ts:80-81`:
/// `const lastSeen = stored ? Number(stored) : 0;`
/// `if (!Number.isFinite(lastSeen) || body.version > lastSeen)`
#[must_use]
pub fn catalog_numeric_version_is_newer(last_seen: Option<&str>, remote_version: f64) -> bool {
    if !remote_version.is_finite() {
        return false;
    }
    let Some(stored) = last_seen.map(str::trim).filter(|s| !s.is_empty()) else {
        return remote_version > 0.0;
    };
    match stored.parse::<f64>() {
        Ok(prev) if prev.is_finite() => remote_version > prev,
        _ => true,
    }
}

/// Decision computed from a `catalogVersionEndpoint` HTTP response + stored watermark.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CatalogVersionPollDecision {
    pub should_refetch: bool,
    pub remote_version: Option<String>,
    pub versioned_url: Option<String>,
}

/// Evaluates an HTTP response from `catalogVersionEndpoint` against `bayaan:lastSeenCatalogVersion`.
///
/// Fail-open: non-2xx status or malformed payload returns `should_refetch = false`.
#[must_use]
pub fn parse_catalog_version_poll_decision(
    last_seen: Option<&str>,
    http_status: u16,
    body: &str,
) -> CatalogVersionPollDecision {
    if !(200..300).contains(&http_status) {
        return CatalogVersionPollDecision {
            should_refetch: false,
            remote_version: None,
            versioned_url: None,
        };
    }
    let Some(payload) = parse_catalog_version_response_json(body) else {
        return CatalogVersionPollDecision {
            should_refetch: false,
            remote_version: None,
            versioned_url: None,
        };
    };
    if catalog_numeric_version_is_newer(last_seen, payload.numeric_version) {
        CatalogVersionPollDecision {
            should_refetch: true,
            remote_version: Some(payload.version),
            versioned_url: payload.url,
        }
    } else {
        CatalogVersionPollDecision {
            should_refetch: false,
            remote_version: Some(payload.version),
            versioned_url: payload.url,
        }
    }
}

// ── Live API Refresh & Pagination Planning (`services/dataService.ts`) ──────

/// Pure-Rust plan for optional backend reciter catalog refresh + killswitch gating.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CatalogApiSyncPlan {
    pub can_fetch_from_api: bool,
    pub should_refresh_now: bool,
    pub killswitch_url: Option<String>,
    pub killswitch_timeout_ms: u64,
    pub first_page_url: Option<String>,
    pub first_load_timeout_ms: u64,
    pub refresh_timeout_ms: u64,
    pub page_size: u32,
}

/// Builds `{api_base_url}/v1/reciters?page={page}&limit={limit}` (`services/dataService.ts:149`).
#[must_use]
pub fn build_reciters_api_page_url(api_base_url: &str, page: u32, limit: u32) -> Option<String> {
    if page == 0 || limit == 0 {
        return None;
    }
    let base = sanitize_configured_endpoint(Some(api_base_url))?;
    let trimmed = base.trim_end_matches('/');
    if trimmed.is_empty() {
        return None;
    }
    Some(format!("{trimmed}/v1/reciters?page={page}&limit={limit}"))
}

/// Extracts the next page index from a paginated `/v1/reciters` JSON envelope (`dataService.ts:165-167`).
#[must_use]
pub fn parse_reciters_api_next_page(page_json: &str, current_page: u32) -> Option<u32> {
    if current_page == 0 {
        return None;
    }
    let value = serde_json::from_str::<serde_json::Value>(page_json).ok()?;
    let total_pages = value
        .get("meta")
        .and_then(|m| m.get("total_pages"))
        .and_then(serde_json::Value::as_u64)
        .and_then(|n| u32::try_from(n).ok())?;
    if total_pages == 0 || current_page >= total_pages {
        None
    } else {
        current_page.checked_add(1)
    }
}

/// Joins the pages of one complete `/v1/reciters` download into the `reciters_cache.json` that
/// startup reads, keeping the rows as the API sent them (`services/dataService.ts`
/// `setStoredData(RECITERS_KEY, ...)`).
///
/// Returns `None` when the pages hold no reciters, and an error when a page is not a reciter list:
/// the caller must keep the cache it has.
pub fn build_reciters_cache_json<S: AsRef<str>>(pages: &[S]) -> BayaanResult<Option<String>> {
    let malformed = |message: String| BayaanError::SerializationError {
        message: format!("failed to cache reciters JSON: {message}"),
    };
    let mut rows: Vec<serde_json::Value> = Vec::new();
    for page in pages {
        ReciterCatalog::from_json_str(page.as_ref(), None)?;
        let mut value: serde_json::Value =
            serde_json::from_str(page.as_ref()).map_err(|e| malformed(e.to_string()))?;
        let list = match value.get_mut("data") {
            Some(data) => data.take(),
            None => value,
        };
        match list {
            serde_json::Value::Array(items) => rows.extend(items),
            _ => return Err(malformed("page is not a list".to_owned())),
        }
    }
    if rows.is_empty() {
        return Ok(None);
    }
    Ok(Some(serde_json::json!({ "data": rows }).to_string()))
}

/// Computes whether live API reciter catalog sync is configured and due right now.
///
/// Mirrors `dataService.ts:240, 406-413`:
/// - Requires BOTH `api_base_url` AND `api_key` to be configured (open-source default without key = no-op).
/// - Names the killswitch only then: it guards the API, so RN never asks it without a key
///   (`dataService.ts:263`). Ask it when a download is about to start, which `should_refresh_now`
///   or a reconnect decides.
/// - Uses `FOREGROUND_RETRY_MS` (60 s) when `is_disrupted == true`, else `FOREGROUND_REFRESH_MS` (5 min).
#[must_use]
pub fn catalog_api_sync_plan(
    api_base_url: Option<&str>,
    api_key: Option<&str>,
    killswitch_url: Option<&str>,
    last_refresh_at_ms: Option<i64>,
    is_disrupted: bool,
    now_ms: i64,
) -> CatalogApiSyncPlan {
    let clean_base = sanitize_configured_endpoint(api_base_url);
    let clean_key = sanitize_configured_endpoint(api_key);
    let clean_ks = sanitize_configured_endpoint(killswitch_url);
    let can_fetch_from_api = clean_base.is_some() && clean_key.is_some();

    let should_refresh_now = if !can_fetch_from_api {
        false
    } else {
        match last_refresh_at_ms {
            None => true,
            Some(prev) => {
                let wait = if is_disrupted {
                    CATALOG_FOREGROUND_RETRY_MS
                } else {
                    CATALOG_FOREGROUND_REFRESH_MS
                };
                now_ms.saturating_sub(prev) >= wait
            }
        }
    };

    let first_page_url = if can_fetch_from_api {
        clean_base
            .as_deref()
            .and_then(|b| build_reciters_api_page_url(b, 1, CATALOG_API_PAGE_SIZE))
    } else {
        None
    };

    CatalogApiSyncPlan {
        can_fetch_from_api,
        should_refresh_now,
        killswitch_url: clean_ks.filter(|_| can_fetch_from_api),
        killswitch_timeout_ms: KILLSWITCH_TIMEOUT_MS,
        first_page_url,
        first_load_timeout_ms: CATALOG_FIRST_LOAD_TIMEOUT_MS,
        refresh_timeout_ms: CATALOG_REFRESH_TIMEOUT_MS,
        page_size: CATALOG_API_PAGE_SIZE,
    }
}
