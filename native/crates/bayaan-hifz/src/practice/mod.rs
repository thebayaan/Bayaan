//! Targeted Ayah Practice streaming engine (`PracticeService.ts`, `practice/judge.ts`,
//! `practice/types.ts`, and `flags.ts` parity).
//!
//! Supports both `Correction` (`structural: true`, with word-level + skipped-ayah + look-alike
//! similar-verse structural correction flags and Ayah retry loops) and `Tracking`
//! (`structural: false`, whole-Quran identification against `accept` / `expected` targets),
//! using the exact same 16 kHz PCM -> fbank -> `drain_tail_windows` -> CTC pipeline.

use std::collections::{HashMap, HashSet};
use std::sync::Arc;

use crate::aligner::{AlignEvent, Aligner, AlignerConfig};
use crate::ctc::{CtcDecoder, DecodedToken};
use crate::engine::{AudioFrontend, PcmStep};
use crate::identify::{AyahIdentifyEngine, IdentifyConfig, IdentifyIndex};
use crate::reference::ReferenceIndex;
use crate::session::{HifzMode, HifzSession, WordState};

mod follow;
mod judge;
mod opening;
mod types;

pub use judge::judge_practice;
use opening::{Opening, Step};
pub use types::{
    PracticeCorrectionFlag, PracticeCorrectionKind, PracticeCorrectionSource, PracticeMode,
    PracticeOutcome, PracticeStopReason, PracticeSummary, PracticeTarget, PracticeUpdate,
};

/// Listening this long without placing anything ends the practice take (`PracticeService.ts`).
pub const PRACTICE_TIMEOUT_MS: u64 = 25_000;
/// Maximum duration of any practice take (`PracticeService.ts`: 3 minutes).
pub const PRACTICE_MAX_MS: u64 = 3 * 60 * 1_000;
/// Grace period after completing the final expected ayah before stopping (`PracticeService.ts`).
pub const COMPLETE_GRACE_MS: u64 = 1_200;
/// Passage phonemes compared with the take's first sounds to tell them from an opening phrase.
const OPENING_PASSAGE_PHONEMES: usize = 64;

/// Stateful streaming Ayah Practice engine (`PracticeService.ts` parity).
#[derive(Debug)]
pub struct PracticeEngine {
    reference: Arc<ReferenceIndex>,
    target: PracticeTarget,
    wanted_ayat: Vec<(u16, u16)>,
    dismissed: HashSet<String>,
    frontend: AudioFrontend,
    ctc: CtcDecoder,
    tok_scratch: Vec<DecodedToken>,
    ev_scratch: Vec<AlignEvent>,
    /// Passage aligner + session active in `Correction` mode (`structural: true`).
    aligner: Option<Aligner>,
    session: Option<HifzSession>,
    /// Whole-Quran identifier for `Tracking` mode AND for `similar_verse` detection in `Correction`.
    identifier: AyahIdentifyEngine,
    attempt: u32,
    placed: bool,
    current: Option<(u16, u16)>,
    recited: Vec<(u16, u16, f32)>,
    flags: Vec<PracticeCorrectionFlag>,
    /// Set in `Correction` mode.
    opening: Option<Opening>,
    /// Ayahs the aligner has followed to their end.
    followed: HashSet<(u16, u16)>,
    /// Words the identifier has heard of each ayah it placed.
    heard_words: HashMap<(u16, u16), HashSet<u16>>,
    /// Flags and matches raised by a pause, delivered with the next update.
    pending_flags: Vec<PracticeCorrectionFlag>,
    pending_matches: Vec<(u16, u16, f32)>,
    target_completed_at_ms: Option<u64>,
    should_stop_reason: Option<PracticeStopReason>,
}

