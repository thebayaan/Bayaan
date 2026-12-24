//! Building one reading row from a verse's words.

use super::*;
use crate::decorations::{
    ARABIC_END_OF_AYAH_CHAR, AyahMedallionToken, format_localized_number, has_ayah_marker,
    is_sajdah_verse, sajdah_for_verse,
};
use crate::rewayah_overlays::is_unnumbered_fatiha_basmala;
use crate::tajweed::{TajweedConfig, TajweedEngine, find_allah_name_spans};
use bayaan_models::{MushafWord, NumberingSystem, RewayahId, VerseKey};
use bayaan_quran::{
    RewayahVerseUnits, dk_to_qul_position, hizb_for_verse, juz_for_verse, rub_for_verse,
    shared_translation_note,
};
use std::collections::HashMap;

pub(super) struct VerseRowSpec {
    pub(super) hafs_verse_key: VerseKey,
    pub(super) row_key: String,
    unit_key: Option<String>,
    display_label: Option<String>,
    rewayah_ayah: Option<u16>,
    is_unnumbered_basmala: bool,
    hafs_keys: Vec<String>,
    hafs_anchor: Option<String>,
    unit_word_bounds: Option<(u32, u32)>,
}

pub(super) fn resolve_word_row_spec(
    rewayah: RewayahId,
    word: &MushafWord,
    units_index: Option<&RewayahVerseUnits>,
) -> VerseRowSpec {
    if rewayah != RewayahId::Hafs {
        if is_unnumbered_fatiha_basmala(rewayah, word.verse_key.surah, word.verse_key.ayah)
            || units_index.is_some_and(|idx| idx.is_unnumbered_word_id(word.id))
        {
            return VerseRowSpec {
                hafs_verse_key: word.verse_key,
                row_key: UNNUMBERED_BASMALA_ROW_KEY.to_owned(),
                unit_key: None,
                display_label: None,
                rewayah_ayah: None,
                is_unnumbered_basmala: true,
                hafs_keys: vec![word.verse_key.as_key_string()],
                hafs_anchor: None,
                unit_word_bounds: None,
            };
        }
        if let Some(idx) = units_index
            && let Some(unit) = idx.unit_for_word_id(word.id)
        {
            let anchor = idx.hafs_anchor(unit).ok().map(|a| a.key.clone());
            return VerseRowSpec {
                hafs_verse_key: word.verse_key,
                row_key: unit.key.clone(),
                unit_key: Some(unit.key.clone()),
                display_label: Some(unit.key.clone()),
                rewayah_ayah: Some(unit.ayah),
                is_unnumbered_basmala: false,
                hafs_keys: unit.hafs_keys.clone(),
                hafs_anchor: anchor,
                unit_word_bounds: Some((unit.first_word_id, unit.last_word_id)),
            };
        }
    }

    let key = word.verse_key.as_key_string();
    VerseRowSpec {
        hafs_verse_key: word.verse_key,
        row_key: key.clone(),
        unit_key: Some(key.clone()),
        display_label: Some(key.clone()),
        rewayah_ayah: Some(word.verse_key.ayah),
        is_unnumbered_basmala: false,
        hafs_keys: vec![key.clone()],
        hafs_anchor: Some(key),
        unit_word_bounds: None,
    }
}

pub(super) fn build_audio_cue_map(
    cues: &[AudioWordCue],
) -> HashMap<(VerseKey, u16), WordAudioTiming> {
    let mut map = HashMap::with_capacity(cues.len());
    for cue in cues {
        map.insert(
            (cue.verse_key, cue.word_position),
            WordAudioTiming {
                start_ms: cue.start_ms,
                end_ms: cue.end_ms,
            },
        );
    }
    map
}

fn translation_parts_for(
    spec: &VerseRowSpec,
    units_index: Option<&RewayahVerseUnits>,
) -> Vec<ReadingTranslationPart> {
    let unit = units_index
        .zip(spec.unit_key.as_deref())
        .and_then(|(idx, key)| {
            let unit = idx.unit_by_key(key)?;
            Some((unit.rewayah, idx.translation_parts(unit).ok()?))
        });
    if let Some((rewayah, parts)) = unit {
        return parts
            .into_iter()
            .map(|part| ReadingTranslationPart {
                note: part.shared.then(|| shared_translation_note(&part, rewayah)),
                hafs_key: part.hafs_key,
                owned_here: part.owned_here,
                shared: part.shared,
            })
            .collect();
    }
    // A Hafs row owns its verse. The unnumbered basmala owns one that no numbered verse holds.
    spec.hafs_keys
        .iter()
        .filter(|key| {
            !spec.is_unnumbered_basmala
                || units_index.is_none_or(|idx| idx.units_for_hafs_key(key).is_empty())
        })
        .map(|key| ReadingTranslationPart {
            hafs_key: key.clone(),
            owned_here: true,
            shared: false,
            note: None,
        })
        .collect()
}

