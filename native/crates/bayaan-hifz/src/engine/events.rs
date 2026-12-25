//! Applying aligner events and building step diffs.

use super::*;

impl HifzPipeline {
    /// Every live mistake no returned diff has carried yet, oldest first.
    pub(super) fn take_new_mistakes(&mut self) -> Vec<MistakeLogEntry> {
        self.collect_unreported();
        let mut out = std::mem::take(&mut self.unreported);
        let dismissed = self.dismissed_mistakes();
        out.retain(|e| {
            !e.dismissed
                && !dismissed.iter().any(|d| {
                    (
                        d.surah,
                        d.ayah,
                        d.word_in_ayah,
                        d.kind == MistakeKind::Added,
                    ) == (
                        e.surah,
                        e.ayah,
                        e.word_in_ayah,
                        e.kind == MistakeKind::Added,
                    )
                })
        });
        // An entry may come from a passage since replaced, and the apps look its word up by
        // index: it counts in the current passage, or names no word.
        for e in &mut out {
            e.index = self.passage_index(e.surah, e.ayah, e.word_in_ayah);
        }
        out
    }

    pub(super) fn collect_unreported(&mut self) {
        let log = self.session.all_log_entries();
        self.unreported
            .extend(log.iter().skip(self.reported_log_len));
        self.reported_log_len = log.len();
    }

    pub(super) fn noop_step_diff(&mut self) -> StepDiff {
        StepDiff {
            word_updates: Vec::new(),
            new_mistakes: self.take_new_mistakes(),
            judge_requests: Vec::new(),
            restarted_at: None,
            summary: self.summary(),
        }
    }

    pub(super) fn noop_judge_step(&mut self) -> JudgeStep {
        JudgeStep {
            diff: self.noop_step_diff(),
            answer: Answer::Neither,
            per_letter: None,
            word_span: None,
            padded_request: None,
        }
    }

    /// Applies the scratch events without waking the judge for deferred checks: clients read new
    /// judge requests from audio steps only, not from the answer to a check.
    pub(super) fn apply_answer_events(&mut self) -> StepDiff {
        self.apply_events_inner(None)
    }

    pub(super) fn apply_events(&mut self) -> StepDiff {
        self.apply_events_inner(Some(false))
    }

    /// `promote` wakes the judge for deferred checks that are ready, or for all when `Some(true)`.
    pub(super) fn apply_events_inner(&mut self, promote: Option<bool>) -> StepDiff {
        let audio_ms = self.audio_clock_ms();
        self.record_timeline_events(audio_ms);
        let mut word_updates = Vec::new();
        let mut judge_requests = Vec::new();
        let mut restarted_at = None;
        for ev in &self.ev_scratch {
            if let AlignEvent::Restart { index } = *ev {
                restarted_at = Some(index);
                self.deferred_checks.retain_mut(|d| {
                    if d.event.index >= index {
                        return false;
                    }
                    if let PendingCheckKind::SkippedPassage { word_indices } = &mut d.kind {
                        word_indices.retain(|&idx| idx < index);
                        return !word_indices.is_empty();
                    }
                    true
                });
                self.pending_checks.retain_mut(|c| {
                    if c.word_index >= index {
                        return false;
                    }
                    if let PendingCheckKind::SkippedPassage { word_indices } = &mut c.kind {
                        word_indices.retain(|&idx| idx < index);
                        return !word_indices.is_empty();
                    }
                    true
                });
            }
        }
        self.session
            .apply(&self.ev_scratch, audio_ms, &mut word_updates);
        self.enqueue_suspects_from_events();
        if let Some(force) = promote {
            self.promote_deferred_judge_checks(&mut word_updates, &mut judge_requests, force);
        }
        self.correct_reread_marks();
        let word_updates = self.on_the_page(word_updates);
        let new_mistakes = self.take_new_mistakes();
        let summary = self.summary();
        StepDiff {
            word_updates,
            new_mistakes,
            judge_requests,
            restarted_at,
            summary,
        }
    }

    /// The restart rule across passages: a word read clean again corrects the mark an earlier
    /// passage of the take left on it (the aligner only knows the mistakes of its own passage).
    pub(super) fn correct_reread_marks(&mut self) {
        if !self.v1_constants.restart.on {
            return;
        }
        let first = self.aligner.first_global();
        let mut corrected = Vec::new();
        for e in &mut self.take_archive.mistake_log {
            if e.resolved || e.dismissed || e.kind == MistakeKind::Added {
                continue;
            }
            let Some((ayah_start, _)) = self.reference.ayah_word_range(e.surah, e.ayah) else {
                continue;
            };
            let Some(index) = (ayah_start + u32::from(e.word_in_ayah)).checked_sub(first) else {
                continue;
            };
            let read_clean = (index as usize) < self.aligner.settled()
                && self.session.state(index as usize).status == WordStatus::Revealed
                && !self
                    .aligner
                    .held()
                    .iter()
                    .any(|&(i, k)| i == index && k != MistakeKind::Added);
            if read_clean {
                e.resolved = true;
                corrected.push((e.surah, e.ayah, e.word_in_ayah));
            }
        }
        for mark in &mut self.take_archive.marks {
            if mark.kind != WordMarkKind::Added
                && corrected.contains(&(mark.surah, mark.ayah, mark.word))
            {
                mark.status = WordMarkStatus::Corrected;
            }
        }
    }
}
