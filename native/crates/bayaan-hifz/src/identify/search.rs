//! Acquiring the first place, following it, and ranking the places the reciter may be.

use super::commit::{commit_margin, is_separated, opens_surah, whole_ayah};
use super::verify::{semi_global_align, verify_ayah_candidate};
use super::*;

impl AyahIdentifyEngine {
    /// Searches the whole Quran for the first place.
    pub(super) fn acquire(&mut self, min_tokens: usize, finishing: bool) {
        let ids = self.hyp_ids();
        // The Isti'adha is not Quran, but parts of it are (`2:67`, `16:98`, `23:98`): place nothing
        // until something else follows it.
        let istiadha = istiadha_forms();
        let mut from = istiadha
            .iter()
            .filter_map(|phrase| align_prefix_phrase(phrase, &ids, PHRASE_MAX_COST))
            .min_by(|a, b| a.0.total_cmp(&b.0))
            .map_or(0, |(_, end)| end);
        if ids.len() - from < min_tokens
            || (from == 0
                && (0..=2usize).any(|skip| {
                    ids.len() >= skip + MIN_SEARCH_TOKENS
                        && istiadha
                            .iter()
                            .any(|phrase| opens_phrase(phrase, &ids[skip..], PHRASE_MAX_COST / 2.0))
                }))
        {
            self.last_candidates.clear();
            return;
        }
        let after_istiadha = from;

        // When not explicitly practicing `1:1` (`hint == Some((1, 1))`), handle leading Basmala
        // cleanly so saying `بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ` before another Surah (e.g.
        // As-Saffat `37:1`) strips the Basmala once post-Basmala phonemes arrive, while bare
        // Basmala still surfaces `1:1` in `verse_candidates` without prematurely locking
        // (`bare_basmala` below).
        let hinted_fatihah = self.config.hint == Some((1, 1));
        if !hinted_fatihah
            && let Some((_, end)) = align_prefix_phrase(
                &self.basmala_phonemes(),
                &ids[after_istiadha..],
                PHRASE_MAX_COST,
            )
            && ids.len() - after_istiadha - end >= MIN_SEARCH_TOKENS
        {
            from += end;
        }
        let after_basmala = from > after_istiadha;
        let mut verified = self.rank_hypothesis(&ids[from..], after_basmala);
        // The Basmala opens a surah, so an ayah that only contains these words is no rival.
        if after_basmala && let Some(top) = verified.first().map(|b| b.confidence) {
            let as_good = |b: &VerifiedSpan| opens_surah(b) && b.confidence >= top - 0.03;
            if verified.iter().any(as_good) {
                verified.retain(as_good);
            }
        }
        // If Basmala was followed by Al-Fatihah `1:2`, re-rank the full Basmala + `1:2` span so
        // `1:1` locks cleanly with active progress on `1:2`.
        if after_basmala
            && verified
                .first()
                .is_some_and(|b| b.surah == 1 && b.ayah == 2 && b.confidence >= LOCK_CONFIDENCE)
            && is_separated(&self.reference, &verified, ids.len() - from)
        {
            let full_verified = self.rank_hypothesis(&ids[after_istiadha..], false);
            if full_verified.first().is_some_and(|b| {
                b.surah == 1
                    && b.ayah == 1
                    && b.active_surah == 1
                    && b.active_ayah == 2
                    && b.confidence >= LOCK_CONFIDENCE
            }) {
                verified = full_verified;
                from = after_istiadha;
            }
        }

        // If the full hypothesis matches nothing well (e.g. noise or a false start before the
        // ayah), re-check recent suffixes.
        if verified
            .first()
            .is_none_or(|b| b.confidence < LOCK_CONFIDENCE)
        {
            for tail_len in TAIL_LENGTHS {
                if ids.len() - from <= tail_len {
                    continue;
                }
                let tail_from = ids.len() - tail_len;
                let tail_verified = self.rank_hypothesis(&ids[tail_from..], false);
                if tail_verified
                    .first()
                    .is_some_and(|b| b.confidence >= LOCK_CONFIDENCE + TAIL_CONFIDENCE_BONUS)
                {
                    verified = tail_verified;
                    from = tail_from;
                    break;
                }
            }
        }
        let whole = if finishing && !is_separated(&self.reference, &verified, ids.len() - from) {
            whole_ayah(&self.reference, &verified, ids.len() - from)
        } else {
            None
        };
        if let Some(found) = whole {
            verified[..=found].rotate_right(1);
        }
        self.last_candidates = self.candidates_of(&verified);

        let Some(best) = verified.first() else {
            return;
        };
        if best.confidence < LOCK_CONFIDENCE
            || !(best.matched_indices.len() >= 2
                || best.total_words <= 2
                || (finishing && !best.matched_indices.is_empty()))
        {
            return;
        }
        // Hold bare partial/complete Basmala `(1, 1)` until `1:2` continues or `finishing`
        // (unless the caller explicitly hinted `(1, 1)` for Al-Fatihah practice).
        let bare_basmala = best.surah == 1
            && best.ayah == 1
            && !(best.active_surah == 1
                && best.active_ayah == 2
                && best.active_matched_indices.len() >= 2);
        if bare_basmala && !finishing && !hinted_fatihah {
            return;
        }
        // A whole hinted ayah may be equally part of another one; the hint decides then.
        let hinted_whole = self.config.hint == Some((best.surah, best.ayah))
            && best.matched_indices.last().copied() == best.total_words.checked_sub(1);
        if !(is_separated(&self.reference, &verified, ids.len() - from)
            || (bare_basmala && finishing)
            || hinted_whole
            || whole.is_some())
        {
            return;
        }
        self.matched = Some((best.surah, best.ayah));
        self.matched_at_ms = Some(self.audio_clock_ms());
        self.status = IdentifyStatus::Found;
        self.place(best, from);
    }

