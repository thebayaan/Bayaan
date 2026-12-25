//! What the UI and the report read: modes, word states, mistake rows and the summary.

use crate::aligner::{MistakeKind, WordStatus};

/// How passage words are masked while reciting.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum HifzMode {
    /// Every unrecited word is hidden.
    #[default]
    HideAll,
    /// Unrecited words are shown blurred.
    BlurWords,
    /// Only the first word of every ayah is shown; the rest is hidden.
    FirstWordOnly,
    /// Words stay hidden; a one-word hint appears automatically when the reader stalls.
    ProgressiveReveal,
}

/// Visibility of a word in the UI.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WordVisibility {
    /// Not drawn (placeholder only).
    Hidden,
    /// Drawn blurred.
    Blurred,
    /// Drawn normally.
    Visible,
}

/// Everything the UI needs to draw one passage word.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct WordState {
    /// Passage-relative word index.
    pub index: u32,
    /// Surah (1-based).
    pub surah: u16,
    /// Ayah (1-based).
    pub ayah: u16,
    /// 0-based word within the ayah.
    pub word_in_ayah: u16,
    /// Recitation status.
    pub status: WordStatus,
    /// Mask state.
    pub visibility: WordVisibility,
    /// The word was revealed by a peek (halves its score credit).
    pub peeked: bool,
}

/// One mistake log row.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct MistakeLogEntry {
    /// Surah.
    pub surah: u16,
    /// Ayah.
    pub ayah: u16,
    /// 0-based word within the ayah.
    pub word_in_ayah: u16,
    /// Passage-relative word index.
    pub index: u32,
    /// Kind of mistake.
    pub kind: MistakeKind,
    /// Decoder confidence 0..1.
    pub confidence: f32,
    /// The reader corrected it later (self-correction).
    pub resolved: bool,
    /// The reader explicitly dismissed it ("I read it correctly").
    pub dismissed: bool,
}

impl MistakeLogEntry {
    /// The word the row is on, red marks and added ones apart.
    pub(crate) fn place(&self) -> (u16, u16, u16, bool) {
        let added = self.kind == MistakeKind::Added;
        (self.surah, self.ayah, self.word_in_ayah, added)
    }
}

/// Per-ayah aggregate.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct AyahSummary {
    /// Surah.
    pub surah: u16,
    /// Ayah.
    pub ayah: u16,
    /// Words in the ayah.
    pub words: u16,
    /// Words recited correctly without a peek.
    pub correct: u16,
    /// Wrong / skipped words (unresolved).
    pub mistakes: u16,
    /// Words revealed by a peek.
    pub peeked: u16,
}

/// Session result card.
#[derive(Debug, Clone, PartialEq)]
pub struct SessionSummary {
    /// Words in the passage.
    pub total_words: u32,
    /// Words the reader got to (settled).
    pub attempted: u32,
    /// Words correct without a peek.
    pub correct: u32,
    /// Unresolved wrong words.
    pub wrong: u32,
    /// Unresolved omitted words.
    pub skipped: u32,
    /// Peeked words (word + ayah peeks).
    pub peeks: u32,
    /// Accuracy 0..100 (peeked words earn half credit, mistakes zero).
    pub accuracy_percent: f32,
    /// Fraction of the passage covered 0..1.
    pub progress: f32,
    /// Per-ayah rows (only ayahs touched).
    pub ayahs: Vec<AyahSummary>,
    /// Mistake log, one row a word (an added sound has its own).
    pub mistake_log: Vec<MistakeLogEntry>,
}
