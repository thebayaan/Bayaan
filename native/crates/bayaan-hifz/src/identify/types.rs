//! What a "Which Ayah?" session is configured with and reports.

use super::*;

/// Tilawa engine version selector (`FFI_SPEC.md` §3.4 — `'v1'` default, `'v0'` optional compat).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum TilawaEngineVersion {
    /// Tilawa 2.1 (`tilawa-v2-full-c16-l128-int8-1.onnx` + `ref-v3.json`, 38-class CTC).
    #[default]
    V1,
    /// Legacy Tilawa 0.4 compatibility tag (`zipformer_a0w_ep1_a05.int8.onnx`).
    V0,
}

/// Configuration for starting an [`AyahIdentifyEngine`] session.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct IdentifyConfig {
    /// Optional `(surah, ayah)` search bias (e.g. currently open Mushaf page).
    pub hint: Option<(u16, u16)>,
    /// Listening timeout in ms when nothing is placed (defaults to [`IDENTIFY_TIMEOUT_MS`]).
    pub timeout_ms: u64,
    /// Tilawa engine contract version (`V1` default).
    pub engine_version: TilawaEngineVersion,
}

impl Default for IdentifyConfig {
    fn default() -> Self {
        Self {
            hint: None,
            timeout_ms: IDENTIFY_TIMEOUT_MS,
            engine_version: TilawaEngineVersion::V1,
        }
    }
}

/// Live status of a "Which Ayah?" session (`AyahIdentifyService.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IdentifyStatus {
    Listening,
    Found,
    NotFound,
    Stopped,
}

/// One ranked candidate emitted in `verse_candidate` (`AyahIdentifyService.ts`).
#[derive(Debug, Clone, PartialEq)]
pub struct IdentifyCandidate {
    pub surah: u16,
    pub ayah: u16,
    pub confidence: f32,
    pub matched_words: u16,
    pub total_words: u16,
    /// Other ayahs in Mushaf order with identical wording (`identicalAyatOf`).
    pub twins: Vec<(u16, u16)>,
}

/// Word-level progress emitted once an ayah is placed (`word_progress` event parity).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct IdentifyWordProgress {
    pub surah: u16,
    pub ayah: u16,
    /// 0-based word index within `(surah, ayah)`.
    pub word_index: u16,
    pub total_words: u16,
    /// 0-based indices of words matched so far in `(surah, ayah)`.
    pub matched_indices: Vec<u16>,
}

/// Incremental output of [`AyahIdentifyEngine::push_ctc_logits`].
#[derive(Debug, Clone, PartialEq)]
pub struct IdentifyUpdate {
    pub status: IdentifyStatus,
    pub verse_candidates: Vec<IdentifyCandidate>,
    pub word_progress: Option<IdentifyWordProgress>,
    /// First locked ayah (`AyahIdentifyState.match`).
    pub matched: Option<(u16, u16)>,
    /// Currently tracked ayah as the reader continues reciting (`AyahIdentifyState.current`).
    pub current: Option<(u16, u16)>,
    /// Identical-wording twins for `current` (or `matched`).
    pub twins: Vec<(u16, u16)>,
    pub elapsed_ms: u64,
}

/// Final summary returned by [`AyahIdentifyEngine::finish`].
#[derive(Debug, Clone, PartialEq)]
pub struct IdentifySummary {
    pub status: IdentifyStatus,
    pub matched: Option<(u16, u16)>,
    pub current: Option<(u16, u16)>,
    pub twins: Vec<(u16, u16)>,
    pub candidates: Vec<IdentifyCandidate>,
    pub recited_ayat: Vec<(u16, u16, f32)>,
    pub time_to_match_ms: Option<u64>,
    pub listened_ms: u64,
    pub engine_version: TilawaEngineVersion,
}
