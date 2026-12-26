//! Reading position and khatm completion tracking.

use super::UserDb;
use crate::sqlite::{i64_to_u16, i64_to_u32, lock_mutex, map_sqlite_err};
use bayaan_models::{BayaanError, BayaanResult, RewayahId, VerseKey};
use rusqlite::OptionalExtension;
use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;

/// User reading position and Khatm completion tracker.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ReadingProgress {
    /// Profile/session identifier (e.g. `"default"`).
    pub id: String,
    pub last_page: u16,
    pub last_verse_key: Option<VerseKey>,
    pub rewayah: RewayahId,
    pub scroll_offset: f64,
    /// Sorted unique 1-based page numbers completed in the current khatm.
    pub pages_read: Vec<u16>,
    /// Total completed khatms.
    pub khatm_count: u32,
    pub updated_at_ms: i64,
}

impl UserDb {
    // ── Reading Progress & Khatm ────────────────────────────────────────────

    /// Persists reading progress (last page, rewayah, scroll offset, khatm pages).
    pub fn save_reading_progress(&self, progress: &ReadingProgress) -> BayaanResult<()> {
        if let Some(vk) = progress.last_verse_key {
            vk.validate()?;
        }
        let sorted_pages: Vec<u16> = progress
            .pages_read
            .iter()
            .copied()
            .collect::<BTreeSet<_>>()
            .into_iter()
            .collect();
        let pages_json =
            serde_json::to_string(&sorted_pages).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to serialize pages_read: {e}"),
            })?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO reading_progress (
                id, last_page, last_verse_key, rewayah, scroll_offset,
                pages_read_json, khatm_count, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
             ON CONFLICT(id) DO UPDATE SET
                last_page = excluded.last_page,
                last_verse_key = excluded.last_verse_key,
                rewayah = excluded.rewayah,
                scroll_offset = excluded.scroll_offset,
                pages_read_json = excluded.pages_read_json,
                khatm_count = excluded.khatm_count,
                updated_at_ms = excluded.updated_at_ms",
            (
                &progress.id,
                i64::from(progress.last_page),
                progress.last_verse_key.map(|vk| vk.as_key_string()),
                progress.rewayah.canonical_slug(),
                progress.scroll_offset,
                pages_json,
                i64::from(progress.khatm_count),
                progress.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Loads reading progress by profile `id` (e.g. `"default"`).
    pub fn get_reading_progress(&self, id: &str) -> BayaanResult<Option<ReadingProgress>> {
        self.with_read_conn(|conn| {
            let row = conn
                .query_row(
                    "SELECT id, last_page, last_verse_key, rewayah, scroll_offset,
                            pages_read_json, khatm_count, updated_at_ms
                       FROM reading_progress
                      WHERE id = ?1",
                    [id],
                    |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, i64>(1)?,
                            row.get::<_, Option<String>>(2)?,
                            row.get::<_, String>(3)?,
                            row.get::<_, f64>(4)?,
                            row.get::<_, String>(5)?,
                            row.get::<_, i64>(6)?,
                            row.get::<_, i64>(7)?,
                        ))
                    },
                )
                .optional()
                .map_err(map_sqlite_err)?;

            let Some((
                row_id,
                last_page_i,
                last_vk_opt,
                rewayah_str,
                scroll_offset,
                pages_json,
                khatm_i,
                updated_at_ms,
            )) = row
            else {
                return Ok(None);
            };

            let last_verse_key = last_vk_opt.as_deref().map(VerseKey::parse).transpose()?;
            let rewayah = RewayahId::parse(&rewayah_str).unwrap_or(RewayahId::Hafs);
            let pages_read: Vec<u16> = serde_json::from_str(&pages_json).unwrap_or_default();

            Ok(Some(ReadingProgress {
                id: row_id,
                last_page: i64_to_u16(last_page_i.max(1), "reading_progress.last_page")?,
                last_verse_key,
                rewayah,
                scroll_offset,
                pages_read,
                khatm_count: i64_to_u32(khatm_i.max(0), "reading_progress.khatm_count")?,
                updated_at_ms,
            }))
        })
    }

    /// Marks `page` as read toward the current Khatm; increments `khatm_count` and resets
    /// `pages_read` when `pages_read.len() >= total_pages`.
    pub fn mark_page_read(
        &self,
        id: &str,
        page: u16,
        total_pages: u16,
        updated_at_ms: i64,
    ) -> BayaanResult<ReadingProgress> {
        if page == 0 || total_pages == 0 || page > total_pages {
            return Err(BayaanError::InvalidPage {
                page,
                max_page: total_pages,
            });
        }
        let mut progress = self
            .get_reading_progress(id)?
            .unwrap_or_else(|| ReadingProgress {
                id: id.to_owned(),
                last_page: page,
                last_verse_key: None,
                rewayah: RewayahId::Hafs,
                scroll_offset: 0.0,
                pages_read: Vec::new(),
                khatm_count: 0,
                updated_at_ms,
            });
        progress.last_page = page;
        progress.updated_at_ms = updated_at_ms;
        let mut set: BTreeSet<u16> = progress.pages_read.into_iter().collect();
        set.insert(page);
        if set.len() >= usize::from(total_pages) {
            progress.khatm_count = progress.khatm_count.saturating_add(1);
            progress.pages_read = Vec::new();
        } else {
            progress.pages_read = set.into_iter().collect();
        }
        self.save_reading_progress(&progress)?;
        Ok(progress)
    }
}
