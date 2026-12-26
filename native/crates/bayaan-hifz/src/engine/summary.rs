//! What the take shows: snapshot, summary, marks and the cursor.

use super::*;

impl HifzPipeline {
    /// Current number of active or hold-deferred second-look checks (`<= CHECK_QUEUE_CAP` active).
    #[must_use]
    pub fn pending_judge_count(&self) -> usize {
        self.pending_checks.len() + self.deferred_checks.len()
    }

    /// Second-look verification diagnostics.
    #[must_use]
    pub fn judge_stats(&self) -> JudgeStats {
        self.judge_stats
    }

    /// Full UI snapshot of every passage word (initial paint or screen resume).
    #[must_use]
    pub fn snapshot(&self) -> Vec<WordState> {
        self.session.snapshot()
    }

    /// Current session summary (combining any archived prior segments from the same free-recitation
    /// take with the currently active passage segment so Surah transitions and window continuations
    /// never lose previously recited ayahs, mistakes, or peeks).
    #[must_use]
    pub fn summary(&self) -> SessionSummary {
        if self.take_archive.is_empty() {
            return self.session.summary();
        }
        let mut word_outcomes = self.take_archive.word_outcomes.clone();
        let mut ayah_order = self.take_archive.ayah_order.clone();
        let mut seen_ayahs: HashSet<(u16, u16)> = ayah_order.iter().copied().collect();
        let mut live_ayahs: HashSet<(u16, u16)> = HashSet::new();

        for i in 0..self.session.len() {
            let st = self.session.state(i);
            live_ayahs.insert((st.surah, st.ayah));
            if let Some(status) = self.session.settled_status(i) {
                word_outcomes.insert((st.surah, st.ayah, st.word_in_ayah), (status, st.peeked));
                if seen_ayahs.insert((st.surah, st.ayah)) {
                    ayah_order.push((st.surah, st.ayah));
                }
            }
        }

        let mut per_ayah_words: HashMap<(u16, u16), Vec<(WordStatus, bool)>> = HashMap::new();
        let (mut clean, mut peeked, mut wrong, mut skipped) = (0u32, 0u32, 0u32, 0u32);
        for (&(surah, ayah, _), &(status, is_peeked)) in &word_outcomes {
            match status {
                WordStatus::Revealed if is_peeked => peeked += 1,
                WordStatus::Revealed => clean += 1,
                WordStatus::Mistake => wrong += 1,
                WordStatus::Skipped => skipped += 1,
                _ => {}
            }
            per_ayah_words
                .entry((surah, ayah))
                .or_default()
                .push((status, is_peeked));
        }

        let mut ayahs = Vec::with_capacity(ayah_order.len());
        let mut archived_only_words = 0u32;
        for (surah, ayah) in ayah_order {
            let Some(entries) = per_ayah_words.get(&(surah, ayah)) else {
                continue;
            };
            let ayah_words = self
                .reference
                .words_in_ayah(surah, ayah)
                .unwrap_or(entries.len() as u16)
                .max(entries.len() as u16);
            if !live_ayahs.contains(&(surah, ayah)) {
                archived_only_words = archived_only_words.saturating_add(u32::from(ayah_words));
            }
            let (mut a_correct, mut a_mistakes, mut a_peeked) = (0u16, 0u16, 0u16);
            for &(status, is_peeked) in entries {
                match status {
                    WordStatus::Revealed if is_peeked => a_peeked = a_peeked.saturating_add(1),
                    WordStatus::Revealed => a_correct = a_correct.saturating_add(1),
                    WordStatus::Mistake | WordStatus::Skipped => {
                        a_mistakes = a_mistakes.saturating_add(1)
                    }
                    _ => {}
                }
            }
            if a_correct + a_mistakes + a_peeked > 0 {
                ayahs.push(AyahSummary {
                    surah,
                    ayah,
                    words: ayah_words,
                    correct: a_correct,
                    mistakes: a_mistakes,
                    peeked: a_peeked,
                });
            }
        }

        let attempted = clean + peeked + wrong + skipped;
        let total_words = (self.session.len() as u32)
            .saturating_add(archived_only_words)
            .max(attempted);
        let accuracy_percent = if attempted == 0 {
            0.0
        } else {
            (clean as f32 + 0.5 * peeked as f32) / attempted as f32 * 100.0
        };
        let progress = if total_words == 0 {
            0.0
        } else {
            (attempted as f32 / total_words as f32).clamp(0.0, 1.0)
        };

        let live_log = self.session.all_log_entries();
        let mut combined_log = one_row_a_word(self.take_archive.mistake_log.iter().chain(live_log));
        combined_log.retain(|x| {
            !live_log
                .iter()
                .any(|e| e.dismissed && e.place() == x.place())
        });

        SessionSummary {
            total_words,
            attempted,
            correct: clean,
            wrong,
            skipped,
            peeks: self
                .take_archive
                .peeks
                .saturating_add(self.session.peek_count()),
            accuracy_percent,
            progress,
            ayahs,
            mistake_log: combined_log,
        }
    }

