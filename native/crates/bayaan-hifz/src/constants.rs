//! Bundled Tilawa & `secondLook` JSON configuration loaders:
//! - [`AlternativesTable`] (`secondLook/alternatives.json`, 1,364,715 B)
//! - [`V1Constants`] (`v1/constants.json`)
//! - [`FollowerConstants`] (`followerConstants.npl.json`)
//!
//! # Licensing Notice (Quran-Lab NPL-1.2)
//! Constants loaded from `followerConstants.npl.json` were tuned on the output of the
//! Quran-Lab follower model (`zipformer_a0w`) and remain subject to **Quran-Lab NPL-1.2**
//! (`licenses/NPL-1.2.txt`): free to use, never behind a payment, derivatives stay NPL-1.2,
//! and any mirror must serve `licenses/NPL-1.2.txt` alongside the files. Keep tuned follower
//! constants separated from application code and loaded dynamically from the bundled asset.

use serde::{Deserialize, Serialize};

use crate::reference::JUDGE_ALPHABET;

/// Canonical NPL-1.2 license notice preserved from `followerConstants.npl.json`.
pub const FOLLOWER_CONSTANTS_NPL_NOTICE: &str = "Quran-Lab NPL-1.2, full text in licenses/NPL-1.2.txt. Every number here was tuned on the output of the follower model (zipformer_a0w), so this file is a Derivative of it and is not under the app's licence. Keep such numbers here, apart from the app's own code.";

/// Pinned SHA-256 of `licenses/NPL-1.2.txt` (7,041 B) from `origin/develop`.
pub const NPL_1_2_LICENSE_SHA256: &str =
    "77526bdbfac94132e5114c3a34492c33f915e4b7f310f00b9995500d3610cab5";

/// Pinned SHA-256 of `licenses/quran-asr-small-MIT.txt` (1,062 B) from `origin/develop`.
pub const QURAN_ASR_SMALL_MIT_LICENSE_SHA256: &str =
    "3a9d79091d3c680c22dfa9af3dc8dfa12e62f6f9eb94bad36361393453a5583c";

/// Pinned byte size of `secondLook/alternatives.json` from `origin/develop`.
pub const ALTERNATIVES_JSON_BYTES: usize = 1_364_715;

/// Pinned SHA-256 of `secondLook/alternatives.json` from `origin/develop`.
pub const ALTERNATIVES_JSON_SHA256: &str =
    "4e2f0c1eca713ee68db0a2acb7fbb59061e0a7ac951a58d90a84978c52051efa";

// ── secondLook/alternatives.json ────────────────────────────────────────────

#[derive(Deserialize)]
struct RawAlternativesTable {
    letters: String,
    lists: String,
    ayat: Vec<String>,
}

/// Compact in-memory lookup table of mutashabih word alternatives (`secondLook/alternatives.json`).
///
/// Mirrors `develop-ref/services/recitation/secondLook/alternatives.ts`:
/// - `letters`: space-separated judge-alphabet strings
/// - `lists`: semicolon-separated lists of comma-separated base-36 indices into `letters`
/// - `ayat`: 114 surah rows; each row is semicolon-separated ayahs of comma-separated
///   1-based base-36 indices into `lists` (empty cell = no alternatives)
#[derive(Debug, Default, Clone)]
pub struct AlternativesTable {
    letters: Vec<String>,
    letter_tokens: Vec<Vec<u8>>,
    /// Flattened lists of indices into `letters` / `letter_tokens`.
    list_items: Vec<u32>,
    /// Per list `(start, len)` into `list_items`.
    list_spans: Vec<(u32, u16)>,
    /// Per surah `(first_ayah_idx, ayah_count)` into `ayah_word_spans`.
    surah_spans: Vec<(u32, u16)>,
    /// Per ayah `(first_word_idx, word_count)` into `word_list_ids`.
    ayah_word_spans: Vec<(u32, u16)>,
    /// Per word 1-based index into `list_spans` (`0` = no alternatives).
    word_list_ids: Vec<u32>,
}

