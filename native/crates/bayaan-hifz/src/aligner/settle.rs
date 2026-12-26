//! Final word statuses: marks, words held for the judge and its answers.

use super::*;

impl Aligner {
    /// Final confirmation of a held (suspected) mistake (prefers non-`Added` if both coexist).
    pub fn confirm(&mut self, index: u32, out: &mut Vec<AlignEvent>) {
        if let Some(pos) = self
            .held
            .iter()
            .position(|&(i, k)| i == index && k != MistakeKind::Added)
            .or_else(|| self.held.iter().position(|&(i, _)| i == index))
        {
            let (_, kind) = self.held.remove(pos);
            if kind != MistakeKind::Added {
                self.soft_held.retain(|&i| i != index);
            }
            self.finalise_mistake(index as usize, kind, 0.5, out);
        }
    }

    /// Final confirmation of a held (suspected) mistake filtered by `added`
    /// (`MistakeKind::Added` vs `Wrong`/`Omitted`).
    pub fn confirm_kind(&mut self, index: u32, added: bool, out: &mut Vec<AlignEvent>) {
        if let Some(pos) = self
            .held
            .iter()
            .position(|&(i, k)| i == index && (k == MistakeKind::Added) == added)
        {
            let (_, kind) = self.held.remove(pos);
            if !added {
                self.soft_held.retain(|&i| i != index);
            }
            self.finalise_mistake(index as usize, kind, 0.5, out);
        }
    }

    /// Confirms every still-held hard suspect (both regular and `Added`), returning how many were
    /// confirmed so end-of-take fail-open never leaves any confirmed suspect orphaned in `self.held`.
    /// Borderline "unsure" suspects (`soft_held`) that never received a judge verdict are released
    /// cleanly as `Revealed` rather than turned red unchecked.
    pub fn confirm_all_held(&mut self, out: &mut Vec<AlignEvent>) -> usize {
        let remaining: Vec<(u32, MistakeKind)> = std::mem::take(&mut self.held);
        let soft: Vec<u32> = std::mem::take(&mut self.soft_held);
        let mut count = 0usize;
        for (index, kind) in remaining {
            if kind != MistakeKind::Added && soft.contains(&index) {
                self.set_status(index as usize, WordStatus::Revealed, out);
                continue;
            }
            self.finalise_mistake(index as usize, kind, 0.5, out);
            count += 1;
        }
        count
    }

    /// Judge dismissed a suspected mistake: the word counts as recited (prefers non-`Added`).
    pub fn dismiss(&mut self, index: u32, out: &mut Vec<AlignEvent>) {
        let added = !self
            .held
            .iter()
            .any(|&(i, k)| i == index && k != MistakeKind::Added)
            && !self
                .mistakes
                .iter()
                .any(|m| m.index == index && m.kind != MistakeKind::Added && !m.resolved);
        self.dismiss_kind(index, added, out);
    }

    /// Dismisses a held suspect (and removes any matching recorded mistake) filtered strictly by
    /// `added` (`MistakeKind::Added` vs `Wrong`/`Omitted`).
    ///
    /// Dismissing an `Added` suspect never overwrites `self.status[index]` (so a coexisting
    /// regular `Mistake` or `Skipped` status on the same word is preserved).
    pub fn dismiss_kind(&mut self, index: u32, added: bool, out: &mut Vec<AlignEvent>) {
        if let Some(pos) = self
            .held
            .iter()
            .position(|&(i, k)| i == index && (k == MistakeKind::Added) == added)
        {
            let (_, kind) = self.held.remove(pos);
            if kind != MistakeKind::Added {
                self.soft_held.retain(|&i| i != index);
                self.set_status(index as usize, WordStatus::Revealed, out);
            }
        }
        self.mistakes
            .retain(|m| !(m.index == index && (m.kind == MistakeKind::Added) == added));
    }

    /// The judge found a held word recited right. As with any other right reading, that corrects a mistake
    /// marked on the word before.
    pub fn cancel_suspect(&mut self, index: u32, out: &mut Vec<AlignEvent>) {
        let Some(pos) = self
            .held
            .iter()
            .position(|&(i, k)| i == index && k != MistakeKind::Added)
        else {
            return;
        };
        self.held.remove(pos);
        self.soft_held.retain(|&i| i != index);
        self.settle_word(index as usize, None, out);
    }

