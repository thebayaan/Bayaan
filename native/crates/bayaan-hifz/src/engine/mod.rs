//! End-to-end streaming Hifz recitation pipeline uniting ring buffer, VAD, Kaldi fbank,
//! Tilawa `c16-l128` window framing, `drain_tail_windows`, CTC decode, Arabic word alignment,
//! full 2-pass `secondLook` judge verification (`CHECK_TIMEOUT_MS = 2000`, `CHECK_QUEUE_CAP = 4`,
//! Pass-1 `word_span` + Pass-2 `[word - 0.3s, word + 0.3s]` + `1.0s` silence padded look with
//! `inner_gap <= -3.34`), and Hifz session scoring.
//!
//! Kotlin / Swift only feed raw 16 kHz `i16` PCM chunks (packed little-endian bytes across FFI)
//! and run the ONNX Runtime forward pass on the pre-computed `[1, 45, 80]` (Tilawa) and
//! `[1, T, 80]` (`quran-asr-small`) feature tensors returned by this pipeline.

use std::collections::{HashMap, HashSet};
use std::sync::Arc;

use crate::aligner::{AlignEvent, Aligner, AlignerConfig, MistakeEvent, MistakeKind, WordStatus};
use crate::constants::{AlternativesTable, FollowerConstants, V1Constants};
use crate::ctc::{CtcDecoder, DecodedToken, FRAME_MS};
use crate::fbank::{self, Fbank, HOP, NUM_BINS, SAMPLE_RATE};
use crate::identify::{IdentifyIndex, align_prefix_phrase, align_suffix_phrase};
use crate::istiadha::{self, IstiadhaFilter};
use crate::judge::{
    self, Answer, CHECK_QUEUE_CAP, CHECK_TIMEOUT_MS, JudgeOptions, LEAST_LETTERS,
    MAX_SKIPPED_WORDS_MARKED, MIN_MEL_FRAMES, MODEL_FRAME_SECONDS, SlicePlaces,
};
use crate::marks::{
    RecitationWordMark, RevealSource, RevealedThrough, WordMarkKind, WordMarkStatus,
    advance_revealed, peek_ayah, peek_word,
};
use crate::reference::ReferenceIndex;
use crate::ring::PcmRing;
use crate::session::{
    AyahSummary, HifzMode, HifzSession, MistakeLogEntry, SessionSummary, WordState, WordVisibility,
    one_row_a_word,
};
use crate::tokens::WORD_BOUNDARY;
use crate::vad::{Vad, VadConfig};

mod acquire;
mod answers;
mod archive;
mod basmala;
mod events;
mod frontend;
mod peek;
mod queue;
mod relocate;
mod setup;
mod skipped;
mod steps;
mod summary;
#[cfg(test)]
mod tests;
mod timeline;

use acquire::{AcquireState, FreeFollowContext};
use archive::TakeArchive;
use archive::keeps_standing;
pub(crate) use basmala::istiadha_phonemes;
pub(crate) use frontend::AudioFrontend;
pub use frontend::tilawa_output_frames;
use queue::{DeferredJudgeCheck, PendingCheckKind, PendingJudgeCheck};
use skipped::fail_open_skip;
use timeline::{PipelinePlaces, WordPlace};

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

