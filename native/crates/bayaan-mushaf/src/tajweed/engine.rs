//! `TajweedEngine`: QPC data with algorithmic fallback, per word, verse and line.

use std::collections::HashMap;
use std::fs;
use std::path::Path;

use bayaan_models::{BayaanError, BayaanResult, MushafLine, MushafLineType, RewayahId, VerseKey};
use bayaan_quran::{
    dk_to_qpc_tajweed_positions, is_tajweed_allowed_for_rewayah, qul_to_dk_positions,
};

use super::{
    QpcTajweedWord, RawQpcTajweedWord, TajweedConfig, TajweedSpan, align_word_tajweed,
    analyze_text_tajweed, is_standalone_non_word_marker, parse_qpc_tajweed_markup,
    split_whitespace_with_offsets,
};

/// Stateful Tajweed engine supporting both exact QPC JSON alignment (production
/// Bayaan Hafs parity) and zero-asset pure-Rust algorithmic fallback.
#[derive(Debug, Clone, Default)]
pub struct TajweedEngine {
    /// Verse-indexed QPC Tajweed words (`VerseKey -> Vec<QpcTajweedWord>`).
    qpc_by_verse: HashMap<VerseKey, Vec<QpcTajweedWord>>,
}

impl TajweedEngine {
    /// Creates an algorithmic-only engine (zero external assets required).
    pub fn new_algorithmic() -> Self {
        Self::default()
    }

    /// Parses a Bayaan `QPC Hafs Tajweed 2.json` payload into an indexed engine.
    pub fn from_qpc_json_str(json: &str) -> BayaanResult<Self> {
        let raw_map: HashMap<String, RawQpcTajweedWord> =
            serde_json::from_str(json).map_err(|err| BayaanError::SerializationError {
                message: format!("failed to parse QPC tajweed JSON: {err}"),
            })?;

        let mut qpc_by_verse: HashMap<VerseKey, Vec<QpcTajweedWord>> = HashMap::new();
        for raw in raw_map.into_values() {
            let mut parts = raw.location.split(':');
            let (Some(s_str), Some(a_str), Some(p_str)) =
                (parts.next(), parts.next(), parts.next())
            else {
                continue;
            };
            let (Ok(surah), Ok(ayah), Ok(pos)) = (
                s_str.parse::<u16>(),
                a_str.parse::<u16>(),
                p_str.parse::<u16>(),
            ) else {
                continue;
            };
            let Ok(verse_key) = VerseKey::new(surah, ayah) else {
                continue;
            };
            let segments = parse_qpc_tajweed_markup(&raw.text);
            qpc_by_verse
                .entry(verse_key)
                .or_default()
                .push(QpcTajweedWord {
                    word_index: raw.word_index,
                    location: raw.location,
                    position_in_verse: pos,
                    segments,
                });
        }

        for words in qpc_by_verse.values_mut() {
            words.sort_by_key(|w| w.word_index);
        }

        Ok(Self { qpc_by_verse })
    }

    /// Loads `QPC Hafs Tajweed 2.json` from disk.
    pub fn from_qpc_json_file(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let path_ref = path.as_ref();
        let text = fs::read_to_string(path_ref).map_err(|err| BayaanError::IoError {
            message: format!(
                "failed to read QPC tajweed file '{}': {err}",
                path_ref.display()
            ),
        })?;
        Self::from_qpc_json_str(&text)
    }

    /// Returns true if QPC Tajweed data has been loaded.
    pub fn has_qpc_data(&self) -> bool {
        !self.qpc_by_verse.is_empty()
    }

    /// Returns the number of verses loaded from QPC Tajweed JSON.
    pub fn loaded_verse_count(&self) -> usize {
        self.qpc_by_verse.len()
    }

