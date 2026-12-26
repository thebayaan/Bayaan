//! Types of ayah practice.

use bayaan_hifz::practice::{
    PRACTICE_TIMEOUT_MS, PracticeCorrectionFlag, PracticeCorrectionKind, PracticeCorrectionSource,
    PracticeMode, PracticeOutcome, PracticeStopReason, PracticeSummary, PracticeTarget,
    PracticeUpdate,
};

use super::{
    FfiHifzRecitedAyah, FfiHifzVerseRef, FfiHifzWordState, FfiIdentifyWordProgress,
    FfiTilawaEngineVersion,
};

/// Practice mode (`PracticeTarget['mode']`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, uniffi::Enum)]
pub enum FfiPracticeMode {
    #[default]
    Correction,
    Tracking,
}

impl From<FfiPracticeMode> for PracticeMode {
    fn from(m: FfiPracticeMode) -> Self {
        match m {
            FfiPracticeMode::Correction => Self::Correction,
            FfiPracticeMode::Tracking => Self::Tracking,
        }
    }
}

/// Final verdict of a practice take (`practice/types.ts::PracticeOutcome`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiPracticeOutcome {
    Clean,
    Flagged,
    Partial,
    Other,
    Nothing,
}

impl From<PracticeOutcome> for FfiPracticeOutcome {
    fn from(o: PracticeOutcome) -> Self {
        match o {
            PracticeOutcome::Clean => Self::Clean,
            PracticeOutcome::Flagged => Self::Flagged,
            PracticeOutcome::Partial => Self::Partial,
            PracticeOutcome::Other => Self::Other,
            PracticeOutcome::Nothing => Self::Nothing,
        }
    }
}

/// Reason a practice take should automatically stop (`PracticeService.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiPracticeStopReason {
    NotFound,
    Completed,
    User,
}

impl From<PracticeStopReason> for FfiPracticeStopReason {
    fn from(r: PracticeStopReason) -> Self {
        match r {
            PracticeStopReason::NotFound => Self::NotFound,
            PracticeStopReason::Completed => Self::Completed,
            PracticeStopReason::User => Self::User,
        }
    }
}

/// Origin of a structural or word practice correction flag.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiPracticeCorrectionSource {
    AyahOrder,
    SimilarVerse,
    Word,
}

impl From<PracticeCorrectionSource> for FfiPracticeCorrectionSource {
    fn from(s: PracticeCorrectionSource) -> Self {
        match s {
            PracticeCorrectionSource::AyahOrder => Self::AyahOrder,
            PracticeCorrectionSource::SimilarVerse => Self::SimilarVerse,
            PracticeCorrectionSource::Word => Self::Word,
        }
    }
}

/// Engine correction issue kind (`take.ts::TakeFlag['kind']`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiPracticeCorrectionKind {
    PossibleSkippedAyah,
    PossibleOmission,
    PossibleSubstitution,
}

impl From<PracticeCorrectionKind> for FfiPracticeCorrectionKind {
    fn from(k: PracticeCorrectionKind) -> Self {
        match k {
            PracticeCorrectionKind::PossibleSkippedAyah => Self::PossibleSkippedAyah,
            PracticeCorrectionKind::PossibleOmission => Self::PossibleOmission,
            PracticeCorrectionKind::PossibleSubstitution => Self::PossibleSubstitution,
        }
    }
}

/// Shown correction flag emitted by `PracticeEngine` (`structural: correction` parity).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPracticeCorrectionFlag {
    pub kind: FfiPracticeCorrectionKind,
    pub shown_kind: String,
    pub surah: u16,
    pub ayah: u16,
    pub word: u16,
    pub total_words: u16,
    pub source: FfiPracticeCorrectionSource,
    pub key: String,
}

impl From<PracticeCorrectionFlag> for FfiPracticeCorrectionFlag {
    fn from(f: PracticeCorrectionFlag) -> Self {
        Self {
            kind: f.kind.into(),
            shown_kind: f.shown_kind,
            surah: f.surah,
            ayah: f.ayah,
            word: f.word,
            total_words: f.total_words,
            source: f.source.into(),
            key: f.key,
        }
    }
}