    /// Follows the reciter from the current place, leaving it for a distant one only when the
    /// distant one clearly fits better for a while.
    pub(super) fn follow(&mut self, min_tokens: usize, finishing: bool) {
        let basmala = self.basmala_phonemes();
        let [long, plain] = istiadha_forms();
        let phrases = [(&long, false), (&plain, false), (&basmala, true)];
        for (phrase, is_basmala) in phrases {
            if let Some(end) = self.finished_phrase(phrase, &self.hyp_ids()) {
                self.hyp.drain(..end);
                self.rival = None;
                self.after_basmala = is_basmala;
            }
        }
        let ids = self.hyp_ids();
        if ids.len() < min_tokens {
            return;
        }
        if phrases
            .iter()
            .any(|&(phrase, _)| self.phrase_in_progress(phrase, &ids))
        {
            self.rival = None;
            return;
        }

        let full = self
            .rank_local(&ids)
            .into_iter()
            .next()
            .filter(|b| b.confidence >= LOCK_CONFIDENCE);
        let steady = full.as_ref().is_some_and(|full| {
            self.rank_local(&ids[ids.len().saturating_sub(RECENT_TOKENS)..])
                .first()
                .is_some_and(|recent| {
                    recent.confidence >= RECENT_CONFIDENCE && recent.active() == full.active()
                })
        });
        if let Some(full) = &full
            && steady
        {
            self.settle(full, 0);
            return;
        }

        for len in TAIL_LENGTHS {
            let from = ids.len().saturating_sub(len);
            let tail = &ids[from..];
            let needed = if from == 0 {
                LOCK_CONFIDENCE
            } else {
                LOCK_CONFIDENCE + TAIL_CONFIDENCE_BONUS
            };
            let local = self
                .rank_local(tail)
                .into_iter()
                .next()
                .filter(|b| b.confidence >= needed);
            let ranked = self.rank_hypothesis(tail, self.after_basmala);
            if let Some(best) = ranked.first()
                && best.confidence >= needed
                && (best.matched_indices.len() >= 2 || best.total_words <= 2)
                && !self.is_local((best.surah, best.ayah))
                && !self.is_local(best.active())
                && local
                    .as_ref()
                    .is_none_or(|l| best.tie_score - l.confidence >= commit_margin(tail.len()))
                && is_separated(&self.reference, &ranked, tail.len())
            {
                if self.rival_holds(best, finishing) {
                    self.settle(best, from);
                }
                return;
            }
            if let Some(local) = local {
                match &full {
                    Some(full) if full.active() == local.active() => self.settle(full, 0),
                    _ => self.settle(&local, from),
                }
                return;
            }
            if from == 0 {
                break;
            }
        }
        self.rival = None;
    }