    /// The index of a word in the current passage, or `u32::MAX` when it is not in it.
    pub(super) fn passage_index(&self, surah: u16, ayah: u16, word_in_ayah: u16) -> u32 {
        let (first, count) = (self.aligner.first_global(), self.aligner.word_count());
        self.reference
            .ayah_word_range(surah, ayah)
            .and_then(|(start, _)| (start + u32::from(word_in_ayah)).checked_sub(first))
            .filter(|&i| (i as usize) < count)
            .unwrap_or(u32::MAX)
    }

    /// Current masking mode.
    #[must_use]
    pub fn mode(&self) -> HifzMode {
        self.session.mode()
    }

    /// Whether unrecited text is currently hidden (`recitationHideText`).
    #[must_use]
    pub fn is_hide_text(&self) -> bool {
        self.session.is_hide_text()
    }

    /// Current forward reveal cursor (`reveal.ts::RevealedThrough`).
    #[must_use]
    pub fn revealed_through(&self) -> Option<RevealedThrough> {
        match (
            self.take_archive.revealed_through,
            self.session.revealed_through(),
        ) {
            (Some(a), Some(b)) => Some(advance_revealed(Some(a), b)),
            (Some(a), None) => Some(a),
            (None, b) => b,
        }
    }

    /// Current `(surah, ayah, word_in_ayah)` of the active recitation cursor (`None` while
    /// still acquiring in free-recitation mode so premature page turns never happen).
    #[must_use]
    pub fn current_verse_location(&self) -> Option<(u16, u16, u16)> {
        if self.acquire.is_some() {
            return None;
        }
        self.session.current_verse_location()
    }

    /// Active visible mistake marks for canvas rendering & `mark_at_char` (preserving marks from
    /// earlier locked segments in the same free-recitation take).
    #[must_use]
    pub fn active_marks(&self) -> Vec<RecitationWordMark> {
        if self.take_archive.marks.is_empty() {
            return self.session.active_marks();
        }
        let mut dismissed_keys: HashSet<(u16, u16, u16, bool)> = self
            .take_archive
            .mistake_log
            .iter()
            .filter(|e| e.dismissed)
            .map(|e| {
                (
                    e.surah,
                    e.ayah,
                    e.word_in_ayah,
                    e.kind == MistakeKind::Added,
                )
            })
            .collect();
        for e in self.session.all_log_entries() {
            if e.dismissed {
                dismissed_keys.insert((
                    e.surah,
                    e.ayah,
                    e.word_in_ayah,
                    e.kind == MistakeKind::Added,
                ));
            }
        }
        let mut out: Vec<RecitationWordMark> = self
            .take_archive
            .marks
            .iter()
            .filter(|m| {
                !dismissed_keys.contains(&(m.surah, m.ayah, m.word, m.kind == WordMarkKind::Added))
            })
            .copied()
            .collect();
        for m in self.session.active_marks() {
            let key = (m.surah, m.ayah, m.word, m.kind == WordMarkKind::Added);
            if dismissed_keys.contains(&key) {
                continue;
            }
            if let Some(slot) = out
                .iter_mut()
                .find(|x| (x.surah, x.ayah, x.word, x.kind == WordMarkKind::Added) == key)
            {
                if !keeps_standing(slot, &m) {
                    *slot = m;
                }
            } else {
                out.push(m);
            }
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
}
