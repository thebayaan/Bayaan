//! The short list of recently read mushaf positions.

use crate::sqlite::{lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use bayaan_models::{BayaanError, BayaanResult};
use rusqlite::{Connection, OptionalExtension};
use serde::{Deserialize, Serialize};

/// Maximum recent reading places retained (`mushafSettingsStore.ts::startNewChain`).
pub const RECENT_READS_MAX: usize = 10;

/// Preference holding the recent reading places in RN's format (filled by the RN import).
const RECENT_READS_PREFERENCE_KEY: &str = "mushaf.recentPages";

// ── Recent Reads ────────────────────────────────────────────────────────────

/// One recent reading place in the mushaf (`mushafSettingsStore.ts::RecentRead`, stored as RN does).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RecentRead {
    /// `None` only for a place imported without one.
    #[serde(rename = "surahId")]
    pub surah_id: Option<u16>,
    pub page: u16,
    #[serde(rename = "timestamp")]
    pub timestamp_ms: i64,
}

impl RecentRead {
    fn new(surah_id: u16, page: u16, timestamp_ms: i64) -> Self {
        Self {
            surah_id: Some(surah_id),
            page,
            timestamp_ms,
        }
    }
}

impl UserDb {
    // ── Recent Reads ────────────────────────────────────────────────────────

    /// Lists the recent reading places, active one first (`mushafSettingsStore.ts::recentPages`).
    pub fn list_recent_reads(&self) -> BayaanResult<Vec<RecentRead>> {
        self.with_read_conn(stored_recent_reads)
    }

    /// Moves the active reading place as pages turn (`updateActiveChain`).
    pub fn update_active_read(
        &self,
        surah_id: u16,
        page: u16,
        now_ms: i64,
    ) -> BayaanResult<Vec<RecentRead>> {
        self.edit_recent_reads(now_ms, |reads| {
            reads.splice(
                ..reads.len().min(1),
                [RecentRead::new(surah_id, page, now_ms)],
            );
        })
    }

    /// Starts a new reading place after a jump, leaving the old one behind it (`startNewChain`).
    /// A jump to the active page changes nothing; an older place on that page moves to the front.
    pub fn start_recent_read(
        &self,
        surah_id: u16,
        page: u16,
        now_ms: i64,
    ) -> BayaanResult<Vec<RecentRead>> {
        self.edit_recent_reads(now_ms, |reads| {
            match reads.iter().position(|read| read.page == page) {
                Some(0) => return,
                Some(at) => {
                    reads.remove(at);
                }
                None => {}
            }
            reads.insert(0, RecentRead::new(surah_id, page, now_ms));
            reads.truncate(RECENT_READS_MAX);
        })
    }

    /// Goes back to the reading place at `index`, moving it to the front (`resumeChain`).
    pub fn resume_recent_read(&self, index: usize, now_ms: i64) -> BayaanResult<Vec<RecentRead>> {
        self.edit_recent_reads(now_ms, |reads| {
            if index > 0 && index < reads.len() {
                let mut read = reads.remove(index);
                read.timestamp_ms = now_ms;
                reads.insert(0, read);
            }
        })
    }

    /// Forgets all recent reading places (`clearRecentPages`).
    pub fn clear_recent_reads(&self) -> BayaanResult<()> {
        self.delete_preference(RECENT_READS_PREFERENCE_KEY)?;
        Ok(())
    }

    fn edit_recent_reads(
        &self,
        now_ms: i64,
        edit: impl FnOnce(&mut Vec<RecentRead>),
    ) -> BayaanResult<Vec<RecentRead>> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let mut reads = stored_recent_reads(&tx)?;
        edit(&mut reads);
        let encoded =
            serde_json::to_string(&reads).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to serialize recent reads: {e}"),
            })?;
        tx.execute(
            "INSERT INTO user_preferences (key, value_json, updated_at_ms) VALUES (?1, ?2, ?3)
             ON CONFLICT(key) DO UPDATE SET
                value_json = excluded.value_json, updated_at_ms = excluded.updated_at_ms",
            (RECENT_READS_PREFERENCE_KEY, encoded, now_ms),
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(reads)
    }
}

fn stored_recent_reads(conn: &Connection) -> BayaanResult<Vec<RecentRead>> {
    let stored: Option<String> = conn
        .query_row(
            "SELECT value_json FROM user_preferences WHERE key = ?1",
            [RECENT_READS_PREFERENCE_KEY],
            |row| row.get(0),
        )
        .optional()
        .map_err(map_sqlite_err)?;
    let items: Vec<serde_json::Value> = stored
        .and_then(|json| serde_json::from_str(&json).ok())
        .unwrap_or_default();
    Ok(items
        .into_iter()
        .filter_map(|item| serde_json::from_value(item).ok())
        .collect())
}
