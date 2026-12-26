//! Work across bookmarks, highlights and notes: atomic batches, per-surah bundles, counts and Hafs anchor parsing.

use super::{
    AnnotatedHighlight, FlatBookmark, HighlightColor, MultiVerseNote, single_whole_verse_highlight,
};
use crate::rn_annotations::canonicalize_persisted_rewayah_id;
use crate::sqlite::{i64_to_u32, lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use bayaan_models::{BayaanError, BayaanResult, RewayahId, VerseKey};
use bayaan_quran::{RewayahVerseUnits, StoredVerseRef, VerseUnit};
use serde::{Deserialize, Serialize};
use std::cmp::Reverse;
use std::collections::{BTreeMap, HashMap};

/// Bookmark insertion descriptor for [`UserDb::apply_annotation_changes`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnnotationBatchBookmark {
    pub verse_key: String,
    pub page_number: Option<u16>,
    pub label: Option<String>,
    pub rewayah_id: RewayahId,
}

/// Highlight upsert descriptor for [`UserDb::apply_annotation_changes`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnnotationBatchHighlight {
    pub verse_key: String,
    pub color: HighlightColor,
    pub page_number: Option<u16>,
    pub rewayah_id: RewayahId,
    /// Optional existing `verse_key` whose `created_at_ms` is preserved on new row creation.
    pub created_at_of: Option<String>,
}

/// Atomic single-transaction batch of bookmark and highlight writes (deletes first, then writes).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnnotationBatchChanges {
    pub remove_bookmarks: Vec<String>,
    pub add_bookmarks: Vec<AnnotationBatchBookmark>,
    pub remove_highlights: Vec<String>,
    pub upsert_highlights: Vec<AnnotationBatchHighlight>,
}

/// All flat bookmarks, multi-verse notes, and 5-color highlights for one surah.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct SurahAnnotationsBundle {
    pub bookmarks: Vec<FlatBookmark>,
    pub notes: Vec<MultiVerseNote>,
    pub highlights: Vec<AnnotatedHighlight>,
}

/// Annotations marking one verse of a shown rewayah ([`UserDb::unit_annotations_for_surah`]).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UnitAnnotationMarks {
    /// `"S:A"` in the shown rewayah's own numbering.
    pub unit_key: String,
    /// `verse_key` of every bookmark row marking the verse.
    pub bookmark_row_keys: Vec<String>,
    /// `verse_key` of every highlight row marking the verse.
    pub highlight_row_keys: Vec<String>,
    /// The colour to show.
    pub highlight_color: Option<HighlightColor>,
    pub note_ids: Vec<String>,
}

/// Exact 7-category Collection home badge counts (`origin/develop`: NO Highlights screen).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct CollectionCounts {
    pub playlists: u32,
    pub favorite_reciters: u32,
    pub downloads: u32,
    pub loved_surahs: u32,
    pub bookmarks: u32,
    pub notes: u32,
    pub uploads: u32,
}

/// Validates a Hafs storage anchor (`"S:A"` or `"S:A:W"`) and returns `(surah, ayah, optional_word)`.
pub fn validate_hafs_anchor(anchor: &str) -> BayaanResult<(u16, u16, Option<u16>)> {
    let trimmed = anchor.trim();
    let parsed =
        bayaan_quran::parse_anchor_key(trimmed).ok_or_else(|| BayaanError::InvalidVerseKey {
            input: anchor.to_owned(),
        })?;
    let _ = VerseKey::new(parsed.surah, parsed.ayah)?;
    Ok((
        parsed.surah,
        parsed.ayah,
        if parsed.has_word {
            Some(parsed.word)
        } else {
            None
        },
    ))
}