fn encode_judge_letters(text: &str) -> Vec<u8> {
    text.chars()
        .filter_map(|c| {
            JUDGE_ALPHABET
                .chars()
                .position(|a| a == c)
                .and_then(|i| u8::try_from(i + 1).ok())
        })
        .collect()
}

impl AlternativesTable {
    /// Parses `secondLook/alternatives.json` into a compact flat-arena table.
    ///
    /// # Errors
    /// Returns a JSON deserialization error if the payload is malformed.
    pub fn from_json(json: &str) -> Result<Self, serde_json::Error> {
        let raw: RawAlternativesTable = serde_json::from_str(json)?;
        let letters: Vec<String> = if raw.letters.is_empty() {
            Vec::new()
        } else {
            raw.letters.split(' ').map(str::to_owned).collect()
        };
        let letter_tokens: Vec<Vec<u8>> = letters.iter().map(|s| encode_judge_letters(s)).collect();

        let mut list_items = Vec::new();
        let mut list_spans = Vec::new();
        if !raw.lists.is_empty() {
            for list_str in raw.lists.split(';') {
                let start = u32::try_from(list_items.len()).unwrap_or(u32::MAX);
                let mut len = 0u16;
                for item in list_str.split(',') {
                    if !item.is_empty()
                        && let Ok(id) = u32::from_str_radix(item, 36)
                        && (id as usize) < letters.len()
                    {
                        list_items.push(id);
                        len = len.saturating_add(1);
                    }
                }
                list_spans.push((start, len));
            }
        }

        let mut surah_spans = Vec::with_capacity(raw.ayat.len());
        let mut ayah_word_spans = Vec::with_capacity(6_236);
        let mut word_list_ids = Vec::with_capacity(78_000);

        for surah_row in &raw.ayat {
            let first_ayah = u32::try_from(ayah_word_spans.len()).unwrap_or(u32::MAX);
            let mut ayah_count = 0u16;
            if !surah_row.is_empty() {
                for ayah_str in surah_row.split(';') {
                    let first_word = u32::try_from(word_list_ids.len()).unwrap_or(u32::MAX);
                    let mut word_count = 0u16;
                    for cell in ayah_str.split(',') {
                        let list_id = if cell.is_empty() {
                            0
                        } else {
                            u32::from_str_radix(cell, 36).unwrap_or(0)
                        };
                        word_list_ids.push(list_id);
                        word_count = word_count.saturating_add(1);
                    }
                    ayah_word_spans.push((first_word, word_count));
                    ayah_count = ayah_count.saturating_add(1);
                }
            }
            surah_spans.push((first_ayah, ayah_count));
        }

        list_items.shrink_to_fit();
        list_spans.shrink_to_fit();
        ayah_word_spans.shrink_to_fit();
        word_list_ids.shrink_to_fit();

        Ok(Self {
            letters,
            letter_tokens,
            list_items,
            list_spans,
            surah_spans,
            ayah_word_spans,
            word_list_ids,
        })
    }

    /// Reads and parses `secondLook/alternatives.json` from a filesystem path.
    ///
    /// # Errors
    /// Returns a descriptive error string on I/O or JSON failure.
    pub fn from_path(path: &str) -> Result<Self, String> {
        let json = std::fs::read_to_string(path)
            .map_err(|e| format!("failed to read alternatives.json at '{path}': {e}"))?;
        Self::from_json(&json).map_err(|e| format!("invalid alternatives.json: {e}"))
    }

