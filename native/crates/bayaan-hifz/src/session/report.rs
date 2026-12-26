//! Dismissing mistakes, the marks still shown, and the session result card.

use super::*;
use crate::aligner::{MistakeKind, WordStatus};
use crate::marks::{RecitationWordMark, WordMarkKind, WordMarkStatus};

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

impl HifzSession {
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
