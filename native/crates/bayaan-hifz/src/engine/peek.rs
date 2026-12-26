//! Peeking ahead and dismissing mistakes.

use super::*;

type PeekFn = fn(Option<RevealedThrough>, (u16, u16), &dyn RevealSource) -> RevealedThrough;

impl HifzPipeline {
    /// A passage kept after a basmala is off the apps' page while the next one is looked for:
    /// its words are not reported, or they would show alone on the emptied page.
    pub(super) fn on_the_page(&self, mut words: Vec<WordState>) -> Vec<WordState> {
        if self.acquire.is_some() {
            words.clear();
        }
        words
    }

    /// Peeks the next hidden word (`reveal.ts::peekWord`), advancing `revealed_through` across
    /// word, ayah, and surah boundaries via `self.reference`, and returns all newly revealed
    /// passage word states. While free recitation is still finding the reader's place there is no
    /// passage: only `revealed_through` moves, from the take's hint ayah if nothing is revealed.
    pub fn peek_next_word(&mut self) -> Vec<WordState> {
        if self.acquire.is_some() {
            self.peek_while_acquiring(peek_word, false);
            return Vec::new();
        }
        let mut diffs = Vec::new();
        self.session
            .peek_next_word_with_source(self.reference.as_ref(), &mut diffs);
        diffs
    }

    /// Peeks the rest of the current ayah, or the entire next ayah when the current ayah is
    /// already completely revealed (`reveal.ts::peekAyah`), advancing `revealed_through` via
    /// `self.reference`, and returns all newly revealed passage word states. While still finding
    /// the reader's place it behaves as [`Self::peek_next_word`] does.
    pub fn peek_next_ayah(&mut self) -> Vec<WordState> {
        if self.acquire.is_some() {
            self.peek_while_acquiring(peek_ayah, true);
            return Vec::new();
        }
        let mut diffs = Vec::new();
        self.session
            .peek_next_ayah_with_source(self.reference.as_ref(), &mut diffs);
        diffs
    }

    /// A peek must not lock the take: that would drop what was heard and put the reader on a
    /// passage they may have left (`RecitationTrackingService.ts::peekRecitation`).
    fn peek_while_acquiring(&mut self, peek: PeekFn, is_ayah: bool) {
        let start = self
            .free_follow
            .as_ref()
            .and_then(|f| f.hint.or_else(|| f.page_ayat.first().copied()))
            .unwrap_or((1, 1));
        let prev = self.revealed_through();
        let next = peek(prev, start, self.reference.as_ref());
        if prev == Some(next) {
            return;
        }
        self.session.count_peek(next, is_ayah);
        if let Some(acq) = self.acquire.as_mut() {
            acq.peeks.push((prev, next));
        }
    }

    /// Dismisses a mistake on `word_index` ("I read it correctly") filtered strictly by `added`
    /// (`MistakeKind::Added` vs regular `Wrong`/`Omitted`), removing any matching pending
    /// second-look check without touching coexisting marks of the opposite `added` discriminator.
    pub fn dismiss_mistake_with_kind(&mut self, word_index: u32, added: bool) -> StepDiff {
        self.deferred_checks.retain_mut(|d| {
            if d.kind.is_added() != added {
                return true;
            }
            if added {
                return d.event.index != word_index;
            }
            match &mut d.kind {
                PendingCheckKind::SkippedPassage { word_indices } => {
                    word_indices.retain(|&idx| idx != word_index);
                    !word_indices.is_empty()
                }
                _ => d.event.index != word_index,
            }
        });
        self.pending_checks.retain_mut(|c| {
            if c.kind.is_added() != added {
                return true;
            }
            if added {
                return c.word_index != word_index;
            }
            match &mut c.kind {
                PendingCheckKind::SkippedPassage { word_indices } => {
                    word_indices.retain(|&idx| idx != word_index);
                    !word_indices.is_empty()
                }
                _ => c.word_index != word_index,
            }
        });
        self.ev_scratch.clear();
        self.aligner
            .dismiss_kind(word_index, added, &mut self.ev_scratch);
        let mut diff = self.apply_answer_events();
        let mut extra_updates = Vec::new();
        let dismissed_live =
            self.session
                .dismiss_mistake_with_kind(word_index, added, &mut extra_updates);
        let dismissed_archive = if (word_index as usize) < self.session.len() {
            let st = self.session.state(word_index as usize);
            self.take_archive
                .dismiss_coord(st.surah, st.ayah, st.word_in_ayah, added)
        } else {
            false
        };
        if dismissed_archive {
            // The mark came from an earlier passage: this one's log does not hold the dismissal.
            self.session.seed_dismissed(word_index, added);
        }
        if dismissed_live || dismissed_archive {
            for u in self.on_the_page(extra_updates) {
                if !diff.word_updates.iter().any(|w| w.index == u.index) {
                    diff.word_updates.push(u);
                }
            }
            diff.summary = self.summary();
        }
        diff
    }

    /// Dismisses a mistake on `word_index` ("I read it correctly"), preferring a regular
    /// (`Wrong`/`Omitted`) mark if present and falling back to `Added` when only `Added` exists.
    pub fn dismiss_mistake(&mut self, word_index: u32) -> StepDiff {
        let has_regular = self
            .pending_checks
            .iter()
            .any(|c| c.word_index == word_index && !c.kind.is_added())
            || self
                .session
                .all_log_entries()
                .iter()
                .any(|e| e.index == word_index && e.kind != MistakeKind::Added && !e.dismissed);
        self.dismiss_mistake_with_kind(word_index, !has_regular)
    }

    /// Returns all mistakes explicitly dismissed by the reader during this take.
    #[must_use]
    pub fn dismissed_mistakes(&self) -> Vec<MistakeLogEntry> {
        let mut out: Vec<MistakeLogEntry> = self
            .take_archive
            .mistake_log
            .iter()
            .filter(|e| e.dismissed)
            .copied()
            .collect();
        for e in self.session.dismissed_mistakes() {
            let key = (
                e.surah,
                e.ayah,
                e.word_in_ayah,
                e.kind == MistakeKind::Added,
            );
            if !out.iter().any(|x| {
                (
                    x.surah,
                    x.ayah,
                    x.word_in_ayah,
                    x.kind == MistakeKind::Added,
                ) == key
            }) {
                out.push(e);
            }
        }
        out
    }
}