    /// Whether any alternatives were loaded.
    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.surah_spans.is_empty()
    }

    /// Total word slots indexed in the table (77,430 on the full Hafs table).
    #[must_use]
    pub fn word_slot_count(&self) -> usize {
        self.word_list_ids.len()
    }

    fn list_slice(&self, surah: u16, ayah: u16, word: usize) -> &[u32] {
        if surah == 0 || ayah == 0 {
            return &[];
        }
        let Some(&(first_ayah, ayah_count)) = self.surah_spans.get(usize::from(surah - 1)) else {
            return &[];
        };
        if usize::from(ayah - 1) >= usize::from(ayah_count) {
            return &[];
        }
        let Some(&(first_word, word_count)) = self
            .ayah_word_spans
            .get(first_ayah as usize + usize::from(ayah - 1))
        else {
            return &[];
        };
        if word >= usize::from(word_count) {
            return &[];
        }
        let Some(&list_id) = self.word_list_ids.get(first_word as usize + word) else {
            return &[];
        };
        if list_id == 0 {
            return &[];
        }
        let Some(&(start, len)) = self.list_spans.get((list_id - 1) as usize) else {
            return &[];
        };
        self.list_items
            .get(start as usize..start as usize + usize::from(len))
            .unwrap_or(&[])
    }

    /// Returns the mutashabih alternatives of `(surah, ayah, word)` (`surah`/`ayah` 1-based,
    /// `word` 0-based) as judge-alphabet letter strings, matching `alternatives.ts::alternativesOf`.
    #[must_use]
    pub fn alternatives_of(&self, surah: u16, ayah: u16, word: usize) -> Vec<&str> {
        self.list_slice(surah, ayah, word)
            .iter()
            .filter_map(|&id| self.letters.get(id as usize).map(String::as_str))
            .collect()
    }

    /// Returns `(text, token_ids)` pairs for every mutashabih alternative of `(surah, ayah, word)`.
    #[must_use]
    pub fn alternative_entries_of(&self, surah: u16, ayah: u16, word: usize) -> Vec<(&str, &[u8])> {
        self.list_slice(surah, ayah, word)
            .iter()
            .filter_map(|&id| {
                let text = self.letters.get(id as usize)?.as_str();
                let toks = self.letter_tokens.get(id as usize)?.as_slice();
                (!toks.is_empty()).then_some((text, toks))
            })
            .collect()
    }
}

// ── v1/constants.json ───────────────────────────────────────────────────────

/// Constants for Tilawa `'v1'` added-word verification (`v1/constants.json`).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct V1AddedConstants {
    pub keep_gain: f64,
    pub repeat_slack: f64,
    pub context_words: usize,
}

impl Default for V1AddedConstants {
    fn default() -> Self {
        Self {
            keep_gain: 10.0,
            repeat_slack: 5.0,
            context_words: 2,
        }
    }
}

/// Constants for Tilawa `'v1'` skipped-passage verification (`v1/constants.json`).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct V1SkippedConstants {
    pub keep_gain: f64,
    pub before_seconds: f64,
    pub after_seconds: f64,
    pub words_ahead: usize,
    pub max_ayat: usize,
    pub context_words: usize,
}

impl Default for V1SkippedConstants {
    fn default() -> Self {
        Self {
            keep_gain: 15.0,
            before_seconds: 1.0,
            after_seconds: 4.0,
            words_ahead: 4,
            max_ayat: 3,
            context_words: 2,
        }
    }
}

/// Restart-correction rule switch (`v1/constants.json`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct V1RestartConstants {
    pub on: bool,
}

impl Default for V1RestartConstants {
    fn default() -> Self {
        Self { on: true }
    }
}

/// First-word basmala wait rule (`v1/constants.json`).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct V1FirstWordConstants {
    pub wait_seconds: f64,
}

impl Default for V1FirstWordConstants {
    fn default() -> Self {
        Self { wait_seconds: 8.0 }
    }
}

/// Tilawa `'v1'` mark-checking constants loaded from `v1/constants.json`.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct V1Constants {
    #[serde(default)]
    pub about: String,
    #[serde(default)]
    pub added: V1AddedConstants,
    #[serde(default)]
    pub skipped: V1SkippedConstants,
    #[serde(default)]
    pub restart: V1RestartConstants,
    #[serde(default)]
    pub first_word: V1FirstWordConstants,
}

