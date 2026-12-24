//! Hifz session logic: hide / blur / first-word / progressive-reveal modes, peeks, session
//! accuracy score and the per-ayah mistake log. Pure state — no audio, no model.

use std::sync::Arc;

use crate::aligner::{AlignEvent, MistakeKind, WordStatus};
use crate::marks::{
    RecitationWordMark, RevealSource, RevealedThrough, WordMarkKind, WordMarkStatus,
    advance_revealed, is_revealed, mushaf_word_position, peek_ayah, peek_word,
};
use crate::reference::ReferenceIndex;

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

/// Passage-scoped [`RevealSource`] fallback for direct [`HifzSession`] callers without a
/// [`ReferenceIndex`]. Advances across every word, ayah, and surah present in the session passage
/// and clamps cleanly at the final word/ayah of the passage.
struct PassageRevealSource<'a>(&'a [WordMeta]);

impl RevealSource for PassageRevealSource<'_> {
    fn ayah_count(&self, surah: u16) -> u16 {
        self.0
            .iter()
            .filter(|m| m.surah == surah)
            .map(|m| m.ayah)
            .max()
            .unwrap_or(0)
    }

    fn last_position(&self, surah: u16, ayah: u16) -> u16 {
        self.0
            .iter()
            .filter(|m| m.surah == surah && m.ayah == ayah)
            .map(WordMeta::position)
            .max()
            .unwrap_or(0)
    }
}

/// Whether a word's verdict is in.
fn is_settled(status: WordStatus) -> bool {
    matches!(
        status,
        WordStatus::Revealed | WordStatus::Mistake | WordStatus::Skipped
    )
}

