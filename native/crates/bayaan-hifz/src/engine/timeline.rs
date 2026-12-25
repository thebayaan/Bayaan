//! The take timeline and the places judge slices are cut from.

use super::*;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) struct WordPlace {
    pub(super) surah: u16,
    pub(super) ayah: u16,
    pub(super) word: u16,
}

impl WordPlace {
    fn is_before(self, other: Self) -> bool {
        (self.surah, self.ayah, self.word) < (other.surah, other.ayah, other.word)
    }
}

pub(super) struct PipelinePlaces<'a> {
    pub(super) reference: &'a ReferenceIndex,
    pub(super) aligner: &'a Aligner,
    pub(super) frontend: &'a AudioFrontend,
    pub(super) ayah_entered: &'a HashMap<(u16, u16), f64>,
}

impl SlicePlaces for PipelinePlaces<'_> {
    fn word_frames(&self, surah: u16, ayah: u16, word: u16) -> Option<(u32, u32)> {
        let (ayah_first, ayah_end) = self.reference.ayah_word_range(surah, ayah)?;
        let global = ayah_first.checked_add(u32::from(word))?;
        if global >= ayah_end || global < self.aligner.first_global() {
            return None;
        }
        let passage_idx = (global - self.aligner.first_global()) as usize;
        let frames = self.aligner.word_frames(passage_idx)?;
        if frames == (0, 0) {
            None
        } else {
            Some((
                self.frontend.ctc_frame_to_audio_frame(frames.0),
                self.frontend.ctc_frame_to_audio_frame(frames.1),
            ))
        }
    }

    fn ayah_entered_at(&self, surah: u16, ayah: u16) -> Option<f64> {
        self.ayah_entered.get(&(surah, ayah)).copied()
    }

    fn word_count(&self, surah: u16, ayah: u16) -> usize {
        usize::from(self.reference.words_in_ayah(surah, ayah).unwrap_or(0))
    }
}

impl HifzPipeline {
    /// Audio span (s) the aligner heard passage word `index` in, or `None` when nothing of it was
    /// heard. A word that got no tokens of its own carries a span bridged up to the newest token,
    /// so the span ends where the next heard word begins.
    fn heard_span_s(&self, index: u32) -> Option<(f64, f64)> {
        let i = index as usize;
        let (mut from, to) = self.aligner.word_frames(i).filter(|&f| f != (0, 0))?;
        let mut end = to.saturating_add(1);
        let before = i.checked_sub(1).and_then(|p| self.aligner.word_frames(p));
        if let Some((_, before_to)) = before.filter(|&(before_from, _)| from < before_from) {
            // Left over from an earlier reading: the word lies between its neighbours.
            from = before_to;
            end = u32::MAX;
        }
        if self.aligner.status(i + 1) == WordStatus::Revealed
            && let Some((next_from, _)) = self.aligner.word_frames(i + 1)
            && next_from > from
        {
            // Sounds that fit no letter are not in the frames of a word said wrongly: such a word
            // lasts until the next one, as `v1/engine.ts::onPosition` has it.
            let said_wrong = self.aligner.held().contains(&(index, MistakeKind::Wrong));
            end = if said_wrong {
                next_from
            } else {
                end.min(next_from)
            };
        }
        if end == u32::MAX {
            return None;
        }
        Some((
            self.frontend.ctc_frame_to_s(from),
            self.frontend.ctc_frame_to_s(end),
        ))
    }

    pub(super) fn record_timeline_events(&mut self, now_ms: u64) {
        let now_s = now_ms as f64 / 1000.0;
        for ev in &self.ev_scratch {
            // `Current` and `Pending` say where the reader is expected, not what was heard, and
            // their frames may still be those of an earlier reading.
            let index = match *ev {
                AlignEvent::Word(u)
                    if !matches!(u.status, WordStatus::Current | WordStatus::Pending) =>
                {
                    u.index
                }
                AlignEvent::Suspect(m) => {
                    // A word revealed early keeps the span of its first tokens: take the final one
                    // of each word this suspect is timed by.
                    for index in [m.index.checked_sub(1), Some(m.index)]
                        .into_iter()
                        .flatten()
                    {
                        if self.aligner.status(index as usize) == WordStatus::Revealed
                            && let Some(span) = self.heard_span_s(index)
                            && let Some(w) =
                                self.reference.word_ref(self.aligner.first_global() + index)
                        {
                            self.word_times_s
                                .insert((w.surah, w.ayah, w.word_in_ayah), span);
                        }
                    }
                    // A word said wrongly changes no status until it is judged. An omitted word
                    // was not heard, and an added one is timed by the words around it.
                    if m.kind != MistakeKind::Wrong {
                        continue;
                    }
                    m.index
                }
                AlignEvent::Restart { index } => {
                    if let Some(w) = self.reference.word_ref(self.aligner.first_global() + index) {
                        let resumed = (w.surah, w.ayah, w.word_in_ayah);
                        self.word_times_s.retain(|&at, _| at < resumed);
                    }
                    continue;
                }
                _ => continue,
            };
            let Some(wref) = self.reference.word_ref(self.aligner.first_global() + index) else {
                continue;
            };
            let place = WordPlace {
                surah: wref.surah,
                ayah: wref.ayah,
                word: wref.word_in_ayah,
            };
            self.ayah_entered_s
                .entry((place.surah, place.ayah))
                .or_insert(now_s);
            if self.first_take_ayah.is_none() {
                self.first_take_ayah = Some((place.surah, place.ayah));
            }
            let key = (place.surah, place.ayah, place.word);
            let to_s = match self.heard_span_s(index) {
                Some(span) => {
                    self.word_times_s.insert(key, span);
                    span.1
                }
                None => {
                    self.word_times_s.entry(key).or_insert((now_s, now_s));
                    now_s
                }
            };
            let last = self.timeline_path.last().map(|&(_, p)| p);
            let settled_late =
                matches!(ev, AlignEvent::Suspect(_)) && last.is_some_and(|p| place.is_before(p));
            if last != Some(place) && !settled_late {
                self.timeline_path.push((to_s, place));
            }
        }
    }

    /// Audio timestamp (s) for checking a suspect at `at` (`v1/checkMark.ts::markTime`).
    pub(super) fn mark_time_s(&self, at: WordPlace, fallback_s: f64) -> f64 {
        if let Some(&(_, to_s)) = self.word_times_s.get(&(at.surah, at.ayah, at.word)) {
            return to_s;
        }
        if let Some(prev) = self.previous_place(at)
            && let Some(&(_, before_to)) =
                self.word_times_s.get(&(prev.surah, prev.ayah, prev.word))
        {
            return before_to;
        }
        if let Some(&(t, _)) = self
            .timeline_path
            .iter()
            .find(|&&(_, p)| p.surah == at.surah && at.is_before(p))
        {
            return t;
        }
        fallback_s
    }

    /// Where the cursor landed after jumping past `at`, if any (`v1/checkMark.ts::landing`).
    pub(super) fn timeline_landing(&self, at: WordPlace) -> Option<WordPlace> {
        for pair in self.timeline_path.windows(2) {
            let prev = pair[0].1;
            let place = pair[1].1;
            if prev.is_before(at) && at.is_before(place) {
                return Some(place);
            }
        }
        None
    }
}
