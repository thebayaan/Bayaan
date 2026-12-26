//! The take archive kept across passages, and the word outcomes read from it.

use super::*;

/// Accumulated take-wide recitation history preserved across free-recitation Surah transitions,
/// relocations, mid-take Basmala re-acquisitions, and automatic 60-ayah / 1,500-word window
/// continuations so prior recited ayahs, mistakes, peeks, and Hide-Text progress are never wiped.
#[derive(Debug, Default)]
pub(super) struct TakeArchive {
    /// Settled/attempted word outcomes keyed by `(surah, ayah, word_in_ayah)`: `(status, peeked)`.
    pub(super) word_outcomes: HashMap<(u16, u16, u16), (WordStatus, bool)>,
    /// First-seen order of archived `(surah, ayah)` pairs.
    pub(super) ayah_order: Vec<(u16, u16)>,
    /// Total peek actions (`peek_words + peek_ayahs`) accumulated from archived segments.
    pub(super) peeks: u32,
    /// Mistake log entries (active, resolved, and dismissed) archived from prior segments.
    pub(super) mistake_log: Vec<MistakeLogEntry>,
    /// Visible/resolved canvas mistake marks archived from prior segments.
    pub(super) marks: Vec<RecitationWordMark>,
    /// Monotonic `revealed_through` preserved across segment transitions.
    pub(super) revealed_through: Option<RevealedThrough>,
}

impl TakeArchive {
    pub(super) fn is_empty(&self) -> bool {
        self.word_outcomes.is_empty()
            && self.peeks == 0
            && self.mistake_log.is_empty()
            && self.marks.is_empty()
            && self.revealed_through.is_none()
    }

    fn upsert_log_entry(&mut self, entry: MistakeLogEntry) {
        let key = (
            entry.surah,
            entry.ayah,
            entry.word_in_ayah,
            entry.kind == MistakeKind::Added,
        );
        if let Some(existing) = self.mistake_log.iter_mut().find(|e| {
            (
                e.surah,
                e.ayah,
                e.word_in_ayah,
                e.kind == MistakeKind::Added,
            ) == key
        }) {
            // A standing mistake keeps the kind it was first given.
            if existing.resolved || existing.dismissed || entry.resolved || entry.dismissed {
                *existing = entry;
            }
        } else {
            self.mistake_log.push(entry);
        }
    }

    fn upsert_mark(&mut self, mark: RecitationWordMark) {
        let key = (
            mark.surah,
            mark.ayah,
            mark.word,
            mark.kind == WordMarkKind::Added,
        );
        if let Some(existing) = self
            .marks
            .iter_mut()
            .find(|m| (m.surah, m.ayah, m.word, m.kind == WordMarkKind::Added) == key)
        {
            if keeps_standing(existing, &mark) {
                return;
            }
            *existing = mark;
        } else {
            self.marks.push(mark);
        }
    }

    pub(super) fn dismiss_coord(
        &mut self,
        surah: u16,
        ayah: u16,
        word_in_ayah: u16,
        added: bool,
    ) -> bool {
        let mut changed = false;
        for e in &mut self.mistake_log {
            if e.surah == surah
                && e.ayah == ayah
                && e.word_in_ayah == word_in_ayah
                && (e.kind == MistakeKind::Added) == added
                && !e.dismissed
            {
                e.dismissed = true;
                e.resolved = false;
                changed = true;
            }
        }
        let before = self.marks.len();
        self.marks.retain(|m| {
            !(m.surah == surah
                && m.ayah == ayah
                && m.word == word_in_ayah
                && (m.kind == WordMarkKind::Added) == added)
        });
        if self.marks.len() != before {
            changed = true;
        }
        if !added
            && let Some((status, _)) = self.word_outcomes.get_mut(&(surah, ayah, word_in_ayah))
            && matches!(*status, WordStatus::Mistake | WordStatus::Skipped)
        {
            *status = WordStatus::Revealed;
            changed = true;
        }
        changed
    }
}

/// A standing mistake keeps the kind and time it was first given (`v1/marks.ts::shownV1`).
pub(super) fn keeps_standing(old: &RecitationWordMark, new: &RecitationWordMark) -> bool {
    old.status == WordMarkStatus::Mistake && new.status == WordMarkStatus::Mistake
}

impl HifzPipeline {
    /// The outcome of every word of the take, in the passages left behind and on the page: one
    /// row a word, in Quran order. These are the words a saved take has rows for: those read or
    /// marked. A word only peeked at or never read has none, and no word has one while mistake
    /// checking is off. A dismissed mistake, or one read again right, is [`WordStatus::Revealed`];
    /// [`Self::dismissed_mistakes`] and [`Self::active_marks`] say which, and hold the added
    /// sounds, which have no row here. `visibility` is always `Visible`, and whether the text was
    /// hidden when a word was judged is not kept. As in [`StepDiff::new_mistakes`], `index`
    /// counts in the current passage, and is `u32::MAX` for a word outside it.
    #[must_use]
    pub fn take_word_outcomes(&self) -> Vec<WordState> {
        if !self.check_mistakes {
            return Vec::new();
        }
        let mut outcomes = self.take_archive.word_outcomes.clone();
        for i in 0..self.session.len() {
            if let Some(status) = self.session.settled_status(i) {
                let st = self.session.state(i);
                outcomes.insert((st.surah, st.ayah, st.word_in_ayah), (status, st.peeked));
            }
        }
        let mut words: Vec<WordState> = outcomes
            .into_iter()
            .map(
                |((surah, ayah, word_in_ayah), (status, peeked))| WordState {
                    index: self.passage_index(surah, ayah, word_in_ayah),
                    surah,
                    ayah,
                    word_in_ayah,
                    status,
                    visibility: WordVisibility::Visible,
                    peeked,
                },
            )
            .collect();
        words.sort_unstable_by_key(|w| (w.surah, w.ayah, w.word_in_ayah));
        words
    }

    /// Archives all settled/attempted words, mistakes, dismissed entries, peeks, active marks, and
    /// monotonic `revealed_through` from the current `self.session` into `self.take_archive`
    /// before switching segments (mid-take Basmala, Surah relocation, or window continuation).
    pub(super) fn archive_current_session(&mut self) {
        // The session is replaced next, and its log with it.
        self.collect_unreported();
        self.reported_log_len = 0;
        if let Some(r) = self.session.revealed_through() {
            self.take_archive.revealed_through =
                Some(advance_revealed(self.take_archive.revealed_through, r));
        }
        self.take_archive.peeks = self
            .take_archive
            .peeks
            .saturating_add(self.session.peek_count());
        if self.session.is_empty() {
            return;
        }
        for i in 0..self.session.len() {
            let st = self.session.state(i);
            if let Some(status) = self.session.settled_status(i) {
                if !self.take_archive.ayah_order.contains(&(st.surah, st.ayah)) {
                    self.take_archive.ayah_order.push((st.surah, st.ayah));
                }
                self.take_archive
                    .word_outcomes
                    .insert((st.surah, st.ayah, st.word_in_ayah), (status, st.peeked));
            }
        }
        for &entry in self.session.all_log_entries() {
            self.take_archive.upsert_log_entry(entry);
            if entry.dismissed {
                self.take_archive.dismiss_coord(
                    entry.surah,
                    entry.ayah,
                    entry.word_in_ayah,
                    entry.kind == MistakeKind::Added,
                );
            }
        }
        for mark in self.session.active_marks() {
            self.take_archive.upsert_mark(mark);
        }
    }
}
