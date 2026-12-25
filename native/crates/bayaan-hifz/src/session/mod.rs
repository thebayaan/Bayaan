//! Hifz session logic: hide / blur / first-word / progressive-reveal modes, peeks, session
//! accuracy score and the per-ayah mistake log. Pure state — no audio, no model.

use std::sync::Arc;

use crate::aligner::{AlignEvent, MistakeKind, WordStatus};
use crate::marks::{RevealedThrough, advance_revealed, is_revealed, mushaf_word_position};
use crate::reference::ReferenceIndex;

mod peek;
mod report;
#[cfg(test)]
mod tests;
mod types;

pub(crate) use report::one_row_a_word;
pub use types::{
    AyahSummary, HifzMode, MistakeLogEntry, SessionSummary, WordState, WordVisibility,
};

#[derive(Debug, Clone, Copy)]
struct WordMeta {
    surah: u16,
    ayah: u16,
    word_in_ayah: u16,
    ayah_word_count: u16,
    first_of_ayah: bool,
}

impl WordMeta {
    /// 1-based Mushaf position, which reveals and peeks count in.
    fn position(&self) -> u16 {
        mushaf_word_position(self.surah, self.ayah, self.word_in_ayah)
    }
}

/// Whether a word's verdict is in.
fn is_settled(status: WordStatus) -> bool {
    matches!(
        status,
        WordStatus::Revealed | WordStatus::Mistake | WordStatus::Skipped
    )
}

/// Hifz session over one passage.
#[derive(Debug)]
pub struct HifzSession {
    mode: HifzMode,
    /// Single `origin/develop` boolean (`recitationHideText`): when `false`, all words are visible.
    hide_text: bool,
    /// Monotonic forward reveal cursor (`reveal.ts::RevealedThrough`).
    revealed_through: Option<RevealedThrough>,
    /// Initial word anchor for mid-ayah free-recitation locks (`0` for passage start).
    anchor: usize,
    meta: Vec<WordMeta>,
    status: Vec<WordStatus>,
    /// What a word had settled as when going back made it pending again. The report still
    /// counts it: a take never loses what was recited.
    cleared: Vec<Option<WordStatus>>,
    peeked: Vec<bool>,
    hint: Option<usize>,
    peek_words: u32,
    peek_ayahs: u32,
    log: Vec<MistakeLogEntry>,
    /// `(index, added)` the reader dismissed in an earlier passage of the same take.
    dismissed_earlier: Vec<(u32, bool)>,
    /// Active / resolved timestamps for marks (`index`, `kind`, `since_ms`).
    mark_since_ms: Vec<(u32, MistakeKind, u64)>,
    /// Audio-clock ms of the last progress (for stall hints).
    last_progress_ms: u64,
    /// Idle stall before the progressive mode shows its hint.
    pub hint_after_ms: u64,
}

impl HifzSession {
    /// Creates a session over global words `[first, end)`.
    #[must_use]
    pub fn new(reference: &Arc<ReferenceIndex>, first: u32, end: u32, mode: HifzMode) -> Self {
        let meta: Vec<WordMeta> = (first..end)
            .filter_map(|g| reference.word_ref(g))
            .map(|w| WordMeta {
                surah: w.surah,
                ayah: w.ayah,
                word_in_ayah: w.word_in_ayah,
                ayah_word_count: reference.words_in_ayah(w.surah, w.ayah).unwrap_or(1),
                first_of_ayah: w.word_in_ayah == 0,
            })
            .collect();
        let n = meta.len();
        let mut status = vec![WordStatus::Pending; n];
        if let Some(s) = status.first_mut() {
            *s = WordStatus::Current;
        }
        Self {
            mode,
            hide_text: true,
            revealed_through: None,
            anchor: 0,
            meta,
            status,
            cleared: vec![None; n],
            peeked: vec![false; n],
            hint: None,
            peek_words: 0,
            peek_ayahs: 0,
            log: Vec::new(),
            dismissed_earlier: Vec::new(),
            mark_since_ms: Vec::new(),
            last_progress_ms: 0,
            hint_after_ms: 4000,
        }
    }

    /// Creates a follow-along session using the single `origin/develop` `hide_text` boolean.
    #[must_use]
    pub fn new_follow(
        reference: &Arc<ReferenceIndex>,
        first: u32,
        end: u32,
        hide_text: bool,
    ) -> Self {
        let mut s = Self::new(reference, first, end, HifzMode::HideAll);
        s.hide_text = hide_text;
        s
    }

