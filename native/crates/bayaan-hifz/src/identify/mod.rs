//! Whole-Quran "Which Ayah?" streaming voice identification engine (`AyahIdentifyService.ts` +
//! `identicalAyat.ts` parity).
//!
//! Operates across the ENTIRE loaded `ReferenceIndex` (up to all 6,236 ayahs of `ref-v3.json`)
//! without requiring a passage-locked `HifzPipeline`. Uses a compact CSR phoneme 3-gram +
//! consonant 2-gram inverted index (~650 KB for the whole Quran) followed by exact confusable-
//! aware semi-global DP re-ranking, emitting exact `verse_candidate` + `word_progress` updates
//! and `identicalAyat` disambiguation twins.

use std::sync::Arc;

use crate::ctc::{CtcDecoder, DecodedToken};
use crate::engine::{AudioFrontend, PcmStep};
use crate::reference::ReferenceIndex;
use crate::tokens::WORD_BOUNDARY;

mod commit;
mod index;
mod phrase;
mod search;
mod types;
mod verify;

pub use index::IdentifyIndex;
pub(crate) use phrase::{align_prefix_phrase, align_suffix_phrase, istiadha_forms, opens_phrase};
pub use types::{
    IdentifyCandidate, IdentifyConfig, IdentifyStatus, IdentifySummary, IdentifyUpdate,
    IdentifyWordProgress, TilawaEngineVersion,
};
pub(crate) use verify::VerifiedSpan;

/// Default timeout before "Which Ayah?" finishes as `NotFound` (`AyahIdentifyService.ts`).
pub const IDENTIFY_TIMEOUT_MS: u64 = 20_000;

/// Maximum hypothesis tokens retained in the sliding identification window.
const MAX_IDENTIFY_HYP: usize = 128;
/// Top candidate ayahs re-ranked with full confusable-aware DP.
const TOP_RERANK_CANDIDATES: usize = 28;
/// Top candidates surfaced in `verse_candidates`.
const MAX_RETURNED_CANDIDATES: usize = 5;
/// Minimum normalized DP confidence required to lock onto a verse.
const LOCK_CONFIDENCE: f32 = 0.62;
/// Extra confidence a place found on a short tail of the hypothesis needs.
const TAIL_CONFIDENCE_BONUS: f32 = 0.08;
/// Phonemes that must follow an opening phrase before anything is placed (fewer when finishing).
const MIN_SEARCH_TOKENS: usize = 6;
/// Edits by which the best place must beat every other one (`tracker.js::commitMargin`): at least
/// one, and more for a short hypothesis, which many ayat share.
const COMMIT_MIN_EDITS: f32 = 1.0;
const COMMIT_EDITS_SCALE: f32 = 30.0;
/// Confidence of a whole ayah named at the end of a take although other ayat contain its words.
const WHOLE_AYAH_CONFIDENCE: f32 = 0.85;
/// Phonemes a distant place must hold before following leaves the current one for it
/// (`tracker.js::jumpPhonemes`).
const JUMP_PHONEMES: u64 = 8;
/// Maximum per-phoneme cost of a complete Isti'adha or Basmala (`tracker.js::PHRASE_MAX_COST`).
pub(crate) const PHRASE_MAX_COST: f32 = 0.30;
/// Shortest phrase opening that counts as a phrase in progress (`tracker.js::PHRASE_PREFIX`).
const PHRASE_PREFIX: usize = 12;
/// Tails of the hypothesis searched when all of it fits nothing well.
const TAIL_LENGTHS: [usize; 3] = [28, 18, 12];
/// Recent phonemes that must fit the followed place well on their own: a long hypothesis keeps a
/// passable average long after the reciter has left it.
const RECENT_TOKENS: usize = 18;
const RECENT_CONFIDENCE: f32 = 0.80;
/// Phonemes heard in the next ayah before the finished one is dropped from the hypothesis.
const NEXT_AYAH_TOKENS: usize = 12;
/// Decoded tokens evaluated at a time, so one large push follows the reciter like many small ones.
const EVALUATE_STEP: usize = 8;
/// Ayat shorter than this are indexed together with the opening of what follows them.
const INDEXED_MIN_PHONEMES: usize = 28;

/// A distant place that fits better than the followed one, and since when.
#[derive(Debug, Clone, Copy)]
struct Rival {
    ayah: (u16, u16),
    active: (u16, u16),
    since: u64,
}

