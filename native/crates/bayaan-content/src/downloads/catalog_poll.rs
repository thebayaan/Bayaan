//! When to poll the catalog version endpoint and whether its answer is newer.

use super::CATALOG_POLL_MIN_INTERVAL_MS;

// ── Catalog Version Poll Helpers (`services/catalogVersionPoll.ts`) ─────────

/// Returns `true` when enough time (`>= 15 min`) has elapsed since `last_poll_ms` to poll
/// `/v1/catalog/version` again.
pub const fn should_poll_catalog(last_poll_ms: Option<i64>, now_ms: i64) -> bool {
    match last_poll_ms {
        None => true,
        Some(prev) => now_ms.saturating_sub(prev) >= CATALOG_POLL_MIN_INTERVAL_MS,
    }
}

/// Returns `true` when `remote_version` is newer than the previously recorded watermark.
///
/// For numeric versions (`catalogVersionPoll.ts`), enforces strict monotonic progression
/// (`remote > lastSeen`, treating non-finite `lastSeen` as stale). For opaque string watermarks,
/// triggers when non-empty and different from `last_seen`.
pub fn catalog_has_newer_version(last_seen: Option<&str>, remote_version: &str) -> bool {
    let trimmed = remote_version.trim();
    if trimmed.is_empty() {
        return false;
    }
    if let Ok(remote_num) = trimmed.parse::<f64>()
        && remote_num.is_finite()
    {
        return crate::catalog_sync::catalog_numeric_version_is_newer(last_seen, remote_num);
    }
    last_seen.map(str::trim) != Some(trimmed)
}
