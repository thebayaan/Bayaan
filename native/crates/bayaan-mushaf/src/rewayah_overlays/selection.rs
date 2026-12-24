//! Detailed tap hit and rewayah verse-unit drag selection.

use super::*;
use crate::justify::{PageGeometry, Rect};
use bayaan_models::{MushafLineType, PageLayout, RewayahId, VerseKey};
use bayaan_quran::{RewayahVerseUnits, VerseUnit, format_unit_range_label, hafs_keys_of_units};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};

// ============================================================================
// 5. Detailed Tap Hit & Rewayah Verse-Unit Drag Selection
// ============================================================================

/// Detailed hit-test result returning BOTH exact word/character offset AND rewayah verse-unit
/// identity (with `unit_key = None` and `is_unnumbered_fatiha_basmala = true` on `1:0`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MushafTapHit {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub line_index: u32,
    pub line_number: u8,
    pub word_index_in_line: u32,
    pub char_start: u32,
    pub char_end: u32,
    pub char_index: u32,
    pub is_ayah_end: bool,
    pub is_unnumbered_fatiha_basmala: bool,
    /// Rewayah-native `"S:A"` unit key, or `None` on unnumbered Fatiha Basmala (`1:0`).
    pub unit_key: Option<String>,
    pub rect: Rect,
}

/// Result of selecting a rewayah verse-unit range (`verseUnitDragSelect.ts` 1:1 parity).
///
/// Explicitly returns empty `units` and `is_unnumbered_fatiha_basmala = true` when the start
/// word falls on the unnumbered Fatiha Basmala (`1:0`) in Warsh/Qalun/Duri/Susi.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct VerseUnitSelection {
    pub rewayah: RewayahId,
    pub page_number: u16,
    pub units: Vec<(VerseUnit, String)>,
    pub hafs_keys: Vec<String>,
    pub range_label: String,
    pub is_unnumbered_fatiha_basmala: bool,
    pub ordered_page_unit_keys: Vec<String>,
}

/// Computes a detailed [`MushafTapHit`] (word + line char offset + rewayah unit key) from a
/// cached [`PageLayout`] and [`PageGeometry`] at viewport pixel `(x, y)`.
pub fn hit_test_detailed(
    layout: &PageLayout,
    geometry: &PageGeometry,
    units_index: Option<&RewayahVerseUnits>,
    x: f32,
    y: f32,
) -> Option<MushafTapHit> {
    let hit = crate::justify::hit_test(geometry, x, y)?;
    let (line_idx, line) = layout
        .lines
        .iter()
        .enumerate()
        .find(|(_, l)| l.line_number == hit.line_number)?;

    let mut char_cursor: u32 = 0;
    let mut found_word_idx: Option<usize> = None;
    let mut found_char_start: u32 = 0;
    let mut found_char_end: u32 = 0;

    for (w_idx, w) in line.words.iter().enumerate() {
        if w_idx > 0 {
            char_cursor = char_cursor.saturating_add(1);
        }
        let len = w.text.chars().count() as u32;
        if w.id == hit.word_id {
            found_word_idx = Some(w_idx);
            found_char_start = char_cursor;
            found_char_end = char_cursor.saturating_add(len);
            break;
        }
        char_cursor = char_cursor.saturating_add(len);
    }

    let word_index_in_line = found_word_idx.unwrap_or(0) as u32;
    let char_len = found_char_end.saturating_sub(found_char_start);
    let char_index = if char_len <= 1 || hit.rect.width <= 0.0 {
        found_char_start
    } else {
        // RTL: right edge of word box corresponds to char_start, left edge to char_end - 1.
        let frac_from_right = ((hit.rect.right() - x) / hit.rect.width).clamp(0.0, 0.9999);
        let offset = (frac_from_right * (char_len as f32)).floor() as u32;
        found_char_start.saturating_add(offset.min(char_len.saturating_sub(1)))
    };

    let unnumbered_basmala =
        is_unnumbered_fatiha_basmala(layout.rewayah, hit.verse_key.surah, hit.verse_key.ayah);
    let unit_key = if unnumbered_basmala {
        None
    } else if layout.rewayah == RewayahId::Hafs {
        Some(hit.verse_key.as_key_string())
    } else {
        units_index
            .and_then(|idx| idx.unit_for_word_id(hit.word_id))
            .map(|u| u.key.clone())
    };

    Some(MushafTapHit {
        word_id: hit.word_id,
        verse_key: hit.verse_key,
        position: hit.position,
        line_index: line_idx as u32,
        line_number: hit.line_number,
        word_index_in_line,
        char_start: found_char_start,
        char_end: found_char_end,
        char_index,
        is_ayah_end: hit.is_ayah_end,
        is_unnumbered_fatiha_basmala: unnumbered_basmala,
        unit_key,
        rect: hit.rect,
    })
}