impl PracticeEngine {
    /// Starts a practice session for `target`.
    ///
    /// Returns `None` if `Correction` mode specifies an invalid or missing expected passage.
    #[must_use]
    pub fn new(
        reference: Arc<ReferenceIndex>,
        index: Arc<IdentifyIndex>,
        target: PracticeTarget,
    ) -> Option<Self> {
        let mut wanted_ayat = Vec::new();
        let mut opening = None;
        let (aligner, session) = if let Some(from) = target.from {
            let to = target.to.unwrap_or(from);
            let (first_global, end_global) = reference.passage_range(from, to)?;
            let start_idx = reference.ayah_index(from.0, from.1)?;
            let end_idx = reference.ayah_index(to.0, to.1)?;
            for idx in start_idx..=end_idx {
                if let Some((s, a, _, _)) = reference.ayah_meta(idx) {
                    wanted_ayat.push((s, a));
                }
            }
            if target.mode == PracticeMode::Correction {
                let aligner = Aligner::new(
                    Arc::clone(&reference),
                    first_global,
                    end_global,
                    AlignerConfig::default(),
                );
                let session =
                    HifzSession::new(&reference, first_global, end_global, HifzMode::HideAll);
                opening = Some(Opening::new(&reference, from, first_global, end_global));
                (Some(aligner), Some(session))
            } else {
                (None, None)
            }
        } else if target.mode == PracticeMode::Correction {
            return None;
        } else {
            (None, None)
        };

        if !target.accept.is_empty() {
            wanted_ayat = target.accept.clone();
        }

        let dismissed: HashSet<String> = target.dismissed_flag_keys.iter().cloned().collect();
        let id_cfg = IdentifyConfig {
            hint: target.from,
            timeout_ms: target.timeout_ms,
            engine_version: target.engine_version,
        };
        let identifier = AyahIdentifyEngine::new(Arc::clone(&reference), index, id_cfg);

        Some(Self {
            reference,
            target,
            wanted_ayat,
            dismissed,
            frontend: AudioFrontend::new(),
            ctc: CtcDecoder::new(),
            tok_scratch: Vec::with_capacity(64),
            ev_scratch: Vec::with_capacity(32),
            aligner,
            session,
            identifier,
            attempt: 1,
            placed: false,
            current: None,
            recited: Vec::new(),
            flags: Vec::new(),
            opening,
            followed: HashSet::new(),
            heard_words: HashMap::new(),
            pending_flags: Vec::new(),
            pending_matches: Vec::new(),
            target_completed_at_ms: None,
            should_stop_reason: None,
        })
    }

    fn effective_timeout_ms(&self) -> u64 {
        if self.target.timeout_ms == 0 {
            PRACTICE_TIMEOUT_MS
        } else {
            self.target.timeout_ms
        }
    }

    fn compute_stop_reason(&self, now_ms: u64) -> Option<PracticeStopReason> {
        if let Some(done_at) = self.target_completed_at_ms
            && now_ms.saturating_sub(done_at) >= COMPLETE_GRACE_MS
        {
            Some(PracticeStopReason::Completed)
        } else if now_ms >= PRACTICE_MAX_MS {
            Some(PracticeStopReason::Completed)
        } else if !self.placed && now_ms >= self.effective_timeout_ms() {
            Some(PracticeStopReason::NotFound)
        } else {
            None
        }
    }

    /// Non-`None` once silence timeout (`PRACTICE_TIMEOUT_MS`), completion grace
    /// (`COMPLETE_GRACE_MS`), or maximum duration (`PRACTICE_MAX_MS`) has been reached.
    #[must_use]
    pub fn should_stop_reason(&self) -> Option<PracticeStopReason> {
        self.should_stop_reason
    }

    /// Returns `true` when the practice session timed out (`PRACTICE_TIMEOUT_MS`) without placing
    /// any recitation.
    #[must_use]
    pub fn is_timed_out(&self) -> bool {
        self.should_stop_reason == Some(PracticeStopReason::NotFound)
    }

    /// Current 1-based retry attempt number.
    #[must_use]
    pub fn attempt(&self) -> u32 {
        self.attempt
    }

    /// Snapshot of expected passage words (empty in `Tracking` mode).
    #[must_use]
    pub fn snapshot(&self) -> Vec<WordState> {
        self.session
            .as_ref()
            .map(HifzSession::snapshot)
            .unwrap_or_default()
    }

    /// Current audio clock in ms.
    #[must_use]
    pub fn audio_clock_ms(&self) -> u64 {
        self.frontend.audio_clock_ms()
    }

    /// Current tracked `(surah, ayah, word_in_ayah)` location, if placed.
    #[must_use]
    pub fn current_verse_location(&self) -> Option<(u16, u16, u16)> {
        if let Some(ref s) = self.session
            && let Some(loc) = s.current_verse_location()
        {
            return Some(loc);
        }
        self.identifier
            .current_verse_location()
            .or_else(|| self.current.map(|(s, a)| (s, a, 0)))
    }

    /// Starts a fresh retry attempt on the same [`PracticeTarget`], preserving the incremented
    /// attempt counter and returning the fresh passage word snapshot.
    pub fn retry_attempt(&mut self) -> Vec<WordState> {
        self.attempt = self.attempt.saturating_add(1);
        self.frontend.reset();
        self.ctc.reset();
        self.tok_scratch.clear();
        self.ev_scratch.clear();
        self.identifier.reset();
        self.placed = false;
        self.current = None;
        self.recited.clear();
        self.flags.clear();
        self.followed.clear();
        self.heard_words.clear();
        self.pending_flags.clear();
        self.pending_matches.clear();
        self.target_completed_at_ms = None;
        self.should_stop_reason = None;

        if self.target.mode == PracticeMode::Correction
            && let Some(from) = self.target.from
        {
            let to = self.target.to.unwrap_or(from);
            if let Some((first_global, end_global)) = self.reference.passage_range(from, to) {
                self.aligner = Some(Aligner::new(
                    Arc::clone(&self.reference),
                    first_global,
                    end_global,
                    AlignerConfig::default(),
                ));
                self.session = Some(HifzSession::new(
                    &self.reference,
                    first_global,
                    end_global,
                    HifzMode::HideAll,
                ));
                self.opening = Some(Opening::new(
                    &self.reference,
                    from,
                    first_global,
                    end_global,
                ));
            }
        }
        self.snapshot()
    }

