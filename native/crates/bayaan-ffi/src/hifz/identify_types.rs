//! Types of the "Which ayah?" search.

use bayaan_hifz::identify::{
    IDENTIFY_TIMEOUT_MS, IdentifyCandidate, IdentifyConfig, IdentifyStatus, IdentifySummary,
    IdentifyUpdate, IdentifyWordProgress,
};

use super::{FfiHifzRecitedAyah, FfiHifzVerseRef, FfiTilawaEngineVersion};

/// Configuration for `start_identify_session` ("Which Ayah?").
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiIdentifyConfig {
    pub hint_surah: Option<u16>,
    pub hint_ayah: Option<u16>,
    /// Listening timeout in ms (`0` uses default `20_000` ms).
    pub timeout_ms: u64,
    pub engine_version: FfiTilawaEngineVersion,
}

impl From<FfiIdentifyConfig> for IdentifyConfig {
    fn from(c: FfiIdentifyConfig) -> Self {
        Self {
            hint: match (c.hint_surah, c.hint_ayah) {
                (Some(s), Some(a)) => Some((s, a)),
                _ => None,
            },
            timeout_ms: if c.timeout_ms == 0 {
                IDENTIFY_TIMEOUT_MS
            } else {
                c.timeout_ms
            },
            engine_version: c.engine_version.into(),
        }
    }
}

/// Live status of a "Which Ayah?" session (`AyahIdentifyService.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiIdentifyStatus {
    Listening,
    Found,
    NotFound,
    Stopped,
}

impl From<IdentifyStatus> for FfiIdentifyStatus {
    fn from(s: IdentifyStatus) -> Self {
        match s {
            IdentifyStatus::Listening => Self::Listening,
            IdentifyStatus::Found => Self::Found,
            IdentifyStatus::NotFound => Self::NotFound,
            IdentifyStatus::Stopped => Self::Stopped,
        }
    }
}

/// Ranked `verse_candidate` emitted by `AyahIdentifyEngine`.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiIdentifyCandidate {
    pub surah: u16,
    pub ayah: u16,
    pub confidence: f32,
    pub matched_words: u16,
    pub total_words: u16,
    pub twins: Vec<FfiHifzVerseRef>,
}

impl From<IdentifyCandidate> for FfiIdentifyCandidate {
    fn from(c: IdentifyCandidate) -> Self {
        Self {
            surah: c.surah,
            ayah: c.ayah,
            confidence: c.confidence,
            matched_words: c.matched_words,
            total_words: c.total_words,
            twins: c.twins.into_iter().map(Into::into).collect(),
        }
    }
}

/// Live `word_progress` cursor emitted by Identify / Practice engines.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiIdentifyWordProgress {
    pub surah: u16,
    pub ayah: u16,
    pub word_index: u16,
    pub total_words: u16,
    pub matched_indices: Vec<u16>,
}

impl From<IdentifyWordProgress> for FfiIdentifyWordProgress {
    fn from(wp: IdentifyWordProgress) -> Self {
        Self {
            surah: wp.surah,
            ayah: wp.ayah,
            word_index: wp.word_index,
            total_words: wp.total_words,
            matched_indices: wp.matched_indices,
        }
    }
}

/// Incremental output of `identify_feed_ctc_logits_le`.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiIdentifyUpdate {
    pub status: FfiIdentifyStatus,
    pub verse_candidates: Vec<FfiIdentifyCandidate>,
    pub word_progress: Option<FfiIdentifyWordProgress>,
    pub matched: Option<FfiHifzVerseRef>,
    pub current: Option<FfiHifzVerseRef>,
    pub twins: Vec<FfiHifzVerseRef>,
    pub elapsed_ms: u64,
}

impl From<IdentifyUpdate> for FfiIdentifyUpdate {
    fn from(u: IdentifyUpdate) -> Self {
        Self {
            status: u.status.into(),
            verse_candidates: u.verse_candidates.into_iter().map(Into::into).collect(),
            word_progress: u.word_progress.map(Into::into),
            matched: u.matched.map(Into::into),
            current: u.current.map(Into::into),
            twins: u.twins.into_iter().map(Into::into).collect(),
            elapsed_ms: u.elapsed_ms,
        }
    }
}

/// Final summary returned by `finish_identify_session`.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiIdentifySummary {
    pub status: FfiIdentifyStatus,
    pub matched: Option<FfiHifzVerseRef>,
    pub current: Option<FfiHifzVerseRef>,
    pub twins: Vec<FfiHifzVerseRef>,
    pub candidates: Vec<FfiIdentifyCandidate>,
    pub recited_ayat: Vec<FfiHifzRecitedAyah>,
    pub time_to_match_ms: Option<u64>,
    pub listened_ms: u64,
    pub engine_version: FfiTilawaEngineVersion,
}

impl From<IdentifySummary> for FfiIdentifySummary {
    fn from(s: IdentifySummary) -> Self {
        Self {
            status: s.status.into(),
            matched: s.matched.map(Into::into),
            current: s.current.map(Into::into),
            twins: s.twins.into_iter().map(Into::into).collect(),
            candidates: s.candidates.into_iter().map(Into::into).collect(),
            recited_ayat: s.recited_ayat.into_iter().map(Into::into).collect(),
            time_to_match_ms: s.time_to_match_ms,
            listened_ms: s.listened_ms,
            engine_version: s.engine_version.into(),
        }
    }
}