    /// Analyzes a single word with optional verse coordinate context.
    ///
    /// Uses exact QPC alignment when QPC data is loaded for `(verse_key, dk_position)`,
    /// otherwise falls back seamlessly to [`analyze_text_tajweed`].
    pub fn analyze_word(
        &self,
        verse_key: VerseKey,
        dk_position: u16,
        word_text: &str,
        config: &TajweedConfig,
    ) -> Vec<TajweedSpan> {
        self.analyze_word_positions(verse_key, &[dk_position], word_text, config)
    }

    /// Analyzes a single word text spanning one or more 1-based Digital Khatt slots (for example,
    /// compound WBW words `بَعْدَ مَا` in `2:181`, `8:6`, and `13:37` mapped via
    /// [`bayaan_quran::qul_to_dk_positions`]).
    ///
    /// Uses exact QPC alignment when QPC data is loaded for `verse_key`, otherwise falls back
    /// seamlessly to [`analyze_text_tajweed`].
    pub fn analyze_word_positions(
        &self,
        verse_key: VerseKey,
        dk_positions: &[u16],
        word_text: &str,
        config: &TajweedConfig,
    ) -> Vec<TajweedSpan> {
        if !config.enabled || word_text.is_empty() {
            return Vec::new();
        }

        if let Some(verse_words) = self.qpc_by_verse.get(&verse_key) {
            let mut merged_segments = Vec::new();
            for &dk_position in dk_positions {
                for qpc_pos in dk_to_qpc_tajweed_positions(verse_key, dk_position) {
                    if let Some(tw) = verse_words.iter().find(|w| w.position_in_verse == qpc_pos) {
                        merged_segments.extend(tw.segments.iter().cloned());
                    }
                }
            }
            if !merged_segments.is_empty() {
                return align_word_tajweed(word_text, &merged_segments, config);
            }
        }

        analyze_text_tajweed(word_text, config)
    }

    /// Analyzes a single verse string using exact QPC word-position alignment when QPC data is
    /// loaded for `verse_key`, preserving exact byte and Unicode scalar (`char`) offsets across
    /// arbitrary whitespace and skipping standalone waqf / Rub el-Hizb / ayah-number marker
    /// tokens so they do not shift QPC word positions.
    ///
    /// Handles both 4-token (`سَلَٰمٌ عَلَىٰٓ إِلْ يَاسِينَ`) and unsplit 3-token
    /// (`سَلَٰمٌ عَلَىٰٓ إِلْيَاسِينَ`) forms of `37:130` via [`dk_to_qpc_tajweed_positions`],
    /// as well as spaced and unsplit forms of `2:181`, `8:6`, and `13:37`.
    ///
    /// Falls back to full-text [`analyze_text_tajweed`] when QPC data is unavailable for
    /// `verse_key`.
    pub fn analyze_verse_text(
        &self,
        verse_key: VerseKey,
        text: &str,
        config: &TajweedConfig,
    ) -> Vec<TajweedSpan> {
        if !config.enabled || text.is_empty() {
            return Vec::new();
        }
        let Some(verse_words) = self.qpc_by_verse.get(&verse_key) else {
            return analyze_text_tajweed(text, config);
        };

        let word_tokens: Vec<(usize, usize, &str)> = split_whitespace_with_offsets(text)
            .into_iter()
            .filter(|&(_, _, token)| !is_standalone_non_word_marker(token))
            .collect();
        let max_qpc_content_pos = verse_words
            .iter()
            .filter(|w| {
                !w.segments
                    .iter()
                    .all(|seg| is_standalone_non_word_marker(&seg.text))
            })
            .map(|w| w.position_in_verse)
            .max()
            .unwrap_or(0);
        // When whitespace-delimited tokens equal QPC's split word count (e.g. 4-token `37:130`
        // `سَلَٰمٌ عَلَىٰٓ إِلْ يَاسِينَ` or `2:181`/`8:6`/`13:37` with spaced `بَعْدَ مَا`), look
        // up each QPC word 1:1. When a single compound word arrives unsplit (one fewer token than
        // QPC's content count, e.g. 3-token `37:130` `سَلَٰمٌ عَلَىٰٓ إِلْيَاسِينَ`), map through
        // `qul_to_dk_positions` + `dk_to_qpc_tajweed_positions` so QPC segments stay aligned.
        let use_position_map = word_tokens.len() + 1 == usize::from(max_qpc_content_pos);

        let mut combined = Vec::new();
        for (idx, (token_start_byte, token_start_char, token)) in
            word_tokens.into_iter().enumerate()
        {
            let word_position = (idx as u16).saturating_add(1);
            let mut merged_segments = Vec::new();
            if use_position_map {
                for dk_pos in qul_to_dk_positions(verse_key, word_position) {
                    for qpc_pos in dk_to_qpc_tajweed_positions(verse_key, dk_pos) {
                        if let Some(tw) =
                            verse_words.iter().find(|w| w.position_in_verse == qpc_pos)
                        {
                            merged_segments.extend(tw.segments.iter().cloned());
                        }
                    }
                }
            } else if let Some(tw) = verse_words
                .iter()
                .find(|w| w.position_in_verse == word_position)
            {
                merged_segments.extend(tw.segments.iter().cloned());
            }
            let spans = if !merged_segments.is_empty() {
                align_word_tajweed(token, &merged_segments, config)
            } else {
                analyze_text_tajweed(token, config)
            };
            for mut sp in spans {
                sp.start_byte += token_start_byte;
                sp.end_byte += token_start_byte;
                sp.start_char += token_start_char;
                sp.end_char += token_start_char;
                combined.push(sp);
            }
        }
        combined
    }