    /// Pushes 16 kHz mono `i16` PCM samples and returns Tilawa `[1, 45, 80]` fbank windows.
    ///
    /// Also enforces `PRACTICE_TIMEOUT_MS` (default 25 s), `COMPLETE_GRACE_MS`, and
    /// `PRACTICE_MAX_MS` on continuous silence when VAD emits zero Tilawa windows.
    pub fn push_pcm(&mut self, pcm: &[i16]) -> PcmStep {
        let fe = self.frontend.push_pcm(pcm);
        let now_ms = self.frontend.audio_clock_ms();
        let mut word_updates = Vec::new();
        if fe.triggered_pause && self.aligner.is_some() {
            let mut new_flags = Vec::new();
            let mut verse_matches = Vec::new();
            self.follow_passage(
                &[],
                Step::Pause,
                now_ms,
                &mut word_updates,
                &mut new_flags,
                &mut verse_matches,
            );
            self.pending_flags.append(&mut new_flags);
            self.pending_matches.append(&mut verse_matches);
        }
        if self.should_stop_reason.is_none() {
            self.should_stop_reason = self.compute_stop_reason(now_ms);
        }
        PcmStep {
            level: fe.level,
            is_speech: fe.is_speech,
            snr_db: fe.snr_db,
            fbank_windows: fe.fbank_windows,
            window_count: fe.window_count,
            word_updates,
            judge_requests: Vec::new(),
        }
    }

    /// Drains any trailing padded Tilawa fbank windows at end-of-take (idempotent).
    pub fn drain_tail_windows(&mut self) -> (Vec<f32>, u32) {
        self.frontend.drain_tail_windows(self.ctc.frames() as usize)
    }

    /// Feeds Tilawa CTC logits (`[frames, 38]` flattened) and emits word updates, verse matches,
    /// and `structural: correction` flags.
    pub fn push_ctc_logits(&mut self, log_probs: &[f32]) -> PracticeUpdate {
        self.tok_scratch.clear();
        self.ctc.push_window(log_probs, &mut self.tok_scratch);
        let tokens = self.tok_scratch.clone();
        self.step_tokens(&tokens, false)
    }

    /// Finalizes the practice take, runs end-of-take structural rules (skipped-ayah and
    /// similar-verse checks), and computes the exact [`PracticeSummary`] verdict.
    pub fn finish(&mut self) -> PracticeSummary {
        self.tok_scratch.clear();
        self.ctc.finish(&mut self.tok_scratch);
        let tokens = self.tok_scratch.clone();
        let _ = self.step_tokens(&tokens, true);

        let id_summary = self.identifier.finish();
        if self.target.mode == PracticeMode::Tracking {
            for &(s, a, conf) in &id_summary.recited_ayat {
                self.record_recited_ayah(s, a, conf);
            }
        } else {
            self.record_identified(id_summary.candidates.first());
            // The verdict carries the flags themselves.
            let mut emitted = Vec::new();
            self.flag_skipped_ayahs(&mut emitted);
            self.judge_outside_ayat(&id_summary, &mut emitted);
        }

        let accept_any = !self.target.accept.is_empty();
        let (outcome, shown_flags) = judge_practice(
            &self.wanted_ayat,
            accept_any,
            &self.recited,
            &self.flags,
            &self.dismissed,
        );

        // Some of the passage was heard, though not enough of any ayah to count as recited.
        let outcome = if outcome == PracticeOutcome::Nothing && self.passage_was_heard() {
            PracticeOutcome::Partial
        } else {
            outcome
        };

        let (total_words, correct_words, accuracy_percent) = match &self.session {
            Some(s) => {
                let sum = s.summary();
                (sum.total_words, sum.correct, sum.accuracy_percent)
            }
            None => (
                0,
                0,
                if outcome == PracticeOutcome::Clean {
                    100.0
                } else {
                    0.0
                },
            ),
        };

        PracticeSummary {
            outcome,
            flags: shown_flags,
            recited: self.recited.clone(),
            attempt: self.attempt,
            total_words,
            correct_words,
            accuracy_percent,
            listened_ms: self.audio_clock_ms(),
            engine_version: self.target.engine_version,
        }
    }
}