    /// Anchors the initial active cursor at `word_idx` for a mid-ayah free-recitation lock
    /// (matching [`crate::aligner::Aligner::anchor_settled_at`]), leaving words `< word_idx`
    /// as `Pending` so `cursor()` and `current_verse_location()` start and advance from `word_idx`.
    pub(crate) fn anchor_at(&mut self, word_idx: usize) {
        let clamped = word_idx.min(self.status.len());
        self.anchor = clamped;
        if clamped == 0 {
            return;
        }
        for s in self.status.iter_mut().take(clamped) {
            *s = WordStatus::Pending;
        }
        if let Some(s) = self.status.get_mut(clamped) {
            *s = WordStatus::Current;
        }
    }

    /// Seeds monotonic `revealed_through` when transitioning segments within the same take so
    /// Hide-Text progress is never wiped across Surah transitions or window continuations.
    pub(crate) fn set_revealed_through(&mut self, revealed: Option<RevealedThrough>) {
        self.revealed_through = revealed;
    }

    /// Total peek actions (`peek_words + peek_ayahs`) recorded in this session segment.
    #[must_use]
    pub(crate) fn peek_count(&self) -> u32 {
        self.peek_words.saturating_add(self.peek_ayahs)
    }

    /// All mistake log entries (active, resolved, and dismissed) recorded in this session segment.
    #[must_use]
    pub(crate) fn all_log_entries(&self) -> &[MistakeLogEntry] {
        &self.log
    }

    /// Whether unrecited text is currently hidden (`recitationHideText`).
    #[must_use]
    pub fn is_hide_text(&self) -> bool {
        self.hide_text
    }

    /// Current forward reveal cursor (`reveal.ts::RevealedThrough`).
    #[must_use]
    pub fn revealed_through(&self) -> Option<RevealedThrough> {
        self.revealed_through
    }

    /// Toggles the single `origin/develop` `recitationHideText` boolean, returning every word
    /// whose visibility changed.
    pub fn set_hide_text(&mut self, hidden: bool, diffs: &mut Vec<WordState>) {
        if self.hide_text == hidden && (!hidden || self.mode == HifzMode::HideAll) {
            return;
        }
        let before: Vec<WordVisibility> = (0..self.len()).map(|i| self.visibility(i)).collect();
        self.hide_text = hidden;
        if hidden {
            self.mode = HifzMode::HideAll;
        }
        self.hint = None;
        for (i, b) in before.iter().enumerate() {
            if *b != self.visibility(i) {
                diffs.push(self.state(i));
            }
        }
    }

    /// Location `(surah, ayah, word_in_ayah)` of the current active recitation cursor.
    #[must_use]
    pub fn current_verse_location(&self) -> Option<(u16, u16, u16)> {
        let idx = self.cursor().min(self.meta.len().saturating_sub(1));
        self.meta
            .get(idx)
            .map(|m| (m.surah, m.ayah, m.word_in_ayah))
    }

    /// Number of passage words.
    #[must_use]
    pub fn len(&self) -> usize {
        self.meta.len()
    }

