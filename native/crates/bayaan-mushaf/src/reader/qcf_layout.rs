//! Page layout built from `qcf-pages.json`.

use super::*;
use crate::metadata::{hizb_for_page, juz_for_page};
use bayaan_models::{
    BayaanError, BayaanResult, MushafLine, MushafLineType, MushafScript, MushafWord, PageLayout,
    RewayahId, VerseKey,
};
use rusqlite::Connection;
use serde::Deserialize;
use std::collections::HashMap;

/// Compact schema matching `qcf/qcf-pages.json` (`format: 2`).
#[derive(Debug, Deserialize)]
pub(super) struct QcfPagesFile {
    #[allow(dead_code)]
    format: u32,
    pub(super) layout: String,
    pub(super) pages: Vec<QcfPageEntry>,
}

#[derive(Debug, Deserialize)]
pub(super) struct QcfPageEntry {
    pub(super) p: u16,
    pub(super) l: Vec<QcfLineEntry>,
}

#[derive(Debug, Deserialize)]
pub(super) struct QcfLineEntry {
    n: u8,
    k: String,
    #[serde(default)]
    c: Option<u8>,
    #[serde(default)]
    s: Option<u16>,
    #[serde(default)]
    pub(super) w: Option<Vec<(u32, String, String)>>,
}

pub(super) fn build_page_from_qcf_json(
    qcf: &QcfPagesFile,
    words_conn: Option<&Connection>,
    script: MushafScript,
    rewayah: RewayahId,
    page_number: u16,
) -> BayaanResult<PageLayout> {
    let page_entry = qcf
        .pages
        .get(usize::from(page_number.saturating_sub(1)))
        .filter(|entry| entry.p == page_number)
        .or_else(|| qcf.pages.iter().find(|entry| entry.p == page_number))
        .ok_or_else(|| BayaanError::NotFound {
            entity: "qcf-pages.json page".to_owned(),
            key: page_number.to_string(),
        })?;

    // Collect min..=max word id for one batched DB lookup when substituting
    // Digital Khatt word texts onto 1441H line breaks.
    let mut min_id: Option<u32> = None;
    let mut max_id: Option<u32> = None;
    for line in &page_entry.l {
        if let Some(words) = &line.w {
            for (wid, _, _) in words {
                min_id = Some(min_id.map_or(*wid, |m| m.min(*wid)));
                max_id = Some(max_id.map_or(*wid, |m| m.max(*wid)));
            }
        }
    }

    let mut dk_words_by_id: HashMap<u32, RawWordRow> = HashMap::new();
    let mut last_in_verse: HashMap<u32, bool> = HashMap::new();
    if let (Some(conn), Some(lo), Some(hi)) = (words_conn, min_id, max_id) {
        let fetched = query_words_range(conn, lo, hi.saturating_add(1))?;
        for i in 0..fetched.len() {
            let cur = &fetched[i];
            let is_last = match fetched.get(i + 1) {
                Some(next) => next.surah != cur.surah || next.ayah != cur.ayah,
                None => true,
            };
            last_in_verse.insert(cur.id, is_last);
        }
        dk_words_by_id = fetched.into_iter().map(|w| (w.id, w)).collect();
    }

    let mut lines = Vec::with_capacity(page_entry.l.len());
    let mut pending_surah_for_basmala: Option<u16> = None;

    for raw in &page_entry.l {
        let line_type = match raw.k.as_str() {
            "a" => MushafLineType::Ayah,
            "b" => MushafLineType::Basmallah,
            "s" => MushafLineType::SurahName,
            other => {
                return Err(BayaanError::SerializationError {
                    message: format!("unknown qcf-pages.json line kind '{other}'"),
                });
            }
        };
        let is_centered = match line_type {
            MushafLineType::SurahName | MushafLineType::Basmallah => true,
            MushafLineType::Ayah => raw.c.unwrap_or(0) != 0,
        };

        let mut first_word_id = None;
        let mut last_word_id = None;
        let mut words = Vec::new();

        if let Some(raw_words) = &raw.w {
            first_word_id = raw_words.first().map(|(id, _, _)| *id);
            last_word_id = raw_words.last().map(|(id, _, _)| *id);

            for (idx, (wid, loc, glyph)) in raw_words.iter().enumerate() {
                if let Some(db_word) = dk_words_by_id.get(wid) {
                    if db_word.text.is_empty() {
                        continue;
                    }
                    let verse_key = VerseKey::new(db_word.surah, db_word.ayah)?;
                    let is_hafs_end = last_in_verse.get(wid).copied().unwrap_or(false);
                    let is_marker = is_ayah_marker_text(&db_word.text);
                    let is_ayah_end = if rewayah != RewayahId::Hafs {
                        is_marker
                    } else {
                        is_marker || is_hafs_end
                    };
                    words.push(MushafWord {
                        id: *wid,
                        location: db_word.location.clone(),
                        verse_key,
                        position: db_word.word,
                        text: db_word.text.clone(),
                        is_ayah_end,
                        page_number,
                        line_number: raw.n,
                    });
                } else {
                    let (verse_key, position) = parse_word_location(loc)?;
                    let is_ayah_end = raw_words
                        .get(idx + 1)
                        .and_then(|(_, next_loc, _)| parse_word_location(next_loc).ok())
                        .is_none_or(|(next_vk, _)| next_vk != verse_key);
                    words.push(MushafWord {
                        id: *wid,
                        location: loc.clone(),
                        verse_key,
                        position,
                        text: glyph.clone(),
                        is_ayah_end,
                        page_number,
                        line_number: raw.n,
                    });
                }
            }
        }

        let surah_number = match line_type {
            MushafLineType::SurahName => {
                pending_surah_for_basmala = raw.s;
                raw.s
            }
            MushafLineType::Basmallah => raw.s.or(pending_surah_for_basmala),
            MushafLineType::Ayah => {
                pending_surah_for_basmala = None;
                raw.s
            }
        };

        lines.push(MushafLine {
            page_number,
            line_number: raw.n,
            line_type,
            is_centered,
            surah_number,
            first_word_id,
            last_word_id,
            words,
        });
    }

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
