//! Key-value user preferences and the compatibility slots that keep the React Native app keys.

use crate::sqlite::{lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use bayaan_models::{BayaanError, BayaanResult};
use rusqlite::OptionalExtension;

/// Preserved `origin/develop` AsyncStorage slot for M10 migration compatibility only.
pub const ANALYTICS_KHATMAH_CURRENT_KEY: &str = "analytics:khatmah:current";

/// Persisted What's New last-seen version key (`origin/develop`).
pub const WHATS_NEW_LAST_SEEN_VERSION_KEY: &str = "@bayaan_last_seen_version";

/// Persisted analytics consent slot (`origin/develop`, default opt-out = enabled).
pub const ANALYTICS_CONSENT_KEY: &str = "analytics-consent-store";

/// Persisted catalog version poll watermark (`origin/develop`).
pub const CATALOG_LAST_SEEN_VERSION_KEY: &str = "bayaan:lastSeenCatalogVersion";

impl UserDb {
    // ── `origin/develop` Compatibility KV Slots ─────────────────────────────

    /// Reads the preserved `analytics:khatmah:current` storage slot (M10 migration compatibility only).
    pub fn get_analytics_khatmah_slot(&self) -> BayaanResult<Option<String>> {
        self.get_user_meta(ANALYTICS_KHATMAH_CURRENT_KEY)
    }

    /// Writes the preserved `analytics:khatmah:current` storage slot (M10 migration compatibility only).
    pub fn set_analytics_khatmah_slot(&self, payload_json: &str) -> BayaanResult<()> {
        self.set_user_meta(ANALYTICS_KHATMAH_CURRENT_KEY, payload_json)
    }

    /// Returns true if the What's New sheet should be shown for `current_version`.
    pub fn whats_new_should_show(&self, current_version: &str) -> BayaanResult<bool> {
        let last_seen = self.get_user_meta(WHATS_NEW_LAST_SEEN_VERSION_KEY)?;
        Ok(last_seen.as_deref() != Some(current_version))
    }

    /// Marks `version` as seen for the What's New modal.
    pub fn whats_new_mark_seen(&self, version: &str) -> BayaanResult<()> {
        self.set_user_meta(WHATS_NEW_LAST_SEEN_VERSION_KEY, version)
    }

    /// Reads the opt-out analytics consent flag (`true` by default, matching `origin/develop`).
    pub fn analytics_get_consent(&self) -> BayaanResult<bool> {
        let stored = self.get_user_meta(ANALYTICS_CONSENT_KEY)?;
        Ok(!matches!(stored.as_deref(), Some("0") | Some("false")))
    }

    /// Persists the analytics consent preference.
    pub fn analytics_set_consent(&self, enabled: bool) -> BayaanResult<()> {
        self.set_user_meta(
            ANALYTICS_CONSENT_KEY,
            if enabled { "true" } else { "false" },
        )
    }

    // ── User Preferences Store ──────────────────────────────────────────────

    /// Persists a user preference value (JSON-encoded string) keyed by `key`.
    pub fn set_preference(
        &self,
        key: &str,
        value_json: &str,
        updated_at_ms: i64,
    ) -> BayaanResult<()> {
        if key.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "preference key must be non-empty".to_owned(),
            });
        }
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO user_preferences (key, value_json, updated_at_ms)
             VALUES (?1, ?2, ?3)
             ON CONFLICT(key) DO UPDATE SET
                value_json = excluded.value_json,
                updated_at_ms = excluded.updated_at_ms",
            (key, value_json, updated_at_ms),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Reads one stored preference value by `key`.
    pub fn get_preference(&self, key: &str) -> BayaanResult<Option<String>> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.query_row(
            "SELECT value_json FROM user_preferences WHERE key = ?1",
            [key],
            |row| row.get(0),
        )
        .optional()
        .map_err(map_sqlite_err)
    }

    /// Lists all stored preferences sorted by key.
    pub fn list_preferences(&self) -> BayaanResult<Vec<(String, String)>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare("SELECT key, value_json FROM user_preferences ORDER BY key ASC")
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r.map_err(map_sqlite_err)?);
        }
        Ok(out)
    }

    /// Deletes a stored preference by `key`.
    pub fn delete_preference(&self, key: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM user_preferences WHERE key = ?1", [key])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }
}