    /// Whether `best` has been the distant place for long enough to move there.
    fn rival_holds(&mut self, best: &VerifiedSpan, finishing: bool) -> bool {
        if self.after_basmala && opens_surah(best) {
            return true;
        }
        let ayah = (best.surah, best.ayah);
        let active = best.active();
        let held = self
            .rival
            .filter(|r| ayah == r.ayah || ayah == r.active || active == r.active);
        let since = held.map_or(self.heard, |r| r.since);
        self.rival = Some(Rival {
            ayah,
            active,
            since,
        });
        held.is_some() && (finishing || self.heard - since >= JUMP_PHONEMES)
    }

    fn settle(&mut self, best: &VerifiedSpan, from: usize) {
        self.rival = None;
        // The hypothesis starts in the previous ayah and now reaches only its end: alignment jitter
        // at the boundary, not a return.
        if from == 0 && self.anchor == Some(best.active()) && self.current != self.anchor {
            return;
        }
        self.last_candidates = self.candidates_of(std::slice::from_ref(best));
        self.place(best, from);
    }

    /// Makes `best`, aligned with the hypothesis from `from` on, the current place.
    fn place(&mut self, best: &VerifiedSpan, from: usize) {
        let active = best.active();
        let start = (best.surah, best.ayah);
        if let Some(prev) = self.current
            && prev != active
        {
            self.after_basmala = false;
            let left = self.occurrence_before(prev, start);
            self.record_recited(left, self.last_confidence);
        }
        // A short ayah can be over before anything is placed: log it if the alignment holds it.
        if start != active && best.matched_indices.len() * 2 >= usize::from(best.total_words) {
            self.record_recited(start, best.confidence);
        }
        self.current = Some(active);
        self.anchor = Some(start);
        self.rival = None;
        self.last_confidence = best.confidence;
        self.last_word_progress = Some(IdentifyWordProgress {
            surah: best.active_surah,
            ayah: best.active_ayah,
            word_index: best.active_word_index,
            total_words: best.active_total_words,
            matched_indices: best.active_matched_indices.clone(),
        });
        self.hyp.drain(..from);
        // Once the next ayah is under way, drop the finished one so that the one after it fits.
        if active != start && best.active_len >= NEXT_AYAH_TOKENS.min(best.active_total_len) {
            let drop = self.hyp.len().saturating_sub(best.active_len);
            self.hyp.drain(..drop);
            self.anchor = Some(active);
        }
    }

    pub(super) fn record_recited(&mut self, ayah: (u16, u16), confidence: f32) {
        if !self.recited_ayat.iter().any(|&(s, a, _)| (s, a) == ayah) {
            self.recited_ayat.push((ayah.0, ayah.1, confidence));
        }
    }

    /// The occurrence of `ayah`'s wording that leads into `next`, when the reciter turns out not to
    /// be at the one first picked among identical ayat.
    fn occurrence_before(&self, ayah: (u16, u16), next: (u16, u16)) -> (u16, u16) {
        if self.is_local(next) {
            return ayah;
        }
        let next_idx = self.reference.ayah_index(next.0, next.1);
        self.reference
            .identical_ayat_of(ayah.0, ayah.1)
            .into_iter()
            .find(|&(s, a)| {
                self.reference
                    .ayah_index(s, a)
                    .zip(next_idx)
                    .is_some_and(|(idx, next_idx)| (idx..=idx + 2).contains(&next_idx))
            })
            .unwrap_or(ayah)
    }

