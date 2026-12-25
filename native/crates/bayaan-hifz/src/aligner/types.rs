//! The aligner's public statuses, events and thresholds.

/// Display status of one passage word.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum WordStatus {
    /// Not recited yet.
    #[default]
    Pending,
    /// Recited correctly.
    Revealed,
    /// The word currently expected / being recited.
    Current,
    /// Recited wrongly.
    Mistake,
    /// Omitted by the reader.
    Skipped,
}

/// Kind of a detected mistake.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MistakeKind {
    /// A different / mispronounced word.
    Wrong,
    /// A word the reader left out.
    Omitted,
    /// Extra words inserted before this word.
    Added,
}

/// A status change of a passage word (index is passage-relative).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct WordUpdate {
    /// Passage-relative word index.
    pub index: u32,
    /// New status.
    pub status: WordStatus,
}

/// A detected (or suspected) mistake.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct MistakeEvent {
    /// Passage-relative word index.
    pub index: u32,
    /// Kind.
    pub kind: MistakeKind,
    /// 0..1 confidence (mean decoder confidence of the aligned tokens, or 0.5).
    pub confidence: f32,
    /// First decoder output frame of the word's audio (inclusive).
    pub start_frame: u32,
    /// Last decoder output frame of the word's audio (inclusive).
    pub end_frame: u32,
}

/// Aligner output events.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum AlignEvent {
    /// A word's status changed.
    Word(WordUpdate),
    /// A word shown as read before it was settled was not read after all: it is pending again.
    Withdrawn {
        /// Passage-relative word index.
        index: u32,
    },
    /// A mistake became final (judge disabled or judge confirmed through [`Aligner::confirm`]).
    Mistake(MistakeEvent),
    /// A mistake is suspected and waits for the second-look judge (only with `hold_for_judge`).
    Suspect(MistakeEvent),
    /// An earlier mistake was resolved (self-correction after a restart, judge dismissal).
    Resolved {
        /// Passage-relative word index.
        index: u32,
    },
    /// The reader restarted / jumped: words from `index` on were reset.
    Restart {
        /// Passage-relative word index the reader resumed from.
        index: u32,
    },
}

/// Tunable thresholds.
#[derive(Debug, Clone, Copy)]
pub struct AlignerConfig {
    /// Max pending hypothesis tokens kept for the DP.
    pub max_hyp: usize,
    /// Extra reference tokens beyond `2 * hyp` allowed as look-ahead.
    pub lookahead: usize,
    /// Word match fraction at/above which a word counts as recited.
    pub reveal_fraction: f32,
    /// Word match fraction below which a word still wakes the second-look judge when
    /// `hold_for_judge` is enabled (`1.0 - okDistance` from `followerConstants.npl.json`).
    pub unsure_fraction: f32,
    /// Pending tokens required before a restart / far-jump resync is attempted.
    pub resync_tokens: usize,
    /// Whether mistake marking & second-look checking are enabled (`recitationCheckMistakes`).
    /// When `false`, the aligner still tracks/reveals words along the passage normally while
    /// emitting zero `Mistake`/`Skipped`/`Added` statuses, zero `Suspect`s, and zero mistake records.
    pub check_mistakes: bool,
    /// Hold suspected mistakes for the second-look judge instead of finalising them.
    pub hold_for_judge: bool,
    /// Resolve earlier wrong/omitted mistakes when the reader restarts and recites them cleanly
    /// (`v1/constants.json::restart.on`).
    pub resolve_on_restart: bool,
}

impl Default for AlignerConfig {
    fn default() -> Self {
        Self {
            max_hyp: 96,
            lookahead: 40,
            reveal_fraction: 0.72,
            unsure_fraction: 0.85,
            resync_tokens: 12,
            check_mistakes: true,
            hold_for_judge: false,
            resolve_on_restart: true,
        }
    }
}

/// One recorded mistake.
#[derive(Debug, Clone, Copy)]
pub struct MistakeRecord {
    /// Passage-relative word index.
    pub index: u32,
    /// Kind.
    pub kind: MistakeKind,
    /// Confidence.
    pub confidence: f32,
    /// Whether the reader later corrected it (or the judge dismissed it).
    pub resolved: bool,
}