/// Practice session configuration (`practice/types.ts::PracticeTarget`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPracticeTarget {
    pub from_surah: Option<u16>,
    pub from_ayah: Option<u16>,
    pub to_surah: Option<u16>,
    pub to_ayah: Option<u16>,
    pub mode: FfiPracticeMode,
    pub accept: Vec<FfiHifzVerseRef>,
    /// Timeout in ms (`0` uses default `25_000` ms).
    pub timeout_ms: u64,
    pub dismissed_flag_keys: Vec<String>,
    pub engine_version: FfiTilawaEngineVersion,
}

impl From<FfiPracticeTarget> for PracticeTarget {
    fn from(t: FfiPracticeTarget) -> Self {
        let from = match (t.from_surah, t.from_ayah) {
            (Some(s), Some(a)) => Some((s, a)),
            _ => None,
        };
        let to = match (t.to_surah, t.to_ayah) {
            (Some(s), Some(a)) => Some((s, a)),
            _ => None,
        };
        Self {
            from,
            to,
            mode: t.mode.into(),
            accept: t.accept.into_iter().map(|v| (v.surah, v.ayah)).collect(),
            timeout_ms: if t.timeout_ms == 0 {
                PRACTICE_TIMEOUT_MS
            } else {
                t.timeout_ms
            },
            dismissed_flag_keys: t.dismissed_flag_keys,
            engine_version: t.engine_version.into(),
        }
    }
}

/// Incremental output of `practice_feed_ctc_logits_le`.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiPracticeUpdate {
    pub word_updates: Vec<FfiHifzWordState>,
    pub current: Option<FfiHifzVerseRef>,
    pub word_progress: Option<FfiIdentifyWordProgress>,
    pub verse_matches: Vec<FfiHifzRecitedAyah>,
    pub new_flags: Vec<FfiPracticeCorrectionFlag>,
    pub attempt: u32,
    pub completed_grace_started: bool,
    pub should_stop_reason: Option<FfiPracticeStopReason>,
    pub elapsed_ms: u64,
}

impl From<PracticeUpdate> for FfiPracticeUpdate {
    fn from(u: PracticeUpdate) -> Self {
        Self {
            word_updates: u.word_updates.into_iter().map(Into::into).collect(),
            current: u.current.map(Into::into),
            word_progress: u.word_progress.map(Into::into),
            verse_matches: u.verse_matches.into_iter().map(Into::into).collect(),
            new_flags: u.new_flags.into_iter().map(Into::into).collect(),
            attempt: u.attempt,
            completed_grace_started: u.completed_grace_started,
            should_stop_reason: u.should_stop_reason.map(Into::into),
            elapsed_ms: u.elapsed_ms,
        }
    }
}

/// Final verdict & summary returned by `finish_practice_session`.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiPracticeSummary {
    pub outcome: FfiPracticeOutcome,
    pub flags: Vec<FfiPracticeCorrectionFlag>,
    pub recited: Vec<FfiHifzRecitedAyah>,
    pub attempt: u32,
    pub total_words: u32,
    pub correct_words: u32,
    pub accuracy_percent: f32,
    pub listened_ms: u64,
    pub engine_version: FfiTilawaEngineVersion,
}

impl From<PracticeSummary> for FfiPracticeSummary {
    fn from(s: PracticeSummary) -> Self {
        Self {
            outcome: s.outcome.into(),
            flags: s.flags.into_iter().map(Into::into).collect(),
            recited: s.recited.into_iter().map(Into::into).collect(),
            attempt: s.attempt,
            total_words: s.total_words,
            correct_words: s.correct_words,
            accuracy_percent: s.accuracy_percent,
            listened_ms: s.listened_ms,
            engine_version: s.engine_version.into(),
        }
    }
}