    /// The followed ayah and the two after it.
    fn local_ayat(&self) -> impl Iterator<Item = (u16, u16)> + '_ {
        std::iter::successors(self.anchor, |&(s, a)| self.reference.next_ayah(s, a)).take(3)
    }

    fn is_local(&self, ayah: (u16, u16)) -> bool {
        self.local_ayat().any(|a| a == ayah)
    }

    /// Ranks [`Self::local_ayat`] against `ids`, nearer ones first when they fit about equally.
    fn rank_local(&self, ids: &[u8]) -> Vec<VerifiedSpan> {
        let mut spans: Vec<VerifiedSpan> = self
            .local_ayat()
            .enumerate()
            .filter_map(|(ahead, (s, a))| {
                let idx = self.reference.ayah_index(s, a)?;
                let mut span =
                    verify_ayah_candidate(&self.reference, idx, ids, None, &[], None, false)?;
                span.tie_score = span.confidence - 0.05 * ahead as f32;
                Some(span)
            })
            .collect();
        spans.sort_by(|a, b| b.tie_score.total_cmp(&a.tie_score));
        spans
    }

    /// Whether the text around the current place accounts for `ids` at least as well as a phrase
    /// that costs `cost_per` (the Basmala in `1:1` and `27:30`, the Isti'adha wording in `16:98`).
    fn expects(&self, ids: &[u8], cost_per: f32) -> bool {
        self.rank_local(ids)
            .iter()
            .any(|b| b.confidence >= 1.0 - cost_per)
    }

    /// End of a finished `phrase` in `ids` that the current place does not itself expect.
    fn finished_phrase(&self, phrase: &[u8], ids: &[u8]) -> Option<usize> {
        if phrase.len() < PHRASE_PREFIX || ids.len() * 3 < phrase.len() * 2 {
            return None;
        }
        let (cost, start, end) = semi_global_align(phrase, ids);
        let cost_per = cost / phrase.len() as f32;
        // The last word may still be coming: it is cheap to leave out.
        let finished =
            end > 0 && (ids[end - 1] == phrase[phrase.len() - 1] || ids.len() >= end + 4);
        (finished
            && cost_per <= PHRASE_MAX_COST
            && end.saturating_sub(start) * 3 >= phrase.len() * 2
            && !self.expects(&ids[start..end], cost_per))
        .then_some(end)
    }

    fn phrase_in_progress(&self, phrase: &[u8], ids: &[u8]) -> bool {
        (PHRASE_PREFIX..=ids.len().min(phrase.len())).any(|len| {
            let tail = &ids[ids.len() - len..];
            align_prefix_phrase(tail, phrase, PHRASE_MAX_COST / 2.0)
                .is_some_and(|(cost_per, _)| !self.expects(tail, cost_per))
        })
    }

    fn candidates_of(&self, spans: &[VerifiedSpan]) -> Vec<IdentifyCandidate> {
        spans
            .iter()
            .take(MAX_RETURNED_CANDIDATES)
            .map(|v| IdentifyCandidate {
                surah: v.surah,
                ayah: v.ayah,
                confidence: v.confidence,
                matched_words: v.matched_indices.len() as u16,
                total_words: v.total_words,
                twins: self.reference.identical_ayat_of(v.surah, v.ayah),
            })
            .collect()
    }

    fn rank_hypothesis(&self, hyp_ids: &[u8], prefer_surah_start: bool) -> Vec<VerifiedSpan> {
        let cand_indices = self.index.retrieve_candidates(
            &self.reference,
            hyp_ids,
            self.config.hint,
            self.current,
            TOP_RERANK_CANDIDATES,
        );

        let mut verified: Vec<VerifiedSpan> = cand_indices
            .into_iter()
            .filter_map(|idx| {
                verify_ayah_candidate(
                    &self.reference,
                    idx,
                    hyp_ids,
                    self.config.hint,
                    &[],
                    self.current,
                    prefer_surah_start,
                )
            })
            .collect();
        verified.sort_by(|a, b| {
            b.tie_score
                .total_cmp(&a.tie_score)
                .then_with(|| (a.surah, a.ayah).cmp(&(b.surah, b.ayah)))
        });
        verified
    }
}
