//! Rewayah diff and Silah overlay (`<prefix>-diff.json`).

use crate::tajweed::{REWAYAH_DIFF_BACKGROUND_ARGB, TajweedRule};
use bayaan_models::{
    BayaanError, BayaanResult, MushafLineType, MushafScript, PageLayout, RewayahId, VerseKey,
};
use serde::{Deserialize, Serialize};
use serde_json::Value as JsonValue;
use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::Path;

// ============================================================================
// 4. Rewayah Diff & Silah Overlay (`<prefix>-diff.json`, Format 2 + Legacy)
// ============================================================================

/// Whole-word background diff highlight (`REWAYAH_DIFF_BACKGROUND = rgba(255, 107, 53, 0.3)`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RewayahWordDiffSpan {
    pub line_number: u8,
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    /// Inclusive Unicode char offset inside the line's space-joined text.
    pub start_char: u32,
    /// Exclusive Unicode char offset inside the line's space-joined text (never covers trailing `۝N`).
    pub end_char: u32,
    /// Packed `0xAARRGGBB` (`0x4DFF_6B35` = `rgba(255, 107, 53, 0.3)`).
    pub color_argb: u32,
}

/// Foreground Silah (`#8A4FFF`) character highlight span on a Mushaf line.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RewayahSilahSpan {
    pub line_number: u8,
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    /// Inclusive Unicode char offset inside the line's space-joined text.
    pub start_char: u32,
    /// Exclusive Unicode char offset inside the line's space-joined text.
    pub end_char: u32,
    /// Packed `0xFF8A_4FFF` (`#8A4FFF`).
    pub color_argb: u32,
}

/// Complete page-level Rewayah diff & Silah highlight bundle (`FFI_SPEC.md` §3.3).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PageRewayahDiffs {
    pub page_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub diff_background_argb: u32,
    pub silah_color_argb: u32,
    pub word_diffs: Vec<RewayahWordDiffSpan>,
    pub silah_spans: Vec<RewayahSilahSpan>,
}

/// Parsed `<prefix>-diff.json` overlay for one non-Hafs rewayah (`RewayahDiffService.ts` 1:1).
///
/// Only paints whole-word content variants (`major` / `mukhtalif`) as background tints and
/// `silah` (`#8A4FFF`) as foreground spans, matching `constants/tajweedColors.ts:34-48`.
#[derive(Debug, Clone, Default)]
pub struct RewayahDiffOverlay {
    pub rewayah: Option<RewayahId>,
    pub format: Option<u32>,
    /// Hafs verse key -> set of 1-based word positions flagged as `major` or `mukhtalif`.
    whole_word_diffs: HashMap<String, HashSet<u16>>,
    /// Hafs verse key -> (word position -> char indices within the word; empty = whole word).
    silah_entries: HashMap<String, HashMap<u16, Vec<u16>>>,
}

impl RewayahDiffOverlay {
    /// Empty overlay (used for Hafs baseline, which has zero diffs).
    pub fn empty(rewayah: RewayahId) -> Self {
        Self {
            rewayah: Some(rewayah),
            format: Some(2),
            whole_word_diffs: HashMap::new(),
            silah_entries: HashMap::new(),
        }
    }

