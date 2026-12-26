//! Five-colour verse highlights, including the annotated (verse-anchored) highlight API.

use super::annotations::parse_rewayah_or_hafs;
use super::validate_hafs_anchor;
use crate::sqlite::{i64_to_u16, lock_mutex, map_sqlite_err};
use crate::user::{UserDb, read_highlights_pub};
use bayaan_models::{BayaanError, BayaanResult, RewayahId, VerseHighlight, VerseKey};
use rusqlite::{Connection, OptionalExtension};
use serde::{Deserialize, Serialize};

/// Persistent teal tint for bookmarked verses (`types/verse-annotations.ts::BOOKMARK_HIGHLIGHT_COLOR`),
/// intentionally distinct from the 5 user highlight hues.
pub const BOOKMARK_HIGHLIGHT_COLOR_RGBA: &str = "rgba(64, 190, 190, 0.34)";

// ── 5-Color Verse Highlights ────────────────────────────────────────────────

/// Five canonical Bayaan verse highlight colors (mirrors `Bayaan/types/verse-annotations.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum HighlightColor {
    Yellow,
    Green,
    Blue,
    Orange,
    Purple,
}

impl HighlightColor {
    /// All 5 highlight palette colors in canonical UI picker order.
    pub const ALL: [Self; 5] = [
        Self::Yellow,
        Self::Green,
        Self::Blue,
        Self::Orange,
        Self::Purple,
    ];

    /// Canonical lowercase color token matching RN v2 (`"yellow" | "green" | ...`).
    pub const fn as_name(self) -> &'static str {
        match self {
            Self::Yellow => "yellow",
            Self::Green => "green",
            Self::Blue => "blue",
            Self::Orange => "orange",
            Self::Purple => "purple",
        }
    }

    /// Canonical 6-digit hex color code stored in `verse_highlights.color_hex`.
    pub const fn hex(self) -> &'static str {
        match self {
            Self::Yellow => "#FFF3B0",
            Self::Green => "#B8F0C0",
            Self::Blue => "#B0D4FF",
            Self::Orange => "#FFD4B0",
            Self::Purple => "#D4B0FF",
        }
    }

    /// Translucent RGBA overlay string matching `HIGHLIGHT_COLORS` in Bayaan RN.
    pub const fn rgba_overlay(self) -> &'static str {
        match self {
            Self::Yellow => "rgba(255, 243, 176, 0.3)",
            Self::Green => "rgba(184, 240, 192, 0.3)",
            Self::Blue => "rgba(176, 212, 255, 0.3)",
            Self::Orange => "rgba(255, 212, 176, 0.3)",
            Self::Purple => "rgba(212, 176, 255, 0.3)",
        }
    }

    /// Parses either a named color token (`"yellow"`) or a canonical hex code (`"#FFF3B0"`).
    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "yellow" | "#fff3b0" => Some(Self::Yellow),
            "green" | "#b8f0c0" => Some(Self::Green),
            "blue" | "#b0d4ff" => Some(Self::Blue),
            "orange" | "#ffd4b0" => Some(Self::Orange),
            "purple" | "#d4b0ff" => Some(Self::Purple),
            _ => None,
        }
    }
}

