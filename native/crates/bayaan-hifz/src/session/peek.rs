//! Peeks: showing the next word or ayah, and the passage-only reveal source behind it.

use super::*;
use crate::aligner::WordStatus;
use crate::marks::{RevealSource, RevealedThrough, is_revealed, peek_ayah, peek_word};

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

impl HifzSession {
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
}