    /// Computes Tajweed spans for a complete [`MushafLine`] strictly enforcing `origin/develop`'s
    /// **Hafs-only Tajweed gating** (`RewayahId::Hafs` required; returns empty for all non-Hafs rewayat).
    pub fn analyze_line_for_rewayah(
        &self,
        line: &MushafLine,
        rewayah: RewayahId,
        config: &TajweedConfig,
    ) -> Vec<TajweedSpan> {
        if !config.enabled || !is_tajweed_allowed_for_rewayah(rewayah) {
            return Vec::new();
        }
        self.analyze_line(line, config)
    }

    /// Computes Tajweed spans for a complete [`MushafLine`] (character/byte offsets
    /// match the space-joined line text from `shaper::shape_mushaf_line`).
    pub fn analyze_line(&self, line: &MushafLine, config: &TajweedConfig) -> Vec<TajweedSpan> {
        if !config.enabled {
            return Vec::new();
        }
        match line.line_type {
            // Only ayah lines carry word slots (`getLineWordSpans`), so a page's surah-opening
            // basmala stays in the text colour.
            MushafLineType::SurahName | MushafLineType::Basmallah => Vec::new(),
            MushafLineType::Ayah => {
                if self.has_qpc_data() {
                    let mut out = Vec::new();
                    let mut byte_off = 0usize;
                    let mut char_off = 0usize;
                    for word in &line.words {
                        if !word.is_ayah_end {
                            let spans = self.analyze_word(
                                word.verse_key,
                                word.position,
                                &word.text,
                                config,
                            );
                            for mut sp in spans {
                                sp.start_byte += byte_off;
                                sp.end_byte += byte_off;
                                sp.start_char += char_off;
                                sp.end_char += char_off;
                                out.push(sp);
                            }
                        }
                        byte_off += word.text.len() + 1;
                        char_off += word.text.chars().count() + 1;
                    }
                    out
                } else {
                    let mut line_text = String::new();
                    for (idx, word) in line.words.iter().enumerate() {
                        if idx > 0 {
                            line_text.push(' ');
                        }
                        line_text.push_str(&word.text);
                    }
                    analyze_text_tajweed(&line_text, config)
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Allah & Rabb Name Highlighting (exact port of AllahNameHighlightService.ts)
// ---------------------------------------------------------------------------
