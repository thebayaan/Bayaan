//! Page layout assembly from raw SQLite page lines and word rows.

use super::*;
use crate::metadata::{hizb_for_page, juz_for_page};
use bayaan_models::{
    BayaanError, BayaanResult, MushafLine, MushafLineType, MushafScript, MushafWord, PageLayout,
    RewayahId, VerseKey,
};
use rusqlite::{Connection, params};
use std::collections::HashMap;

/// Internal raw row read from a SQLite `pages` table.
#[derive(Debug, Clone)]
pub(super) struct RawPageLine {
    line_number: u8,
    line_type: MushafLineType,
    is_centered: bool,
    first_word_id: Option<u32>,
    last_word_id: Option<u32>,
    surah_number: Option<u16>,
}

/// Internal raw word read from a SQLite `words` table.
#[derive(Debug, Clone)]
pub(super) struct RawWordRow {
    pub(super) id: u32,
    pub(super) location: String,
    pub(super) surah: u16,
    pub(super) ayah: u16,
    pub(super) word: u16,
    pub(super) text: String,
}

pub(super) fn query_raw_page_lines(
    conn: &Connection,
    page_number: u16,
) -> BayaanResult<Vec<RawPageLine>> {
    let mut stmt = conn
        .prepare(
            "SELECT line_number, line_type, is_centered, first_word_id, last_word_id, surah_number \
             FROM pages WHERE page_number = ?1 ORDER BY line_number ASC",
        )
        .map_err(map_sqlite_err)?;

    let rows = stmt
        .query_map(params![page_number], |row| {
            let line_num_i64: i64 = row.get(0)?;
            let line_type_str: String = row.get(1)?;
            let is_centered_i64: i64 = row.get(2)?;
            let first_word_id = read_optional_u32(row, 3)?;
            let last_word_id = read_optional_u32(row, 4)?;
            let surah_number = read_optional_u16(row, 5)?;
            Ok((
                line_num_i64,
                line_type_str,
                is_centered_i64 != 0,
                first_word_id,
                last_word_id,
                surah_number,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut result = Vec::new();
    for row_res in rows {
        let (line_num_i64, line_type_str, is_centered, first_word_id, last_word_id, surah_number) =
            row_res.map_err(map_sqlite_err)?;
        let line_number = u8::try_from(line_num_i64).map_err(|_| BayaanError::DatabaseError {
            message: format!("invalid line_number {line_num_i64} on page {page_number}"),
        })?;
        let line_type = MushafLineType::from_db_str(&line_type_str)?;
        result.push(RawPageLine {
            line_number,
            line_type,
            is_centered,
            first_word_id,
            last_word_id,
            surah_number,
        });
    }

    if result.is_empty() {
        return Err(BayaanError::NotFound {
            entity: "mushaf page".to_owned(),
            key: page_number.to_string(),
        });
    }

    Ok(result)
}

/// True for a bare verse-end marker token. A non-Hafs slot can hold a word followed by the marker
/// of a split verse; that slot is still a word.
pub(super) fn is_ayah_marker_text(text: &str) -> bool {
    text.trim_start().starts_with(ARABIC_END_OF_AYAH)
}

pub(super) fn assemble_page_layout(
    raw_lines: Vec<RawPageLine>,
    words_conn: &Connection,
    script: MushafScript,
    rewayah: RewayahId,
    page_number: u16,
) -> BayaanResult<PageLayout> {
    // Compute one contiguous [min_id ..= max_id + 1] window so the entire page
    // fetches its words in a single SQLite query (crucial for unindexed QCF/IndoPak DBs).
    let mut min_id: Option<u32> = None;
    let mut max_id: Option<u32> = None;
    for line in &raw_lines {
        if let (Some(first), Some(last)) = (line.first_word_id, line.last_word_id)
            && first <= last
        {
            min_id = Some(min_id.map_or(first, |m| m.min(first)));
            max_id = Some(max_id.map_or(last, |m| m.max(last)));
        }
    }

    let raw_words = match (min_id, max_id) {
        (Some(lo), Some(hi)) => query_words_range(words_conn, lo, hi.saturating_add(1))?,
        _ => Vec::new(),
    };

    // Precompute whether each fetched word id is the last token of its (surah, ayah).
    let mut last_in_verse: HashMap<u32, bool> = HashMap::with_capacity(raw_words.len());
    for i in 0..raw_words.len() {
        let cur = &raw_words[i];
        let is_last = match raw_words.get(i + 1) {
            Some(next) => next.surah != cur.surah || next.ayah != cur.ayah,
            None => true,
        };
        last_in_verse.insert(cur.id, is_last);
    }

    let words_by_id: HashMap<u32, RawWordRow> = raw_words.into_iter().map(|w| (w.id, w)).collect();

    let is_digital_khatt_script = matches!(
        script,
        MushafScript::Madani1405
            | MushafScript::Madani1421
            | MushafScript::Madani1441
            | MushafScript::IndoPak
    );

    let mut lines = Vec::with_capacity(raw_lines.len());
    let mut pending_surah_for_basmala: Option<u16> = None;

    for raw in raw_lines {
        let mut line_words = Vec::new();
        if let (Some(first), Some(last)) = (raw.first_word_id, raw.last_word_id)
            && first <= last
        {
            for id in first..=last {
                if let Some(w) = words_by_id.get(&id) {
                    // Non-Hafs Digital Khatt word DBs store empty strings for
                    // suppressed verse-end markers or merged second-half spans.
                    if w.text.is_empty() {
                        continue;
                    }
                    let verse_key = VerseKey::new(w.surah, w.ayah)?;
                    let is_hafs_verse_end = last_in_verse.get(&id).copied().unwrap_or(false);
                    let is_marker = is_ayah_marker_text(&w.text);
                    let is_ayah_end = if is_digital_khatt_script && rewayah != RewayahId::Hafs {
                        is_marker
                    } else {
                        is_marker || is_hafs_verse_end
                    };

                    line_words.push(MushafWord {
                        id: w.id,
                        location: w.location.clone(),
                        verse_key,
                        position: w.word,
                        text: w.text.clone(),
                        is_ayah_end,
                        page_number,
                        line_number: raw.line_number,
                    });
                }
            }
        }

        let surah_number = match raw.line_type {
            MushafLineType::SurahName => {
                pending_surah_for_basmala = raw.surah_number;
                raw.surah_number
            }
            MushafLineType::Basmallah => raw.surah_number.or(pending_surah_for_basmala),
            MushafLineType::Ayah => {
                pending_surah_for_basmala = None;
                raw.surah_number
            }
        };

        lines.push(MushafLine {
            page_number,
            line_number: raw.line_number,
            line_type: raw.line_type,
            is_centered: raw.is_centered,
            surah_number,
            first_word_id: raw.first_word_id,
            last_word_id: raw.last_word_id,
            words: line_words,
        });
    }

    // Back-fill Basmallah surah_number if a page begins directly with Basmallah
    // followed by an Ayah line.
    for i in 0..lines.len() {
        if lines[i].line_type == MushafLineType::Basmallah && lines[i].surah_number.is_none() {
            let inferred = lines[i + 1..]
                .iter()
                .find_map(|l| l.words.first().map(|w| w.verse_key.surah));
            lines[i].surah_number = inferred;
        }
    }

    Ok(PageLayout {
        page_number,
        script,
        rewayah,
        juz_number: juz_for_page(page_number),
        hizb_number: hizb_for_page(page_number),
        lines,
    })
}

pub(super) fn query_words_range(
    conn: &Connection,
    lo: u32,
    hi: u32,
) -> BayaanResult<Vec<RawWordRow>> {
    let mut stmt = conn
        .prepare(
            "SELECT id, location, surah, ayah, word, text \
             FROM words WHERE id BETWEEN ?1 AND ?2 ORDER BY id ASC",
        )
        .map_err(map_sqlite_err)?;

    let rows = stmt
        .query_map(params![lo, hi], |row| {
            Ok(RawWordRow {
                id: row.get(0)?,
                location: row.get(1)?,
                surah: row.get(2)?,
                ayah: row.get(3)?,
                word: row.get(4)?,
                text: row.get(5)?,
            })
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row_res in rows {
        out.push(row_res.map_err(map_sqlite_err)?);
    }
    Ok(out)
}