    /// Loads and parses `<prefix>-diff.json` from disk.
    pub fn from_file(rewayah: RewayahId, path: impl AsRef<Path>) -> BayaanResult<Self> {
        let content = fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!("failed to read rewayah diff overlay: {e}"),
        })?;
        Self::from_json(rewayah, &content)
    }

    /// Parses format-2 (`"__format": 2`) or legacy diff JSON.
    pub fn from_json(rewayah: RewayahId, json: &str) -> BayaanResult<Self> {
        if rewayah == RewayahId::Hafs {
            return Ok(Self::empty(rewayah));
        }
        let root: JsonValue =
            serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
                message: format!("invalid rewayah diff JSON: {e}"),
            })?;
        let Some(obj) = root.as_object() else {
            return Err(BayaanError::SerializationError {
                message: "rewayah diff JSON root must be an object".to_owned(),
            });
        };

        let format = obj
            .get("__format")
            .and_then(JsonValue::as_u64)
            .and_then(|v| u32::try_from(v).ok());

        let mut whole_word_diffs: HashMap<String, HashSet<u16>> = HashMap::new();
        let mut silah_entries: HashMap<String, HashMap<u16, Vec<u16>>> = HashMap::new();

        for (key, value) in obj {
            if key.starts_with("__") {
                continue;
            }
            if let Some(arr) = value.as_array() {
                // Legacy flat array (Shu'bah): whole-word 'major'
                let entry = whole_word_diffs.entry(key.clone()).or_default();
                for item in arr {
                    if let Some(pos) = item.as_u64().and_then(|v| u16::try_from(v).ok()) {
                        entry.insert(pos);
                    }
                }
                continue;
            }
            let Some(cat_map) = value.as_object() else {
                continue;
            };
            for (cat, entries_val) in cat_map {
                let Some(entries) = entries_val.as_array() else {
                    continue;
                };
                match cat.as_str() {
                    "major" | "mukhtalif" => {
                        let set = whole_word_diffs.entry(key.clone()).or_default();
                        for entry in entries {
                            if let Some(pos) = entry.as_u64().and_then(|v| u16::try_from(v).ok()) {
                                set.insert(pos);
                            } else if let Some(pair) = entry.as_array()
                                && let Some(pos) = pair
                                    .first()
                                    .and_then(JsonValue::as_u64)
                                    .and_then(|v| u16::try_from(v).ok())
                            {
                                set.insert(pos);
                            }
                        }
                    }
                    "silah" => {
                        let map = silah_entries.entry(key.clone()).or_default();
                        for entry in entries {
                            if let Some(pos) = entry.as_u64().and_then(|v| u16::try_from(v).ok()) {
                                map.insert(pos, Vec::new());
                            } else if let Some(pair) = entry.as_array()
                                && let Some(pos) = pair
                                    .first()
                                    .and_then(JsonValue::as_u64)
                                    .and_then(|v| u16::try_from(v).ok())
                            {
                                let char_indices = pair
                                    .get(1)
                                    .and_then(JsonValue::as_array)
                                    .map(|arr| {
                                        arr.iter()
                                            .filter_map(|v| {
                                                v.as_u64().and_then(|n| u16::try_from(n).ok())
                                            })
                                            .collect::<Vec<_>>()
                                    })
                                    .unwrap_or_default();
                                map.insert(pos, char_indices);
                            }
                        }
                    }
                    // Legacy removed categories (`tashil`, `madd`, `ibdal`, `taghliz`, `minor`)
                    // intentionally excluded per `constants/tajweedColors.ts:34-39`.
                    _ => {}
                }
            }
        }

        Ok(Self {
            rewayah: Some(rewayah),
            format,
            whole_word_diffs,
            silah_entries,
        })
    }

    pub fn has_diffs(&self) -> bool {
        !self.whole_word_diffs.is_empty()
    }

    pub fn has_silah(&self) -> bool {
        !self.silah_entries.is_empty()
    }

    /// Computes page-level whole-word diff background spans (`#FF6B35` @ 30%) and foreground
    /// Silah (`#8A4FFF`) spans indexed over each line's space-joined text.
    pub fn compute_page_diffs(&self, layout: &PageLayout) -> PageRewayahDiffs {
        let silah_argb = TajweedRule::Silah.default_color_argb();
        if layout.rewayah == RewayahId::Hafs {
            return PageRewayahDiffs {
                page_number: layout.page_number,
                script: layout.script,
                rewayah: layout.rewayah,
                diff_background_argb: REWAYAH_DIFF_BACKGROUND_ARGB,
                silah_color_argb: silah_argb,
                word_diffs: Vec::new(),
                silah_spans: Vec::new(),
            };
        }

        let mut word_diffs = Vec::new();
        let mut silah_spans = Vec::new();
        let legacy_silah_scan = self.format.is_none()
            && matches!(
                layout.rewayah,
                RewayahId::Bazzi | RewayahId::Qunbul | RewayahId::Warsh | RewayahId::Qalun
            );

        for line in &layout.lines {
            if line.line_type != MushafLineType::Ayah {
                continue;
            }
            let mut char_cursor: u32 = 0;
            for (word_idx, word) in line.words.iter().enumerate() {
                if word_idx > 0 {
                    char_cursor = char_cursor.saturating_add(1);
                }
                let word_start = char_cursor;
                let total_chars = word.text.chars().count() as u32;
                let whole_word_len = whole_word_char_len_excluding_marker(&word.text);
                char_cursor = char_cursor.saturating_add(total_chars);

                if whole_word_len == 0 {
                    continue;
                }

                let vk_str = word.verse_key.as_key_string();

                // 1. Whole-word content diff (`major` / `mukhtalif`)
                if self
                    .whole_word_diffs
                    .get(&vk_str)
                    .is_some_and(|set| set.contains(&word.position))
                {
                    word_diffs.push(RewayahWordDiffSpan {
                        line_number: line.line_number,
                        word_id: word.id,
                        verse_key: word.verse_key,
                        position: word.position,
                        start_char: word_start,
                        end_char: word_start.saturating_add(whole_word_len),
                        color_argb: REWAYAH_DIFF_BACKGROUND_ARGB,
                    });
                }

                // 2. Silah foreground spans (`#8A4FFF`)
                if let Some(indices) = self
                    .silah_entries
                    .get(&vk_str)
                    .and_then(|m| m.get(&word.position))
                {
                    if indices.is_empty() {
                        silah_spans.push(RewayahSilahSpan {
                            line_number: line.line_number,
                            word_id: word.id,
                            verse_key: word.verse_key,
                            position: word.position,
                            start_char: word_start,
                            end_char: word_start.saturating_add(whole_word_len),
                            color_argb: silah_argb,
                        });
                    } else {
                        let mut valid: Vec<u32> = indices
                            .iter()
                            .copied()
                            .map(u32::from)
                            .filter(|&c| c < whole_word_len)
                            .collect();
                        valid.sort_unstable();
                        valid.dedup();
                        for (run_start, run_end) in coalesce_char_runs(&valid) {
                            silah_spans.push(RewayahSilahSpan {
                                line_number: line.line_number,
                                word_id: word.id,
                                verse_key: word.verse_key,
                                position: word.position,
                                start_char: word_start.saturating_add(run_start),
                                end_char: word_start.saturating_add(run_end),
                                color_argb: silah_argb,
                            });
                        }
                    }
                } else if legacy_silah_scan {
                    let chars: Vec<char> =
                        word.text.chars().take(whole_word_len as usize).collect();
                    let mut scanned = Vec::new();
                    for (ci, &ch) in chars.iter().enumerate() {
                        if matches!(ch, '\u{06E5}' | '\u{06E6}') {
                            if ci > 0 && matches!(chars[ci - 1], '\u{064F}' | '\u{0650}') {
                                scanned.push((ci - 1) as u32);
                            }
                            scanned.push(ci as u32);
                        }
                    }
                    scanned.sort_unstable();
                    scanned.dedup();
                    for (run_start, run_end) in coalesce_char_runs(&scanned) {
                        silah_spans.push(RewayahSilahSpan {
                            line_number: line.line_number,
                            word_id: word.id,
                            verse_key: word.verse_key,
                            position: word.position,
                            start_char: word_start.saturating_add(run_start),
                            end_char: word_start.saturating_add(run_end),
                            color_argb: silah_argb,
                        });
                    }
                }
            }
        }

        PageRewayahDiffs {
            page_number: layout.page_number,
            script: layout.script,
            rewayah: layout.rewayah,
            diff_background_argb: REWAYAH_DIFF_BACKGROUND_ARGB,
            silah_color_argb: silah_argb,
            word_diffs,
            silah_spans,
        }
    }
}

/// Returns the character length of `word_text` excluding any trailing inline verse-end marker
/// (`" ۝N"` or standalone `"۝N"`), matching `lineWordSpans.ts::wordEnd`.
fn whole_word_char_len_excluding_marker(word_text: &str) -> u32 {
    if let Some(marker_byte) = word_text.find('\u{06DD}') {
        let prefix = word_text[..marker_byte].trim_end();
        prefix.chars().count() as u32
    } else {
        word_text.chars().count() as u32
    }
}

fn coalesce_char_runs(sorted_indices: &[u32]) -> Vec<(u32, u32)> {
    let mut runs = Vec::new();
    let mut iter = sorted_indices.iter().copied();
    let Some(mut start) = iter.next() else {
        return runs;
    };
    let mut end = start.saturating_add(1);
    for idx in iter {
        if idx == end {
            end = end.saturating_add(1);
        } else {
            runs.push((start, end));
            start = idx;
            end = idx.saturating_add(1);
        }
    }
    runs.push((start, end));
    runs
}
