//! Parses tafseer chapters from the API or the compact bundled form.

use bayaan_content::{
    AVAILABLE_TAFASEER, TafseerEditionMeta, TafseerEngine, TafseerVerseInput,
    direction_for_language,
};
use bayaan_models::{BayaanError, TextDirection, VerseKey};
use serde::Deserialize;

#[derive(Deserialize)]
struct CompactTafseerEntry {
    s: u16,
    f: u16,
    t: u16,
    text: String,
}

pub(crate) fn resolve_tafseer_meta(edition_id: &str) -> TafseerEditionMeta {
    if let Some(static_ed) = AVAILABLE_TAFASEER
        .iter()
        .find(|e| e.identifier == edition_id)
    {
        return TafseerEditionMeta {
            identifier: static_ed.identifier.to_owned(),
            name: static_ed.name.to_owned(),
            english_name: static_ed.english_name.to_owned(),
            author_name: Some(static_ed.author_name.to_owned()),
            language: static_ed.language.to_owned(),
            direction: direction_for_language(static_ed.language),
        };
    }

    TafseerEditionMeta {
        identifier: edition_id.to_owned(),
        name: edition_id.to_owned(),
        english_name: edition_id.to_owned(),
        author_name: None,
        language: "English".to_owned(),
        direction: TextDirection::Ltr,
    }
}

pub(crate) fn parse_tafseer_chapter_or_compact(
    json: &str,
) -> Result<Vec<TafseerVerseInput>, BayaanError> {
    if let Ok(verses) = TafseerEngine::parse_quran_com_chapter_json(json) {
        return Ok(verses);
    }

    let compact: Vec<CompactTafseerEntry> =
        serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
            message: format!("failed to parse tafseer chapter JSON: {e}"),
        })?;
    let mut verses = Vec::new();
    for entry in compact {
        let group_key = format!("{}:{}", entry.s, entry.f);
        for ayah in entry.f..=entry.t {
            if let Ok(vk) = VerseKey::new(entry.s, ayah) {
                verses.push(TafseerVerseInput {
                    verse_key: vk,
                    text_html: entry.text.clone(),
                    group_verse_key: Some(group_key.clone()),
                    from_ayah: Some(entry.f),
                    to_ayah: Some(entry.t),
                });
            }
        }
    }
    Ok(verses)
}

pub(crate) fn parse_tafseer_chapter_pages_or_compact(
    pages_json: &[String],
) -> Result<Vec<TafseerVerseInput>, BayaanError> {
    if pages_json.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "tafseer chapter pages_json must be non-empty".to_owned(),
        });
    }
    let refs: Vec<&str> = pages_json.iter().map(String::as_str).collect();
    if let Ok(verses) = TafseerEngine::parse_quran_com_chapter_pages_json(&refs) {
        return Ok(verses);
    }
    if pages_json.len() == 1 {
        return parse_tafseer_chapter_or_compact(&pages_json[0]);
    }
    Err(BayaanError::SerializationError {
        message: "failed to parse paginated tafseer chapter JSON".to_owned(),
    })
}