impl V1Constants {
    /// Parses `v1/constants.json`.
    ///
    /// # Errors
    /// Returns a JSON deserialization error if malformed.
    pub fn from_json(json: &str) -> Result<Self, serde_json::Error> {
        serde_json::from_str(json)
    }
}

// ── followerConstants.npl.json (Quran-Lab NPL-1.2) ──────────────────────────

/// Word-mark confirmation & confusion constants (Quran-Lab NPL-1.2).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MarksConstants {
    pub confirm_ms: u64,
    pub next_ok_window_ms: u64,
    pub next_ok_words: usize,
    pub skip_fits_gop: f64,
    pub wrong_fits_gop: f64,
    pub first_skip_heard: f64,
    pub confused_neighbours: usize,
    pub neighbour_span: usize,
    pub neighbour_window_ms: u64,
    pub realign_words: usize,
    pub realign_ayat: usize,
    pub after_skip_words: usize,
}

impl Default for MarksConstants {
    fn default() -> Self {
        Self {
            confirm_ms: 500,
            next_ok_window_ms: 3_000,
            next_ok_words: 2,
            skip_fits_gop: -5.0,
            wrong_fits_gop: -1.0,
            first_skip_heard: 0.1,
            confused_neighbours: 3,
            neighbour_span: 3,
            neighbour_window_ms: 2_000,
            realign_words: 11,
            realign_ayat: 3,
            after_skip_words: 3,
        }
    }
}

/// Follower engine tuning constants (Quran-Lab NPL-1.2).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FollowerEngineConstants {
    pub commit_dwell: u32,
    pub cut_at_jump: u32,
}

impl Default for FollowerEngineConstants {
    fn default() -> Self {
        Self {
            commit_dwell: 2,
            cut_at_jump: 10_000,
        }
    }
}

/// Junction-check constants (Quran-Lab NPL-1.2).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JunctionConstants {
    pub llr_missing: f64,
    pub fit_next: f64,
    pub fit_late: f64,
    pub look_back_frames: usize,
    pub anchor_tokens: usize,
    pub wait_frames: usize,
    pub look_back_words: usize,
}

impl Default for JunctionConstants {
    fn default() -> Self {
        Self {
            llr_missing: -7.0,
            fit_next: -4.0,
            fit_late: -20.0,
            look_back_frames: 75,
            anchor_tokens: 3,
            wait_frames: 12,
            look_back_words: 3,
        }
    }
}

/// Gap-report constants (Quran-Lab NPL-1.2).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GapReportConstants {
    pub run_cost: f64,
    pub look_ahead: usize,
    pub max_region: usize,
}

impl Default for GapReportConstants {
    fn default() -> Self {
        Self {
            run_cost: 0.05,
            look_ahead: 8,
            max_region: 200,
        }
    }
}

/// Added-word detection constants (Quran-Lab NPL-1.2).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AddedWordConstants {
    pub min_sounds: usize,
    pub fit: f64,
    pub fit_last: f64,
    pub no_gap: f64,
    pub loose_from: usize,
    pub nasal_from: usize,
    pub short_run: usize,
    pub back_short: usize,
    pub ahead_short: usize,
    pub back: usize,
    pub ahead: usize,
    pub tol_short: f64,
    pub tol_mid: f64,
    pub mid_run: usize,
    pub tol_long: f64,
    pub two_parts_from: usize,
    #[serde(default)]
    pub not_text_phrases: Vec<String>,
}

impl Default for AddedWordConstants {
    fn default() -> Self {
        Self {
            min_sounds: 3,
            fit: 0.15,
            fit_last: 0.4,
            no_gap: -2.0,
            loose_from: 5,
            nasal_from: 4,
            short_run: 5,
            back_short: 4,
            ahead_short: 2,
            back: 12,
            ahead: 12,
            tol_short: 0.3,
            tol_mid: 1.0,
            mid_run: 12,
            tol_long: 0.3,
            two_parts_from: 10,
            not_text_phrases: Vec::new(),
        }
    }
}