/// Stateful whole-Quran "Which Ayah?" streaming engine (`AyahIdentifyService.ts` parity).
#[derive(Debug)]
pub struct AyahIdentifyEngine {
    reference: Arc<ReferenceIndex>,
    index: Arc<IdentifyIndex>,
    config: IdentifyConfig,
    frontend: AudioFrontend,
    ctc: CtcDecoder,
    tok_scratch: Vec<DecodedToken>,
    hyp: Vec<DecodedToken>,
    status: IdentifyStatus,
    matched: Option<(u16, u16)>,
    current: Option<(u16, u16)>,
    matched_at_ms: Option<u64>,
    last_candidates: Vec<IdentifyCandidate>,
    last_word_progress: Option<IdentifyWordProgress>,
    recited_ayat: Vec<(u16, u16, f32)>,
    last_confidence: f32,
    /// Ayah the hypothesis starts in once placed: `current` or the one before it.
    anchor: Option<(u16, u16)>,
    rival: Option<Rival>,
    /// A Basmala was just heard between surahs, so a surah opening is expected.
    after_basmala: bool,
    /// Phonemes heard so far.
    heard: u64,
}

impl AyahIdentifyEngine {
    /// Creates a new whole-Quran identification session sharing a prebuilt [`IdentifyIndex`].
    #[must_use]
    pub fn new(
        reference: Arc<ReferenceIndex>,
        index: Arc<IdentifyIndex>,
        config: IdentifyConfig,
    ) -> Self {
        Self {
            reference,
            index,
            config,
            frontend: AudioFrontend::new(),
            ctc: CtcDecoder::new(),
            tok_scratch: Vec::with_capacity(64),
            hyp: Vec::with_capacity(MAX_IDENTIFY_HYP),
            status: IdentifyStatus::Listening,
            matched: None,
            current: None,
            matched_at_ms: None,
            last_candidates: Vec::new(),
            last_word_progress: None,
            recited_ayat: Vec::new(),
            last_confidence: 0.0,
            anchor: None,
            rival: None,
            after_basmala: false,
            heard: 0,
        }
    }

    /// Current audio clock in ms.
    #[must_use]
    pub fn audio_clock_ms(&self) -> u64 {
        self.frontend.audio_clock_ms()
    }

    /// Current session status.
    #[must_use]
    pub fn status(&self) -> IdentifyStatus {
        self.status
    }

    /// Current locked `(surah, ayah, word_in_ayah)` location, if placed.
    #[must_use]
    pub fn current_verse_location(&self) -> Option<(u16, u16, u16)> {
        if let Some(ref wp) = self.last_word_progress {
            return Some((wp.surah, wp.ayah, wp.word_index));
        }
        self.current.map(|(s, a)| (s, a, 0))
    }

    /// Pushes 16 kHz mono `i16` PCM samples and returns Tilawa `[1, 45, 80]` fbank windows.
    pub fn push_pcm(&mut self, pcm: &[i16]) -> PcmStep {
        let fe = self.frontend.push_pcm(pcm);
        if self.matched.is_none()
            && self.status == IdentifyStatus::Listening
            && self.audio_clock_ms() >= self.config.timeout_ms
        {
            self.status = IdentifyStatus::NotFound;
        }
        PcmStep {
            level: fe.level,
            is_speech: fe.is_speech,
            snr_db: fe.snr_db,
            fbank_windows: fe.fbank_windows,
            window_count: fe.window_count,
            word_updates: Vec::new(),
            judge_requests: Vec::new(),
        }
    }

    /// Drains any trailing padded Tilawa fbank windows at end-of-take (idempotent).
    pub fn drain_tail_windows(&mut self) -> (Vec<f32>, u32) {
        self.frontend.drain_tail_windows(self.ctc.frames() as usize)
    }

    /// Feeds Tilawa CTC logits (`[frames, 38]` flattened) and emits `verse_candidate` &
    /// `word_progress` events.
    pub fn push_ctc_logits(&mut self, log_probs: &[f32]) -> IdentifyUpdate {
        self.tok_scratch.clear();
        self.ctc.push_window(log_probs, &mut self.tok_scratch);
        self.step_scratch()
    }

    /// Evaluates the hypothesis directly from pre-decoded tokens (shared by `PracticeEngine`).
    pub(crate) fn push_decoded_tokens(&mut self, tokens: &[DecodedToken]) -> IdentifyUpdate {
        self.tok_scratch.clear();
        self.tok_scratch.extend_from_slice(tokens);
        self.step_scratch()
    }

