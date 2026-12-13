//! End-to-end streaming Hifz recitation pipeline uniting ring buffer, VAD, Kaldi fbank,
//! Tilawa `c16-l128` window framing, `drain_tail_windows`, CTC decode, Arabic word alignment,
//! full 2-pass `secondLook` judge verification (`CHECK_TIMEOUT_MS = 2000`, `CHECK_QUEUE_CAP = 4`,
//! Pass-1 `word_span` + Pass-2 `[word - 0.3s, word + 0.3s]` + `1.0s` silence padded look with
//! `inner_gap <= -3.34`), and Hifz session scoring.
//!
//! Kotlin / Swift only feed raw 16 kHz `i16` PCM chunks (packed little-endian bytes across FFI)
//! and run the ONNX Runtime forward pass on the pre-computed `[1, 45, 80]` (Tilawa) and
//! `[1, T, 80]` (`quran-asr-small`) feature tensors returned by this pipeline.

use std::collections::HashMap;
use std::sync::Arc;

use crate::aligner::{AlignEvent, Aligner, AlignerConfig, MistakeEvent, MistakeKind};
use crate::constants::{AlternativesTable, FollowerConstants, V1Constants};
use crate::ctc::{CtcDecoder, DecodedToken, FRAME_MS};
use crate::fbank::{self, Fbank, NUM_BINS, SAMPLE_RATE};
use crate::judge::{
    self, Answer, CHECK_QUEUE_CAP, CHECK_TIMEOUT_MS, JudgeOptions, LEAST_LETTERS,
    MAX_SKIPPED_WORDS_MARKED, MIN_MEL_FRAMES, MODEL_FRAME_SECONDS, SlicePlaces,
};
use crate::marks::{RecitationWordMark, RevealedThrough};
use crate::reference::ReferenceIndex;
use crate::ring::PcmRing;
use crate::session::{HifzMode, HifzSession, MistakeLogEntry, SessionSummary, WordState};
use crate::vad::{Vad, VadConfig};

/// Fbank frames per Tilawa `c16-l128` streaming window (`[1, 45, 80]`).
pub const TILAWA_WINDOW_FRAMES: usize = 45;
/// Fbank frame shift between consecutive Tilawa windows (320 ms).
pub const TILAWA_SHIFT_FRAMES: usize = 32;
/// Pad value used when draining the final partial window (matches Tilawa manifest).
pub const TILAWA_PAD_VALUE: f32 = -23.0259;
/// Ring buffer retention in seconds (60 s @ 16 kHz mono i16 = 960,000 samples = 1.92 MB,
/// matching `origin/develop` `secondLook/audioRing.ts::RING_SECONDS`).
pub const RING_SECONDS: usize = 60;
/// Number of silent 20 ms VAD frames before pausing inference (1.6 s).
const PAUSE_SILENT_FRAMES: u32 = 80;
/// Pre-roll copied from the PCM ring when VAD reopens after a pause (200 ms).
const PREROLL_SAMPLES: u64 = (SAMPLE_RATE / 5) as u64;
/// Canonical Isti'adha words in judge alphabet (`v1/checkMark.ts::ISTIADHA`), used only as
/// lookup keys for Pass-1 opening-word scoring (never shown or stored).
const ISTIADHA_WORDS: [&str; 5] = ["اعوذ", "بالله", "من", "الشيطان", "الرجيم"];

/// Which pass of `secondLook` a [`JudgeRequest`] belongs to.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum JudgePass {
    /// Pass 1: scores the expected word + `alternatives.json` inside its ayah context slice
    /// and locates `word_span` (`start_frame`, `end_frame`).
    #[default]
    FirstPass,
    /// Pass 2 (padded look): `[word - 0.3s, word + 0.3s]` + `1.0s` digital silence each side,
    /// evaluated with `inner_gap <= -3.34`.
    PaddedWord,
}

/// Pipeline configuration.
#[derive(Debug, Clone, Copy)]
pub struct PipelineConfig {
    /// Initial Hifz masking mode.
    pub mode: HifzMode,
    /// Whether mistake marking & second-look checking are enabled (`recitationCheckMistakes`).
    /// When `false`, tracking/reveal continues normally while emitting zero mistakes, suspects,
    /// judge requests, or active marks.
    pub check_mistakes: bool,
    /// When `true` (and `check_mistakes == true`), suspected mistakes are held and emitted as
    /// [`JudgeRequest`]s for 2-pass `quran-asr-small` verification before being shown as final
    /// mistakes.
    pub enable_second_look: bool,
    /// Stall threshold (ms) before [`HifzMode::ProgressiveReveal`] shows a one-word hint.
    pub hint_after_ms: u64,
}

impl Default for PipelineConfig {
    fn default() -> Self {
        Self {
            mode: HifzMode::HideAll,
            check_mistakes: true,
            enable_second_look: false,
            hint_after_ms: 4_000,
        }
    }
}

/// Output of [`HifzPipeline::push_pcm`].
#[derive(Debug, Clone, PartialEq)]
pub struct PcmStep {
    /// Latest normalised mic loudness (`0..=1`) for the live waveform pill.
    pub level: f32,
    /// Whether VAD currently detects speech.
    pub is_speech: bool,
    /// Estimated SNR over the adaptive noise floor (dB).
    pub snr_db: f32,
    /// Flat row-major fbank windows ready for Tilawa ONNX: length is
    /// `window_count * 45 * 80`. Each slice of `3600` floats has shape `[1, 45, 80]`.
    pub fbank_windows: Vec<f32>,
    /// Number of `[1, 45, 80]` windows packed into `fbank_windows`.
    pub window_count: u32,
    /// Word updates triggered on silence/pause, timeouts, or stall hints.
    pub word_updates: Vec<WordState>,
    /// Suspected mistakes ready for second-look verification (e.g. settled on pause).
    pub judge_requests: Vec<JudgeRequest>,
}

/// A pre-sliced fbank payload ready for `quran-asr-small` ONNX inference (`[1, frames, 80]`).
#[derive(Debug, Clone, PartialEq)]
pub struct JudgeRequest {
    /// Monotonic per-take identifier linking Pass-1, Pass-2 (`PaddedWord`), fail-open, and
    /// stale-answer rejection (`RecitationTrackingService.ts::checkId`).
    pub check_id: u64,
    /// `true` for an `Added`-word gap check; `false` for `Wrong` / `Omitted` / `SkippedPassage`.
    pub is_added: bool,
    /// Which pass (`FirstPass` vs `PaddedWord`).
    pub pass: JudgePass,
    /// Passage-relative word index to verify.
    pub word_index: u32,
    /// Surah (1-based).
    pub surah: u16,
    /// Ayah (1-based).
    pub ayah: u16,
    /// 0-based word index within the ayah.
    pub word_in_ayah: u16,
    /// Flat row-major 80-bin log-mel features (`frames * 80` floats, `snip_edges = false`).
    pub fbank_features: Vec<f32>,
    /// Number of fbank frames (`T` in `[1, T, 80]`).
    pub fbank_frames: u32,
    /// Timeout budget in milliseconds (`CHECK_TIMEOUT_MS = 2000`) before caller fails open.
    pub timeout_ms: u64,
}

/// Incremental UI diff produced after CTC logits or a judge verdict.
#[derive(Debug, Clone, PartialEq)]
pub struct StepDiff {
    /// Minimal list of passage words whose status or visibility changed.
    pub word_updates: Vec<WordState>,
    /// Newly finalised mistakes in this step.
    pub new_mistakes: Vec<MistakeLogEntry>,
    /// Suspected mistakes awaiting `quran-asr-small` verification (Pass 1 or Pass 2).
    pub judge_requests: Vec<JudgeRequest>,
    /// Set when the reader restarted or jumped to a new word index.
    pub restarted_at: Option<u32>,
    /// Updated live session summary.
    pub summary: SessionSummary,
}

/// Structured output of Pass-1 `submit_judge_logits_step` (`FFI_SPEC.md` §3.4).
#[derive(Debug, Clone, PartialEq)]
pub struct JudgeStep {
    /// Resulting word/mistake diff (also contains `padded_request` in `diff.judge_requests` if any).
    pub diff: StepDiff,
    /// Pass-1 verdict (`Fits`, `Wrong`, `Absent`, or `Neither`).
    pub answer: Answer,
    /// Expected word's Pass-1 score per letter, when Pass 1 produced a valid judgement.
    pub per_letter: Option<f64>,
    /// Pass-1 word frame span `(start_frame, end_frame)` inside the slice, if found.
    pub word_span: Option<(i32, i32)>,
    /// Set when Pass 2 padded-look is required (`per_letter > -6.0`, `>= 3` letters, valid span).
    pub padded_request: Option<JudgeRequest>,
}

/// Diagnostics for 2-pass `secondLook` verification during a take (`checkWord.ts::TakeStats`).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct JudgeStats {
    pub wakes: u32,
    pub first_passes: u32,
    pub padded_looks: u32,
    pub shown: u32,
    pub cancelled: u32,
    pub failed_open: u32,
    pub timeouts: u32,
    pub dropped_queue_full: u32,
}

/// Tilawa `outputsFor(fbank_frames)` formula: exact output CTC frame count for `frames` fbank
/// frames through the 4x Zipformer subsampling stack.
#[must_use]
pub fn tilawa_output_frames(fbank_frames: usize) -> usize {
    if fbank_frames < 7 {
        0
    } else {
        ((fbank_frames - 7) / 2).div_ceil(2)
    }
}

/// Shared 16 kHz PCM -> VAD -> Kaldi fbank -> Tilawa `[1, 45, 80]` window frontend reused by
/// [`HifzPipeline`], [`crate::identify::AyahIdentifyEngine`], and [`crate::practice::PracticeEngine`].
#[derive(Debug)]
pub(crate) struct AudioFrontend {
    pub(crate) ring: PcmRing,
    vad: Vad,
    fbank: Fbank,
    feat_buf: Vec<f32>,
    feat_consumed: usize,
    fbank_frames_total: usize,
    windows_emitted: usize,
    pcm_scratch: Vec<f32>,
    silent_frames: u32,
    paused_by_vad: bool,
    last_level: f32,
    last_snr_db: f32,
}

pub(crate) struct FrontendStep {
    pub(crate) level: f32,
    pub(crate) is_speech: bool,
    pub(crate) snr_db: f32,
    pub(crate) fbank_windows: Vec<f32>,
    pub(crate) window_count: u32,
    pub(crate) triggered_pause: bool,
}

impl AudioFrontend {
    pub(crate) fn new() -> Self {
        Self {
            ring: PcmRing::new(SAMPLE_RATE * RING_SECONDS),
            vad: Vad::new(VadConfig::default()),
            fbank: Fbank::new(),
            feat_buf: Vec::with_capacity(TILAWA_WINDOW_FRAMES * 4 * NUM_BINS),
            feat_consumed: 0,
            fbank_frames_total: 0,
            windows_emitted: 0,
            pcm_scratch: Vec::with_capacity(SAMPLE_RATE / 4),
            silent_frames: 0,
            paused_by_vad: true,
            last_level: 0.0,
            last_snr_db: 0.0,
        }
    }