/// Computes forward-only rewayah verse-unit drag selection across a Mushaf page
/// (`develop-ref/components/mushaf/skia/verseUnitDragSelect.ts` 1:1 parity):
/// - Start word on unnumbered Fatiha Basmala (`1:0` in Warsh/Qalun/Duri/Susi) explicitly returns
///   an EMPTY selection (`units = []`, `is_unnumbered_fatiha_basmala = true`).
/// - Forward drag (`current_idx >= start_idx`) selects consecutive units `ordered[start..=current]`.
/// - Backward drag (`current_idx < start_idx`) clamps to `[start_unit]` (never extends backwards).
pub fn select_verse_units_in_range(
    layout: &PageLayout,
    units_index: Option<&RewayahVerseUnits>,
    start_word_id: u32,
    current_word_id: Option<u32>,
) -> VerseUnitSelection {
    let rewayah = layout.rewayah;

    // Collect ordered selectable units on this page in reading order.
    let mut ordered_units: Vec<(VerseUnit, String)> = Vec::new();
    let mut seen_keys: HashSet<String> = HashSet::new();
    let mut word_to_unit_key: HashMap<u32, String> = HashMap::new();
    let mut start_word_vk: Option<VerseKey> = None;

    for line in &layout.lines {
        if line.line_type != MushafLineType::Ayah {
            continue;
        }
        for word in &line.words {
            if word.id == start_word_id {
                start_word_vk = Some(word.verse_key);
            }
            if is_unnumbered_fatiha_basmala(rewayah, word.verse_key.surah, word.verse_key.ayah) {
                continue;
            }
            if rewayah == RewayahId::Hafs {
                let key = word.verse_key.as_key_string();
                word_to_unit_key.insert(word.id, key.clone());
                if seen_keys.insert(key.clone()) {
                    // Build synthetic Hafs identity unit covering this verse's word IDs on the page.
                    let (first_id, last_id) = page_word_id_bounds_for_verse(layout, word.verse_key);
                    let unit = VerseUnit {
                        rewayah: RewayahId::Hafs,
                        surah: word.verse_key.surah,
                        ayah: word.verse_key.ayah,
                        key: key.clone(),
                        index: ordered_units.len(),
                        first_word_id: first_id,
                        last_word_id: last_id,
                        hafs_keys: vec![key.clone()],
                    };
                    ordered_units.push((unit, key));
                }
            } else if let Some(idx) = units_index
                && let Some(unit) = idx.unit_for_word_id(word.id)
            {
                word_to_unit_key.insert(word.id, unit.key.clone());
                if seen_keys.insert(unit.key.clone()) {
                    let anchor = idx
                        .hafs_anchor(unit)
                        .map(|a| a.key.clone())
                        .unwrap_or_else(|_| unit.key.clone());
                    ordered_units.push((unit.clone(), anchor));
                }
            }
        }
    }

    let ordered_page_unit_keys: Vec<String> =
        ordered_units.iter().map(|(u, _)| u.key.clone()).collect();

    // Check unnumbered Fatiha Basmala (`1:0`) explicitly!
    let start_is_unnumbered_basmala =
        start_word_vk.is_some_and(|vk| is_unnumbered_fatiha_basmala(rewayah, vk.surah, vk.ayah));
    if start_is_unnumbered_basmala {
        return VerseUnitSelection {
            rewayah,
            page_number: layout.page_number,
            units: Vec::new(),
            hafs_keys: Vec::new(),
            range_label: String::new(),
            is_unnumbered_fatiha_basmala: true,
            ordered_page_unit_keys,
        };
    }

    let Some(start_key) = word_to_unit_key.get(&start_word_id) else {
        return VerseUnitSelection {
            rewayah,
            page_number: layout.page_number,
            units: Vec::new(),
            hafs_keys: Vec::new(),
            range_label: String::new(),
            is_unnumbered_fatiha_basmala: false,
            ordered_page_unit_keys,
        };
    };

    let Some(start_idx) = ordered_page_unit_keys.iter().position(|k| k == start_key) else {
        return VerseUnitSelection {
            rewayah,
            page_number: layout.page_number,
            units: Vec::new(),
            hafs_keys: Vec::new(),
            range_label: String::new(),
            is_unnumbered_fatiha_basmala: false,
            ordered_page_unit_keys,
        };
    };

    let end_idx = current_word_id
        .and_then(|wid| word_to_unit_key.get(&wid))
        .and_then(|cur_key| ordered_page_unit_keys.iter().position(|k| k == cur_key))
        .map_or(start_idx, |cur_idx| {
            // Forward-only drag: backward past start clamps cleanly to start_idx.
            if cur_idx < start_idx {
                start_idx
            } else {
                cur_idx
            }
        });

    let selected: Vec<(VerseUnit, String)> = ordered_units[start_idx..=end_idx].to_vec();
    let unit_refs: Vec<VerseUnit> = selected.iter().map(|(u, _)| u.clone()).collect();
    let hafs_keys = hafs_keys_of_units(&unit_refs);
    let range_label = match (unit_refs.first(), unit_refs.last()) {
        (Some(first), Some(last)) => {
            format_unit_range_label(first.surah, first.ayah, last.surah, last.ayah)
        }
        _ => String::new(),
    };

    VerseUnitSelection {
        rewayah,
        page_number: layout.page_number,
        units: selected,
        hafs_keys,
        range_label,
        is_unnumbered_fatiha_basmala: false,
        ordered_page_unit_keys,
    }
}

fn page_word_id_bounds_for_verse(layout: &PageLayout, verse_key: VerseKey) -> (u32, u32) {
    let mut first = u32::MAX;
    let mut last = 0u32;
    for line in &layout.lines {
        for w in &line.words {
            if w.verse_key == verse_key {
                first = first.min(w.id);
                last = last.max(w.id);
            }
        }
    }
    if first == u32::MAX {
        (0, 0)
    } else {
        (first, last)
    }
}