    /// Whether the passage is empty.
    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.meta.is_empty()
    }

    /// Current mode.
    #[must_use]
    pub fn mode(&self) -> HifzMode {
        self.mode
    }

    /// Changes the mode; returns every word whose visibility changed.
    pub fn set_mode(&mut self, mode: HifzMode, diffs: &mut Vec<WordState>) {
        if self.mode == mode && self.hide_text {
            return;
        }
        let before: Vec<WordVisibility> = (0..self.len()).map(|i| self.visibility(i)).collect();
        self.mode = mode;
        self.hide_text = true;
        self.hint = None;
        for (i, b) in before.iter().enumerate() {
            if *b != self.visibility(i) {
                diffs.push(self.state(i));
            }
        }
    }

    /// Visibility of word `i` under `hide_text` / current mode and monotonic `revealed_through`.
    #[must_use]
    pub fn visibility(&self, i: usize) -> WordVisibility {
        let (Some(&status), Some(&peeked), Some(meta)) =
            (self.status.get(i), self.peeked.get(i), self.meta.get(i))
        else {
            return WordVisibility::Hidden;
        };
        if !self.hide_text {
            return WordVisibility::Visible;
        }
        if matches!(
            status,
            WordStatus::Revealed | WordStatus::Mistake | WordStatus::Skipped
        ) || peeked
            || is_revealed(
                self.revealed_through,
                meta.surah,
                meta.ayah,
                meta.position(),
            )
        {
            return WordVisibility::Visible;
        }
        match self.mode {
            HifzMode::HideAll => WordVisibility::Hidden,
            HifzMode::BlurWords => WordVisibility::Blurred,
            HifzMode::FirstWordOnly => {
                if meta.first_of_ayah {
                    WordVisibility::Visible
                } else {
                    WordVisibility::Hidden
                }
            }
            HifzMode::ProgressiveReveal => {
                if self.hint == Some(i) {
                    WordVisibility::Visible
                } else {
                    WordVisibility::Hidden
                }
            }
        }
    }

    /// Full UI state of word `i` (default word state when out of range).
    #[must_use]
    pub fn state(&self, i: usize) -> WordState {
        let meta = self.meta.get(i).copied().unwrap_or(WordMeta {
            surah: 0,
            ayah: 0,
            word_in_ayah: 0,
            ayah_word_count: 0,
            first_of_ayah: false,
        });
        WordState {
            index: i as u32,
            surah: meta.surah,
            ayah: meta.ayah,
            word_in_ayah: meta.word_in_ayah,
            status: self.status.get(i).copied().unwrap_or_default(),
            visibility: self.visibility(i),
            peeked: self.peeked.get(i).copied().unwrap_or(false),
        }
    }

    /// Snapshot of every word (initial paint).
    #[must_use]
    pub fn snapshot(&self) -> Vec<WordState> {
        (0..self.len()).map(|i| self.state(i)).collect()
    }

    /// Expected-next word index (prefers an active `Current` word over earlier skipped `Pending`
    /// words so forward jumps / mid-ayah locks / cross-surah resyncs immediately update
    /// `current_verse_location`, and never falls back before `self.anchor`).
    #[must_use]
    pub fn cursor(&self) -> usize {
        self.status
            .iter()
            .position(|s| *s == WordStatus::Current)
            .or_else(|| {
                let start = self.anchor.min(self.status.len());
                self.status[start..]
                    .iter()
                    .position(|s| *s == WordStatus::Pending)
                    .map(|rel| start + rel)
            })
            .unwrap_or(self.len())
    }

    fn dismissed_before(&self, index: u32, added: bool) -> bool {
        self.dismissed_earlier.contains(&(index, added))
            || self
                .log
                .iter()
                .any(|e| e.index == index && (e.kind == MistakeKind::Added) == added && e.dismissed)
    }

    /// Carries a dismissal over from an earlier passage of the take. It is not logged, so
    /// [`Self::dismissed_mistakes`] does not list it twice.
    pub(crate) fn seed_dismissed(&mut self, index: u32, added: bool) {
        self.dismissed_earlier.push((index, added));
    }

    /// How word `i` counts in the report: its settled status, or the one it had before the
    /// reader went back over it. `None` when it was never settled.
    #[must_use]
    pub(crate) fn settled_status(&self, i: usize) -> Option<WordStatus> {
        self.status
            .get(i)
            .copied()
            .filter(|&s| is_settled(s))
            .or_else(|| self.cleared.get(i).copied().flatten())
    }

    fn make_pending(&mut self, i: usize) {
        if let Some(slot) = self.status.get_mut(i) {
            if is_settled(*slot) {
                self.cleared[i] = Some(*slot);
            }
            *slot = WordStatus::Pending;
        }
    }

    /// Applies aligner events; changed words are appended to `diffs` (deduplicated per call).
    pub fn apply(&mut self, events: &[AlignEvent], now_ms: u64, diffs: &mut Vec<WordState>) {
        let mut touched: Vec<usize> = Vec::new();
        let note = |i: usize, t: &mut Vec<usize>| {
            if !t.contains(&i) {
                t.push(i);
            }
        };
        for ev in events {
            match *ev {
                AlignEvent::Word(u) => {
                    let i = u.index as usize;
                    // A word the reader said they read correctly is not marked again.
                    let status = if matches!(u.status, WordStatus::Mistake | WordStatus::Skipped)
                        && self.dismissed_before(u.index, false)
                    {
                        WordStatus::Revealed
                    } else {
                        u.status
                    };
                    if i < self.status.len() {
                        if status == WordStatus::Pending {
                            self.make_pending(i);
                        } else {
                            self.status[i] = status;
                        }
                        note(i, &mut touched);
                        // A hint is spent once its word settles, right or wrong.
                        if is_settled(status) && self.hint == Some(i) {
                            self.hint = None;
                            self.last_progress_ms = now_ms;
                        }
                        if status == WordStatus::Revealed {
                            self.last_progress_ms = now_ms;
                            if let Some(meta) = self.meta.get(i) {
                                let prev_through = self.revealed_through;
                                let next_through = advance_revealed(
                                    prev_through,
                                    RevealedThrough::new(meta.surah, meta.ayah, meta.position()),
                                );
                                self.revealed_through = Some(next_through);
                                if prev_through != self.revealed_through {
                                    // Every other word the cursor now covers, including a
                                    // later one on the same Mushaf word.
                                    for (j, mj) in self.meta.iter().enumerate() {
                                        let pos = mj.position();
                                        if !is_revealed(prev_through, mj.surah, mj.ayah, pos)
                                            && is_revealed(
                                                self.revealed_through,
                                                mj.surah,
                                                mj.ayah,
                                                pos,
                                            )
                                        {
                                            note(j, &mut touched);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                AlignEvent::Withdrawn { index } => {
                    let i = index as usize;
                    // It never settled, so it must not count as read (`Self::cleared`).
                    if let Some(slot) = self.status.get_mut(i) {
                        *slot = WordStatus::Pending;
                        note(i, &mut touched);
                    }
                }
                AlignEvent::Mistake(m) => {
                    let i = m.index as usize;
                    if let Some(meta) = self.meta.get(i) {
                        let is_added = m.kind == MistakeKind::Added;
                        let dismissed_before = self.dismissed_before(m.index, is_added);
                        // A word already showing a mistake is not marked or announced again.
                        let dup = self.log.iter().any(|e| {
                            e.index == m.index
                                && (e.kind == MistakeKind::Added) == is_added
                                && !e.resolved
                                && !e.dismissed
                        });
                        if !dismissed_before && !dup {
                            self.log.push(MistakeLogEntry {
                                surah: meta.surah,
                                ayah: meta.ayah,
                                word_in_ayah: meta.word_in_ayah,
                                index: m.index,
                                kind: m.kind,
                                confidence: m.confidence,
                                resolved: false,
                                dismissed: false,
                            });
                            self.mark_since_ms.push((m.index, m.kind, now_ms));
                        }
                    }
                }
                AlignEvent::Resolved { index } => {
                    for e in &mut self.log {
                        if e.index == index && e.kind != MistakeKind::Added && !e.dismissed {
                            e.resolved = true;
                        }
                    }
                }
                AlignEvent::Restart { index } => {
                    // Words from the restart point are fresh again (and any peek is spent).
                    let start = index as usize;
                    self.anchor = self.anchor.min(start);
                    for i in 0..start.min(self.status.len()) {
                        if self.status[i] == WordStatus::Current {
                            self.status[i] = WordStatus::Pending;
                            note(i, &mut touched);
                        }
                    }
                    for i in start..self.status.len() {
                        if self.status[i] != WordStatus::Pending && i != start {
                            self.make_pending(i);
                            note(i, &mut touched);
                        }
                    }
                    self.hint = None;
                    self.last_progress_ms = now_ms;
                }
                AlignEvent::Suspect(_) => {}
            }
        }
        touched.sort_unstable();
        for i in touched {
            diffs.push(self.state(i));
        }
    }

    /// Audio-clock tick: progressive mode shows its hint after a stall.
    pub fn tick(&mut self, now_ms: u64, diffs: &mut Vec<WordState>) {
        if self.mode != HifzMode::ProgressiveReveal || self.hint.is_some() {
            return;
        }
        if now_ms.saturating_sub(self.last_progress_ms) >= self.hint_after_ms {
            let c = self.cursor();
            if c < self.len() {
                self.hint = Some(c);
                // An automatic hint costs half a peek.
                self.peek_words += 1;
                diffs.push(self.state(c));
            }
        }
    }
}