    pub(crate) fn reset(&mut self) {
        self.ring.clear();
        self.vad.reset();
        self.fbank.reset();
        self.feat_buf.clear();
        self.feat_consumed = 0;
        self.fbank_frames_total = 0;
        self.windows_emitted = 0;
        self.silent_frames = 0;
        self.paused_by_vad = true;
        self.last_level = 0.0;
        self.last_snr_db = 0.0;
    }

    #[must_use]
    pub(crate) fn audio_clock_ms(&self) -> u64 {
        self.ring.written() * 1000 / SAMPLE_RATE as u64
    }

    pub(crate) fn push_pcm(&mut self, pcm: &[i16]) -> FrontendStep {
        let prev_written = self.ring.written();
        self.ring.push(pcm);

        let mut saw_speech = false;
        let mut triggered_pause = false;
        let mut level = self.last_level;
        let mut snr = self.last_snr_db;
        let mut silent_run = self.silent_frames;

        self.vad.process(pcm, |f| {
            level = f.level;
            snr = f.snr_db;
            if f.speech {
                saw_speech = true;
                silent_run = 0;
                triggered_pause = false;
            } else {
                silent_run = silent_run.saturating_add(1);
                if silent_run == PAUSE_SILENT_FRAMES {
                    triggered_pause = true;
                }
            }
        });
        self.last_level = level;
        self.last_snr_db = snr;
        self.silent_frames = silent_run;

        if saw_speech && self.paused_by_vad {
            self.paused_by_vad = false;
            self.fbank.reset();
            let preroll_start = prev_written.saturating_sub(PREROLL_SAMPLES);
            self.ring
                .copy_f32(preroll_start, self.ring.written(), &mut self.pcm_scratch);
            let produced = self.fbank.push(&self.pcm_scratch, &mut self.feat_buf);
            self.fbank_frames_total += produced;
        } else if !self.paused_by_vad {
            self.pcm_scratch.clear();
            self.pcm_scratch
                .extend(pcm.iter().map(|&s| f32::from(s) / 32768.0));
            let produced = self.fbank.push(&self.pcm_scratch, &mut self.feat_buf);
            self.fbank_frames_total += produced;
        }

        let did_pause = triggered_pause && !self.paused_by_vad && !self.vad.is_speech();
        if did_pause {
            self.paused_by_vad = true;
        }

        let (fbank_windows, window_count) = self.drain_ready_windows();
        FrontendStep {
            level,
            is_speech: self.vad.is_speech(),
            snr_db: snr,
            fbank_windows,
            window_count,
            triggered_pause: did_pause,
        }
    }

    fn drain_ready_windows(&mut self) -> (Vec<f32>, u32) {
        let total_buffered = self.feat_buf.len() / NUM_BINS;
        let avail = total_buffered.saturating_sub(self.feat_consumed);
        if avail < TILAWA_WINDOW_FRAMES {
            return (Vec::new(), 0);
        }
        let win_floats = TILAWA_WINDOW_FRAMES * NUM_BINS;
        let mut out = Vec::new();
        let mut count = 0u32;
        while total_buffered - self.feat_consumed >= TILAWA_WINDOW_FRAMES {
            let start = self.feat_consumed * NUM_BINS;
            out.extend_from_slice(&self.feat_buf[start..start + win_floats]);
            self.feat_consumed += TILAWA_SHIFT_FRAMES;
            self.windows_emitted += 1;
            count += 1;
        }
        if self.feat_consumed > 4 * TILAWA_WINDOW_FRAMES {
            self.feat_buf.drain(..self.feat_consumed * NUM_BINS);
            self.feat_consumed = 0;
        }
        (out, count)
    }

    /// Drains any trailing padded Tilawa fbank windows at end-of-take (idempotent).
    pub(crate) fn drain_tail_windows(&mut self, ctc_frames_emitted: usize) -> (Vec<f32>, u32) {
        let target_out = tilawa_output_frames(self.fbank_frames_total);
        let covered = ctc_frames_emitted.max(self.windows_emitted * 8);
        if covered >= target_out {
            return (Vec::new(), 0);
        }
        let needed_windows = (target_out - covered).div_ceil(8);
        let mut out = Vec::with_capacity(needed_windows * TILAWA_WINDOW_FRAMES * NUM_BINS);
        let mut count = 0u32;
        for _ in 0..needed_windows {
            let total_buffered = self.feat_buf.len() / NUM_BINS;
            let have = total_buffered.saturating_sub(self.feat_consumed);
            if have < TILAWA_WINDOW_FRAMES {
                let pad_floats = (TILAWA_WINDOW_FRAMES - have) * NUM_BINS;
                self.feat_buf
                    .extend(std::iter::repeat_n(TILAWA_PAD_VALUE, pad_floats));
            }
            let start = self.feat_consumed * NUM_BINS;
            out.extend_from_slice(&self.feat_buf[start..start + TILAWA_WINDOW_FRAMES * NUM_BINS]);
            self.feat_consumed += TILAWA_SHIFT_FRAMES;
            self.windows_emitted += 1;
            count += 1;
        }
        (out, count)
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum PendingCheckKind {
    /// Single-word check (`MistakeKind::Wrong` or single `MistakeKind::Omitted`).
    Word(MistakeKind),
    /// Added-word insertion check (`v1/checkMark.ts::checkAddedMark`, `insertion_score`).
    Added,
    /// Multi-word skipped-passage check (`v1/checkMark.ts::checkSkippedMark`, `skip_gain`).
    SkippedPassage { word_indices: Vec<u32> },
}

impl PendingCheckKind {
    fn is_added(&self) -> bool {
        matches!(self, Self::Added)
    }
}

#[derive(Debug, Clone)]
struct PendingJudgeCheck {
    check_id: u64,
    word_index: u32,
    pass: JudgePass,
    kind: PendingCheckKind,
    slice_start_sample: usize,
    slice_end_sample: usize,
    hold_limit_sample: usize,
    requested_at_ms: u64,
    first_per_letter: Option<f64>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct WordPlace {
    surah: u16,
    ayah: u16,
    word: u16,
}

impl WordPlace {
    fn is_before(self, other: Self) -> bool {
        (self.surah, self.ayah, self.word) < (other.surah, other.ayah, other.word)
    }
}

struct PipelinePlaces<'a> {
    reference: &'a ReferenceIndex,
    aligner: &'a Aligner,
    ayah_entered: &'a HashMap<(u16, u16), f64>,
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
        if frames == (0, 0) { None } else { Some(frames) }
    }

    fn ayah_entered_at(&self, surah: u16, ayah: u16) -> Option<f64> {
        self.ayah_entered.get(&(surah, ayah)).copied()
    }

    fn word_count(&self, surah: u16, ayah: u16) -> usize {
        usize::from(self.reference.words_in_ayah(surah, ayah).unwrap_or(0))
    }
}

/// Stateful pure-Rust Hifz recitation pipeline for one passage.
#[derive(Debug)]
pub struct HifzPipeline {
    reference: Arc<ReferenceIndex>,
    alternatives: Arc<AlternativesTable>,
    v1_constants: Arc<V1Constants>,
    follower_constants: Arc<FollowerConstants>,
    frontend: AudioFrontend,
    ctc: CtcDecoder,
    aligner: Aligner,
    session: HifzSession,
    tok_scratch: Vec<DecodedToken>,
    ev_scratch: Vec<AlignEvent>,
    /// Audio time (s) when the cursor first entered each `(surah, ayah)` (for `judge_slice`).
    ayah_entered_s: HashMap<(u16, u16), f64>,
    /// Audio time span `(from_s, to_s)` per visited `(surah, ayah, word)` (`v1/checkMark.ts::timeline.words`).
    word_times_s: HashMap<(u16, u16, u16), (f64, f64)>,
    /// Ordered cursor path `(audio_s, place)` for `markTime` / `landing` (`v1/checkMark.ts::timeline.path`).
    timeline_path: Vec<(f64, WordPlace)>,
    /// First `(surah, ayah)` of the take (for `startsTheTake` / `mayOpenWithBasmala`).
    first_take_ayah: Option<(u16, u16)>,
    /// Monotonic wall-clock ms (when driven by an external session clock) for judge check timeouts.
    clock_ms: u64,
    /// When `true`, `PendingJudgeCheck.requested_at_ms` and timeout checks use `clock_ms`
    /// (decoupled from `audio_clock_ms()` so holds/interruptions never corrupt `CHECK_TIMEOUT_MS`).
    use_external_clock: bool,
    /// Whether mistake marking & second-look checking are active for this take.
    check_mistakes: bool,
    /// Monotonic counter for `PendingJudgeCheck.check_id` (starts at `1`).
    next_check_id: u64,
    /// Active Pass-1 / Pass-2 checks awaiting `quran-asr-small` inference (`<= CHECK_QUEUE_CAP`).
    pending_checks: Vec<PendingJudgeCheck>,
    /// Second-look verification telemetry.
    judge_stats: JudgeStats,
}

impl HifzPipeline {
    /// Creates a pipeline for the inclusive ayah range `from..=to` with default constants.
    ///
    /// Returns `None` if either `(surah, ayah)` is not in `reference` or `to < from`.
    #[must_use]
    pub fn new(
        reference: Arc<ReferenceIndex>,
        from: (u16, u16),
        to: (u16, u16),
        cfg: PipelineConfig,
    ) -> Option<Self> {
        Self::new_with_assets(
            reference,
            from,
            to,
            cfg,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        )
    }

    /// Creates a pipeline wired to bundled `alternatives.json`, `v1/constants.json`, and
    /// `followerConstants.npl.json`.
    #[must_use]
    pub fn new_with_assets(
        reference: Arc<ReferenceIndex>,
        from: (u16, u16),
        to: (u16, u16),
        cfg: PipelineConfig,
        alternatives: Arc<AlternativesTable>,
        v1_constants: Arc<V1Constants>,
        follower_constants: Arc<FollowerConstants>,
    ) -> Option<Self> {
        let (first, end) = reference.passage_range(from, to)?;
        let align_cfg = AlignerConfig {
            check_mistakes: cfg.check_mistakes,
            hold_for_judge: cfg.check_mistakes && cfg.enable_second_look,
            resolve_on_restart: v1_constants.restart.on,
            ..AlignerConfig::default()
        };
        let aligner = Aligner::new(Arc::clone(&reference), first, end, align_cfg);
        let mut session = HifzSession::new(&reference, first, end, cfg.mode);
        session.hint_after_ms = cfg.hint_after_ms;
        Some(Self {
            reference,
            alternatives,
            v1_constants,
            follower_constants,
            frontend: AudioFrontend::new(),
            ctc: CtcDecoder::new(),
            aligner,
            session,
            tok_scratch: Vec::with_capacity(64),
            ev_scratch: Vec::with_capacity(32),
            ayah_entered_s: HashMap::new(),
            word_times_s: HashMap::new(),
            timeline_path: Vec::new(),
            first_take_ayah: Some(from),
            clock_ms: 0,
            use_external_clock: false,
            check_mistakes: cfg.check_mistakes,
            next_check_id: 1,
            pending_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            judge_stats: JudgeStats::default(),
        })
    }

