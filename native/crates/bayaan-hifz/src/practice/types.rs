//! Practice targets, correction flags, and what a take reports.

use super::*;
use crate::identify::{IdentifyWordProgress, TilawaEngineVersion};
use crate::session::WordState;

/// Practice target mode (`practice/types.ts::PracticeTarget['mode']`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum PracticeMode {
    /// Checks the expected passage with `structural: true` correction flags.
    #[default]
    Correction,
    /// Only places what was recited (quiz / tracking drills).
    Tracking,
}

/// Final verdict of a practice take (`practice/types.ts::PracticeOutcome`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PracticeOutcome {
    Clean,
    Flagged,
    Partial,
    Other,
    Nothing,
}

/// Reason a practice take should automatically stop (`PracticeService.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PracticeStopReason {
    NotFound,
    Completed,
    User,
}

/// Origin of a structural or word correction flag (`take.ts::TakeFlag['source']`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum PracticeCorrectionSource {
    AyahOrder,
    SimilarVerse,
    Word,
}

impl PracticeCorrectionSource {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::AyahOrder => "ayah_order",
            Self::SimilarVerse => "similar_verse",
            Self::Word => "word",
        }
    }
}

/// Engine correction issue kind (`take.ts::TakeFlag['kind']`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum PracticeCorrectionKind {
    PossibleSkippedAyah,
    PossibleOmission,
    PossibleSubstitution,
}

impl PracticeCorrectionKind {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::PossibleSkippedAyah => "possible_skipped_ayah",
            Self::PossibleOmission => "possible_omission",
            Self::PossibleSubstitution => "possible_substitution",
        }
    }
}

/// Shown correction flag (`flags.ts::ShownFlag` + `take.ts::TakeFlag`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PracticeCorrectionFlag {
    pub kind: PracticeCorrectionKind,
    /// UI-facing flag kind (`"skippedAyah" | "skippedWord" | "similarAyah" | "differentWord"`).
    pub shown_kind: String,
    pub surah: u16,
    pub ayah: u16,
    /// 0-based word index (`0` for ayah-level kinds `skippedAyah` / `similarAyah`).
    pub word: u16,
    pub total_words: u16,
    pub source: PracticeCorrectionSource,
    /// Stable dismissal key (`"<shown_kind>:<surah>:<ayah>:<word>"` matching `flags.ts::flagKey`).
    pub key: String,
}

impl PracticeCorrectionFlag {
    /// Constructs a canonical shown flag matching `flags.ts::toShownFlag`.
    #[must_use]
    pub fn build(
        kind: PracticeCorrectionKind,
        source: PracticeCorrectionSource,
        surah: u16,
        ayah: u16,
        word: u16,
        total_words: u16,
    ) -> Self {
        let shown_kind = match kind {
            PracticeCorrectionKind::PossibleSkippedAyah => "skippedAyah",
            PracticeCorrectionKind::PossibleOmission => "skippedWord",
            PracticeCorrectionKind::PossibleSubstitution => match source {
                PracticeCorrectionSource::SimilarVerse => "similarAyah",
                _ => "differentWord",
            },
        };
        let ayah_level = shown_kind == "skippedAyah" || shown_kind == "similarAyah";
        let normalized_word = if ayah_level { 0 } else { word };
        let key = format!("{shown_kind}:{surah}:{ayah}:{normalized_word}");
        Self {
            kind,
            shown_kind: shown_kind.to_owned(),
            surah,
            ayah,
            word: normalized_word,
            total_words,
            source,
            key,
        }
    }
}

/// What a practice take asks the reader to recite (`practice/types.ts::PracticeTarget`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PracticeTarget {
    /// Expected passage start `(surah, ayah)` (required for `Correction` mode; optional for `Tracking`).
    pub from: Option<(u16, u16)>,
    /// Expected passage end `(surah, ayah)` inclusive (defaults to `from` when `None`).
    pub to: Option<(u16, u16)>,
    /// `Correction` (`structural: true`) vs `Tracking` (`structural: false`).
    pub mode: PracticeMode,
    /// Tracking targets: accepted `(surah, ayah)` pairs. Empty means use `from..=to`.
    pub accept: Vec<(u16, u16)>,
    /// Timeout (ms) before ending as `Nothing` if nothing was placed (default `25_000`).
    pub timeout_ms: u64,
    /// Stable flag keys (`flags.ts::flagKey`) previously dismissed by the reader.
    pub dismissed_flag_keys: Vec<String>,
    /// Tilawa engine contract version (`V1` default).
    pub engine_version: TilawaEngineVersion,
}

impl Default for PracticeTarget {
    fn default() -> Self {
        Self {
            from: None,
            to: None,
            mode: PracticeMode::Correction,
            accept: Vec::new(),
            timeout_ms: PRACTICE_TIMEOUT_MS,
            dismissed_flag_keys: Vec::new(),
            engine_version: TilawaEngineVersion::V1,
        }
    }
}

/// Incremental update emitted by [`PracticeEngine::push_ctc_logits`].
#[derive(Debug, Clone, PartialEq)]
pub struct PracticeUpdate {
    /// Passage word state diffs (populated in `Correction` mode).
    pub word_updates: Vec<WordState>,
    /// Currently tracked `(surah, ayah)`.
    pub current: Option<(u16, u16)>,
    /// Word-level cursor progress (`word_progress` event parity).
    pub word_progress: Option<IdentifyWordProgress>,
    /// Newly completed ayahs `(surah, ayah, confidence)` (`verse_match` parity).
    pub verse_matches: Vec<(u16, u16, f32)>,
    /// Newly emitted structural or word correction flags (`structural: correction` parity).
    pub new_flags: Vec<PracticeCorrectionFlag>,
    /// 1-based retry attempt counter.
    pub attempt: u32,
    /// Whether the `COMPLETE_GRACE_MS` (1.2s) end-of-target countdown has started.
    pub completed_grace_started: bool,
    /// Set when timeout, cap, or completion grace advises stopping the session.
    pub should_stop_reason: Option<PracticeStopReason>,
    pub elapsed_ms: u64,
}

/// Final verdict & summary returned by [`PracticeEngine::finish`].
#[derive(Debug, Clone, PartialEq)]
pub struct PracticeSummary {
    pub outcome: PracticeOutcome,
    pub flags: Vec<PracticeCorrectionFlag>,
    pub recited: Vec<(u16, u16, f32)>,
    pub attempt: u32,
    pub total_words: u32,
    pub correct_words: u32,
    pub accuracy_percent: f32,
    pub listened_ms: u64,
    pub engine_version: TilawaEngineVersion,
}
