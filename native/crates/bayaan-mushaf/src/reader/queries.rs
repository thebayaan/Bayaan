//! SQLite queries for line counts, verse-unit slots, layout info and verse-to-page lookup.

use super::*;
use bayaan_models::{BayaanError, BayaanResult, MushafScript, VerseKey};
use bayaan_quran::VerseUnitSlot;
use rusqlite::types::ValueRef;
use rusqlite::{Connection, OptionalExtension, Row, params};

pub(super) fn query_page_line_count(conn: &Connection, page_number: u16) -> BayaanResult<u8> {
    let count: i64 = conn
        .query_row(
            "SELECT COUNT(*) FROM pages WHERE page_number = ?1",
            params![page_number],
            |r| r.get(0),
        )
        .map_err(map_sqlite_err)?;
    Ok(u8::try_from(count.max(1)).unwrap_or(15))
}

pub(super) fn query_surah_verse_unit_slots(
    conn: &Connection,
    surahs: &[u16],
) -> BayaanResult<Vec<VerseUnitSlot>> {
    if surahs.is_empty() {
        return Ok(Vec::new());
    }
    let mut sorted: Vec<u16> = surahs.to_vec();
    sorted.sort_unstable();
    sorted.dedup();

    let mut out = Vec::new();
    let mut stmt = conn
        .prepare(
            "SELECT id, surah, ayah, word, text \
             FROM words WHERE surah = ?1 ORDER BY id ASC",
        )
        .map_err(map_sqlite_err)?;

    for surah in sorted {
        let rows = stmt
            .query_map(params![surah], |row| {
                Ok(VerseUnitSlot {
                    id: row.get(0)?,
                    surah: row.get(1)?,
                    ayah: row.get(2)?,
                    word: row.get(3)?,
                    text: row.get(4)?,
                })
            })
            .map_err(map_sqlite_err)?;
        for row_res in rows {
            out.push(row_res.map_err(map_sqlite_err)?);
        }
    }
    Ok(out)
}

pub(super) fn query_layout_info(
    conn: &Connection,
    script: MushafScript,
) -> BayaanResult<MushafLayoutInfo> {
    let row: Option<(String, u16, u8, String)> = conn
        .query_row(
            "SELECT name, number_of_pages, lines_per_page, font_name FROM info LIMIT 1",
            [],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
        )
        .optional()
        .map_err(map_sqlite_err)?;

    match row {
        Some((name, number_of_pages, lines_per_page, font_name)) => Ok(MushafLayoutInfo {
            name,
            number_of_pages,
            lines_per_page,
            font_name,
        }),
        None => Ok(MushafLayoutInfo {
            name: format!("{script:?}"),
            number_of_pages: script.total_pages(),
            lines_per_page: script.lines_per_page(),
            font_name: String::new(),
        }),
    }
}

pub(super) fn query_first_word_id_for_verse(
    conn: &Connection,
    verse_key: VerseKey,
) -> BayaanResult<u32> {
    let word_id: Option<u32> = conn
        .query_row(
            "SELECT MIN(id) FROM words WHERE surah = ?1 AND ayah = ?2",
            params![verse_key.surah, verse_key.ayah],
            |r| r.get(0),
        )
        .optional()
        .map_err(map_sqlite_err)?
        .flatten();

    word_id.ok_or_else(|| BayaanError::NotFound {
        entity: "verse words".to_owned(),
        key: verse_key.as_key_string(),
    })
}

pub(super) fn query_page_for_word_id(
    conn: &Connection,
    word_id: u32,
    verse_key: VerseKey,
) -> BayaanResult<u16> {
    // Only filter rows where first_word_id/last_word_id are numeric (ayah lines).
    let page: Option<u16> = conn
        .query_row(
            "SELECT page_number FROM pages \
             WHERE line_type = 'ayah' \
               AND typeof(first_word_id) = 'integer' \
               AND typeof(last_word_id) = 'integer' \
               AND first_word_id <= ?1 AND last_word_id >= ?1 \
             LIMIT 1",
            params![word_id],
            |r| r.get(0),
        )
        .optional()
        .map_err(map_sqlite_err)?;

    page.ok_or_else(|| BayaanError::NotFound {
        entity: "verse page".to_owned(),
        key: verse_key.as_key_string(),
    })
}

pub(super) fn read_optional_u32(row: &Row<'_>, idx: usize) -> rusqlite::Result<Option<u32>> {
    match row.get_ref(idx)? {
        ValueRef::Null => Ok(None),
        ValueRef::Integer(n) => Ok(u32::try_from(n).ok()),
        ValueRef::Text(bytes) => {
            let text = std::str::from_utf8(bytes).unwrap_or("").trim();
            if text.is_empty() {
                Ok(None)
            } else {
                Ok(text.parse::<u32>().ok())
            }
        }
        ValueRef::Real(_) | ValueRef::Blob(_) => Ok(None),
    }
}

pub(super) fn read_optional_u16(row: &Row<'_>, idx: usize) -> rusqlite::Result<Option<u16>> {
    read_optional_u32(row, idx).map(|opt| opt.and_then(|v| u16::try_from(v).ok()))
}