pub(super) fn build_reading_verse(
    spec: VerseRowSpec,
    raw_words: &[&MushafWord],
    tajweed: &TajweedEngine,
    tajweed_config: &TajweedConfig,
    numbering: NumberingSystem,
    cue_map: &HashMap<(VerseKey, u16), WordAudioTiming>,
    units_index: Option<&RewayahVerseUnits>,
) -> ReadingVerse {
    let translation_parts = translation_parts_for(&spec, units_index);
    let verse_key = spec.hafs_verse_key;
    let display_ayah = spec.rewayah_ayah.unwrap_or(verse_key.ayah);

    let mut arabic_text = String::new();
    let mut arabic_text_with_medallion = String::new();
    let mut reading_words = Vec::with_capacity(raw_words.len());
    let mut line_numbers: Vec<u8> = Vec::new();
    let mut ayah_medallion: Option<AyahMedallionToken> = None;
    let mut min_start_ms: Option<u64> = None;
    let mut max_end_ms: Option<u64> = None;

    let first_page = raw_words.first().map_or(1, |w| w.page_number);
    let last_page = raw_words.last().map_or(first_page, |w| w.page_number);

    let mut cur_byte = 0usize;
    let mut cur_char = 0usize;
    let mut content_idx = 0usize;

    for (raw_idx, word) in raw_words.iter().enumerate() {
        if !line_numbers.contains(&word.line_number) {
            line_numbers.push(word.line_number);
        }
        if raw_idx > 0 {
            arabic_text_with_medallion.push(' ');
        }
        arabic_text_with_medallion.push_str(&word.text);

        let word_vk = word.verse_key;
        let qul_position = dk_to_qul_position(word_vk, word.position);

        if has_ayah_marker(word) && !spec.is_unnumbered_basmala {
            // Non-Hafs split verses (e.g. Warsh 1:7:4 `'عَلَي۟هِم۟ ۝٦'`) embed the inline
            // ayah medallion at the end of a real content word. Preserve the content word
            // in `arabic_text` and `words` while also emitting the medallion token.
            let split_inline = word.text.find(ARABIC_END_OF_AYAH_CHAR).and_then(|idx| {
                let prefix = word.text[..idx].trim_end();
                if prefix.is_empty() {
                    None
                } else {
                    Some((prefix, word.text[idx..].trim()))
                }
            });

            if let Some((content_prefix, marker_suffix)) = split_inline {
                if content_idx > 0 {
                    arabic_text.push(' ');
                    cur_byte += 1;
                    cur_char += 1;
                }
                content_idx += 1;

                let start_byte = cur_byte;
                let start_char = cur_char;
                arabic_text.push_str(content_prefix);
                cur_byte += content_prefix.len();
                cur_char += content_prefix.chars().count();

                let audio_timing = cue_map.get(&(word_vk, qul_position)).copied();
                if let Some(timing) = audio_timing {
                    min_start_ms =
                        Some(min_start_ms.map_or(timing.start_ms, |m| m.min(timing.start_ms)));
                    max_end_ms = Some(max_end_ms.map_or(timing.end_ms, |m| m.max(timing.end_ms)));
                }

                let word_tajweed =
                    tajweed.analyze_word(word_vk, word.position, content_prefix, tajweed_config);

                reading_words.push(ReadingWord {
                    word_id: word.id,
                    verse_key: word_vk,
                    dk_position: word.position,
                    qul_position,
                    text: content_prefix.to_owned(),
                    is_ayah_end: false,
                    page_number: word.page_number,
                    line_number: word.line_number,
                    start_byte,
                    end_byte: cur_byte,
                    start_char,
                    end_char: cur_char,
                    tajweed_spans: word_tajweed,
                    audio_timing,
                });

                let localized = format_localized_number(display_ayah, numbering);
                let display_token = format!("{ARABIC_END_OF_AYAH_CHAR}{localized}");
                ayah_medallion = Some(AyahMedallionToken {
                    word_id: word.id,
                    verse_key,
                    line_number: word.line_number,
                    ayah_number: display_ayah,
                    raw_text: marker_suffix.to_owned(),
                    ornament_char: ARABIC_END_OF_AYAH_CHAR,
                    localized_numeral: localized,
                    display_token,
                    is_sajdah_verse: is_sajdah_verse(verse_key),
                    rect: None,
                });
                reading_words.push(ReadingWord {
                    word_id: word.id,
                    verse_key: word_vk,
                    dk_position: word.position,
                    qul_position,
                    text: marker_suffix.to_owned(),
                    is_ayah_end: true,
                    page_number: word.page_number,
                    line_number: word.line_number,
                    start_byte: cur_byte,
                    end_byte: cur_byte,
                    start_char: cur_char,
                    end_char: cur_char,
                    tajweed_spans: Vec::new(),
                    audio_timing: None,
                });
                continue;
            }

            let localized = format_localized_number(display_ayah, numbering);
            let display_token = format!("{ARABIC_END_OF_AYAH_CHAR}{localized}");
            ayah_medallion = Some(AyahMedallionToken {
                word_id: word.id,
                verse_key,
                line_number: word.line_number,
                ayah_number: display_ayah,
                raw_text: word.text.clone(),
                ornament_char: ARABIC_END_OF_AYAH_CHAR,
                localized_numeral: localized,
                display_token,
                is_sajdah_verse: is_sajdah_verse(verse_key),
                rect: None,
            });
            reading_words.push(ReadingWord {
                word_id: word.id,
                verse_key: word_vk,
                dk_position: word.position,
                qul_position,
                text: word.text.clone(),
                is_ayah_end: true,
                page_number: word.page_number,
                line_number: word.line_number,
                start_byte: cur_byte,
                end_byte: cur_byte,
                start_char: cur_char,
                end_char: cur_char,
                tajweed_spans: Vec::new(),
                audio_timing: None,
            });
            continue;
        }

        if content_idx > 0 {
            arabic_text.push(' ');
            cur_byte += 1;
            cur_char += 1;
        }
        content_idx += 1;

        let start_byte = cur_byte;
        let start_char = cur_char;
        arabic_text.push_str(&word.text);
        cur_byte += word.text.len();
        cur_char += word.text.chars().count();

        let audio_timing = cue_map.get(&(word_vk, qul_position)).copied();
        if let Some(timing) = audio_timing {
            min_start_ms = Some(min_start_ms.map_or(timing.start_ms, |m| m.min(timing.start_ms)));
            max_end_ms = Some(max_end_ms.map_or(timing.end_ms, |m| m.max(timing.end_ms)));
        }

        let word_tajweed = tajweed.analyze_word(word_vk, word.position, &word.text, tajweed_config);

        reading_words.push(ReadingWord {
            word_id: word.id,
            verse_key: word_vk,
            dk_position: word.position,
            qul_position,
            text: word.text.clone(),
            is_ayah_end: false,
            page_number: word.page_number,
            line_number: word.line_number,
            start_byte,
            end_byte: cur_byte,
            start_char,
            end_char: cur_char,
            tajweed_spans: word_tajweed,
            audio_timing,
        });
    }

    let (is_partial_start, is_partial_end) = if let Some((u_first, u_last)) = spec.unit_word_bounds
    {
        (
            raw_words.first().is_some_and(|w| w.id > u_first),
            raw_words.last().is_some_and(|w| w.id < u_last) && ayah_medallion.is_none(),
        )
    } else if spec.is_unnumbered_basmala {
        (false, false)
    } else {
        (
            raw_words.first().is_some_and(|w| w.position > 1),
            ayah_medallion.is_none(),
        )
    };

    // Verse-level Tajweed spans: if QPC data is loaded, combine exact per-word aligned spans;
    // otherwise run full-verse algorithmic analysis so cross-word Idgham/Ikhfa/Munfasil fire cleanly!
    let tajweed_spans = if !tajweed_config.enabled {
        Vec::new()
    } else if tajweed.has_qpc_data() {
        let mut combined = Vec::new();
        for rw in &reading_words {
            if rw.is_ayah_end {
                continue;
            }
            for sp in &rw.tajweed_spans {
                let mut shifted = sp.clone();
                shifted.start_byte += rw.start_byte;
                shifted.end_byte += rw.start_byte;
                shifted.start_char += rw.start_char;
                shifted.end_char += rw.start_char;
                combined.push(shifted);
            }
        }
        combined
    } else {
        crate::tajweed::analyze_text_tajweed(&arabic_text, tajweed_config)
    };

    let allah_name_spans = find_allah_name_spans(&arabic_text);
    let audio_range_ms = match (min_start_ms, max_end_ms) {
        (Some(start_ms), Some(end_ms)) if end_ms >= start_ms => {
            Some(WordAudioTiming { start_ms, end_ms })
        }
        _ => None,
    };

    ReadingVerse {
        verse_key,
        row_key: spec.row_key,
        unit_key: spec.unit_key,
        display_label: spec.display_label,
        rewayah_ayah: spec.rewayah_ayah,
        is_unnumbered_basmala: spec.is_unnumbered_basmala,
        hafs_keys: spec.hafs_keys,
        translation_parts,
        hafs_anchor: spec.hafs_anchor,
        page_number: first_page,
        end_page_number: last_page,
        juz_number: juz_for_verse(verse_key).unwrap_or(1),
        hizb_number: hizb_for_verse(verse_key).unwrap_or(1),
        rub_number: rub_for_verse(verse_key).unwrap_or(1),
        sajdah: sajdah_for_verse(verse_key),
        arabic_text,
        arabic_text_with_medallion,
        ayah_medallion,
        tajweed_spans,
        allah_name_spans,
        words: reading_words,
        line_numbers,
        audio_range_ms,
        is_partial_start,
        is_partial_end,
    }
}