    fn step_scratch(&mut self) -> IdentifyUpdate {
        let tokens = std::mem::take(&mut self.tok_scratch);
        for chunk in tokens.chunks(EVALUATE_STEP) {
            self.ingest_decoded_tokens(chunk);
            self.evaluate(false);
        }
        self.tok_scratch = tokens;
        self.update()
    }

    /// Resets audio/CTC state while retaining the index & config.
    pub fn reset(&mut self) {
        self.frontend.reset();
        self.ctc.reset();
        self.tok_scratch.clear();
        self.hyp.clear();
        self.status = IdentifyStatus::Listening;
        self.matched = None;
        self.current = None;
        self.matched_at_ms = None;
        self.last_candidates.clear();
        self.last_word_progress = None;
        self.recited_ayat.clear();
        self.last_confidence = 0.0;
        self.anchor = None;
        self.rival = None;
        self.after_basmala = false;
        self.heard = 0;
    }

    /// Finalizes the session, flushing any pending CTC run and computing final twins & summary.
    pub fn finish(&mut self) -> IdentifySummary {
        self.tok_scratch.clear();
        self.ctc.finish(&mut self.tok_scratch);
        let tokens = std::mem::take(&mut self.tok_scratch);
        self.ingest_decoded_tokens(&tokens);
        self.evaluate(true);

        if let Some(current) = self.current {
            self.record_recited(current, self.last_confidence);
        }

        let final_status = if self.matched.is_some() {
            IdentifyStatus::Found
        } else if self.status == IdentifyStatus::NotFound
            || self.audio_clock_ms() >= self.config.timeout_ms
        {
            IdentifyStatus::NotFound
        } else {
            IdentifyStatus::Stopped
        };
        self.status = final_status;
        let twins = self
            .current
            .or(self.matched)
            .map(|(s, a)| self.reference.identical_ayat_of(s, a))
            .unwrap_or_default();

        IdentifySummary {
            status: final_status,
            matched: self.matched,
            current: self.current,
            twins,
            candidates: self.last_candidates.clone(),
            recited_ayat: self.recited_ayat.clone(),
            time_to_match_ms: self.matched_at_ms,
            listened_ms: self.audio_clock_ms(),
            engine_version: self.config.engine_version,
        }
    }

    fn ingest_decoded_tokens(&mut self, tokens: &[DecodedToken]) {
        for &t in tokens {
            if t.id == WORD_BOUNDARY {
                continue;
            }
            if let Some(last) = self.hyp.last_mut()
                && last.id == t.id
                && t.start_frame.saturating_sub(last.end_frame) <= 3
            {
                last.end_frame = t.end_frame;
                last.conf = last.conf.max(t.conf);
                continue;
            }
            self.hyp.push(t);
            self.heard += 1;
        }
        if self.hyp.len() > MAX_IDENTIFY_HYP {
            let drop = self.hyp.len() - MAX_IDENTIFY_HYP;
            self.hyp.drain(..drop);
        }
    }

    fn evaluate(&mut self, finishing: bool) {
        let min_tokens = if finishing { 4 } else { MIN_SEARCH_TOKENS };
        if self.hyp.len() < min_tokens {
            return;
        }
        if self.matched.is_none() {
            self.acquire(min_tokens, finishing);
        } else {
            self.follow(min_tokens, finishing);
        }
    }

    fn update(&mut self) -> IdentifyUpdate {
        let now_ms = self.audio_clock_ms();
        if self.matched.is_none()
            && now_ms >= self.config.timeout_ms
            && self.status != IdentifyStatus::NotFound
        {
            self.status = IdentifyStatus::NotFound;
            self.evaluate(true);
        }
        let twins = self
            .current
            .or(self.matched)
            .map(|(s, a)| self.reference.identical_ayat_of(s, a))
            .unwrap_or_default();
        IdentifyUpdate {
            status: self.status,
            verse_candidates: self.last_candidates.clone(),
            word_progress: self.last_word_progress.clone(),
            matched: self.matched,
            current: self.current,
            twins,
            elapsed_ms: now_ms,
        }
    }

    fn hyp_ids(&self) -> Vec<u8> {
        self.hyp.iter().map(|t| t.id).collect()
    }

    fn basmala_phonemes(&self) -> Vec<u8> {
        let Some((b0, b1)) = self.reference.ayah_word_range(1, 1) else {
            return Vec::new();
        };
        (b0..b1)
            .flat_map(|g| self.reference.primary_form(g).iter().copied())
            .collect()
    }
}