/// Number of 16 kHz samples per 40 ms CTC output frame (`FRAME_MS * SAMPLE_RATE / 1000`).
const CTC_FRAME_SAMPLES: u64 = (FRAME_MS as u64) * (SAMPLE_RATE as u64) / 1000;
/// Maximum ayahs spanned by a newly locked free-recitation follow passage.
const FREE_FOLLOW_MAX_AYAT: usize = 60;
/// Minimum ayahs spanned by a newly locked free-recitation follow passage (capped by end of Quran).
const FREE_FOLLOW_MIN_AYAT: usize = 10;
/// Soft word cap for a free-recitation follow passage so snapshots remain lightweight.
const FREE_FOLLOW_MAX_WORDS: usize = 1_500;
/// Remaining unsettled-word runway before rolling a locked free-recitation passage window forward
/// so streaming alignment never hits `aligner.settled >= n` and freezes past 60 ayahs / 1,500 words.
const FREE_FOLLOW_EXTEND_MARGIN_WORDS: usize = 20;
/// Maximum hypothesis phonemes buffered during free-recitation acquisition.
const MAX_ACQUIRE_TOKENS: usize = 128;
/// Maximum recent phonemes kept while locked in free-recitation mode for live relocation /
/// mid-take Basmala detection (`tracker.js::HEARD = 64`).
const MAX_RECENT_LOCKED_TOKENS: usize = 64;
/// Maximum per-phoneme edit cost for matching a leading Basmala prefix (`tracker.js::MAX_BASMALA_PER`).
const FREE_BASMALA_PREFIX_MAX_COST: f32 = 0.30;
/// Maximum per-phoneme edit cost for matching a leading Isti'adha prefix (`tracker.js::PHRASE_MAX_COST`).
const FREE_ISTIADHA_PREFIX_MAX_COST: f32 = 0.32;
/// Minimum raw DP confidence to lock free-recitation onto a Quran ayah.
const FREE_LOCK_CONFIDENCE: f32 = 0.65;
/// Minimum runner-up tie-score separation required between distinct (non-twin) ayahs so shared
/// openings (`الْحَمْدُ لِلَّهِ`, `يَا أَيُّهَا الَّذِينَ آمَنُوا`) wait for a disambiguating word.
const FREE_MIN_SEPARATION: f32 = 0.045;
/// Minimum raw DP confidence required to relocate off a locked Surah onto a distant Surah/ayah.
const FREE_RELOCATE_CONFIDENCE: f32 = 0.72;
/// Strong confidence allowing immediate relocation on a long suffix without waiting a second chunk.
const FREE_RELOCATE_STRONG_CONFIDENCE: f32 = 0.80;

/// Stateful pure-Rust Hifz recitation pipeline for one passage (or whole-Quran free recitation
/// that acquires the reader's starting ayah before locking into follow-along + checking).
#[derive(Debug)]
pub struct HifzPipeline {
    reference: Arc<ReferenceIndex>,
    alternatives: Arc<AlternativesTable>,
    v1_constants: Arc<V1Constants>,
    follower_constants: Arc<FollowerConstants>,
    frontend: AudioFrontend,
    ctc: CtcDecoder,
    /// Keeps an isti'adha said while following from the aligner.
    istiadha: IstiadhaFilter,
    aligner: Aligner,
    session: HifzSession,
    /// Take-wide archived progress from earlier locked segments in free-recitation mode.
    take_archive: TakeArchive,
    /// Persistent whole-Quran free-recitation context (retained after lock for live relocation
    /// and tracking-loss recovery; `None` for fixed-passage sessions).
    free_follow: Option<FreeFollowContext>,
    /// `Some(_)` while searching ("Finding your place…") in free recitation; `None` once locked.
    acquire: Option<AcquireState>,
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
    /// Suspects waiting for `holdSeconds` / `afterSeconds` of trailing audio before slicing.
    deferred_checks: Vec<DeferredJudgeCheck>,
    /// Active Pass-1 / Pass-2 checks awaiting `quran-asr-small` inference (`<= CHECK_QUEUE_CAP`).
    pending_checks: Vec<PendingJudgeCheck>,
    /// Second-look verification telemetry.
    judge_stats: JudgeStats,
    /// Log entries of `session` already taken into `unreported` or a returned diff.
    reported_log_len: usize,
    /// Mistakes no returned [`StepDiff`] has carried yet: raised during [`Self::push_pcm`], whose
    /// [`PcmStep`] has no place for them, or in a diff that was not handed out.
    unreported: Vec<MistakeLogEntry>,
}