/// Second-judge slicing & wake constants (Quran-Lab NPL-1.2).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SecondJudgeConstants {
    pub alt_margin: f64,
    #[serde(default)]
    pub wake_step1: Vec<String>,
    #[serde(default)]
    pub wake_step2: Vec<String>,
    pub wake_ok_gop: f64,
    pub wake_ok_no_gop: bool,
    pub hold_seconds: f64,
    pub tracker_lag_seconds: f64,
    pub cursor_lag_seconds: f64,
    pub after_previous_seconds: f64,
    pub no_previous_seconds: f64,
    pub min_slice_seconds: f64,
    pub fallback_seconds: f64,
}

impl Default for SecondJudgeConstants {
    fn default() -> Self {
        Self {
            alt_margin: 3.0,
            wake_step1: vec!["wrong".to_owned(), "skipped".to_owned()],
            wake_step2: vec!["unsure".to_owned()],
            wake_ok_gop: -1.5,
            wake_ok_no_gop: true,
            hold_seconds: 0.48,
            tracker_lag_seconds: 0.23,
            cursor_lag_seconds: 1.5,
            after_previous_seconds: 0.3,
            no_previous_seconds: 1.0,
            min_slice_seconds: 1.5,
            fallback_seconds: 3.0,
        }
    }
}

/// Cancel-step & Pass-2 padded-look constants (`followerConstants.npl.json` -> `cancel`).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CancelConstants {
    pub keep_first_per_letter: f64,
    pub keep_gap: f64,
    pub margin_seconds: f64,
    pub silence_seconds: f64,
    pub min_cut_seconds: f64,
}

impl Default for CancelConstants {
    fn default() -> Self {
        Self {
            keep_first_per_letter: -6.0,
            keep_gap: -3.34,
            margin_seconds: 0.3,
            silence_seconds: 1.0,
            min_cut_seconds: 0.2,
        }
    }
}

/// Follower constants loaded from `followerConstants.npl.json` (preserving NPL-1.2 license notice).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FollowerConstants {
    /// Preserved Quran-Lab NPL-1.2 license string from `followerConstants.npl.json`.
    #[serde(default = "default_npl_license")]
    pub license: String,
    #[serde(default)]
    pub about: String,
    #[serde(default)]
    pub marks: MarksConstants,
    #[serde(default)]
    pub engine: FollowerEngineConstants,
    #[serde(default)]
    pub junction: JunctionConstants,
    #[serde(default)]
    pub gap_report: GapReportConstants,
    #[serde(default)]
    pub added_word: AddedWordConstants,
    #[serde(default)]
    pub second_judge: SecondJudgeConstants,
    #[serde(default)]
    pub cancel: CancelConstants,
}

fn default_npl_license() -> String {
    FOLLOWER_CONSTANTS_NPL_NOTICE.to_owned()
}

impl Default for FollowerConstants {
    fn default() -> Self {
        Self {
            license: default_npl_license(),
            about: String::new(),
            marks: MarksConstants::default(),
            engine: FollowerEngineConstants::default(),
            junction: JunctionConstants::default(),
            gap_report: GapReportConstants::default(),
            added_word: AddedWordConstants::default(),
            second_judge: SecondJudgeConstants::default(),
            cancel: CancelConstants::default(),
        }
    }
}

impl FollowerConstants {
    /// Parses `followerConstants.npl.json`, preserving its NPL-1.2 license notice.
    ///
    /// # Errors
    /// Returns a JSON deserialization error if malformed.
    pub fn from_json(json: &str) -> Result<Self, serde_json::Error> {
        serde_json::from_str(json)
    }

    /// Returns `true` when the NPL-1.2 license attribution notice is intact.
    #[must_use]
    pub fn has_npl_license_notice(&self) -> bool {
        self.license.contains("NPL-1.2")
    }
}