/// Production M7 5-color highlight record anchored by Hafs storage key (`"S:A"` or `"S:A:W"`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnnotatedHighlight {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub color: HighlightColor,
    pub page_number: Option<u16>,
    pub rewayah_id: RewayahId,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl UserDb {
    // ── Highlights & Notes Extensions ───────────────────────────────────────

    /// Sets or updates a verse-level highlight using one of Bayaan's 5 canonical [`HighlightColor`] values.
    pub fn set_verse_highlight_color(
        &self,
        id: &str,
        verse_key: VerseKey,
        color: HighlightColor,
        page_number: Option<u16>,
        now_ms: i64,
    ) -> BayaanResult<VerseHighlight> {
        let hl = VerseHighlight {
            id: id.to_owned(),
            verse_key,
            word_from: None,
            word_to: None,
            color_hex: color.hex().to_owned(),
            created_at_ms: now_ms,
            updated_at_ms: now_ms,
        };
        self.upsert_highlight(&hl, page_number)
    }

    /// Lists all highlights matching one of the 5 canonical [`HighlightColor`] values.
    pub fn highlights_by_color(&self, color: HighlightColor) -> BayaanResult<Vec<VerseHighlight>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, surah_number, ayah_number, word_from, word_to, color_hex,
                        created_at_ms, updated_at_ms
                   FROM verse_highlights
                  WHERE LOWER(color_hex) = LOWER(?1) OR LOWER(color_hex) = LOWER(?2)
                  ORDER BY updated_at_ms DESC, id",
            )
            .map_err(map_sqlite_err)?;
        read_highlights_pub(&mut stmt, (color.hex(), color.as_name()))
    }

    /// Upserts a single-verse 5-color highlight keyed by Hafs storage anchor `verse_key`,
    /// preserving original `id` and `created_at_ms` when changing color (matching `origin/develop`).
    pub fn upsert_annotated_highlight(
        &self,
        highlight: &AnnotatedHighlight,
    ) -> BayaanResult<AnnotatedHighlight> {
        if highlight.id.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "highlight id must be non-empty".to_owned(),
            });
        }
        let (surah, ayah, _) = validate_hafs_anchor(&highlight.verse_key)?;
        let anchor = highlight.verse_key.trim();
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let existing = single_whole_verse_highlight(&tx, anchor)?;

        let saved = if let Some((existing_id, existing_created)) = existing {
            tx.execute(
                "UPDATE verse_highlights
                    SET color_hex = ?1,
                        page_number = COALESCE(?2, page_number),
                        rewayah_id = ?3,
                        updated_at_ms = ?4
                  WHERE id = ?5",
                (
                    highlight.color.hex(),
                    highlight.page_number.map(i64::from),
                    highlight.rewayah_id.canonical_slug(),
                    highlight.updated_at_ms,
                    &existing_id,
                ),
            )
            .map_err(map_sqlite_err)?;
            AnnotatedHighlight {
                id: existing_id,
                verse_key: anchor.to_owned(),
                surah_number: surah,
                ayah_number: ayah,
                color: highlight.color,
                page_number: highlight.page_number,
                rewayah_id: highlight.rewayah_id,
                created_at_ms: existing_created,
                updated_at_ms: highlight.updated_at_ms,
            }
        } else {
            tx.execute(
                "INSERT INTO verse_highlights (
                    id, verse_key, surah_number, ayah_number, page_number,
                    word_from, word_to, color_hex, rewayah_id, created_at_ms, updated_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, NULL, NULL, ?6, ?7, ?8, ?9)",
                (
                    &highlight.id,
                    anchor,
                    i64::from(surah),
                    i64::from(ayah),
                    highlight.page_number.map(i64::from),
                    highlight.color.hex(),
                    highlight.rewayah_id.canonical_slug(),
                    highlight.created_at_ms,
                    highlight.updated_at_ms,
                ),
            )
            .map_err(map_sqlite_err)?;
            AnnotatedHighlight {
                id: highlight.id.clone(),
                verse_key: anchor.to_owned(),
                surah_number: surah,
                ayah_number: ayah,
                color: highlight.color,
                page_number: highlight.page_number,
                rewayah_id: highlight.rewayah_id,
                created_at_ms: highlight.created_at_ms,
                updated_at_ms: highlight.updated_at_ms,
            }
        };

        tx.commit().map_err(map_sqlite_err)?;
        Ok(saved)
    }

    /// Deletes any highlight anchored at Hafs storage key `verse_key` (`"S:A"` or `"S:A:W"`).
    pub fn remove_highlight_by_anchor(&self, verse_key: &str) -> BayaanResult<bool> {
        let _ = validate_hafs_anchor(verse_key)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM verse_highlights WHERE verse_key = ?1",
                [verse_key.trim()],
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Lists all 5-color verse highlights newest-first.
    pub fn list_annotated_highlights(&self) -> BayaanResult<Vec<AnnotatedHighlight>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, verse_key, surah_number, ayah_number, color_hex, page_number,
                            COALESCE(rewayah_id, 'hafs'), created_at_ms, updated_at_ms
                       FROM verse_highlights
                      ORDER BY updated_at_ms DESC, id ASC",
                )
                .map_err(map_sqlite_err)?;
            read_annotated_highlights(&mut stmt, [])
        })
    }

    /// Lists all 5-color verse highlights for `surah`, ordered ascending by ayah then anchor key.
    pub fn annotated_highlights_for_surah(
        &self,
        surah: u16,
    ) -> BayaanResult<Vec<AnnotatedHighlight>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, verse_key, surah_number, ayah_number, color_hex, page_number,
                            COALESCE(rewayah_id, 'hafs'), created_at_ms, updated_at_ms
                       FROM verse_highlights
                      WHERE surah_number = ?1
                      ORDER BY ayah_number ASC, verse_key ASC",
                )
                .map_err(map_sqlite_err)?;
            read_annotated_highlights(&mut stmt, [i64::from(surah)])
        })
    }
}

fn read_annotated_highlights<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<AnnotatedHighlight>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, Option<i64>>(5)?,
                row.get::<_, String>(6)?,
                row.get::<_, i64>(7)?,
                row.get::<_, i64>(8)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            id,
            verse_key,
            surah_i,
            ayah_i,
            color_raw,
            page_opt,
            rewayah_str,
            created_at_ms,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        let color = HighlightColor::parse(&color_raw).unwrap_or(HighlightColor::Yellow);
        let page_number = page_opt
            .map(|p| i64_to_u16(p, "verse_highlights.page_number"))
            .transpose()?;
        out.push(AnnotatedHighlight {
            id,
            verse_key,
            surah_number: i64_to_u16(surah_i.max(1), "verse_highlights.surah_number")?,
            ayah_number: i64_to_u16(ayah_i.max(1), "verse_highlights.ayah_number")?,
            color,
            page_number,
            rewayah_id: parse_rewayah_or_hafs(&rewayah_str),
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}

/// `(id, created_at_ms)` of the whole-verse highlight at `anchor`. A verse has one: if older
/// versions stored several, the newest is kept and the others are deleted.
pub(crate) fn single_whole_verse_highlight(
    tx: &Connection,
    anchor: &str,
) -> BayaanResult<Option<(String, i64)>> {
    let newest: Option<(String, i64)> = tx
        .query_row(
            "SELECT id, created_at_ms FROM verse_highlights
              WHERE verse_key = ?1 AND word_from IS NULL AND word_to IS NULL
              ORDER BY updated_at_ms DESC, id
              LIMIT 1",
            [anchor],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )
        .optional()
        .map_err(map_sqlite_err)?;
    if let Some((id, _)) = &newest {
        tx.execute(
            "DELETE FROM verse_highlights
              WHERE verse_key = ?1 AND word_from IS NULL AND word_to IS NULL AND id != ?2",
            (anchor, id),
        )
        .map_err(map_sqlite_err)?;
    }
    Ok(newest)
}