/// The rows the reader is shown: one a word, red marks and added ones apart. Dismissed rows are
/// left out. A standing mistake keeps the kind it was first given (`v1/marks.ts::shownV1`);
/// otherwise the later row wins. Rows may come from several passages of a take, so `index` is
/// the later row's. The log itself keeps every row, as new mistakes are read off its growth.
pub(crate) fn one_row_a_word<'a>(
    log: impl IntoIterator<Item = &'a MistakeLogEntry>,
) -> Vec<MistakeLogEntry> {
    let mut out: Vec<MistakeLogEntry> = Vec::new();
    for &e in log.into_iter().filter(|e| !e.dismissed) {
        match out.iter_mut().find(|x| x.place() == e.place()) {
            Some(kept) if kept.resolved => *kept = e,
            Some(kept) => kept.index = e.index,
            None => out.push(e),
        }
    }
    out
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

    fn peek_start_ayah(&self) -> Option<(u16, u16)> {
        self.meta
            .get(self.cursor())
            .or_else(|| self.meta.first())
            .map(|m| (m.surah, m.ayah))
    }

    fn commit_peek(
        &mut self,
        prev: Option<RevealedThrough>,
        next: RevealedThrough,
        is_ayah: bool,
        diffs: &mut Vec<WordState>,
    ) -> bool {
        if prev == Some(next) {
            return false;
        }
        self.revealed_through = Some(next);
        if is_ayah {
            self.peek_ayahs += 1;
        } else {
            self.peek_words += 1;
        }
        for i in 0..self.len() {
            let m = self.meta[i];
            let pos = m.position();
            if !is_revealed(prev, m.surah, m.ayah, pos)
                && is_revealed(Some(next), m.surah, m.ayah, pos)
            {
                if self.hint == Some(i) {
                    self.hint = None;
                }
                if !matches!(self.status[i], WordStatus::Revealed) {
                    self.peeked[i] = true;
                }
                diffs.push(self.state(i));
            }
        }
        true
    }

    /// Counts a peek made while the reader's place is unknown, when there may be no words.
    pub(crate) fn count_peek(&mut self, through: RevealedThrough, is_ayah: bool) {
        self.revealed_through = Some(through);
        if is_ayah {
            self.peek_ayahs += 1;
        } else {
            self.peek_words += 1;
        }
    }

    /// Marks the words a peek from `after` to `through` showed, for a passage laid out later.
    pub(crate) fn mark_peeked(&mut self, after: Option<RevealedThrough>, through: RevealedThrough) {
        for (m, peeked) in self.meta.iter().zip(&mut self.peeked) {
            let pos = m.position();
            if (m.surah, m.ayah) == (through.surah, through.ayah)
                && pos <= through.position
                && !is_revealed(after, m.surah, m.ayah, pos)
            {
                *peeked = true;
            }
        }
    }

    /// Peeks the next hidden word using `source` (`marks::peek_word` / `reveal.ts::peekWord`),
    /// advancing `revealed_through` monotonically across words, ayahs, and surahs and emitting
    /// every newly covered passage word.
    ///
    /// Returns `true` when `revealed_through` advanced, or `false` when already at the end of
    /// `source`.
    pub fn peek_next_word_with_source(
        &mut self,
        source: &dyn RevealSource,
        diffs: &mut Vec<WordState>,
    ) -> bool {
        let Some(start) = self.peek_start_ayah() else {
            return false;
        };
        let prev = self.revealed_through;
        let next = peek_word(prev, start, source);
        self.commit_peek(prev, next, false, diffs)
    }

    /// Peeks the rest of the current ayah, or the entire next ayah when the current ayah is
    /// already completely revealed (`marks::peek_ayah` / `reveal.ts::peekAyah`), advancing
    /// `revealed_through` monotonically and emitting every newly covered passage word.
    ///
    /// Returns `true` when `revealed_through` advanced, or `false` when already at the end of
    /// `source`.
    pub fn peek_next_ayah_with_source(
        &mut self,
        source: &dyn RevealSource,
        diffs: &mut Vec<WordState>,
    ) -> bool {
        let Some(start) = self.peek_start_ayah() else {
            return false;
        };
        let prev = self.revealed_through;
        let next = peek_ayah(prev, start, source);
        self.commit_peek(prev, next, true, diffs)
    }

    /// Peeks the next hidden word using passage metadata as [`RevealSource`], advancing
    /// `revealed_through` across word, ayah, and surah boundaries within the passage and clamping
    /// cleanly at passage end.
    pub fn peek_next_word(&mut self, diffs: &mut Vec<WordState>) {
        let Some(start) = self.peek_start_ayah() else {
            return;
        };
        let prev = self.revealed_through;
        let next = {
            let source = PassageRevealSource(&self.meta);
            peek_word(prev, start, &source)
        };
        self.commit_peek(prev, next, false, diffs);
    }

    /// Peeks the rest of the current ayah, or the entire next ayah when the current ayah is
    /// already fully revealed, using passage metadata as [`RevealSource`] and clamping cleanly at
    /// passage end.
    pub fn peek_next_ayah(&mut self, diffs: &mut Vec<WordState>) {
        let Some(start) = self.peek_start_ayah() else {
            return;
        };
        let prev = self.revealed_through;
        let next = {
            let source = PassageRevealSource(&self.meta);
            peek_ayah(prev, start, &source)
        };
        self.commit_peek(prev, next, true, diffs);
    }

    /// Dismisses a marked mistake ("I read it correctly") filtered strictly by `added`
    /// (`MistakeKind::Added` vs regular `Wrong`/`Omitted`):
    /// - Marks matching log entries `dismissed = true` (leaving `resolved = false` so dismissed
    ///   marks are NEVER misclassified as `.corrected`).
    /// - Leaves coexisting marks of the opposite `added` discriminator untouched.
    /// - Restores `status[index]` to `Revealed` ONLY when `!added`.
    pub fn dismiss_mistake_with_kind(
        &mut self,
        index: u32,
        added: bool,
        diffs: &mut Vec<WordState>,
    ) -> bool {
        let i = index as usize;
        let mut changed = false;
        for e in &mut self.log {
            if e.index == index && (e.kind == MistakeKind::Added) == added && !e.dismissed {
                e.dismissed = true;
                e.resolved = false;
                changed = true;
            }
        }
        if !added
            && let Some(slot) = self.status.get_mut(i)
            && matches!(*slot, WordStatus::Mistake | WordStatus::Skipped)
        {
            *slot = WordStatus::Revealed;
            changed = true;
            diffs.push(self.state(i));
        }
        if !added
            && let Some(Some(kept)) = self.cleared.get_mut(i)
            && matches!(*kept, WordStatus::Mistake | WordStatus::Skipped)
        {
            *kept = WordStatus::Revealed;
            changed = true;
        }
        changed
    }

    /// Dismisses a marked mistake ("I read it correctly") on `index`, preferring a regular
    /// (`Wrong`/`Omitted`) mark if present and falling back to an `Added` mark when only `Added`
    /// exists (never collapsing both at once).
    pub fn dismiss_mistake(&mut self, index: u32, diffs: &mut Vec<WordState>) -> bool {
        let has_regular = self
            .log
            .iter()
            .any(|e| e.index == index && e.kind != MistakeKind::Added && !e.dismissed)
            || self
                .status
                .get(index as usize)
                .is_some_and(|s| matches!(s, WordStatus::Mistake | WordStatus::Skipped));
        if has_regular {
            self.dismiss_mistake_with_kind(index, false, diffs)
        } else {
            self.dismiss_mistake_with_kind(index, true, diffs)
        }
    }

    /// Returns all mistakes explicitly dismissed by the reader during this session.
    #[must_use]
    pub fn dismissed_mistakes(&self) -> Vec<MistakeLogEntry> {
        self.log.iter().filter(|e| e.dismissed).copied().collect()
    }

    /// Returns visible canvas mistake marks (`WordMark` parity) for `mark_at_char` and rendering.
    ///
    /// Live-dismissed marks (`entry.dismissed == true`) are omitted completely (never emitted as
    /// `WordMarkStatus::Corrected`).
    #[must_use]
    pub fn active_marks(&self) -> Vec<RecitationWordMark> {
        let mut out = Vec::new();
        for entry in one_row_a_word(&self.log) {
            let i = entry.index as usize;
            let total_words = self.meta.get(i).map_or(1, |m| m.ayah_word_count);
            let kind = match entry.kind {
                MistakeKind::Wrong => WordMarkKind::Wrong,
                MistakeKind::Omitted => WordMarkKind::Missed,
                MistakeKind::Added => WordMarkKind::Added,
            };
            let status = if entry.resolved {
                WordMarkStatus::Corrected
            } else {
                WordMarkStatus::Mistake
            };
            let since_ms = self
                .mark_since_ms
                .iter()
                .rev()
                .find(|&&(idx, k, _)| idx == entry.index && k == entry.kind)
                .map_or(0, |&(_, _, t)| t);
            out.push(RecitationWordMark {
                surah: entry.surah,
                ayah: entry.ayah,
                word: entry.word_in_ayah,
                total_words,
                kind,
                status,
                since_ms,
            });
        }
        out.sort_by(|a, b| {
            (a.surah, a.ayah, a.word, a.kind == WordMarkKind::Added).cmp(&(
                b.surah,
                b.ayah,
                b.word,
                b.kind == WordMarkKind::Added,
            ))
        });
        out
    }

    /// Words correct without a peek / with a peek / wrong / skipped (unresolved).
    fn tally(&self) -> (u32, u32, u32, u32) {
        let (mut clean, mut peeked, mut wrong, mut skipped) = (0, 0, 0, 0);
        for i in 0..self.len() {
            match self.settled_status(i) {
                Some(WordStatus::Revealed) if self.peeked[i] => peeked += 1,
                Some(WordStatus::Revealed) => clean += 1,
                Some(WordStatus::Mistake) => wrong += 1,
                Some(WordStatus::Skipped) => skipped += 1,
                _ => {}
            }
        }
        (clean, peeked, wrong, skipped)
    }

    /// Final / live summary.
    #[must_use]
    pub fn summary(&self) -> SessionSummary {
        let (clean, peeked, wrong, skipped) = self.tally();
        let attempted = clean + peeked + wrong + skipped;
        let accuracy = if attempted == 0 {
            0.0
        } else {
            (clean as f32 + 0.5 * peeked as f32) / attempted as f32 * 100.0
        };
        let mut ayahs: Vec<AyahSummary> = Vec::new();
        for (i, m) in self.meta.iter().enumerate() {
            let row = match ayahs.last_mut() {
                Some(r) if r.surah == m.surah && r.ayah == m.ayah => r,
                _ => {
                    ayahs.push(AyahSummary {
                        surah: m.surah,
                        ayah: m.ayah,
                        words: 0,
                        correct: 0,
                        mistakes: 0,
                        peeked: 0,
                    });
                    let last = ayahs.len() - 1;
                    &mut ayahs[last]
                }
            };
            row.words += 1;
            match self.settled_status(i) {
                Some(WordStatus::Revealed) if self.peeked[i] => row.peeked += 1,
                Some(WordStatus::Revealed) => row.correct += 1,
                Some(WordStatus::Mistake | WordStatus::Skipped) => row.mistakes += 1,
                _ => {}
            }
        }
        ayahs.retain(|a| a.correct + a.mistakes + a.peeked > 0);
        SessionSummary {
            total_words: self.len() as u32,
            attempted,
            correct: clean,
            wrong,
            skipped,
            peeks: self.peek_words + self.peek_ayahs,
            accuracy_percent: accuracy,
            progress: if self.is_empty() {
                0.0
            } else {
                attempted as f32 / self.len() as f32
            },
            ayahs,
            mistake_log: one_row_a_word(&self.log),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::aligner::{MistakeEvent, WordUpdate};

    const MINI: &[u8] = include_bytes!("../tests/fixtures/ref-mini.json");

    fn session(mode: HifzMode) -> HifzSession {
        let r = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("fixture"));
        let (a, b) = r.passage_range((1, 1), (1, 3)).expect("range");
        HifzSession::new(&r, a, b, mode)
    }

    fn upd(i: u32, s: WordStatus) -> AlignEvent {
        AlignEvent::Word(WordUpdate {
            index: i,
            status: s,
        })
    }

    #[test]
    fn visibility_by_mode() {
        let hide = session(HifzMode::HideAll);
        assert_eq!(hide.visibility(0), WordVisibility::Hidden);
        let blur = session(HifzMode::BlurWords);
        assert_eq!(blur.visibility(3), WordVisibility::Blurred);
        let first = session(HifzMode::FirstWordOnly);
        assert_eq!(first.visibility(0), WordVisibility::Visible);
        assert_eq!(first.visibility(1), WordVisibility::Hidden);
        // First word of ayah 2 (index 4).
        assert_eq!(first.visibility(4), WordVisibility::Visible);
    }

    #[test]
    fn revealed_words_become_visible_and_diffs_are_minimal() {
        let mut s = session(HifzMode::HideAll);
        let mut d = Vec::new();
        s.apply(
            &[upd(0, WordStatus::Revealed), upd(1, WordStatus::Current)],
            100,
            &mut d,
        );
        assert_eq!(d.len(), 2);
        assert_eq!(d[0].visibility, WordVisibility::Visible);
        assert_eq!(d[1].visibility, WordVisibility::Hidden);
        assert_eq!(s.cursor(), 1);
    }

    #[test]
    fn peeks_reveal_and_cost_credit() {
        let mut s = session(HifzMode::HideAll);
        let mut d = Vec::new();
        s.peek_next_word(&mut d);
        assert_eq!(d.len(), 1);
        assert!(d[0].peeked && d[0].visibility == WordVisibility::Visible);
        // Reader then recites words 0 (peeked) and 1 (clean).
        s.apply(
            &[upd(0, WordStatus::Revealed), upd(1, WordStatus::Revealed)],
            0,
            &mut Vec::new(),
        );
        let sum = s.summary();
        assert_eq!(sum.correct, 1);
        assert_eq!(sum.peeks, 1);
        assert!((sum.accuracy_percent - 75.0).abs() < 0.01, "{sum:?}");
        // Peeking the ayah reveals the remaining words of the cursor ayah only.
        let mut d2 = Vec::new();
        s.peek_next_ayah(&mut d2);
        assert!(d2.iter().all(|w| w.ayah == 1));
    }

    #[test]
    fn progressive_hint_after_stall_and_mode_switch() {
        let mut s = session(HifzMode::ProgressiveReveal);
        let mut d = Vec::new();
        s.tick(1000, &mut d);
        assert!(d.is_empty());
        s.tick(4500, &mut d);
        assert_eq!(d.len(), 1);
        assert_eq!(d[0].visibility, WordVisibility::Visible);
        let mut d2 = Vec::new();
        s.set_mode(HifzMode::BlurWords, &mut d2);
        assert!(d2.iter().any(|w| w.visibility == WordVisibility::Blurred));
        assert_eq!(s.mode(), HifzMode::BlurWords);
    }

    #[test]
    fn mistake_log_summary_and_resolution() {
        let mut s = session(HifzMode::BlurWords);
        let m = MistakeEvent {
            index: 2,
            kind: MistakeKind::Wrong,
            confidence: 0.9,
            start_frame: 0,
            end_frame: 4,
        };
        s.apply(
            &[
                upd(0, WordStatus::Revealed),
                upd(1, WordStatus::Revealed),
                upd(2, WordStatus::Mistake),
                AlignEvent::Mistake(m),
                upd(3, WordStatus::Revealed),
            ],
            0,
            &mut Vec::new(),
        );
        let sum = s.summary();
        assert_eq!((sum.attempted, sum.correct, sum.wrong), (4, 3, 1));
        assert!((sum.accuracy_percent - 75.0).abs() < 0.01);
        assert_eq!(sum.mistake_log.len(), 1);
        assert_eq!(sum.mistake_log[0].word_in_ayah, 2);
        assert_eq!(sum.ayahs[0].mistakes, 1);
        // Duplicate mistake events don't duplicate the log.
        s.apply(&[AlignEvent::Mistake(m)], 0, &mut Vec::new());
        assert_eq!(s.summary().mistake_log.len(), 1);
        // Self-correction.
        s.apply(
            &[
                upd(2, WordStatus::Revealed),
                AlignEvent::Resolved { index: 2 },
            ],
            0,
            &mut Vec::new(),
        );
        let sum = s.summary();
        assert!(sum.mistake_log[0].resolved);
        assert_eq!(sum.wrong, 0);
        assert!((sum.accuracy_percent - 100.0).abs() < 0.01);
    }

    #[test]
    fn restart_resets_later_words() {
        let mut s = session(HifzMode::HideAll);
        s.apply(
            &[
                upd(0, WordStatus::Revealed),
                upd(1, WordStatus::Revealed),
                upd(2, WordStatus::Revealed),
            ],
            0,
            &mut Vec::new(),
        );
        let mut d = Vec::new();
        s.apply(&[AlignEvent::Restart { index: 1 }], 10, &mut d);
        assert_eq!(s.state(2).status, WordStatus::Pending);
        assert_eq!(s.state(0).status, WordStatus::Revealed);
        assert!(d.iter().any(|w| w.index == 2));
    }

    #[test]
    fn dismiss_with_kind_keeps_coexisting_added_and_regular_marks_independent() {
        let mut s = session(HifzMode::HideAll);
        let wrong = MistakeEvent {
            index: 2,
            kind: MistakeKind::Wrong,
            confidence: 0.9,
            start_frame: 10,
            end_frame: 15,
        };
        let added = MistakeEvent {
            index: 2,
            kind: MistakeKind::Added,
            confidence: 0.7,
            start_frame: 8,
            end_frame: 10,
        };
        s.apply(
            &[
                upd(2, WordStatus::Mistake),
                AlignEvent::Mistake(wrong),
                AlignEvent::Mistake(added),
            ],
            500,
            &mut Vec::new(),
        );
        assert_eq!(s.active_marks().len(), 2);

        // Dismiss ONLY `added = true` on word 2 -> regular `Wrong` mark and `Mistake` status stay!
        let mut d1 = Vec::new();
        assert!(s.dismiss_mistake_with_kind(2, true, &mut d1));
        assert!(d1.is_empty(), "dismissing Added must not reveal word 2");
        assert_eq!(s.state(2).status, WordStatus::Mistake);
        let marks_after_added = s.active_marks();
        assert_eq!(marks_after_added.len(), 1);
        assert_eq!(marks_after_added[0].kind, WordMarkKind::Wrong);
        assert_eq!(marks_after_added[0].status, WordMarkStatus::Mistake);
        assert_eq!(s.dismissed_mistakes().len(), 1);
        assert_eq!(s.dismissed_mistakes()[0].kind, MistakeKind::Added);
        assert!(s.dismissed_mistakes()[0].dismissed && !s.dismissed_mistakes()[0].resolved);

        // Dismiss `added = false` on word 2 -> word 2 becomes Revealed and active_marks is empty
        // (NEVER emitted as WordMarkStatus::Corrected!).
        let mut d2 = Vec::new();
        assert!(s.dismiss_mistake_with_kind(2, false, &mut d2));
        assert_eq!(s.state(2).status, WordStatus::Revealed);
        assert!(s.active_marks().is_empty());
        assert!(s.summary().mistake_log.is_empty());
        assert_eq!(s.dismissed_mistakes().len(), 2);
        assert!(
            s.dismissed_mistakes()
                .iter()
                .all(|e| e.dismissed && !e.resolved)
        );
    }

    // @ai-start
    #[test]
    fn a_dismissed_word_is_not_marked_again_when_reread() {
        let mut s = session(HifzMode::HideAll);
        let wrong = MistakeEvent {
            index: 2,
            kind: MistakeKind::Wrong,
            confidence: 0.9,
            start_frame: 0,
            end_frame: 4,
        };
        let misheard = [upd(2, WordStatus::Mistake), AlignEvent::Mistake(wrong)];
        s.apply(&misheard, 0, &mut Vec::new());
        assert!(s.dismiss_mistake_with_kind(2, false, &mut Vec::new()));

        s.apply(&[AlignEvent::Restart { index: 0 }], 1, &mut Vec::new());
        s.apply(&misheard, 2, &mut Vec::new());

        assert_eq!(s.state(2).status, WordStatus::Revealed);
        assert_eq!(s.summary().wrong, 0);
        assert!(s.active_marks().is_empty());
    }

    #[test]
    fn a_dismissed_added_word_does_not_hide_a_wrong_word() {
        let mut s = session(HifzMode::HideAll);
        let added = MistakeEvent {
            index: 2,
            kind: MistakeKind::Added,
            confidence: 0.7,
            start_frame: 0,
            end_frame: 4,
        };
        s.apply(&[AlignEvent::Mistake(added)], 0, &mut Vec::new());
        assert!(s.dismiss_mistake_with_kind(2, true, &mut Vec::new()));
        s.apply(&[upd(2, WordStatus::Mistake)], 1, &mut Vec::new());
        assert_eq!(s.state(2).status, WordStatus::Mistake);
    }
    // @ai-end

    // @ai-start
    fn wrong(i: u32) -> AlignEvent {
        AlignEvent::Mistake(MistakeEvent {
            index: i,
            kind: MistakeKind::Wrong,
            confidence: 0.9,
            start_frame: 0,
            end_frame: 4,
        })
    }

    #[test]
    fn a_word_misread_again_after_a_correction_has_one_mark() {
        let mut s = session(HifzMode::HideAll);
        let misread = [upd(2, WordStatus::Mistake), wrong(2)];
        s.apply(&misread, 100, &mut Vec::new());
        let reread = [
            upd(2, WordStatus::Revealed),
            AlignEvent::Resolved { index: 2 },
        ];
        s.apply(&reread, 200, &mut Vec::new());
        s.apply(&[AlignEvent::Restart { index: 0 }], 300, &mut Vec::new());
        s.apply(&misread, 300, &mut Vec::new());

        let marks = s.active_marks();
        assert_eq!(marks.len(), 1, "{marks:?}");
        assert_eq!(marks[0].status, WordMarkStatus::Mistake);
        assert_eq!(marks[0].since_ms, 300);
        let log = s.summary().mistake_log;
        assert_eq!(log.len(), 1, "{log:?}");
        assert!(!log[0].resolved);
    }

    #[test]
    fn another_kind_of_mistake_leaves_the_standing_mark_as_it_was() {
        let mut s = session(HifzMode::HideAll);
        s.apply(
            &[upd(2, WordStatus::Mistake), wrong(2)],
            100,
            &mut Vec::new(),
        );
        let omitted = AlignEvent::Mistake(MistakeEvent {
            index: 2,
            kind: MistakeKind::Omitted,
            confidence: 0.9,
            start_frame: 0,
            end_frame: 4,
        });
        s.apply(
            &[upd(2, WordStatus::Skipped), omitted],
            200,
            &mut Vec::new(),
        );
        let marks = s.active_marks();
        assert_eq!(marks.len(), 1, "{marks:?}");
        assert_eq!(
            (marks[0].kind, marks[0].since_ms),
            (WordMarkKind::Wrong, 100)
        );
        assert_eq!(s.summary().mistake_log.len(), 1);
        assert_eq!(s.all_log_entries().len(), 1, "not a new mistake");
    }

    #[test]
    fn a_corrected_word_takes_the_kind_it_is_next_misread_with() {
        let mut s = session(HifzMode::HideAll);
        s.apply(
            &[upd(2, WordStatus::Mistake), wrong(2)],
            100,
            &mut Vec::new(),
        );
        let reread = [
            upd(2, WordStatus::Revealed),
            AlignEvent::Resolved { index: 2 },
        ];
        s.apply(&reread, 200, &mut Vec::new());
        let omitted = AlignEvent::Mistake(MistakeEvent {
            index: 2,
            kind: MistakeKind::Omitted,
            confidence: 0.9,
            start_frame: 0,
            end_frame: 4,
        });
        s.apply(
            &[upd(2, WordStatus::Skipped), omitted],
            300,
            &mut Vec::new(),
        );
        let marks = s.active_marks();
        assert_eq!(marks.len(), 1, "{marks:?}");
        assert_eq!(
            (marks[0].kind, marks[0].status, marks[0].since_ms),
            (WordMarkKind::Missed, WordMarkStatus::Mistake, 300)
        );
    }

    /// What the aligner sends when the reader goes back from word `upto` to the start.
    fn go_back(s: &mut HifzSession, upto: u32) {
        let mut events: Vec<AlignEvent> = (0..upto).map(|i| upd(i, WordStatus::Pending)).collect();
        events.push(upd(0, WordStatus::Current));
        events.push(AlignEvent::Restart { index: 0 });
        s.apply(&events, 100, &mut Vec::new());
    }

    fn read(s: &mut HifzSession, words: std::ops::Range<u32>) {
        let events: Vec<AlignEvent> = words.map(|i| upd(i, WordStatus::Revealed)).collect();
        s.apply(&events, 0, &mut Vec::new());
    }

    fn ayahs_of(summary: &SessionSummary) -> Vec<u16> {
        summary.ayahs.iter().map(|a| a.ayah).collect()
    }

    #[test]
    fn repeating_an_earlier_ayah_keeps_the_later_ones_in_the_report() {
        let mut s = session(HifzMode::HideAll);
        read(&mut s, 0..10);
        go_back(&mut s, 10);
        read(&mut s, 0..4);
        let sum = s.summary();
        assert_eq!((sum.attempted, sum.correct), (10, 10));
        assert_eq!(ayahs_of(&sum), [1, 2, 3]);
        assert_eq!(s.state(5).status, WordStatus::Pending);
    }

    #[test]
    fn a_mistake_gone_back_over_stays_in_the_report_until_dismissed() {
        let mut s = session(HifzMode::HideAll);
        read(&mut s, 0..8);
        s.apply(&[upd(8, WordStatus::Mistake), wrong(8)], 0, &mut Vec::new());
        // A bare restart, without the aligner's updates before it.
        s.apply(&[AlignEvent::Restart { index: 0 }], 100, &mut Vec::new());
        assert_eq!((s.summary().attempted, s.summary().wrong), (9, 1));
        assert!(s.dismiss_mistake(8, &mut Vec::new()));
        assert_eq!((s.summary().correct, s.summary().wrong), (9, 0));
    }

    #[test]
    fn a_misread_hinted_word_does_not_end_the_hints() {
        let mut s = session(HifzMode::ProgressiveReveal);
        let mut d = Vec::new();
        s.tick(4500, &mut d);
        assert_eq!(d.len(), 1);
        s.apply(
            &[
                upd(0, WordStatus::Mistake),
                upd(1, WordStatus::Revealed),
                upd(2, WordStatus::Current),
            ],
            5000,
            &mut Vec::new(),
        );
        d.clear();
        s.tick(9500, &mut d);
        assert_eq!(d.len(), 1);
        assert_eq!((d[0].index, d[0].visibility), (2, WordVisibility::Visible));
    }

    #[test]
    fn a_skipped_hinted_word_restarts_the_stall_clock() {
        let mut s = session(HifzMode::ProgressiveReveal);
        s.tick(4500, &mut Vec::new());
        s.apply(
            &[upd(0, WordStatus::Skipped), upd(1, WordStatus::Current)],
            20_000,
            &mut Vec::new(),
        );
        let mut d = Vec::new();
        s.tick(21_000, &mut d);
        assert!(d.is_empty(), "{d:?}");
        s.tick(24_000, &mut d);
        assert_eq!(d.len(), 1);
        assert_eq!(d[0].index, 1);
    }

    #[test]
    fn reading_il_shows_the_whole_mushaf_word_of_ilyasin() {
        let r = Arc::new(
            ReferenceIndex::from_json_bytes(crate::marks::tests::SAFFAT.as_bytes()).expect("ref"),
        );
        let mut s = HifzSession::new(&r, 0, 5, HifzMode::HideAll);
        let mut d = Vec::new();
        s.apply(
            &[
                upd(0, WordStatus::Revealed),
                upd(1, WordStatus::Revealed),
                upd(2, WordStatus::Revealed),
            ],
            0,
            &mut d,
        );
        assert_eq!(s.revealed_through(), Some(RevealedThrough::new(37, 130, 3)));
        assert!(
            d.iter()
                .any(|w| w.index == 3 && w.visibility == WordVisibility::Visible),
            "{d:?}"
        );

        d.clear();
        s.peek_next_word(&mut d);
        assert_eq!(d.iter().map(|w| w.index).collect::<Vec<_>>(), [4]);
    }
    // @ai-end

    #[test]
    fn repeated_peek_next_word_advances_across_words_ayahs_and_clamps_at_passage_end() {
        let mut s = session(HifzMode::HideAll);
        // Passage 1:1..=1:3 has 4 + 4 + 2 = 10 words.
        assert_eq!(s.len(), 10);
        assert_eq!(s.revealed_through(), None);

        let expected: [(u16, u16, u16); 10] = [
            (1, 1, 1),
            (1, 1, 2),
            (1, 1, 3),
            (1, 1, 4),
            (1, 2, 1),
            (1, 2, 2),
            (1, 2, 3),
            (1, 2, 4),
            (1, 3, 1),
            (1, 3, 2),
        ];

        for (step, &(surah, ayah, pos)) in expected.iter().enumerate() {
            let mut d = Vec::new();
            s.peek_next_word(&mut d);
            assert_eq!(
                d.len(),
                1,
                "tap {} should reveal exactly 1 word ({surah}:{ayah}:{pos})",
                step + 1
            );
            assert_eq!(d[0].index, step as u32);
            assert_eq!(d[0].surah, surah);
            assert_eq!(d[0].ayah, ayah);
            assert_eq!(d[0].word_in_ayah, pos - 1);
            assert!(d[0].peeked);
            assert_eq!(d[0].visibility, WordVisibility::Visible);
            assert_eq!(
                s.revealed_through(),
                Some(RevealedThrough::new(surah, ayah, pos))
            );
            assert_eq!(s.summary().peeks, (step + 1) as u32);
        }

        // Passage-end clamping: subsequent peek_next_word and peek_next_ayah are clean no-ops.
        let mut extra_word = Vec::new();
        s.peek_next_word(&mut extra_word);
        assert!(extra_word.is_empty());
        assert_eq!(s.revealed_through(), Some(RevealedThrough::new(1, 3, 2)));
        assert_eq!(s.summary().peeks, 10);

        let mut extra_ayah = Vec::new();
        s.peek_next_ayah(&mut extra_ayah);
        assert!(extra_ayah.is_empty());
        assert_eq!(s.revealed_through(), Some(RevealedThrough::new(1, 3, 2)));
        assert_eq!(s.summary().peeks, 10);
    }

    #[test]
    fn repeated_peek_next_ayah_advances_across_ayahs_and_clamps_at_passage_end() {
        use crate::marks::WHOLE_AYAH;

        let mut s = session(HifzMode::HideAll);

        // Tap 1: 1:1 (4 words)
        let mut d1 = Vec::new();
        s.peek_next_ayah(&mut d1);
        assert_eq!(d1.len(), 4);
        assert!(d1.iter().all(|w| w.surah == 1 && w.ayah == 1 && w.peeked));
        assert!(d1.iter().all(|w| w.visibility == WordVisibility::Visible));
        assert_eq!(
            s.revealed_through(),
            Some(RevealedThrough::new(1, 1, WHOLE_AYAH))
        );
        assert_eq!(s.summary().peeks, 1);

        // Tap 2: 1:2 (4 words)
        let mut d2 = Vec::new();
        s.peek_next_ayah(&mut d2);
        assert_eq!(d2.len(), 4);
        assert!(d2.iter().all(|w| w.surah == 1 && w.ayah == 2 && w.peeked));
        assert_eq!(
            s.revealed_through(),
            Some(RevealedThrough::new(1, 2, WHOLE_AYAH))
        );
        assert_eq!(s.summary().peeks, 2);

        // Tap 3: 1:3 (2 words)
        let mut d3 = Vec::new();
        s.peek_next_ayah(&mut d3);
        assert_eq!(d3.len(), 2);
        assert!(d3.iter().all(|w| w.surah == 1 && w.ayah == 3 && w.peeked));
        assert_eq!(
            s.revealed_through(),
            Some(RevealedThrough::new(1, 3, WHOLE_AYAH))
        );
        assert_eq!(s.summary().peeks, 3);

        // Tap 4+: clamped at passage end 1:3
        let mut d4 = Vec::new();
        s.peek_next_ayah(&mut d4);
        assert!(d4.is_empty());
        assert_eq!(
            s.revealed_through(),
            Some(RevealedThrough::new(1, 3, WHOLE_AYAH))
        );
        assert_eq!(s.summary().peeks, 3);

        let mut d5 = Vec::new();
        s.peek_next_word(&mut d5);
        assert!(d5.is_empty());
        assert_eq!(s.summary().peeks, 3);
    }

    #[test]
    fn interleaved_peek_word_and_peek_ayah_and_post_recitation_advance() {
        use crate::marks::WHOLE_AYAH;

        // 1. Peek Ayah -> Peek Word lands on word 1 of the NEXT ayah; Peek Ayah finishes that ayah.
        let mut s = session(HifzMode::HideAll);
        let mut d = Vec::new();
        s.peek_next_ayah(&mut d);
        assert_eq!(d.len(), 4);
        assert_eq!(
            s.revealed_through(),
            Some(RevealedThrough::new(1, 1, WHOLE_AYAH))
        );

        d.clear();
        s.peek_next_word(&mut d);
        assert_eq!(d.len(), 1);
        assert_eq!((d[0].surah, d[0].ayah, d[0].word_in_ayah), (1, 2, 0));
        assert_eq!(s.revealed_through(), Some(RevealedThrough::new(1, 2, 1)));

        d.clear();
        s.peek_next_word(&mut d);
        assert_eq!(d.len(), 1);
        assert_eq!((d[0].surah, d[0].ayah, d[0].word_in_ayah), (1, 2, 1));
        assert_eq!(s.revealed_through(), Some(RevealedThrough::new(1, 2, 2)));

        // Peek Ayah mid-ayah reveals ONLY remaining words (indices 2 and 3 of 1:2).
        d.clear();
        s.peek_next_ayah(&mut d);
        assert_eq!(d.len(), 2);
        assert_eq!((d[0].surah, d[0].ayah, d[0].word_in_ayah), (1, 2, 2));
        assert_eq!((d[1].surah, d[1].ayah, d[1].word_in_ayah), (1, 2, 3));
        assert_eq!(
            s.revealed_through(),
            Some(RevealedThrough::new(1, 2, WHOLE_AYAH))
        );

        // Peek Word after Peek Ayah on 1:2 jumps to first word of 1:3.
        d.clear();
        s.peek_next_word(&mut d);
        assert_eq!(d.len(), 1);
        assert_eq!((d[0].surah, d[0].ayah, d[0].word_in_ayah), (1, 3, 0));
        assert_eq!(s.revealed_through(), Some(RevealedThrough::new(1, 3, 1)));

        // 2. Reciting words 0..3 of 1:1 and peeking word 4 (last word of 1:1), then peeking again
        //    MUST advance into 1:2 without dead-ending (exact Gate 2 R3 trace).
        let mut s2 = session(HifzMode::HideAll);
        s2.apply(
            &[
                upd(0, WordStatus::Revealed),
                upd(1, WordStatus::Revealed),
                upd(2, WordStatus::Revealed),
                upd(3, WordStatus::Current),
            ],
            100,
            &mut Vec::new(),
        );
        assert_eq!(s2.revealed_through(), Some(RevealedThrough::new(1, 1, 3)));

        let mut p1 = Vec::new();
        s2.peek_next_word(&mut p1);
        assert_eq!(p1.len(), 1);
        assert_eq!((p1[0].surah, p1[0].ayah, p1[0].word_in_ayah), (1, 1, 3));
        assert_eq!(s2.revealed_through(), Some(RevealedThrough::new(1, 1, 4)));

        // Previously recited words 0..3 keep clean credit (`!peeked`).
        assert!(!s2.state(0).peeked && !s2.state(1).peeked && !s2.state(2).peeked);

        let mut p2 = Vec::new();
        s2.peek_next_word(&mut p2);
        assert_eq!(p2.len(), 1);
        assert_eq!((p2[0].surah, p2[0].ayah, p2[0].word_in_ayah), (1, 2, 0));
        assert_eq!(s2.revealed_through(), Some(RevealedThrough::new(1, 2, 1)));

        let mut p3 = Vec::new();
        s2.peek_next_ayah(&mut p3);
        assert_eq!(p3.len(), 3);
        assert_eq!((p3[0].surah, p3[0].ayah, p3[0].word_in_ayah), (1, 2, 1));
        assert_eq!((p3[2].surah, p3[2].ayah, p3[2].word_in_ayah), (1, 2, 3));
        assert_eq!(
            s2.revealed_through(),
            Some(RevealedThrough::new(1, 2, WHOLE_AYAH))
        );
    }

    #[test]
    fn cross_surah_session_peeking_and_empty_session_safety() {
        let r = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("fixture"));
        // 1:7 (9 words), 2:1 (1 word), 2:2 (7 words)
        let (a, b) = r.passage_range((1, 7), (2, 2)).expect("range");
        let mut s = HifzSession::new(&r, a, b, HifzMode::HideAll);

        // Reveal all 9 words of 1:7 via peek_next_ayah.
        let mut d = Vec::new();
        s.peek_next_ayah(&mut d);
        assert_eq!(d.len(), 9);
        assert!(d.iter().all(|w| w.surah == 1 && w.ayah == 7));

        // Next peek_next_word crosses surah boundary 1:7 -> 2:1 word 1.
        d.clear();
        s.peek_next_word(&mut d);
        assert_eq!(d.len(), 1);
        assert_eq!((d[0].surah, d[0].ayah, d[0].word_in_ayah), (2, 1, 0));
        assert_eq!(s.revealed_through(), Some(RevealedThrough::new(2, 1, 1)));

        // 2:1 has only 1 word, so the very next peek_next_word crosses 2:1 -> 2:2 word 1!
        d.clear();
        s.peek_next_word(&mut d);
        assert_eq!(d.len(), 1);
        assert_eq!((d[0].surah, d[0].ayah, d[0].word_in_ayah), (2, 2, 0));
        assert_eq!(s.revealed_through(), Some(RevealedThrough::new(2, 2, 1)));

        // Empty session does not panic and emits nothing.
        let mut empty = HifzSession::new(&r, 0, 0, HifzMode::HideAll);
        d.clear();
        empty.peek_next_word(&mut d);
        empty.peek_next_ayah(&mut d);
        assert!(d.is_empty());
        assert_eq!(empty.revealed_through(), None);
        assert_eq!(empty.summary().peeks, 0);
    }
}