    /// Words currently held for the judge.
    #[must_use]
    pub fn held(&self) -> &[(u32, MistakeKind)] {
        &self.held
    }

    pub(super) fn finalise_mistake(
        &mut self,
        index: usize,
        kind: MistakeKind,
        confidence: f32,
        out: &mut Vec<AlignEvent>,
    ) {
        // `Added` marks sit in the gap before `index` and must not overwrite the word's own
        // `Revealed`/`Mistake`/`Skipped` status.
        if kind != MistakeKind::Added {
            let status = match kind {
                MistakeKind::Omitted => WordStatus::Skipped,
                _ => WordStatus::Mistake,
            };
            self.set_status(index, status, out);
        }
        let idx = index as u32;
        if !self
            .mistakes
            .iter()
            .any(|m| m.index == idx && m.kind == kind && !m.resolved)
        {
            self.mistakes.push(MistakeRecord {
                index: idx,
                kind,
                confidence,
                resolved: false,
            });
        }
        let (start_frame, end_frame) = self.frames.get(index).copied().unwrap_or((0, 0));
        out.push(AlignEvent::Mistake(MistakeEvent {
            index: idx,
            kind,
            confidence,
            start_frame,
            end_frame,
        }));
    }

    pub(super) fn settle_word(
        &mut self,
        index: usize,
        outcome: Option<(MistakeKind, f32)>,
        out: &mut Vec<AlignEvent>,
    ) {
        match outcome {
            None => {
                self.set_status(index, WordStatus::Revealed, out);
                if self.cfg.resolve_on_restart {
                    let idx = index as u32;
                    for m in &mut self.mistakes {
                        if m.index == idx && m.kind != MistakeKind::Added && !m.resolved {
                            m.resolved = true;
                            out.push(AlignEvent::Resolved { index: idx });
                        }
                    }
                }
            }
            Some((kind, conf)) => {
                if !self.cfg.check_mistakes {
                    // Checking is OFF (`recitationCheckMistakes == false`): keep following and
                    // revealing words along the passage without emitting Mistake/Skipped statuses,
                    // Suspects, or mistake records.
                    self.set_status(index, WordStatus::Revealed, out);
                    return;
                }
                if self.cfg.hold_for_judge {
                    let is_added = kind == MistakeKind::Added;
                    // The reader is past a held word: it shows as passed until the judge
                    // answers, or the cursor would stay on it.
                    if !is_added && self.status[index] == WordStatus::Current {
                        self.set_status(index, WordStatus::Revealed, out);
                    }
                    if !self
                        .held
                        .iter()
                        .any(|&(i, k)| i as usize == index && (k == MistakeKind::Added) == is_added)
                    {
                        self.held.push((index as u32, kind));
                        let (start_frame, end_frame) =
                            self.frames.get(index).copied().unwrap_or((0, 0));
                        out.push(AlignEvent::Suspect(MistakeEvent {
                            index: index as u32,
                            kind,
                            confidence: conf,
                            start_frame,
                            end_frame,
                        }));
                    }
                } else {
                    self.finalise_mistake(index, kind, conf, out);
                }
            }
        }
    }

    pub(super) fn emit_unsure_suspect(
        &mut self,
        index: usize,
        conf: f32,
        out: &mut Vec<AlignEvent>,
    ) {
        if !self.cfg.check_mistakes || !self.cfg.hold_for_judge {
            return;
        }
        let idx = index as u32;
        if !self
            .held
            .iter()
            .any(|&(i, k)| i == idx && k != MistakeKind::Added)
        {
            self.held.push((idx, MistakeKind::Wrong));
            if !self.soft_held.contains(&idx) {
                self.soft_held.push(idx);
            }
            let (start_frame, end_frame) = self.frames.get(index).copied().unwrap_or((0, 0));
            out.push(AlignEvent::Suspect(MistakeEvent {
                index: idx,
                kind: MistakeKind::Wrong,
                confidence: conf,
                start_frame,
                end_frame,
            }));
        }
    }
}