impl UserDb {
    /// Applies bookmark/highlight removals and inserts/upserts atomically in ONE SQLite transaction
    /// (deletes first, then inserts/upserts, carrying over `created_at_ms` for `created_at_of`
    /// anchors read before any write — exact `VerseAnnotationDatabaseService.ts` parity).
    pub fn apply_annotation_changes(
        &self,
        changes: &AnnotationBatchChanges,
        now_ms: i64,
    ) -> BayaanResult<()> {
        // Validate every anchor before opening a write transaction.
        let mut add_bm_parsed = Vec::with_capacity(changes.add_bookmarks.len());
        for bm in &changes.add_bookmarks {
            let (s, a, _) = validate_hafs_anchor(&bm.verse_key)?;
            add_bm_parsed.push((bm, s, a));
        }
        let mut upsert_hl_parsed = Vec::with_capacity(changes.upsert_highlights.len());
        for hl in &changes.upsert_highlights {
            let (s, a, _) = validate_hafs_anchor(&hl.verse_key)?;
            upsert_hl_parsed.push((hl, s, a));
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let mut carried_created_at: HashMap<String, i64> = HashMap::new();
        for (hl, _, _) in &upsert_hl_parsed {
            if let Some(source_key) = hl.created_at_of.as_deref()
                && !source_key.is_empty()
                && !carried_created_at.contains_key(source_key)
                && let Ok(ts) = tx.query_row(
                    "SELECT created_at_ms FROM verse_highlights WHERE verse_key = ?1 LIMIT 1",
                    [source_key],
                    |row| row.get::<_, i64>(0),
                )
            {
                carried_created_at.insert(source_key.to_owned(), ts);
            }
        }

        for vk in &changes.remove_bookmarks {
            tx.execute("DELETE FROM bookmarks WHERE verse_key = ?1", [vk.trim()])
                .map_err(map_sqlite_err)?;
        }
        for vk in &changes.remove_highlights {
            tx.execute(
                "DELETE FROM verse_highlights WHERE verse_key = ?1",
                [vk.trim()],
            )
            .map_err(map_sqlite_err)?;
        }

        for (idx, (bm, surah, ayah)) in add_bm_parsed.into_iter().enumerate() {
            let anchor = bm.verse_key.trim();
            let id = format!("bm_{}_{now_ms}_{idx}", anchor.replace(':', "_"));
            tx.execute(
                "INSERT OR IGNORE INTO bookmarks (
                    id, verse_key, surah_number, ayah_number,
                    page_number, folder_id, label, rewayah_id, created_at_ms, updated_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, NULL, ?6, ?7, ?8, ?9)",
                (
                    id,
                    anchor,
                    i64::from(surah),
                    i64::from(ayah),
                    bm.page_number.map(i64::from),
                    bm.label.as_deref(),
                    bm.rewayah_id.canonical_slug(),
                    now_ms,
                    now_ms,
                ),
            )
            .map_err(map_sqlite_err)?;
        }

        for (idx, (hl, surah, ayah)) in upsert_hl_parsed.into_iter().enumerate() {
            let anchor = hl.verse_key.trim();
            let carried = hl
                .created_at_of
                .as_deref()
                .and_then(|k| carried_created_at.get(k).copied())
                .unwrap_or(now_ms);
            if let Some((existing_id, _)) = single_whole_verse_highlight(&tx, anchor)? {
                tx.execute(
                    "UPDATE verse_highlights
                        SET color_hex = ?1,
                            page_number = COALESCE(?2, page_number),
                            rewayah_id = ?3,
                            updated_at_ms = ?4
                      WHERE id = ?5",
                    (
                        hl.color.hex(),
                        hl.page_number.map(i64::from),
                        hl.rewayah_id.canonical_slug(),
                        now_ms,
                        existing_id,
                    ),
                )
                .map_err(map_sqlite_err)?;
            } else {
                let id = format!("hl_{}_{now_ms}_{idx}", anchor.replace(':', "_"));
                tx.execute(
                    "INSERT INTO verse_highlights (
                        id, verse_key, surah_number, ayah_number, page_number,
                        word_from, word_to, color_hex, rewayah_id, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, NULL, NULL, ?6, ?7, ?8, ?9)",
                    (
                        id,
                        anchor,
                        i64::from(surah),
                        i64::from(ayah),
                        hl.page_number.map(i64::from),
                        hl.color.hex(),
                        hl.rewayah_id.canonical_slug(),
                        carried,
                        now_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            }
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Batch-fetches flat bookmarks, multi-verse notes, and 5-color highlights for `surah`.
    pub fn annotations_for_surah(&self, surah: u16) -> BayaanResult<SurahAnnotationsBundle> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        Ok(SurahAnnotationsBundle {
            bookmarks: self.flat_bookmarks_for_surah(surah)?,
            notes: self.multi_verse_notes_for_surah(surah)?,
            highlights: self.annotated_highlights_for_surah(surah)?,
        })
    }

    /// Maps the stored annotations of `surah` onto the verses of the shown rewayah (`units`), as RN
    /// `unitAnnotations.ts::deriveUnitAnnotations`. Rows are saved at Hafs anchors, and one of them
    /// can mark several verses, or a part of a Hafs verse.
    ///
    /// Removing a mark from a verse means deleting all of its `bookmark_row_keys` or
    /// `highlight_row_keys` (see [`Self::apply_annotation_changes`]). Only marked verses are
    /// returned, in reading order. In Hafs, only rows saved for the whole verse mark it, as in RN.
    pub fn unit_annotations_for_surah(
        &self,
        units: &RewayahVerseUnits,
        surah: u16,
    ) -> BayaanResult<Vec<UnitAnnotationMarks>> {
        let rows = self.annotations_for_surah(surah)?;
        let marked = |verse_key: &str, rewayah_id: RewayahId| -> Vec<VerseUnit> {
            if units.rewayah() == RewayahId::Hafs {
                return units.unit_by_key(verse_key).cloned().into_iter().collect();
            }
            let row = StoredVerseRef {
                verse_key,
                rewayah_id: Some(rewayah_id),
            };
            units.units_for_stored_verse(row, None).units
        };
        fn marks_of<'a>(
            out: &'a mut BTreeMap<usize, UnitAnnotationMarks>,
            unit: &VerseUnit,
        ) -> &'a mut UnitAnnotationMarks {
            out.entry(unit.index)
                .or_insert_with(|| UnitAnnotationMarks {
                    unit_key: unit.key.clone(),
                    ..UnitAnnotationMarks::default()
                })
        }

        let mut out = BTreeMap::new();
        for row in &rows.bookmarks {
            for unit in marked(&row.verse_key, row.rewayah_id) {
                marks_of(&mut out, &unit)
                    .bookmark_row_keys
                    .push(row.verse_key.clone());
            }
        }
        for note in &rows.notes {
            let anchors = std::iter::once(&note.verse_key).chain(&note.verse_keys);
            for unit in anchors.flat_map(|key| marked(key, note.rewayah_id)) {
                let ids = &mut marks_of(&mut out, &unit).note_ids;
                if !ids.contains(&note.id) {
                    ids.push(note.id.clone());
                }
            }
        }
        // The colour a verse shows: the row at its own anchor, then other rows of the shown
        // rewayah, Hafs rows, and rows of other rewayat; ties go to the earlier anchor.
        let mut shown: HashMap<usize, (u8, Reverse<u32>)> = HashMap::new();
        for row in &rows.highlights {
            let order = units.word_id_for_anchor(&row.verse_key).unwrap_or(u32::MAX);
            for unit in marked(&row.verse_key, row.rewayah_id) {
                let rank = if row.rewayah_id != units.rewayah() {
                    u8::from(row.rewayah_id == RewayahId::Hafs)
                } else if units.hafs_anchor(&unit)?.key == row.verse_key {
                    3
                } else {
                    2
                };
                let marks = marks_of(&mut out, &unit);
                if !marks.highlight_row_keys.contains(&row.verse_key) {
                    marks.highlight_row_keys.push(row.verse_key.clone());
                }
                let priority = (rank, Reverse(order));
                if shown.get(&unit.index).is_none_or(|best| priority > *best) {
                    shown.insert(unit.index, priority);
                    marks.highlight_color = Some(row.color);
                }
            }
        }
        Ok(out.into_values().collect())
    }