    /// Creates an `origin/develop` follow-along session using the single `hide_text` boolean
    /// (`recitationHideText`), `check_mistakes` (`recitationCheckMistakes`), and bundled
    /// `secondLook` assets.
    #[must_use]
    #[allow(clippy::too_many_arguments)]
    pub fn new_follow_v1_with_checking(
        reference: Arc<ReferenceIndex>,
        from: (u16, u16),
        to: (u16, u16),
        hide_text: bool,
        check_mistakes: bool,
        enable_second_look: bool,
        alternatives: Arc<AlternativesTable>,
        v1_constants: Arc<V1Constants>,
        follower_constants: Arc<FollowerConstants>,
    ) -> Option<Self> {
        let (first, end) = reference.passage_range(from, to)?;
        let align_cfg = AlignerConfig {
            check_mistakes,
            hold_for_judge: check_mistakes && enable_second_look,
            resolve_on_restart: v1_constants.restart.on,
            ..AlignerConfig::default()
        };
        let aligner = Aligner::new(Arc::clone(&reference), first, end, align_cfg);
        let session = HifzSession::new_follow(&reference, first, end, hide_text);
        Some(Self {
            reference,
            alternatives,
            v1_constants,
            follower_constants,
            frontend: AudioFrontend::new(),
            ctc: CtcDecoder::new(),
            aligner,
            session,
            tok_scratch: Vec::with_capacity(64),
            ev_scratch: Vec::with_capacity(32),
            ayah_entered_s: HashMap::new(),
            word_times_s: HashMap::new(),
            timeline_path: Vec::new(),
            first_take_ayah: Some(from),
            clock_ms: 0,
            use_external_clock: false,
            check_mistakes,
            next_check_id: 1,
            pending_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            judge_stats: JudgeStats::default(),
        })
    }

    /// Creates an `origin/develop` follow-along session using the single `hide_text` boolean
    /// (`recitationHideText`) and bundled `secondLook` assets (with `check_mistakes = true`).
    #[must_use]
    #[allow(clippy::too_many_arguments)]
    pub fn new_follow_v1(
        reference: Arc<ReferenceIndex>,
        from: (u16, u16),
        to: (u16, u16),
        hide_text: bool,
        enable_second_look: bool,
        alternatives: Arc<AlternativesTable>,
        v1_constants: Arc<V1Constants>,
        follower_constants: Arc<FollowerConstants>,
    ) -> Option<Self> {
        Self::new_follow_v1_with_checking(
            reference,
            from,
            to,
            hide_text,
            true,
            enable_second_look,
            alternatives,
            v1_constants,
            follower_constants,
        )
    }

    /// Whether mistake marking & second-look checking are active for this take.
    #[must_use]
    pub fn check_mistakes(&self) -> bool {
        self.check_mistakes
    }

    /// Current audio clock in milliseconds (derived from total PCM pushed; strictly for
    /// sample/ring-buffer offsets and audio timeline).
    #[must_use]
    pub fn audio_clock_ms(&self) -> u64 {
        self.frontend.audio_clock_ms()
    }

    /// Total PCM samples written into the ring buffer so far.
    #[must_use]
    pub fn ring_written(&self) -> u64 {
        self.frontend.ring.written()
    }

    /// Oldest PCM sample index still retained in the 60 s ring buffer.
    #[must_use]
    pub fn ring_oldest(&self) -> u64 {
        self.frontend.ring.oldest()
    }

    /// Synchronises the monotonic wall-clock timestamp (ms) used for `PendingJudgeCheck` timeout
    /// tracking (`CHECK_TIMEOUT_MS`), decoupling judge deadlines from the sample clock during
    /// holds and OS audio interruptions.
    pub fn set_clock_ms(&mut self, now_ms: u64) {
        self.use_external_clock = true;
        self.clock_ms = self.clock_ms.max(now_ms);
    }

    #[must_use]
    fn judge_clock_ms(&self) -> u64 {
        if self.use_external_clock {
            self.clock_ms
        } else {
            self.audio_clock_ms()
        }
    }

    /// Reference to loaded `v1/constants.json`.
    #[must_use]
    pub fn v1_constants(&self) -> &V1Constants {
        &self.v1_constants
    }

    /// Reference to loaded `followerConstants.npl.json`.
    #[must_use]
    pub fn follower_constants(&self) -> &FollowerConstants {
        &self.follower_constants
    }