    /// Returns live counts for all 7 Collection screen categories (`origin/develop` order;
    /// zero Highlights category per `no_highlights_collection_screen_invariant`).
    pub fn collection_counts(&self) -> BayaanResult<CollectionCounts> {
        self.with_read_conn(|conn| {
            let count_table = |sql: &str, label: &str| -> BayaanResult<u32> {
                let n: i64 = conn
                    .query_row(sql, [], |row| row.get(0))
                    .map_err(map_sqlite_err)?;
                i64_to_u32(n.max(0), label)
            };
            Ok(CollectionCounts {
                playlists: count_table("SELECT COUNT(*) FROM playlists", "playlists.count")?,
                favorite_reciters: count_table(
                    "SELECT COUNT(*) FROM favorite_reciters",
                    "favorite_reciters.count",
                )?,
                downloads: count_table(
                    "SELECT COUNT(*) FROM downloaded_surahs",
                    "downloaded_surahs.count",
                )?,
                loved_surahs: count_table(
                    "SELECT COUNT(*) FROM favorite_surahs",
                    "favorite_surahs.count",
                )?,
                bookmarks: count_table("SELECT COUNT(*) FROM bookmarks", "bookmarks.count")?,
                notes: count_table("SELECT COUNT(*) FROM verse_notes", "verse_notes.count")?,
                uploads: count_table("SELECT COUNT(*) FROM user_uploads", "user_uploads.count")?,
            })
        })
    }
}

pub(super) fn parse_rewayah_or_hafs(raw: &str) -> RewayahId {
    let canonical = canonicalize_persisted_rewayah_id(raw);
    RewayahId::parse(canonical).unwrap_or(RewayahId::Hafs)
}