    /// Current number of active in-flight second-look checks (`<= CHECK_QUEUE_CAP`).
    #[must_use]
    pub fn pending_judge_count(&self) -> usize {
        self.pending_checks.len()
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

    /// Current session summary.
    #[must_use]
    pub fn summary(&self) -> SessionSummary {
        self.session.summary()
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
        self.session.revealed_through()
    }

    /// Current `(surah, ayah, word_in_ayah)` of the active recitation cursor.
    #[must_use]
    pub fn current_verse_location(&self) -> Option<(u16, u16, u16)> {
        self.session.current_verse_location()
    }

    /// Active visible mistake marks for canvas rendering & `mark_at_char`.
    #[must_use]
    pub fn active_marks(&self) -> Vec<RecitationWordMark> {
        self.session.active_marks()
    }

    /// Toggles the single `origin/develop` `recitationHideText` boolean.
    pub fn set_hide_text(&mut self, hidden: bool) -> Vec<WordState> {
        let mut diffs = Vec::new();
        self.session.set_hide_text(hidden, &mut diffs);
        diffs
    }

    /// Switches masking mode and returns changed words.
    pub fn set_mode(&mut self, mode: HifzMode) -> Vec<WordState> {
        let mut diffs = Vec::new();
        self.session.set_mode(mode, &mut diffs);
        diffs
    }

    /// Peeks the next hidden word (`reveal.ts::peekWord`), advancing `revealed_through` across
    /// word, ayah, and surah boundaries via `self.reference`, and returns all newly revealed
    /// passage word states.
    pub fn peek_next_word(&mut self) -> Vec<WordState> {
        let mut diffs = Vec::new();
        self.session
            .peek_next_word_with_source(self.reference.as_ref(), &mut diffs);
        diffs
    }

    /// Peeks the rest of the current ayah, or the entire next ayah when the current ayah is
    /// already completely revealed (`reveal.ts::peekAyah`), advancing `revealed_through` via
    /// `self.reference`, and returns all newly revealed passage word states.
    pub fn peek_next_ayah(&mut self) -> Vec<WordState> {
        let mut diffs = Vec::new();
        self.session
            .peek_next_ayah_with_source(self.reference.as_ref(), &mut diffs);
        diffs
    }

    /// Dismisses a mistake on `word_index` ("I read it correctly") filtered strictly by `added`
    /// (`MistakeKind::Added` vs regular `Wrong`/`Omitted`), removing any matching pending
    /// second-look check without touching coexisting marks of the opposite `added` discriminator.
    pub fn dismiss_mistake_with_kind(&mut self, word_index: u32, added: bool) -> StepDiff {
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
        let mut diff = self.apply_events();
        let mut extra_updates = Vec::new();
        if self
            .session
            .dismiss_mistake_with_kind(word_index, added, &mut extra_updates)
        {
            for u in extra_updates {
                if !diff.word_updates.iter().any(|w| w.index == u.index) {
                    diff.word_updates.push(u);
                }
            }
            diff.summary = self.session.summary();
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
                .summary()
                .mistake_log
                .iter()
                .any(|e| e.index == word_index && e.kind != MistakeKind::Added && !e.dismissed);
        self.dismiss_mistake_with_kind(word_index, !has_regular)
    }

    /// Returns all mistakes explicitly dismissed by the reader during this take.
    #[must_use]
    pub fn dismissed_mistakes(&self) -> Vec<MistakeLogEntry> {
        self.session.dismissed_mistakes()
    }

    /// Pushes raw 16 kHz mono `i16` PCM samples from the microphone at monotonic wall clock `now_ms`.
    pub fn push_pcm_at(&mut self, pcm: &[i16], now_ms: u64) -> PcmStep {
        self.set_clock_ms(now_ms);
        self.push_pcm(pcm)
    }

    /// Pushes raw 16 kHz mono `i16` PCM samples from the microphone.
    ///
    /// Runs VAD, gates fbank extraction during long silences, expires any timed-out second-look
    /// checks (`>= CHECK_TIMEOUT_MS`), and packs any complete `[1, 45, 80]` Tilawa windows.
    pub fn push_pcm(&mut self, pcm: &[i16]) -> PcmStep {
        let fe = self.frontend.push_pcm(pcm);
        let mut word_updates = Vec::new();
        let mut judge_requests = Vec::new();

        if fe.triggered_pause {
            self.ev_scratch.clear();
            self.aligner.on_pause(&mut self.ev_scratch);
            let audio_ms = self.audio_clock_ms();
            self.record_timeline_events(audio_ms);
            self.session
                .apply(&self.ev_scratch, audio_ms, &mut word_updates);
            self.collect_judge_requests(&mut word_updates, &mut judge_requests);
        }

        let judge_now_ms = self.judge_clock_ms();
        let expired = self.expire_timed_out_checks(judge_now_ms);
        for u in expired.word_updates {
            if !word_updates.iter().any(|w| w.index == u.index) {
                word_updates.push(u);
            }
        }
        let audio_ms = self.audio_clock_ms();
        self.session.tick(audio_ms, &mut word_updates);

        PcmStep {
            level: fe.level,
            is_speech: fe.is_speech,
            snr_db: fe.snr_db,
            fbank_windows: fe.fbank_windows,
            window_count: fe.window_count,
            word_updates,
            judge_requests,
        }
    }

    /// Expires any pending Pass-1 or Pass-2 judge checks whose age `>= CHECK_TIMEOUT_MS` (2000 ms),
    /// failing open so timeouts never hide real mistakes.
    pub fn expire_timed_out_checks(&mut self, now_ms: u64) -> StepDiff {
        if self.use_external_clock {
            self.clock_ms = self.clock_ms.max(now_ms);
        }
        let mut expired_checks = Vec::new();
        let mut i = 0;
        while i < self.pending_checks.len() {
            if now_ms.saturating_sub(self.pending_checks[i].requested_at_ms) >= CHECK_TIMEOUT_MS {
                expired_checks.push(self.pending_checks.remove(i));
            } else {
                i += 1;
            }
        }
        if expired_checks.is_empty() {
            return StepDiff {
                word_updates: Vec::new(),
                new_mistakes: Vec::new(),
                judge_requests: Vec::new(),
                restarted_at: None,
                summary: self.session.summary(),
            };
        }
        self.ev_scratch.clear();
        for check in expired_checks {
            self.judge_stats.timeouts += 1;
            self.judge_stats.failed_open += 1;
            self.confirm_pending_kind(check.word_index, &check.kind);
        }
        self.apply_events()
    }

    /// Fails open every still-pending judge check AND any remaining held aligner suspects
    /// (used on end-of-take teardown after `finish()` and the `V1_SETTLE_CHECKS_MS` settle window
    /// so no final-word mistake is ever silently dropped).
    pub fn fail_open_all_pending(&mut self) -> StepDiff {
        let remaining: Vec<PendingJudgeCheck> = self.pending_checks.drain(..).collect();
        self.ev_scratch.clear();
        for check in remaining {
            self.judge_stats.failed_open += 1;
            self.confirm_pending_kind(check.word_index, &check.kind);
        }
        let extra = self.aligner.confirm_all_held(&mut self.ev_scratch);
        self.judge_stats.failed_open = self
            .judge_stats
            .failed_open
            .saturating_add(u32::try_from(extra).unwrap_or(u32::MAX));
        self.apply_events()
    }

    /// Feeds one Tilawa ONNX `log_probs` output tensor (`[rows, 38]` flattened) at monotonic
    /// wall clock `now_ms`.
    pub fn push_ctc_logits_at(&mut self, log_probs: &[f32], now_ms: u64) -> StepDiff {
        self.set_clock_ms(now_ms);
        self.push_ctc_logits(log_probs)
    }

    /// Feeds one Tilawa ONNX `log_probs` output tensor (`[rows, 38]` flattened) into the CTC
    /// decoder, aligner and session, returning the minimal UI diff.
    pub fn push_ctc_logits(&mut self, log_probs: &[f32]) -> StepDiff {
        self.tok_scratch.clear();
        self.ctc.push_window(log_probs, &mut self.tok_scratch);
        self.ev_scratch.clear();
        self.aligner
            .push_tokens(&self.tok_scratch, &mut self.ev_scratch);
        self.apply_events()
    }

    fn noop_step_diff(&self) -> StepDiff {
        StepDiff {
            word_updates: Vec::new(),
            new_mistakes: Vec::new(),
            judge_requests: Vec::new(),
            restarted_at: None,
            summary: self.session.summary(),
        }
    }

    fn noop_judge_step(&self) -> JudgeStep {
        JudgeStep {
            diff: self.noop_step_diff(),
            answer: Answer::Neither,
            per_letter: None,
            word_span: None,
            padded_request: None,
        }
    }

    fn find_pending_first_pass(
        &self,
        word_index: u32,
        check_id: Option<u64>,
        is_added: Option<bool>,
    ) -> Option<usize> {
        if let Some(id) = check_id.filter(|&id| id != 0) {
            return self.pending_checks.iter().position(|c| {
                c.check_id == id
                    && c.word_index == word_index
                    && c.pass == JudgePass::FirstPass
                    && is_added.is_none_or(|added| c.kind.is_added() == added)
            });
        }
        if let Some(added) = is_added {
            return self.pending_checks.iter().position(|c| {
                c.word_index == word_index
                    && c.pass == JudgePass::FirstPass
                    && c.kind.is_added() == added
            });
        }
        // Legacy call without discriminator: strictly filter `FirstPass` so a Pass-1 result can
        // never hijack a coexisting `PaddedWord` check, preferring non-`Added` when both coexist.
        self.pending_checks
            .iter()
            .position(|c| {
                c.word_index == word_index && c.pass == JudgePass::FirstPass && !c.kind.is_added()
            })
            .or_else(|| {
                self.pending_checks
                    .iter()
                    .position(|c| c.word_index == word_index && c.pass == JudgePass::FirstPass)
            })
    }

    fn find_pending_padded(&self, word_index: u32, check_id: Option<u64>) -> Option<usize> {
        if let Some(id) = check_id.filter(|&id| id != 0) {
            return self.pending_checks.iter().position(|c| {
                c.check_id == id && c.word_index == word_index && c.pass == JudgePass::PaddedWord
            });
        }
        self.pending_checks
            .iter()
            .position(|c| c.word_index == word_index && c.pass == JudgePass::PaddedWord)
    }

    fn remove_pending_by_id(&mut self, check_id: u64) {
        if let Some(pos) = self
            .pending_checks
            .iter()
            .position(|c| c.check_id == check_id)
        {
            self.pending_checks.remove(pos);
        }
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` flattened) with explicit
    /// `(check_id, is_added)` discrimination at monotonic wall clock `now_ms`.
    pub fn submit_judge_logits_step_for_check_at(
        &mut self,
        word_index: u32,
        check_id: u64,
        is_added: bool,
        log_probs: &[f32],
        frames: u32,
        now_ms: u64,
    ) -> JudgeStep {
        self.set_clock_ms(now_ms);
        self.submit_judge_logits_step_inner(
            word_index,
            Some(check_id),
            Some(is_added),
            log_probs,
            frames,
        )
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` flattened) with explicit
    /// `(check_id, is_added)` discrimination.
    pub fn submit_judge_logits_step_for_check(
        &mut self,
        word_index: u32,
        check_id: u64,
        is_added: bool,
        log_probs: &[f32],
        frames: u32,
    ) -> JudgeStep {
        self.submit_judge_logits_step_inner(
            word_index,
            Some(check_id),
            Some(is_added),
            log_probs,
            frames,
        )
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` flattened) at monotonic
    /// wall clock `now_ms`.
    pub fn submit_judge_logits_step_at(
        &mut self,
        word_index: u32,
        log_probs: &[f32],
        frames: u32,
        now_ms: u64,
    ) -> JudgeStep {
        self.set_clock_ms(now_ms);
        self.submit_judge_logits_step(word_index, log_probs, frames)
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` flattened) for `word_index`
    /// and returns the full [`JudgeStep`] (including any Pass-2 `padded_request`).
    ///
    /// Decision flow (exact `develop-ref` `v1/checkMark.ts` + `secondLook/{checkWord,judge}.ts` parity):
    /// - Stale answers ("too late to count" — no matching `FirstPass` entry after timeout, restart,
    ///   dismissal, or prior resolution) return a clean no-op [`JudgeStep`] with zero mutations.
    /// - `Added`: runs `judge::insertion_score` with `v1_constants.added` (`keep_gain`, `repeat_slack`,
    ///   `context_words`), cancelling straight-on readings and repeats.
    /// - `SkippedPassage`: runs `judge::skip_gain` across `went_on_candidates` with
    ///   `v1_constants.skipped` (`keep_gain`, `words_ahead`, `max_ayat`, `context_words`).
    /// - `Word` (`Wrong` / single `Omitted`):
    ///   1. Corrupt row (`corrupt_row`) or missing audio/letters -> fail open (confirm mark).
    ///   2. Tries `openings_before` (`[]`, `basmala`, `ISTIADHA`, `ISTIADHA + basmala`) on eligible
    ///      first words and picks the highest `exact` reading.
    ///   3. `Answer::Fits && (Omitted || interior)` -> cancel suspect (dismiss -> `Revealed`).
    ///   4. `Answer::Wrong | Answer::Absent` -> confirm mark immediately (no Pass 2).
    ///   5. Otherwise (`Answer::Neither` or non-interior `Wrong` with `Answer::Fits`):
    ///      - `start_frame < 0` -> fail open (confirm mark).
    ///      - `per_letter <= -6.0` (`keep_first_per_letter`) -> confirm mark immediately (no Pass 2).
    ///      - word has `< 3` Arabic letters (`LEAST_LETTERS`) -> cancel suspect (no inner letter).
    ///      - Otherwise -> slice `[word - 0.3s, word + 0.3s]` + `1.0s` digital silence on each side,
    ///        compute offline log-mel fbank, and emit Pass-2 [`JudgeRequest`] (`JudgePass::PaddedWord`).
    pub fn submit_judge_logits_step(
        &mut self,
        word_index: u32,
        log_probs: &[f32],
        frames: u32,
    ) -> JudgeStep {
        self.submit_judge_logits_step_inner(word_index, None, None, log_probs, frames)
    }

    fn submit_judge_logits_step_inner(
        &mut self,
        word_index: u32,
        check_id: Option<u64>,
        is_added: Option<bool>,
        log_probs: &[f32],
        frames: u32,
    ) -> JudgeStep {
        let frames_usize = frames as usize;
        let Some(check_pos) = self.find_pending_first_pass(word_index, check_id, is_added) else {
            // "Too late to count": check already timed out, restarted, dismissed, failed open, or
            // transitioned to Pass 2. Never mutate stats/aligner or enqueue a phantom Pass-2 check.
            return self.noop_judge_step();
        };
        let check = self.pending_checks[check_pos].clone();
        let matched_check_id = check.check_id;
        let check_kind = check.kind.clone();

        if judge::corrupt_row(log_probs, frames_usize, judge::VOCAB).is_some() {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                Answer::Neither,
                None,
                None,
            );
        }

        match &check_kind {
            PendingCheckKind::Added => {
                return self.finish_added_check(
                    matched_check_id,
                    word_index,
                    log_probs,
                    frames_usize,
                );
            }
            PendingCheckKind::SkippedPassage { word_indices } => {
                return self.finish_skipped_check(
                    matched_check_id,
                    word_index,
                    word_indices,
                    log_probs,
                    frames_usize,
                );
            }
            PendingCheckKind::Word(_) => {}
        }

        let mistake_kind = match check_kind {
            PendingCheckKind::Word(k) => k,
            _ => MistakeKind::Wrong,
        };

        let global = self.aligner.first_global() + word_index;
        let Some(wref) = self.reference.word_ref(global) else {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                Answer::Neither,
                None,
                None,
            );
        };
        if judge::is_engine_split(wref.surah, wref.ayah) {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                Answer::Neither,
                None,
                None,
            );
        }
        let Some((ayah_first, ayah_end)) = self.reference.ayah_word_range(wref.surah, wref.ayah)
        else {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                Answer::Neither,
                None,
                None,
            );
        };
        let words: Vec<&[u8]> = (ayah_first..ayah_end)
            .map(|g| self.reference.letters(g))
            .collect();
        let j = usize::from(wref.word_in_ayah);
        let alts = self
            .alternatives
            .alternative_entries_of(wref.surah, wref.ayah, j);

        // Before an eligible first word (`v1/checkMark.ts:234-243`), try `[]`, `basmala`,
        // `ISTIADHA`, and `ISTIADHA + basmala` and keep the reading with highest `exact`.
        let openings = self.openings_before(wref.surah, wref.ayah, wref.word_in_ayah);
        let mut best_judgement: Option<judge::Judgement> = None;
        for opening in &openings {
            let mut combined: Vec<&[u8]> = Vec::with_capacity(opening.len() + words.len());
            combined.extend(opening.iter().map(Vec::as_slice));
            combined.extend_from_slice(&words);
            if let Some(reading) = judge::judge_word_full(
                log_probs,
                frames_usize,
                &combined,
                opening.len() + j,
                &alts,
                JudgeOptions::default(),
            ) {
                let replace = best_judgement
                    .as_ref()
                    .is_none_or(|prev| reading.exact > prev.exact);
                if replace {
                    best_judgement = Some(reading);
                }
            }
        }
        let Some(judgement) = best_judgement else {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                Answer::Neither,
                None,
                None,
            );
        };

        self.judge_stats.first_passes += 1;
        let ans =
            judge::answer_with_margin(&judgement, self.follower_constants.second_judge.alt_margin);
        let span = if judgement.start_frame >= 0 && judgement.end_frame >= 0 {
            Some((judgement.start_frame, judgement.end_frame))
        } else {
            None
        };

        // Exact `v1/checkMark.ts:248-251` interior-only `fits` rule:
        // on an ayah's first or last word, `fits` cancels immediately ONLY for `Omitted`;
        // a `Wrong` word at an ayah edge proceeds to the Pass-2 padded-word cancel step.
        let interior = j > 0 && j + 1 < words.len();
        if ans == Answer::Fits && (mistake_kind == MistakeKind::Omitted || interior) {
            self.remove_pending_by_id(matched_check_id);
            self.judge_stats.cancelled += 1;
            self.ev_scratch.clear();
            self.aligner
                .dismiss_kind(word_index, false, &mut self.ev_scratch);
            return JudgeStep {
                diff: self.apply_events(),
                answer: ans,
                per_letter: Some(judgement.per_letter),
                word_span: span,
                padded_request: None,
            };
        }
        if matches!(ans, Answer::Absent | Answer::Wrong) {
            self.remove_pending_by_id(matched_check_id);
            self.judge_stats.shown += 1;
            self.ev_scratch.clear();
            self.aligner
                .confirm_kind(word_index, false, &mut self.ev_scratch);
            return JudgeStep {
                diff: self.apply_events(),
                answer: ans,
                per_letter: Some(judgement.per_letter),
                word_span: span,
                padded_request: None,
            };
        }

        let Some((sf, ef)) = span else {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                ans,
                Some(judgement.per_letter),
                None,
            );
        };
        if judge::scores_far_too_low(
            judgement.per_letter,
            self.follower_constants.cancel.keep_first_per_letter,
        ) {
            self.remove_pending_by_id(matched_check_id);
            self.judge_stats.shown += 1;
            self.ev_scratch.clear();
            self.aligner
                .confirm_kind(word_index, false, &mut self.ev_scratch);
            return JudgeStep {
                diff: self.apply_events(),
                answer: ans,
                per_letter: Some(judgement.per_letter),
                word_span: span,
                padded_request: None,
            };
        }
        let target_len = words.get(j).map_or(0, |w| w.len());
        if target_len < LEAST_LETTERS {
            self.remove_pending_by_id(matched_check_id);
            self.judge_stats.cancelled += 1;
            self.ev_scratch.clear();
            self.aligner
                .dismiss_kind(word_index, false, &mut self.ev_scratch);
            return JudgeStep {
                diff: self.apply_events(),
                answer: ans,
                per_letter: Some(judgement.per_letter),
                word_span: span,
                padded_request: None,
            };
        }

        // Pass 2: build padded `[word - 0.3s, word + 0.3s]` + `1.0s` silence request.
        let slice_start_sample = check.slice_start_sample;
        let limit_sample = check.hold_limit_sample.max(check.slice_end_sample);
        let slice_start_s = slice_start_sample as f64 / SAMPLE_RATE as f64;
        let word_start_s = slice_start_s + f64::from(sf) * MODEL_FRAME_SECONDS;
        let word_end_s = slice_start_s + f64::from(ef + 1) * MODEL_FRAME_SECONDS;
        let heard = self.frontend.ring.written() as usize;
        let Some(range) = judge::padded_range(
            word_start_s,
            word_end_s,
            limit_sample,
            heard,
            &self.follower_constants.cancel,
        ) else {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                ans,
                Some(judgement.per_letter),
                span,
            );
        };

        if (range.start as u64) < self.frontend.ring.oldest() {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                ans,
                Some(judgement.per_letter),
                span,
            );
        }

        let mut cut = Vec::new();
        self.frontend
            .ring
            .copy_f32(range.start as u64, range.end as u64, &mut cut);
        if cut.is_empty() {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                ans,
                Some(judgement.per_letter),
                span,
            );
        }
        let wave = judge::with_silence(&cut, self.follower_constants.cancel.silence_seconds);
        let feats = fbank::compute_offline(&wave, false);
        let fbank_frames = (feats.len() / NUM_BINS) as u32;
        if (fbank_frames as usize) < MIN_MEL_FRAMES {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                ans,
                Some(judgement.per_letter),
                span,
            );
        }

        let now_ms = self.judge_clock_ms();
        let Some(slot) = self
            .pending_checks
            .iter_mut()
            .find(|c| c.check_id == matched_check_id)
        else {
            return self.noop_judge_step();
        };
        slot.pass = JudgePass::PaddedWord;
        slot.first_per_letter = Some(judgement.per_letter);
        slot.requested_at_ms = now_ms;

        let req = JudgeRequest {
            check_id: matched_check_id,
            is_added: false,
            pass: JudgePass::PaddedWord,
            word_index,
            surah: wref.surah,
            ayah: wref.ayah,
            word_in_ayah: wref.word_in_ayah,
            fbank_features: feats,
            fbank_frames,
            timeout_ms: CHECK_TIMEOUT_MS,
        };
        let diff = StepDiff {
            word_updates: Vec::new(),
            new_mistakes: Vec::new(),
            judge_requests: vec![req.clone()],
            restarted_at: None,
            summary: self.session.summary(),
        };
        JudgeStep {
            diff,
            answer: ans,
            per_letter: Some(judgement.per_letter),
            word_span: span,
            padded_request: Some(req),
        }
    }

    fn finish_added_check(
        &mut self,
        check_id: u64,
        word_index: u32,
        log_probs: &[f32],
        frames: usize,
    ) -> JudgeStep {
        let kind = PendingCheckKind::Added;
        let global = self.aligner.first_global() + word_index;
        let Some(wref) = self.reference.word_ref(global) else {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        };
        let right = WordPlace {
            surah: wref.surah,
            ayah: wref.ayah,
            word: wref.word_in_ayah,
        };
        let Some(left_end) = self.previous_place(right) else {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        };
        let ctx_words = self.v1_constants.added.context_words.max(1);
        let left = self.words_around(left_end, ctx_words, false);
        let after = self.words_around(right, ctx_words, true);
        let Some(score) = judge::insertion_score(log_probs, frames, &left, &after) else {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        };

        self.judge_stats.first_passes += 1;
        self.remove_pending_by_id(check_id);
        self.ev_scratch.clear();

        let keep_gain = self.v1_constants.added.keep_gain;
        let repeat_slack = self.v1_constants.added.repeat_slack;
        if score.gain < keep_gain || score.repeat >= -repeat_slack {
            self.judge_stats.cancelled += 1;
            self.aligner
                .dismiss_kind(word_index, true, &mut self.ev_scratch);
            JudgeStep {
                diff: self.apply_events(),
                answer: Answer::Fits,
                per_letter: Some(score.gain),
                word_span: None,
                padded_request: None,
            }
        } else {
            self.judge_stats.shown += 1;
            self.aligner
                .confirm_kind(word_index, true, &mut self.ev_scratch);
            JudgeStep {
                diff: self.apply_events(),
                answer: Answer::Wrong,
                per_letter: Some(score.gain),
                word_span: None,
                padded_request: None,
            }
        }
    }

    fn finish_skipped_check(
        &mut self,
        check_id: u64,
        word_index: u32,
        word_indices: &[u32],
        log_probs: &[f32],
        frames: usize,
    ) -> JudgeStep {
        let kind = PendingCheckKind::SkippedPassage {
            word_indices: word_indices.to_vec(),
        };
        let global = self.aligner.first_global() + word_index;
        let Some(wref) = self.reference.word_ref(global) else {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        };
        let at = WordPlace {
            surah: wref.surah,
            ayah: wref.ayah,
            word: wref.word_in_ayah,
        };
        let Some(left_end) = self.previous_place(at) else {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        };
        let ctx_words = self.v1_constants.skipped.context_words.max(1);
        let left = self.words_around(left_end, ctx_words, false);
        let said = self.words_around(at, ctx_words, true);
        let candidates = self.went_on_candidates(at, word_indices);
        if left.is_empty() || said.is_empty() || candidates.is_empty() {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        }

        let mut best_gain: Option<f64> = None;
        for place in candidates {
            let went = self.words_around(place, ctx_words, true);
            if went.is_empty() {
                continue;
            }
            if let Some(gain) = judge::skip_gain(log_probs, frames, &left, &said, &went) {
                best_gain = Some(best_gain.map_or(gain, |b| b.max(gain)));
            }
        }
        let Some(gain) = best_gain else {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        };

        self.judge_stats.first_passes += 1;
        self.remove_pending_by_id(check_id);
        self.ev_scratch.clear();
        if gain >= self.v1_constants.skipped.keep_gain {
            self.judge_stats.shown += 1;
            for &idx in word_indices.iter().take(MAX_SKIPPED_WORDS_MARKED) {
                self.aligner.confirm_kind(idx, false, &mut self.ev_scratch);
            }
            for &idx in word_indices.iter().skip(MAX_SKIPPED_WORDS_MARKED) {
                self.aligner.drop_held_kind(idx, false);
            }
            JudgeStep {
                diff: self.apply_events(),
                answer: Answer::Absent,
                per_letter: Some(gain),
                word_span: None,
                padded_request: None,
            }
        } else {
            self.judge_stats.cancelled += 1;
            for &idx in word_indices {
                self.aligner.dismiss_kind(idx, false, &mut self.ev_scratch);
            }
            JudgeStep {
                diff: self.apply_events(),
                answer: Answer::Fits,
                per_letter: Some(gain),
                word_span: None,
                padded_request: None,
            }
        }
    }

    fn confirm_pending_kind(&mut self, word_index: u32, kind: &PendingCheckKind) {
        match kind {
            PendingCheckKind::Word(_) => {
                self.aligner
                    .confirm_kind(word_index, false, &mut self.ev_scratch);
            }
            PendingCheckKind::Added => {
                self.aligner
                    .confirm_kind(word_index, true, &mut self.ev_scratch);
            }
            PendingCheckKind::SkippedPassage { word_indices } => {
                for &idx in word_indices.iter().take(MAX_SKIPPED_WORDS_MARKED) {
                    self.aligner.confirm_kind(idx, false, &mut self.ev_scratch);
                }
                for &idx in word_indices.iter().skip(MAX_SKIPPED_WORDS_MARKED) {
                    self.aligner.drop_held_kind(idx, false);
                }
            }
        }
    }

    fn fail_open_step(
        &mut self,
        check_id: u64,
        word_index: u32,
        kind: &PendingCheckKind,
        ans: Answer,
        per_letter: Option<f64>,
        word_span: Option<(i32, i32)>,
    ) -> JudgeStep {
        self.remove_pending_by_id(check_id);
        self.judge_stats.failed_open += 1;
        self.ev_scratch.clear();
        self.confirm_pending_kind(word_index, kind);
        JudgeStep {
            diff: self.apply_events(),
            answer: ans,
            per_letter,
            word_span,
            padded_request: None,
        }
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` flattened) for `word_index`.
    ///
    /// When Pass 2 is required, the returned [`StepDiff::judge_requests`] carries the Pass-2
    /// [`JudgeRequest`] (`pass == JudgePass::PaddedWord`).
    pub fn submit_judge_logits(
        &mut self,
        word_index: u32,
        log_probs: &[f32],
        frames: u32,
    ) -> StepDiff {
        self.submit_judge_logits_step(word_index, log_probs, frames)
            .diff
    }

    /// Submits Pass-2 padded-look `quran-asr-small` judge output (`[frames, 31]` flattened) for
    /// a specific `check_id` (`word_index`), evaluating `inner_gap <= -3.34` (`cancel_keeps_with`).
    /// Stale responses (no matching `PaddedWord` check) return a clean no-op diff.
    pub fn submit_padded_judge_logits_for_check(
        &mut self,
        word_index: u32,
        check_id: u64,
        log_probs: &[f32],
        frames: u32,
    ) -> StepDiff {
        self.submit_padded_judge_logits_inner(word_index, Some(check_id), log_probs, frames)
    }

    /// Submits Pass-2 padded-look `quran-asr-small` judge output (`[frames, 31]` flattened) for
    /// `word_index`, evaluating `inner_gap <= -3.34` (`cancel_keeps_with`).
    /// Stale responses (no matching `PaddedWord` check) return a clean no-op diff.
    pub fn submit_padded_judge_logits(
        &mut self,
        word_index: u32,
        log_probs: &[f32],
        frames: u32,
    ) -> StepDiff {
        self.submit_padded_judge_logits_inner(word_index, None, log_probs, frames)
    }

    fn submit_padded_judge_logits_inner(
        &mut self,
        word_index: u32,
        check_id: Option<u64>,
        log_probs: &[f32],
        frames: u32,
    ) -> StepDiff {
        let frames_usize = frames as usize;
        let Some(pos) = self.find_pending_padded(word_index, check_id) else {
            // "Too late to count": Pass-2 check already timed out, restarted, dismissed, or failed
            // open. Never mutate judge_stats or aligner!
            return self.noop_step_diff();
        };
        let check = self.pending_checks.remove(pos);

        if judge::corrupt_row(log_probs, frames_usize, judge::VOCAB).is_some() {
            self.judge_stats.failed_open += 1;
            self.ev_scratch.clear();
            self.aligner
                .confirm_kind(word_index, false, &mut self.ev_scratch);
            return self.apply_events();
        }

        let global = self.aligner.first_global() + word_index;
        let target_letters = self.reference.letters(global);
        if target_letters.is_empty() {
            self.judge_stats.failed_open += 1;
            self.ev_scratch.clear();
            self.aligner
                .confirm_kind(word_index, false, &mut self.ev_scratch);
            return self.apply_events();
        }

        self.judge_stats.padded_looks += 1;
        let gap = judge::inner_gap(log_probs, frames_usize, target_letters);
        let first_per_letter = check.first_per_letter;
        let keep = judge::cancel_keeps_with(first_per_letter, gap, &self.follower_constants.cancel);

        self.ev_scratch.clear();
        if keep {
            self.judge_stats.shown += 1;
            self.aligner
                .confirm_kind(word_index, false, &mut self.ev_scratch);
        } else {
            self.judge_stats.cancelled += 1;
            self.aligner
                .dismiss_kind(word_index, false, &mut self.ev_scratch);
        }
        self.apply_events()
    }

    /// Fails open a single specific pending judge check identified by `(word_index, check_id,
    /// is_added)` without disturbing coexisting checks of the opposite kind or newer restarts.
    /// Stale fail-open calls (no matching pending check) return a clean no-op diff.
    pub fn judge_fail_open_for_check(
        &mut self,
        word_index: u32,
        check_id: u64,
        is_added: bool,
    ) -> StepDiff {
        self.judge_fail_open_inner(word_index, Some(check_id), Some(is_added))
    }

    /// Fails open when the judge model is unavailable, times out, or overflows the queue:
    /// confirms a single matching pending check for `word_index` (preferring non-`Added` if both
    /// coexist) without wiping coexisting opposite-kind checks. Stale calls return a clean no-op.
    pub fn judge_fail_open(&mut self, word_index: u32) -> StepDiff {
        self.judge_fail_open_inner(word_index, None, None)
    }

    fn judge_fail_open_inner(
        &mut self,
        word_index: u32,
        check_id: Option<u64>,
        is_added: Option<bool>,
    ) -> StepDiff {
        let pos = if let Some(id) = check_id.filter(|&id| id != 0) {
            self.pending_checks.iter().position(|c| {
                c.check_id == id
                    && c.word_index == word_index
                    && is_added.is_none_or(|added| c.kind.is_added() == added)
            })
        } else if let Some(added) = is_added {
            self.pending_checks
                .iter()
                .position(|c| c.word_index == word_index && c.kind.is_added() == added)
        } else {
            self.pending_checks
                .iter()
                .position(|c| c.word_index == word_index && !c.kind.is_added())
                .or_else(|| {
                    self.pending_checks
                        .iter()
                        .position(|c| c.word_index == word_index)
                })
        };
        let Some(pos) = pos else {
            return self.noop_step_diff();
        };
        let check = self.pending_checks.remove(pos);
        self.ev_scratch.clear();
        self.judge_stats.failed_open += 1;
        self.confirm_pending_kind(check.word_index, &check.kind);
        self.apply_events()
    }

    /// Drains any trailing padded Tilawa fbank windows at end-of-take (mirrors Tilawa `end()`).
    /// Idempotent; returns `(flat_windows, window_count)`.
    pub fn drain_tail_windows(&mut self) -> (Vec<f32>, u32) {
        self.frontend.drain_tail_windows(self.ctc.frames() as usize)
    }

    /// Finalises the session at monotonic wall clock `now_ms`.
    pub fn finish_at(&mut self, now_ms: u64) -> StepDiff {
        self.set_clock_ms(now_ms);
        self.finish()
    }

    /// Finalises the session (flushes CTC, settles any open aligner words) and returns the
    /// final diff + summary (including any Pass-1 `judge_requests` emitted for final words).
    pub fn finish(&mut self) -> StepDiff {
        self.tok_scratch.clear();
        self.ctc.finish(&mut self.tok_scratch);
        self.ev_scratch.clear();
        if !self.tok_scratch.is_empty() {
            self.aligner
                .push_tokens(&self.tok_scratch, &mut self.ev_scratch);
        }
        self.aligner.finish(&mut self.ev_scratch);
        self.apply_events()
    }

    fn record_timeline_events(&mut self, now_ms: u64) {
        let now_s = now_ms as f64 / 1000.0;
        for ev in &self.ev_scratch {
            if let AlignEvent::Word(u) = *ev {
                let global = self.aligner.first_global() + u.index;
                if let Some(wref) = self.reference.word_ref(global) {
                    self.ayah_entered_s
                        .entry((wref.surah, wref.ayah))
                        .or_insert(now_s);
                    let place = WordPlace {
                        surah: wref.surah,
                        ayah: wref.ayah,
                        word: wref.word_in_ayah,
                    };
                    if self.first_take_ayah.is_none() {
                        self.first_take_ayah = Some((wref.surah, wref.ayah));
                    }
                    let (from_s, to_s) = match self.aligner.word_frames(u.index as usize) {
                        Some((sf, ef)) if ef > 0 || sf > 0 => (
                            f64::from(sf) * f64::from(FRAME_MS) / 1000.0,
                            f64::from(ef.saturating_add(1)) * f64::from(FRAME_MS) / 1000.0,
                        ),
                        _ => (now_s, now_s),
                    };
                    self.word_times_s
                        .entry((wref.surah, wref.ayah, wref.word_in_ayah))
                        .and_modify(|span| {
                            span.0 = span.0.min(from_s);
                            span.1 = span.1.max(to_s);
                        })
                        .or_insert((from_s, to_s));
                    if self.timeline_path.last().map(|&(_, p)| p) != Some(place) {
                        self.timeline_path.push((to_s.max(now_s), place));
                    }
                }
            }
        }
    }

    /// True when the reader may open before `place` with Basmala or Isti'adha
    /// (`v1/checkMark.ts::mayOpenWithBasmala`).
    fn may_open_with_basmala(&self, surah: u16, ayah: u16, word: u16) -> bool {
        if word != 0 {
            return false;
        }
        let surah_start = ayah == 1 && surah != 1 && surah != 9;
        let starts_take = self.first_take_ayah == Some((surah, ayah));
        surah_start || starts_take
    }

    /// Readings to try before `(surah, ayah, word)` (`v1/checkMark.ts::openingsBefore`).
    fn openings_before(&self, surah: u16, ayah: u16, word: u16) -> Vec<Vec<Vec<u8>>> {
        if !self.may_open_with_basmala(surah, ayah, word) {
            return vec![Vec::new()];
        }
        let istiadha: Vec<Vec<u8>> = ISTIADHA_WORDS
            .iter()
            .filter_map(|w| judge::tokens_of(w))
            .collect();
        let basmala: Vec<Vec<u8>> = self
            .reference
            .ayah_word_range(1, 1)
            .map(|(b0, b1)| {
                (b0..b1)
                    .map(|g| self.reference.letters(g).to_vec())
                    .filter(|w| !w.is_empty())
                    .collect()
            })
            .unwrap_or_default();
        if basmala.is_empty() {
            vec![Vec::new(), istiadha]
        } else {
            let mut both = Vec::with_capacity(istiadha.len() + basmala.len());
            both.extend(istiadha.iter().cloned());
            both.extend(basmala.iter().cloned());
            vec![Vec::new(), basmala, istiadha, both]
        }
    }

    /// Word immediately before `at` in reading order within the same surah (`v1/checkMark.ts::previousPlace`).
    fn previous_place(&self, at: WordPlace) -> Option<WordPlace> {
        if at.word > 0 {
            return Some(WordPlace {
                surah: at.surah,
                ayah: at.ayah,
                word: at.word - 1,
            });
        }
        if at.ayah <= 1 {
            return None;
        }
        let prev_len = self.reference.words_in_ayah(at.surah, at.ayah - 1)?;
        if prev_len == 0 {
            return None;
        }
        Some(WordPlace {
            surah: at.surah,
            ayah: at.ayah - 1,
            word: prev_len - 1,
        })
    }

    /// Collects `count` words as judge letter slices starting at `from` (`ahead = true`) or
    /// ending at `from` (`ahead = false`), crossing ayah boundaries within the same surah
    /// (`v1/checkMark.ts::wordsAround`).
    fn words_around(&self, from: WordPlace, count: usize, ahead: bool) -> Vec<&[u8]> {
        let mut out: Vec<&[u8]> = Vec::with_capacity(count);
        let surah = from.surah;
        let mut ayah = from.ayah;
        let mut word: i32 = i32::from(from.word);
        let mut range = self.reference.ayah_word_range(surah, ayah);
        while out.len() < count
            && let Some((a0, a1)) = range
        {
            let len = (a1 - a0) as i32;
            if word >= 0 && word < len {
                let letters = self.reference.letters(a0 + word as u32);
                if !letters.is_empty() {
                    if ahead {
                        out.push(letters);
                    } else {
                        out.insert(0, letters);
                    }
                }
                word += if ahead { 1 } else { -1 };
                continue;
            }
            if ahead {
                ayah = ayah.saturating_add(1);
            } else {
                if ayah <= 1 {
                    break;
                }
                ayah -= 1;
            }
            range = self.reference.ayah_word_range(surah, ayah);
            if let Some((na0, na1)) = range {
                word = if ahead { 0 } else { (na1 - na0) as i32 - 1 };
            }
        }
        out
    }

    /// Audio timestamp (s) for checking a suspect at `at` (`v1/checkMark.ts::markTime`).
    fn mark_time_s(&self, at: WordPlace, fallback_s: f64) -> f64 {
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
    fn timeline_landing(&self, at: WordPlace) -> Option<WordPlace> {
        for pair in self.timeline_path.windows(2) {
            let prev = pair[0].1;
            let place = pair[1].1;
            if prev.is_before(at) && at.is_before(place) {
                return Some(place);
            }
        }
        None
    }

    /// Candidate continuation places after skipping from `at` (`v1/checkMark.ts::wentOnCandidates`).
    fn went_on_candidates(&self, at: WordPlace, skipped_indices: &[u32]) -> Vec<WordPlace> {
        let mut out = Vec::new();
        let ayah_len = self.reference.words_in_ayah(at.surah, at.ayah).unwrap_or(0);
        for k in 1..=self.v1_constants.skipped.words_ahead {
            let next_w = usize::from(at.word) + k;
            if next_w < usize::from(ayah_len) {
                out.push(WordPlace {
                    surah: at.surah,
                    ayah: at.ayah,
                    word: next_w as u16,
                });
            }
        }
        for k in 1..=self.v1_constants.skipped.max_ayat {
            let next_a = at.ayah.saturating_add(k as u16);
            if self.reference.ayah_word_range(at.surah, next_a).is_none() {
                break;
            }
            out.push(WordPlace {
                surah: at.surah,
                ayah: next_a,
                word: 0,
            });
        }
        if let Some(landed) = self.timeline_landing(at)
            && !out.contains(&landed)
        {
            out.push(landed);
        }
        if let Some(&last_idx) = skipped_indices.last()
            && let Some(next_ref) = self
                .reference
                .word_ref(self.aligner.first_global() + last_idx + 1)
        {
            let resumed = WordPlace {
                surah: next_ref.surah,
                ayah: next_ref.ayah,
                word: next_ref.word_in_ayah,
            };
            if !out.contains(&resumed) {
                out.push(resumed);
            }
        }
        out
    }

    fn apply_events(&mut self) -> StepDiff {
        let prev_log_len = self.session.summary().mistake_log.len();
        let audio_ms = self.audio_clock_ms();
        self.record_timeline_events(audio_ms);
        let mut word_updates = Vec::new();
        let mut judge_requests = Vec::new();
        let mut restarted_at = None;
        for ev in &self.ev_scratch {
            if let AlignEvent::Restart { index } = *ev {
                restarted_at = Some(index);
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
        self.collect_judge_requests(&mut word_updates, &mut judge_requests);
        let summary = self.session.summary();
        let new_mistakes = summary
            .mistake_log
            .get(prev_log_len..)
            .unwrap_or(&[])
            .to_vec();
        StepDiff {
            word_updates,
            new_mistakes,
            judge_requests,
            restarted_at,
            summary,
        }
    }

    fn collect_judge_requests(
        &mut self,
        word_updates: &mut Vec<WordState>,
        out: &mut Vec<JudgeRequest>,
    ) {
        if !self.check_mistakes {
            return;
        }
        let suspects: Vec<MistakeEvent> = self
            .ev_scratch
            .iter()
            .filter_map(|e| match *e {
                AlignEvent::Suspect(m) => Some(m),
                _ => None,
            })
            .collect();
        if suspects.is_empty() {
            return;
        }

        // Group contiguous runs of `>= 2` `Omitted` suspects into `SkippedPassage` checks
        // (`v1/checkMark.ts::checkSkippedMark`), keeping single `Omitted`, `Wrong`, and `Added`
        // as individual checks.
        let mut work_items: Vec<(MistakeEvent, PendingCheckKind)> = Vec::new();
        let mut idx_i = 0;
        while idx_i < suspects.len() {
            let m = suspects[idx_i];
            if m.kind == MistakeKind::Omitted {
                let mut run_indices = vec![m.index];
                let mut j = idx_i + 1;
                while j < suspects.len()
                    && suspects[j].kind == MistakeKind::Omitted
                    && suspects[j].index == *run_indices.last().unwrap_or(&0) + 1
                {
                    run_indices.push(suspects[j].index);
                    j += 1;
                }
                if run_indices.len() >= 2 {
                    work_items.push((
                        m,
                        PendingCheckKind::SkippedPassage {
                            word_indices: run_indices,
                        },
                    ));
                } else {
                    work_items.push((m, PendingCheckKind::Word(MistakeKind::Omitted)));
                }
                idx_i = j;
            } else if m.kind == MistakeKind::Added {
                work_items.push((m, PendingCheckKind::Added));
                idx_i += 1;
            } else {
                work_items.push((m, PendingCheckKind::Word(m.kind)));
                idx_i += 1;
            }
        }

        let mut immediate_fail_open: Vec<(u32, PendingCheckKind)> = Vec::new();
        let mut auto_cancelled_added: Vec<u32> = Vec::new();
        let audio_now_ms = self.audio_clock_ms();
        let judge_now_ms = self.judge_clock_ms();

        for (m, kind) in work_items {
            self.judge_stats.wakes += 1;
            let global = self.aligner.first_global() + m.index;
            let Some(wref) = self.reference.word_ref(global) else {
                immediate_fail_open.push((m.index, kind));
                continue;
            };
            if judge::is_engine_split(wref.surah, wref.ayah)
                || self.reference.letters(global).is_empty()
            {
                immediate_fail_open.push((m.index, kind));
                continue;
            }
            let at = WordPlace {
                surah: wref.surah,
                ayah: wref.ayah,
                word: wref.word_in_ayah,
            };

            // `v1/checkMark.ts:296-301`: Before a basmala/isti'adha-eligible first word,
            // an added-word suspect is automatically cancelled without waking the judge.
            if matches!(kind, PendingCheckKind::Added)
                && self.may_open_with_basmala(at.surah, at.ayah, at.word)
            {
                self.judge_stats.cancelled += 1;
                auto_cancelled_added.push(m.index);
                continue;
            }

            // Validate required context words for `Added` before enforcing queue / slicing.
            if matches!(kind, PendingCheckKind::Added) {
                let ctx_words = self.v1_constants.added.context_words.max(1);
                let Some(left_end) = self.previous_place(at) else {
                    immediate_fail_open.push((m.index, kind));
                    continue;
                };
                if self.words_around(left_end, ctx_words, false).is_empty()
                    || self.words_around(at, ctx_words, true).is_empty()
                {
                    immediate_fail_open.push((m.index, kind));
                    continue;
                }
            }

            // Enforce CHECK_QUEUE_CAP = 4: queue overflow fails open immediately.
            let is_added = kind.is_added();
            let waiting_pass1 = self
                .pending_checks
                .iter()
                .filter(|c| {
                    c.pass == JudgePass::FirstPass
                        && !(c.word_index == m.index && c.kind.is_added() == is_added)
                })
                .count();
            if waiting_pass1 >= CHECK_QUEUE_CAP {
                self.judge_stats.dropped_queue_full += 1;
                immediate_fail_open.push((m.index, kind));
                continue;
            }

            let written = self.frontend.ring.written() as usize;
            let oldest = self.frontend.ring.oldest() as usize;
            let t_from_frames =
                f64::from(m.end_frame.saturating_add(1)) * f64::from(FRAME_MS) / 1000.0;
            let audio_s = written as f64 / SAMPLE_RATE as f64;
            let fallback_t = if t_from_frames > 0.0 && t_from_frames <= audio_s {
                t_from_frames
            } else {
                audio_s
            };
            let t = self.mark_time_s(at, fallback_t).min(audio_s);

            let (start_sample, end_sample, hold_limit) = match &kind {
                PendingCheckKind::SkippedPassage { word_indices } => {
                    let Some(left_end) = self.previous_place(at) else {
                        immediate_fail_open.push((m.index, kind));
                        continue;
                    };
                    let left_time = self
                        .word_times_s
                        .get(&(left_end.surah, left_end.ayah, left_end.word))
                        .copied()
                        .or_else(|| {
                            if m.index > 0 {
                                self.aligner
                                    .word_frames((m.index - 1) as usize)
                                    .map(|(sf, ef)| {
                                        (
                                            f64::from(sf) * f64::from(FRAME_MS) / 1000.0,
                                            f64::from(ef.saturating_add(1)) * f64::from(FRAME_MS)
                                                / 1000.0,
                                        )
                                    })
                            } else {
                                None
                            }
                        });
                    let Some((left_from_s, left_to_s)) = left_time else {
                        immediate_fail_open.push((m.index, kind));
                        continue;
                    };
                    let ctx_words = self.v1_constants.skipped.context_words.max(1);
                    if self.words_around(left_end, ctx_words, false).is_empty()
                        || self.words_around(at, ctx_words, true).is_empty()
                        || self.went_on_candidates(at, word_indices).is_empty()
                    {
                        immediate_fail_open.push((m.index, kind));
                        continue;
                    }
                    let sr = SAMPLE_RATE as f64;
                    let end = written.min(
                        ((left_to_s + self.v1_constants.skipped.after_seconds) * sr)
                            .round()
                            .max(0.0) as usize,
                    );
                    let max_slice = (f64::from(judge::rule::SLICE_SECONDS) * sr).round() as usize;
                    let start = (((left_from_s - self.v1_constants.skipped.before_seconds) * sr)
                        .round()
                        .max(0.0) as usize)
                        .max(end.saturating_sub(max_slice))
                        .max(oldest);
                    (start, end, end)
                }
                PendingCheckKind::Word(_) | PendingCheckKind::Added => {
                    let slice = {
                        let places = PipelinePlaces {
                            reference: &self.reference,
                            aligner: &self.aligner,
                            ayah_entered: &self.ayah_entered_s,
                        };
                        judge::judge_slice(
                            &places,
                            wref.surah,
                            wref.ayah,
                            t,
                            written,
                            &self.follower_constants.second_judge,
                        )
                    };
                    let mut start = slice.start.max(oldest);
                    let end = slice.end.min(written);
                    // On basmala/isti'adha-eligible first words, keep up to `first_word.wait_seconds`
                    // (default 8 s) of opening context in the slice.
                    if !is_added && self.may_open_with_basmala(at.surah, at.ayah, at.word) {
                        let opening_window = (self
                            .v1_constants
                            .first_word
                            .wait_seconds
                            .max(f64::from(judge::rule::SLICE_SECONDS))
                            * SAMPLE_RATE as f64)
                            .round()
                            .max(0.0) as usize;
                        start = start.min(end.saturating_sub(opening_window).max(oldest));
                    }
                    let hold =
                        judge::heard_at_hold(t, self.follower_constants.second_judge.hold_seconds)
                            .max(end);
                    (start, end, hold)
                }
            };

            if end_sample.saturating_sub(start_sample) < SAMPLE_RATE / 4 {
                immediate_fail_open.push((m.index, kind));
                continue;
            }

            let mut audio = Vec::new();
            let actual_start =
                self.frontend
                    .ring
                    .copy_f32(start_sample as u64, end_sample as u64, &mut audio)
                    as usize;
            let feats = fbank::compute_offline(&audio, false);
            let frames = (feats.len() / NUM_BINS) as u32;
            if (frames as usize) < MIN_MEL_FRAMES {
                immediate_fail_open.push((m.index, kind));
                continue;
            }

            let check_id = self.next_check_id;
            self.next_check_id = self.next_check_id.saturating_add(1);
            self.pending_checks
                .retain(|c| !(c.word_index == m.index && c.kind.is_added() == is_added));
            self.pending_checks.push(PendingJudgeCheck {
                check_id,
                word_index: m.index,
                pass: JudgePass::FirstPass,
                kind,
                slice_start_sample: actual_start,
                slice_end_sample: end_sample,
                hold_limit_sample: hold_limit,
                requested_at_ms: judge_now_ms,
                first_per_letter: None,
            });

            out.push(JudgeRequest {
                check_id,
                is_added,
                pass: JudgePass::FirstPass,
                word_index: m.index,
                surah: wref.surah,
                ayah: wref.ayah,
                word_in_ayah: wref.word_in_ayah,
                fbank_features: feats,
                fbank_frames: frames,
                timeout_ms: CHECK_TIMEOUT_MS,
            });
        }

        if !auto_cancelled_added.is_empty() {
            let mut cancel_events = Vec::new();
            for idx in auto_cancelled_added {
                self.aligner.dismiss_kind(idx, true, &mut cancel_events);
            }
            if !cancel_events.is_empty() {
                self.session
                    .apply(&cancel_events, audio_now_ms, word_updates);
            }
        }

        if !immediate_fail_open.is_empty() {
            let mut fo_events = Vec::new();
            for (idx, kind) in immediate_fail_open {
                self.judge_stats.failed_open += 1;
                match kind {
                    PendingCheckKind::Word(_) => {
                        self.aligner.confirm_kind(idx, false, &mut fo_events);
                    }
                    PendingCheckKind::Added => {
                        self.aligner.confirm_kind(idx, true, &mut fo_events);
                    }
                    PendingCheckKind::SkippedPassage { word_indices } => {
                        for &w_idx in word_indices.iter().take(MAX_SKIPPED_WORDS_MARKED) {
                            self.aligner.confirm_kind(w_idx, false, &mut fo_events);
                        }
                        for &w_idx in word_indices.iter().skip(MAX_SKIPPED_WORDS_MARKED) {
                            self.aligner.drop_held_kind(w_idx, false);
                        }
                    }
                }
            }
            self.session.apply(&fo_events, audio_now_ms, word_updates);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::aligner::WordStatus;
    use crate::session::WordVisibility;
    use crate::tokens::VOCAB_SIZE;

    const MINI: &[u8] = include_bytes!("../tests/fixtures/ref-mini.json");

    fn voiced_pcm(secs: f32) -> Vec<i16> {
        (0..(SAMPLE_RATE as f32 * secs) as usize)
            .map(|i| {
                let t = i as f32 / SAMPLE_RATE as f32;
                let v = 0.25 * (2.0 * std::f32::consts::PI * 240.0 * t).sin()
                    + 0.1 * (2.0 * std::f32::consts::PI * 720.0 * t).sin();
                (v * 32767.0) as i16
            })
            .collect()
    }

    fn ctc_logits_for(ids: &[u8]) -> Vec<f32> {
        let mut out = Vec::new();
        for &id in ids {
            let mut row = vec![-12.0f32; VOCAB_SIZE];
            row[usize::from(id)] = -0.01;
            out.extend(row);
            let mut blank = vec![-12.0f32; VOCAB_SIZE];
            blank[0] = -0.01;
            out.extend(blank);
        }
        out
    }

    #[test]
    fn pcm_vad_gate_and_tilawa_window_framing() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("load"));
        let mut pipe =
            HifzPipeline::new(ref_idx, (1, 1), (1, 2), PipelineConfig::default()).expect("start");
        let snap = pipe.snapshot();
        assert_eq!(snap.len(), 8);
        assert_eq!(snap[0].visibility, WordVisibility::Hidden);

        let quiet = pipe.push_pcm(&vec![0i16; SAMPLE_RATE / 2]);
        assert_eq!(quiet.window_count, 0);
        assert!(!quiet.is_speech);

        let speech = pipe.push_pcm(&voiced_pcm(1.0));
        assert!(speech.is_speech);
        assert!(speech.window_count >= 2, "got {}", speech.window_count);
        assert_eq!(
            speech.fbank_windows.len(),
            speech.window_count as usize * TILAWA_WINDOW_FRAMES * NUM_BINS
        );
        assert!(speech.level > 0.4);
    }

    #[test]
    fn full_recitation_through_engine_scores_100_percent() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = HifzPipeline::new(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 3),
            PipelineConfig {
                mode: HifzMode::HideAll,
                check_mistakes: true,
                enable_second_look: false,
                hint_after_ms: 4_000,
            },
        )
        .expect("pipe");

        let (start, end) = ref_idx.passage_range((1, 1), (1, 3)).expect("range");
        let phonemes: Vec<u8> = (start..end)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        let logits = ctc_logits_for(&phonemes);
        for chunk in logits.chunks(VOCAB_SIZE * 8) {
            let _ = pipe.push_ctc_logits(chunk);
        }
        let final_diff = pipe.finish();
        assert_eq!(final_diff.summary.total_words, end - start);
        assert_eq!(final_diff.summary.correct, end - start);
        assert_eq!(final_diff.summary.wrong, 0);
        assert!((final_diff.summary.accuracy_percent - 100.0).abs() < 0.01);
        assert!(
            pipe.snapshot()
                .iter()
                .all(|w| w.visibility == WordVisibility::Visible)
        );
    }

    #[test]
    fn second_look_judge_dismisses_false_positive_via_engine() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = HifzPipeline::new(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 3),
            PipelineConfig {
                mode: HifzMode::HideAll,
                check_mistakes: true,
                enable_second_look: true,
                hint_after_ms: 4_000,
            },
        )
        .expect("pipe");

        let _ = pipe.push_pcm(&voiced_pcm(2.0));

        let mut phonemes: Vec<u8> = Vec::new();
        for g in [0u32, 1, 4, 3, 4, 5, 6, 7] {
            phonemes.extend_from_slice(ref_idx.primary_form(g));
        }
        let logits = ctc_logits_for(&phonemes);
        let mut reqs = Vec::new();
        for chunk in logits.chunks(VOCAB_SIZE * 8) {
            reqs.extend(pipe.push_ctc_logits(chunk).judge_requests);
        }
        reqs.extend(pipe.finish().judge_requests);
        let req = reqs
            .iter()
            .find(|r| r.word_index == 2)
            .expect("judge req for word 2");
        assert_eq!(req.pass, JudgePass::FirstPass);
        assert_eq!(req.timeout_ms, CHECK_TIMEOUT_MS);
        assert!(req.fbank_frames >= 16);
        assert_eq!(
            req.fbank_features.len(),
            req.fbank_frames as usize * NUM_BINS
        );

        let (a0, a1) = ref_idx.ayah_word_range(1, 1).expect("ayah 1");
        let mut seq = vec![0usize; 3];
        for g in a0..a1 {
            if g > a0 {
                seq.push(usize::from(judge::WORD));
                seq.push(0);
            }
            for &l in ref_idx.letters(g) {
                seq.push(usize::from(l));
                seq.push(0);
            }
        }
        let mut jlp = Vec::new();
        for &c in &seq {
            let mut row = vec![-12.0f32; judge::VOCAB];
            row[c] = -0.01;
            jlp.extend(row);
        }
        let verdict = pipe.submit_judge_logits(2, &jlp, seq.len() as u32);
        assert_eq!(pipe.snapshot()[2].status, WordStatus::Revealed);
        assert_eq!(verdict.summary.wrong, 0);
    }

    #[test]
    fn tilawa_output_frames_matches_reference_formula() {
        assert_eq!(tilawa_output_frames(0), 0);
        assert_eq!(tilawa_output_frames(6), 0);
        assert_eq!(tilawa_output_frames(45), 10);
        assert_eq!(tilawa_output_frames(77), 18);
    }

    #[test]
    fn immediate_speech_at_sample_zero_emits_fbank_windows_in_iphone_chunks() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("load"));
        let mut pipe =
            HifzPipeline::new(ref_idx, (1, 1), (1, 2), PipelineConfig::default()).expect("start");

        // Stream 1.2s of immediate speech in realistic 682-sample iPhone 48kHz->16kHz tap chunks
        // with ZERO leading silence.
        let pcm = voiced_pcm(1.2);
        let mut total_windows = 0u32;
        let mut saw_speech = false;
        for chunk in pcm.chunks(682) {
            let step = pipe.push_pcm(chunk);
            if step.is_speech {
                saw_speech = true;
            }
            total_windows += step.window_count;
            assert_eq!(
                step.fbank_windows.len(),
                step.window_count as usize * TILAWA_WINDOW_FRAMES * NUM_BINS
            );
            assert!(step.fbank_windows.iter().all(|v| v.is_finite()));
        }
        assert!(saw_speech, "immediate speech must open VAD gate");
        assert!(
            total_windows >= 2,
            "immediate 1.2s speech must emit >= 2 Tilawa windows, got {total_windows}"
        );
    }
}
