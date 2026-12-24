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

/// Canonical Isti'adha (`أَعُوذُ بِٱللَّهِ مِنَ ٱلشَّيْطَـٰنِ ٱلرَّجِيمِ`) in `tilawa-atomic-v3`
/// compact phoneme IDs.
pub(crate) fn istiadha_phonemes() -> Vec<u8> {
    "ءaعUذuبiلAهiمiنaشaيطAنiرaجIم"
        .chars()
        .filter_map(crate::tokens::id_of)
        .collect()
}

/// Shared 16 kHz PCM -> VAD -> Kaldi fbank -> Tilawa `[1, 45, 80]` window frontend reused by
/// [`HifzPipeline`], [`crate::identify::AyahIdentifyEngine`], and [`crate::practice::PracticeEngine`].
#[derive(Debug)]
pub(crate) struct AudioFrontend {
    pub(crate) ring: PcmRing,
    vad: Vad,
    fbank: Fbank,
    feat_buf: Vec<f32>,
    /// Exact `ring` sample index of each 10 ms fbank frame currently in `feat_buf`.
    feat_frame_samples: Vec<u64>,
    /// Exact `ring` sample index that will be assigned to the next produced fbank frame.
    next_fbank_sample: u64,
    /// Exact `ring` sample index of each emitted Tilawa `[1, 45, 80]` window (8 CTC frames/window).
    ctc_window_start_samples: Vec<u64>,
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
            feat_frame_samples: Vec::with_capacity(TILAWA_WINDOW_FRAMES * 4),
            next_fbank_sample: 0,
            ctc_window_start_samples: Vec::with_capacity(256),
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
        self.feat_frame_samples.clear();
        self.next_fbank_sample = 0;
        self.ctc_window_start_samples.clear();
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

    /// Maps a CTC decoder output frame index to its true 16 kHz sample position in `self.ring`,
    /// preserving exact alignment across initial silence and VAD pauses. Falls back to linear
    /// `frame * 640` when CTC logits are fed synthetically without PCM windows.
    #[must_use]
    pub(crate) fn ctc_frame_to_sample(&self, frame: u32) -> u64 {
        let win = (frame / 8) as usize;
        let sub = u64::from(frame % 8);
        if let Some(&win_start) = self.ctc_window_start_samples.get(win) {
            win_start + sub * CTC_FRAME_SAMPLES
        } else if let Some(&last_start) = self.ctc_window_start_samples.last() {
            let last_win = self.ctc_window_start_samples.len() - 1;
            let extra_wins = win.saturating_sub(last_win) as u64;
            last_start + (extra_wins * 8 + sub) * CTC_FRAME_SAMPLES
        } else {
            u64::from(frame) * CTC_FRAME_SAMPLES
        }
    }

    /// Maps a CTC decoder output frame index to its true 40 ms audio-ring frame index.
    #[must_use]
    pub(crate) fn ctc_frame_to_audio_frame(&self, frame: u32) -> u32 {
        (self.ctc_frame_to_sample(frame) / CTC_FRAME_SAMPLES) as u32
    }

    /// Maps a CTC decoder output frame index to seconds in the audio-ring stream.
    #[must_use]
    pub(crate) fn ctc_frame_to_s(&self, frame: u32) -> f64 {
        self.ctc_frame_to_sample(frame) as f64 / SAMPLE_RATE as f64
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
            // Discard any stale unemitted `< 45` partial frames left over from before the 1.6 s
            // VAD pause so post-pause audio is never spliced to a pre-pause window.
            self.feat_buf.clear();
            self.feat_frame_samples.clear();
            self.feat_consumed = 0;
            let preroll_start = prev_written.saturating_sub(PREROLL_SAMPLES);
            self.next_fbank_sample = preroll_start;
            self.ring
                .copy_f32(preroll_start, self.ring.written(), &mut self.pcm_scratch);
            let produced = self.fbank.push(&self.pcm_scratch, &mut self.feat_buf);
            for _ in 0..produced {
                self.feat_frame_samples.push(self.next_fbank_sample);
                self.next_fbank_sample += HOP as u64;
            }
            self.fbank_frames_total = self.windows_emitted * TILAWA_SHIFT_FRAMES + produced;
        } else if !self.paused_by_vad {
            self.pcm_scratch.clear();
            self.pcm_scratch
                .extend(pcm.iter().map(|&s| f32::from(s) / 32768.0));
            let produced = self.fbank.push(&self.pcm_scratch, &mut self.feat_buf);
            for _ in 0..produced {
                self.feat_frame_samples.push(self.next_fbank_sample);
                self.next_fbank_sample += HOP as u64;
            }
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
            let win_sample = self
                .feat_frame_samples
                .get(self.feat_consumed)
                .copied()
                .unwrap_or(0);
            self.ctc_window_start_samples.push(win_sample);
            out.extend_from_slice(&self.feat_buf[start..start + win_floats]);
            self.feat_consumed += TILAWA_SHIFT_FRAMES;
            self.windows_emitted += 1;
            count += 1;
        }
        if self.feat_consumed > 4 * TILAWA_WINDOW_FRAMES {
            self.feat_buf.drain(..self.feat_consumed * NUM_BINS);
            let drop_samples = self.feat_consumed.min(self.feat_frame_samples.len());
            self.feat_frame_samples.drain(..drop_samples);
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
            let win_sample = self
                .feat_frame_samples
                .get(self.feat_consumed)
                .copied()
                .or_else(|| {
                    self.ctc_window_start_samples
                        .last()
                        .map(|&s| s + (TILAWA_SHIFT_FRAMES * HOP) as u64)
                })
                .unwrap_or(0);
            self.ctc_window_start_samples.push(win_sample);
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

#[derive(Debug, Clone)]
struct DeferredJudgeCheck {
    event: MistakeEvent,
    kind: PendingCheckKind,
    ready_at_sample: usize,
    wait_past_word0: bool,
    created_at_ms: u64,
}

/// Accumulated take-wide recitation history preserved across free-recitation Surah transitions,
/// relocations, mid-take Basmala re-acquisitions, and automatic 60-ayah / 1,500-word window
/// continuations so prior recited ayahs, mistakes, peeks, and Hide-Text progress are never wiped.
#[derive(Debug, Default)]
struct TakeArchive {
    /// Settled/attempted word outcomes keyed by `(surah, ayah, word_in_ayah)`: `(status, peeked)`.
    word_outcomes: HashMap<(u16, u16, u16), (WordStatus, bool)>,
    /// First-seen order of archived `(surah, ayah)` pairs.
    ayah_order: Vec<(u16, u16)>,
    /// Total peek actions (`peek_words + peek_ayahs`) accumulated from archived segments.
    peeks: u32,
    /// Mistake log entries (active, resolved, and dismissed) archived from prior segments.
    mistake_log: Vec<MistakeLogEntry>,
    /// Visible/resolved canvas mistake marks archived from prior segments.
    marks: Vec<RecitationWordMark>,
    /// Monotonic `revealed_through` preserved across segment transitions.
    revealed_through: Option<RevealedThrough>,
}

impl TakeArchive {
    fn is_empty(&self) -> bool {
        self.word_outcomes.is_empty()
            && self.peeks == 0
            && self.mistake_log.is_empty()
            && self.marks.is_empty()
            && self.revealed_through.is_none()
    }

    fn upsert_log_entry(&mut self, entry: MistakeLogEntry) {
        let key = (
            entry.surah,
            entry.ayah,
            entry.word_in_ayah,
            entry.kind == MistakeKind::Added,
        );
        if let Some(existing) = self.mistake_log.iter_mut().find(|e| {
            (
                e.surah,
                e.ayah,
                e.word_in_ayah,
                e.kind == MistakeKind::Added,
            ) == key
        }) {
            // A standing mistake keeps the kind it was first given.
            if existing.resolved || existing.dismissed || entry.resolved || entry.dismissed {
                *existing = entry;
            }
        } else {
            self.mistake_log.push(entry);
        }
    }

    fn upsert_mark(&mut self, mark: RecitationWordMark) {
        let key = (
            mark.surah,
            mark.ayah,
            mark.word,
            mark.kind == WordMarkKind::Added,
        );
        if let Some(existing) = self
            .marks
            .iter_mut()
            .find(|m| (m.surah, m.ayah, m.word, m.kind == WordMarkKind::Added) == key)
        {
            if keeps_standing(existing, &mark) {
                return;
            }
            *existing = mark;
        } else {
            self.marks.push(mark);
        }
    }

    fn dismiss_coord(&mut self, surah: u16, ayah: u16, word_in_ayah: u16, added: bool) -> bool {
        let mut changed = false;
        for e in &mut self.mistake_log {
            if e.surah == surah
                && e.ayah == ayah
                && e.word_in_ayah == word_in_ayah
                && (e.kind == MistakeKind::Added) == added
                && !e.dismissed
            {
                e.dismissed = true;
                e.resolved = false;
                changed = true;
            }
        }
        let before = self.marks.len();
        self.marks.retain(|m| {
            !(m.surah == surah
                && m.ayah == ayah
                && m.word == word_in_ayah
                && (m.kind == WordMarkKind::Added) == added)
        });
        if self.marks.len() != before {
            changed = true;
        }
        if !added
            && let Some((status, _)) = self.word_outcomes.get_mut(&(surah, ayah, word_in_ayah))
            && matches!(*status, WordStatus::Mistake | WordStatus::Skipped)
        {
            *status = WordStatus::Revealed;
            changed = true;
        }
        changed
    }
}

/// A standing mistake keeps the kind and time it was first given (`v1/marks.ts::shownV1`).
fn keeps_standing(old: &RecitationWordMark, new: &RecitationWordMark) -> bool {
    old.status == WordMarkStatus::Mistake && new.status == WordMarkStatus::Mistake
}

type PeekFn = fn(Option<RevealedThrough>, (u16, u16), &dyn RevealSource) -> RevealedThrough;

/// Persistent whole-Quran free-recitation context retained across lock, relocation, and
/// tracking-loss cycles (`@tilawa/core-v1` `tracker.js` parity).
#[derive(Debug)]
struct FreeFollowContext {
    index: Arc<IdentifyIndex>,
    hint: Option<(u16, u16)>,
    page_ayat: Vec<(u16, u16)>,
    hide_text: bool,
    enable_second_look: bool,
    /// Rolling window of recent decoded tokens while locked (for mid-take Basmala & relocation).
    recent_tokens: Vec<DecodedToken>,
    /// Tokens temporarily held while a mid-take Basmala prefix (`بِسْمِ...`) is streaming in, so
    /// `Aligner::try_restart` cannot prematurely snap back to `1:1` and wipe earlier ayahs before
    /// the full Basmala completes (`drop_lock_to_acquire`). Flushed immediately if speech diverges.
    pending_basmala_tokens: Vec<DecodedToken>,
    /// Candidate distant `(surah, ayah)` seen while local fit is weak, and consecutive hit streak.
    relocate_candidate: Option<(u16, u16)>,
    relocate_streak: u8,
}

/// Whole-Quran acquisition state active during Phase 1 ("Finding your place…") of a
/// free-recitation follow-along session before the engine locks (or after lock is lost).
#[derive(Debug)]
struct AcquireState {
    buffered_tokens: Vec<DecodedToken>,
    /// Set once a leading Basmala was heard so Surah openings (`ayah == 1` and `1:2`) receive a
    /// gentle tie-breaker (`tracker.js::surahStart`).
    saw_basmala: bool,
    /// Peeks made meanwhile, as `(revealed before, revealed after)`.
    peeks: Vec<(Option<RevealedThrough>, RevealedThrough)>,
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
    frontend: &'a AudioFrontend,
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
            istiadha: IstiadhaFilter::default(),
            aligner,
            session,
            take_archive: TakeArchive::default(),
            free_follow: None,
            acquire: None,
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
            deferred_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            pending_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            judge_stats: JudgeStats::default(),
            reported_log_len: 0,
            unreported: Vec::new(),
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
            istiadha: IstiadhaFilter::default(),
            aligner,
            session,
            take_archive: TakeArchive::default(),
            free_follow: None,
            acquire: None,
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
            deferred_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            pending_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            judge_stats: JudgeStats::default(),
            reported_log_len: 0,
            unreported: Vec::new(),
        })
    }

    /// Creates a whole-Quran Free-Recitation follow-along session matching `origin/develop`
    /// (`services/recitation/v1/engine.ts::startFreeRecitation` + `RecitationTrackingService.ts`):
    ///
    /// - Starts unlocked (`is_locked() == false`, UI shows "Finding your place…") using the open
    ///   page's ayahs (`page_ayat`) and `hint` ONLY as soft tie-breakers.
    /// - Emits ZERO mistakes, skipped marks, or page turns until the reader's actual starting ayah
    ///   in the 6,236-ayah Quran is identified.
    /// - Upon locking, creates a generous forward passage starting at the locked ayah, replays
    ///   buffered tokens cleanly (trimming leading Isti'adha or Surah-opening Basmala), and emits
    ///   the full passage snapshot + auto page-turn trigger if on a different page.
    #[must_use]
    #[allow(clippy::too_many_arguments)]
    pub fn new_free_follow_v1(
        reference: Arc<ReferenceIndex>,
        identify_index: Arc<IdentifyIndex>,
        hint: Option<(u16, u16)>,
        page_ayat: Vec<(u16, u16)>,
        hide_text: bool,
        check_mistakes: bool,
        enable_second_look: bool,
        alternatives: Arc<AlternativesTable>,
        v1_constants: Arc<V1Constants>,
        follower_constants: Arc<FollowerConstants>,
    ) -> Self {
        let align_cfg = AlignerConfig {
            check_mistakes,
            hold_for_judge: check_mistakes && enable_second_look,
            resolve_on_restart: v1_constants.restart.on,
            ..AlignerConfig::default()
        };
        let aligner = Aligner::new(Arc::clone(&reference), 0, 0, align_cfg);
        let session = HifzSession::new_follow(&reference, 0, 0, hide_text);
        let resolved_hint = hint.or_else(|| page_ayat.first().copied());
        Self {
            reference,
            alternatives,
            v1_constants,
            follower_constants,
            frontend: AudioFrontend::new(),
            ctc: CtcDecoder::new(),
            istiadha: IstiadhaFilter::default(),
            aligner,
            session,
            take_archive: TakeArchive::default(),
            free_follow: Some(FreeFollowContext {
                index: identify_index,
                hint: resolved_hint,
                page_ayat,
                hide_text,
                enable_second_look,
                recent_tokens: Vec::with_capacity(MAX_RECENT_LOCKED_TOKENS),
                pending_basmala_tokens: Vec::with_capacity(32),
                relocate_candidate: None,
                relocate_streak: 0,
            }),
            acquire: Some(AcquireState {
                buffered_tokens: Vec::with_capacity(MAX_ACQUIRE_TOKENS),
                saw_basmala: false,
                peeks: Vec::new(),
            }),
            tok_scratch: Vec::with_capacity(64),
            ev_scratch: Vec::with_capacity(32),
            ayah_entered_s: HashMap::new(),
            word_times_s: HashMap::new(),
            timeline_path: Vec::new(),
            first_take_ayah: None,
            clock_ms: 0,
            use_external_clock: false,
            check_mistakes,
            next_check_id: 1,
            deferred_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            pending_checks: Vec::with_capacity(CHECK_QUEUE_CAP),
            judge_stats: JudgeStats::default(),
            reported_log_len: 0,
            unreported: Vec::new(),
        }
    }

    /// The reader opened another page during a free take: the next search for their place, and a
    /// peek made while it goes on with nothing revealed yet, start from this page. `hint` and
    /// `page_ayat` are as in [`Self::new_free_follow_v1`]. A locked passage and revealed words
    /// stay. Does nothing on a fixed passage.
    pub fn set_page_hint(&mut self, hint: Option<(u16, u16)>, page_ayat: Vec<(u16, u16)>) {
        if let Some(ff) = self.free_follow.as_mut() {
            ff.hint = hint.or_else(|| page_ayat.first().copied());
            ff.page_ayat = page_ayat;
        }
    }

    /// Returns `true` when the follow-along pipeline is locked onto a passage (`false` while still
    /// searching / "Finding your place…" in free-recitation mode).
    #[must_use]
    pub fn is_locked(&self) -> bool {
        self.acquire.is_none()
    }

    /// Returns the first `(surah, ayah)` the pipeline locked onto, or `None` while acquiring.
    #[must_use]
    pub fn locked_ayah(&self) -> Option<(u16, u16)> {
        if self.acquire.is_some() {
            None
        } else {
            self.first_take_ayah
        }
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

    /// The outcome of every word of the take, in the passages left behind and on the page: one
    /// row a word, in Quran order. These are the words a saved take has rows for: those read or
    /// marked. A word only peeked at or never read has none, and no word has one while mistake
    /// checking is off. A dismissed mistake, or one read again right, is [`WordStatus::Revealed`];
    /// [`Self::dismissed_mistakes`] and [`Self::active_marks`] say which, and hold the added
    /// sounds, which have no row here. `visibility` is always `Visible`, and whether the text was
    /// hidden when a word was judged is not kept. As in [`StepDiff::new_mistakes`], `index`
    /// counts in the current passage, and is `u32::MAX` for a word outside it.
    #[must_use]
    pub fn take_word_outcomes(&self) -> Vec<WordState> {
        if !self.check_mistakes {
            return Vec::new();
        }
        let mut outcomes = self.take_archive.word_outcomes.clone();
        for i in 0..self.session.len() {
            if let Some(status) = self.session.settled_status(i) {
                let st = self.session.state(i);
                outcomes.insert((st.surah, st.ayah, st.word_in_ayah), (status, st.peeked));
            }
        }
        let mut words: Vec<WordState> = outcomes
            .into_iter()
            .map(
                |((surah, ayah, word_in_ayah), (status, peeked))| WordState {
                    index: self.passage_index(surah, ayah, word_in_ayah),
                    surah,
                    ayah,
                    word_in_ayah,
                    status,
                    visibility: WordVisibility::Visible,
                    peeked,
                },
            )
            .collect();
        words.sort_unstable_by_key(|w| (w.surah, w.ayah, w.word_in_ayah));
        words
    }

    /// The index of a word in the current passage, or `u32::MAX` when it is not in it.
    fn passage_index(&self, surah: u16, ayah: u16, word_in_ayah: u16) -> u32 {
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

    /// Toggles the single `origin/develop` `recitationHideText` boolean.
    pub fn set_hide_text(&mut self, hidden: bool) -> Vec<WordState> {
        if let Some(ff) = self.free_follow.as_mut() {
            ff.hide_text = hidden;
        }
        let mut diffs = Vec::new();
        self.session.set_hide_text(hidden, &mut diffs);
        self.on_the_page(diffs)
    }

    /// Switches masking mode and returns changed words.
    pub fn set_mode(&mut self, mode: HifzMode) -> Vec<WordState> {
        let mut diffs = Vec::new();
        self.session.set_mode(mode, &mut diffs);
        self.on_the_page(diffs)
    }

    /// A passage kept after a basmala is off the apps' page while the next one is looked for:
    /// its words are not reported, or they would show alone on the emptied page.
    fn on_the_page(&self, mut words: Vec<WordState>) -> Vec<WordState> {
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

        if self.acquire.is_some() {
            // While acquiring in free-recitation mode, NEVER prematurely lock bare Basmala onto
            // Al-Fatihah `(1, 1)` on a breath pause — almost every reciter pauses briefly after
            // saying Basmala before reciting any Surah (e.g. As-Saffat `37:1`, Al-Ma'idah `5:1`).
            return PcmStep {
                level: fe.level,
                is_speech: fe.is_speech,
                snr_db: fe.snr_db,
                fbank_windows: fe.fbank_windows,
                window_count: fe.window_count,
                word_updates,
                judge_requests,
            };
        }

        if fe.triggered_pause {
            // Before settling pending aligner tokens on a pause in free-recitation mode, check
            // whether the pending tokens actually belong to a different Surah (relocate!) or are
            // severely mismatched (drop lock cleanly) rather than spraying false mistakes!
            if self.free_follow.is_some()
                && self.aligner.pending_hyp_len() >= 10
                && self.aligner.last_avg_cost() > 0.48
            {
                if let Some(reloc_diff) = self.try_relocate_locked(true) {
                    word_updates = reloc_diff.word_updates;
                    judge_requests = reloc_diff.judge_requests;
                    self.unreported.extend(reloc_diff.new_mistakes);
                    return PcmStep {
                        level: fe.level,
                        is_speech: fe.is_speech,
                        snr_db: fe.snr_db,
                        fbank_windows: fe.fbank_windows,
                        window_count: fe.window_count,
                        word_updates,
                        judge_requests,
                    };
                }
                if self.aligner.last_avg_cost() > 0.56 && self.aligner.last_exact_fraction() < 0.44
                {
                    let _ = self.drop_lock_to_acquire(None);
                    return PcmStep {
                        level: fe.level,
                        is_speech: fe.is_speech,
                        snr_db: fe.snr_db,
                        fbank_windows: fe.fbank_windows,
                        window_count: fe.window_count,
                        word_updates,
                        judge_requests,
                    };
                }
            }
            self.ev_scratch.clear();
            self.flush_pending_basmala_into_aligner();
            let held = self.istiadha.release(&self.reference, &self.aligner);
            self.aligner.push_tokens(&held, &mut self.ev_scratch);
            self.aligner.on_pause(&mut self.ev_scratch);
            let audio_ms = self.audio_clock_ms();
            self.record_timeline_events(audio_ms);
            self.session
                .apply(&self.ev_scratch, audio_ms, &mut word_updates);
            self.enqueue_suspects_from_events();
            self.promote_deferred_judge_checks(&mut word_updates, &mut judge_requests, true);
            self.correct_reread_marks();
            if let Some(roll_diff) = self.maybe_extend_free_follow_window() {
                word_updates = roll_diff.word_updates;
                judge_requests = roll_diff.judge_requests;
                self.unreported.extend(roll_diff.new_mistakes);
            }
        } else if !self.deferred_checks.is_empty() {
            self.promote_deferred_judge_checks(&mut word_updates, &mut judge_requests, false);
        }

        let judge_now_ms = self.judge_clock_ms();
        let expired = self.expire_timed_out_checks(judge_now_ms);
        for u in expired.word_updates {
            if !word_updates.iter().any(|w| w.index == u.index) {
                word_updates.push(u);
            }
        }
        judge_requests.extend(expired.judge_requests);
        self.unreported.extend(expired.new_mistakes);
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
    /// failing open for confirmed suspects so timeouts never hide real mistakes (and cleanly
    /// releasing borderline `unsure` suspects).
    ///
    /// NOTE: `deferred_checks` (waiting for trailing audio `hold_seconds`, `skipped.after_seconds`
    /// = 4 s, or `first_word.wait_seconds` = 8 s BEFORE waking `quran-asr-small`) are NOT killed at
    /// `CHECK_TIMEOUT_MS = 2000`; instead they are promoted to `quran-asr-small` once their own
    /// audio wait budget elapses so the second-look judge always gets to cancel false positives!
    pub fn expire_timed_out_checks(&mut self, now_ms: u64) -> StepDiff {
        if self.use_external_clock {
            self.clock_ms = self.clock_ms.max(now_ms);
        }
        // Promote any deferred checks whose audio wait window has already elapsed so the
        // second-look model actually runs on them (e.g. if mic paused before `ready_at_sample`).
        let mut promoted_words = Vec::new();
        let mut promoted_reqs = Vec::new();
        if !self.deferred_checks.is_empty() {
            let hold_budget_ms =
                (self.follower_constants.second_judge.hold_seconds * 1000.0).round() as u64 + 1_500;
            let skipped_budget_ms =
                (self.v1_constants.skipped.after_seconds * 1000.0).round() as u64 + 1_500;
            let first_word_budget_ms =
                (self.v1_constants.first_word.wait_seconds * 1000.0).round() as u64 + 1_500;
            let any_overdue = self.deferred_checks.iter().any(|d| {
                let budget = if d.wait_past_word0 {
                    first_word_budget_ms
                } else if matches!(d.kind, PendingCheckKind::SkippedPassage { .. }) {
                    skipped_budget_ms
                } else {
                    hold_budget_ms
                };
                now_ms.saturating_sub(d.created_at_ms) >= budget
            });
            if any_overdue {
                self.promote_deferred_judge_checks(&mut promoted_words, &mut promoted_reqs, true);
                promoted_words = self.on_the_page(promoted_words);
            }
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
                word_updates: promoted_words,
                new_mistakes: self.take_new_mistakes(),
                judge_requests: promoted_reqs,
                restarted_at: None,
                summary: self.summary(),
            };
        }
        self.ev_scratch.clear();
        for check in expired_checks {
            self.judge_stats.timeouts += 1;
            self.fail_open_or_release_soft(check.word_index, &check.kind);
        }
        let mut diff = self.apply_events();
        for u in promoted_words {
            if !diff.word_updates.iter().any(|w| w.index == u.index) {
                diff.word_updates.push(u);
            }
        }
        diff.judge_requests.extend(promoted_reqs);
        diff
    }

    /// Fails open every still-pending judge check AND any remaining held aligner suspects
    /// (used on end-of-take teardown after `finish()` and the `V1_SETTLE_CHECKS_MS` settle window
    /// so no final-word mistake is ever silently dropped).
    pub fn fail_open_all_pending(&mut self) -> StepDiff {
        let deferred: Vec<DeferredJudgeCheck> = std::mem::take(&mut self.deferred_checks);
        let remaining: Vec<PendingJudgeCheck> = std::mem::take(&mut self.pending_checks);
        self.ev_scratch.clear();
        for d in deferred {
            self.fail_open_or_release_soft(d.event.index, &d.kind);
        }
        for check in remaining {
            self.fail_open_or_release_soft(check.word_index, &check.kind);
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
    /// decoder, aligner and session (or whole-Quran free-recitation acquirer until locked),
    /// returning the minimal UI diff.
    pub fn push_ctc_logits(&mut self, log_probs: &[f32]) -> StepDiff {
        self.tok_scratch.clear();
        self.ctc.push_window(log_probs, &mut self.tok_scratch);
        if self.acquire.is_some() {
            self.ingest_acquire_tokens();
            return self
                .try_acquire_lock(false)
                .unwrap_or_else(|| self.noop_step_diff());
        }
        self.tok_scratch = self
            .istiadha
            .push(&self.tok_scratch, &self.reference, &self.aligner);
        let prev_loc = if self.free_follow.is_some() {
            self.session.current_verse_location()
        } else {
            None
        };
        let at_expected_basmala = matches!(prev_loc, Some((1, 1, _)) | Some((27, 30, _)));
        let mut align_tokens: Option<Vec<DecodedToken>> = None;
        if self.free_follow.is_some() && !self.tok_scratch.is_empty() {
            self.record_recent_locked_tokens();
            // 1. Mid-take Basmala while locked (e.g. reader finished a Surah or switched Surahs
            //    and said Basmala): check BEFORE `aligner.push_tokens` so `try_restart` cannot
            //    snap back to passage index 0 (`1:1`) and wipe earlier ayahs (`tracker.js:1236-1247`).
            //    Skip when currently positioned on `1:1` (reciting Fatihah's opening Basmala) or
            //    `27:30` (the only non-1:1 ayah in the Quran containing Basmala).
            if !at_expected_basmala
                && let Some(basmala_start) = self.recent_tail_ends_with_basmala()
            {
                // What was said before it still belongs to the passage being left.
                let from = self
                    .free_follow
                    .as_ref()
                    .and_then(|ff| ff.recent_tokens.get(basmala_start))
                    .map(|t| t.start_frame);
                self.ev_scratch.clear();
                if let Some(from) = from {
                    self.aligner.close_before(from, &mut self.ev_scratch);
                }
                let mut diff = self.apply_events();
                // Left for the next diff, as in `drop_lock_to_acquire`.
                self.unreported = std::mem::take(&mut diff.new_mistakes);
                self.drop_lock_to_acquire(Some(basmala_start));
                diff.summary = self.summary();
                return diff;
            }
            if !at_expected_basmala {
                let to_align = self.filter_or_hold_basmala_prefix();
                if to_align.is_empty() {
                    return self.noop_step_diff();
                }
                align_tokens = Some(to_align);
            }
            // Safety rollover BEFORE feeding incoming tokens if the previous window already hit
            // `settled >= word_count` (ensuring `aligner.rs:777` never discards incoming tokens).
            if self.aligner.word_count() > 0
                && self.aligner.settled() >= self.aligner.word_count()
                && let Some(roll_diff) = self.maybe_extend_free_follow_window()
            {
                self.unreported.extend(roll_diff.new_mistakes);
            }
        }
        self.ev_scratch.clear();
        if let Some(ref toks) = align_tokens {
            self.aligner.push_tokens(toks, &mut self.ev_scratch);
        } else {
            self.aligner
                .push_tokens(&self.tok_scratch, &mut self.ev_scratch);
        }
        if self.free_follow.is_some() {
            if at_expected_basmala
                && !matches!(
                    self.session.current_verse_location(),
                    Some((1, 1, _)) | Some((27, 30, _))
                )
                && let Some(ff) = self.free_follow.as_mut()
            {
                ff.recent_tokens.clear();
            }
            // 2. Local fit degraded (`pending_hyp_len >= 10 && avg_cost > 0.45`): run whole-Quran
            //    relocation search alongside local alignment (`tracker.js:1267-1303`).
            if self.aligner.pending_hyp_len() >= 10 && self.aligner.last_avg_cost() > 0.45 {
                if let Some(reloc_diff) = self.try_relocate_locked(false) {
                    return reloc_diff;
                }
                if !self.is_near_free_follow_window_end() && self.aligner.is_severely_mismatched() {
                    self.ev_scratch.clear();
                    return self.drop_lock_to_acquire(None);
                }
            } else if self.aligner.last_avg_cost() <= 0.40
                && let Some(ff) = self.free_follow.as_mut()
            {
                ff.relocate_candidate = None;
                ff.relocate_streak = 0;
            }
        }
        let mut diff = self.apply_events();
        // Handed over after a window roll, so their indices count in the passage then on the page.
        self.unreported = std::mem::take(&mut diff.new_mistakes);
        if let Some(roll_diff) = self.maybe_extend_free_follow_window() {
            return roll_diff;
        }
        diff.new_mistakes = self.take_new_mistakes();
        diff
    }

    /// Every live mistake no returned diff has carried yet, oldest first.
    fn take_new_mistakes(&mut self) -> Vec<MistakeLogEntry> {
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

    fn collect_unreported(&mut self) {
        let log = self.session.all_log_entries();
        self.unreported
            .extend(log.iter().skip(self.reported_log_len));
        self.reported_log_len = log.len();
    }

    fn noop_step_diff(&mut self) -> StepDiff {
        StepDiff {
            word_updates: Vec::new(),
            new_mistakes: self.take_new_mistakes(),
            judge_requests: Vec::new(),
            restarted_at: None,
            summary: self.summary(),
        }
    }

    fn noop_judge_step(&mut self) -> JudgeStep {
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
                diff: self.apply_answer_events(),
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
                diff: self.apply_answer_events(),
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
                diff: self.apply_answer_events(),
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
                diff: self.apply_answer_events(),
                answer: ans,
                per_letter: Some(judgement.per_letter),
                word_span: span,
                padded_request: None,
            };
        }

        // Pass 2: build padded `[word - 0.3s, word + 0.3s]` + `1.0s` silence request.
        let slice_start_sample = check.slice_start_sample;
        let heard = self.frontend.ring.written() as usize;
        let submitted_end_sample = slice_start_sample
            .saturating_add(frames_usize.saturating_mul(CTC_FRAME_SAMPLES as usize))
            .min(heard);
        let limit_sample = check
            .hold_limit_sample
            .max(check.slice_end_sample)
            .max(submitted_end_sample);
        let slice_start_s = slice_start_sample as f64 / SAMPLE_RATE as f64;
        let word_start_s = slice_start_s + f64::from(sf) * MODEL_FRAME_SECONDS;
        let word_end_s = slice_start_s + f64::from(ef + 1) * MODEL_FRAME_SECONDS;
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
            summary: self.summary(),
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
                diff: self.apply_answer_events(),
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
                diff: self.apply_answer_events(),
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
                diff: self.apply_answer_events(),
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
                diff: self.apply_answer_events(),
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
                fail_open_skip(&mut self.aligner, word_indices, &mut self.ev_scratch);
            }
        }
    }

    /// True for a check of a word the follower accepted: shown only when the judge confirms it.
    fn is_borderline_check(&self, word_index: u32, kind: &PendingCheckKind) -> bool {
        matches!(kind, PendingCheckKind::Word(_)) && self.aligner.is_soft_held(word_index)
    }

    fn fail_open_or_release_soft(&mut self, word_index: u32, kind: &PendingCheckKind) {
        if self.is_borderline_check(word_index, kind) {
            self.judge_stats.cancelled += 1;
            self.aligner
                .dismiss_kind(word_index, false, &mut self.ev_scratch);
            return;
        }
        self.judge_stats.failed_open += 1;
        self.confirm_pending_kind(word_index, kind);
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
        self.ev_scratch.clear();
        self.fail_open_or_release_soft(word_index, kind);
        JudgeStep {
            diff: self.apply_answer_events(),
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

        let global = self.aligner.first_global() + word_index;
        let target_letters = self.reference.letters(global);
        if target_letters.is_empty()
            || judge::corrupt_row(log_probs, frames_usize, judge::VOCAB).is_some()
        {
            self.ev_scratch.clear();
            self.fail_open_or_release_soft(word_index, &check.kind);
            return self.apply_answer_events();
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
        self.apply_answer_events()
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
        self.fail_open_or_release_soft(check.word_index, &check.kind);
        self.apply_answer_events()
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

    /// Finalises the session (flushes CTC, settles any open aligner words, promotes any
    /// hold-deferred judge checks immediately) and returns the final diff + summary.
    pub fn finish(&mut self) -> StepDiff {
        self.tok_scratch.clear();
        self.ctc.finish(&mut self.tok_scratch);
        if self.acquire.is_some() {
            if !self.tok_scratch.is_empty() {
                self.ingest_acquire_tokens();
            }
            let Some(lock_diff) = self.try_acquire_lock(true) else {
                return self.noop_step_diff();
            };
            // Locked on finish: finalize the newly created aligner & promote all deferred checks.
            self.ev_scratch.clear();
            self.aligner.finish(&mut self.ev_scratch);
            let mut diff = self.apply_events_inner(Some(true));
            diff.word_updates = self.session.snapshot();
            // Replaying the buffered speech may already have woken the judge.
            let mut judge_requests = lock_diff.judge_requests;
            judge_requests.append(&mut diff.judge_requests);
            judge_requests.retain(|r| self.pending_checks.iter().any(|c| c.check_id == r.check_id));
            diff.judge_requests = judge_requests;
            diff.new_mistakes.splice(0..0, lock_diff.new_mistakes);
            return diff;
        }
        self.ev_scratch.clear();
        self.flush_pending_basmala_into_aligner();
        let mut tail = self
            .istiadha
            .push(&self.tok_scratch, &self.reference, &self.aligner);
        tail.extend(self.istiadha.release(&self.reference, &self.aligner));
        self.aligner.push_tokens(&tail, &mut self.ev_scratch);
        self.aligner.finish(&mut self.ev_scratch);
        self.apply_events_inner(Some(true))
    }

    // ── Whole-Quran Free-Recitation Acquire / Relocate / Unlock Helpers ─────

    fn basmala_phonemes(&self) -> Vec<u8> {
        let Some((b0, b1)) = self.reference.ayah_word_range(1, 1) else {
            return Vec::new();
        };
        (b0..b1)
            .flat_map(|g| self.reference.primary_form(g).iter().copied())
            .collect()
    }

    /// Strips leading non-Quran opening phrases (`Isti'adha` and/or `Basmala`) from `hyp_ids`.
    /// Returns `(after_opening_idx, basmala_start_idx, saw_istiadha)`.
    fn strip_opening_phrases(&self, hyp_ids: &[u8]) -> (usize, Option<usize>, bool) {
        let istiadha = istiadha_phonemes();
        let basmala = self.basmala_phonemes();
        let mut offset = 0usize;
        let mut basmala_start = None;
        let mut saw_istiadha = false;

        for _ in 0..3 {
            let rem = &hyp_ids[offset..];
            if !saw_istiadha
                && !istiadha.is_empty()
                && let Some((_, end)) =
                    align_prefix_phrase(&istiadha, rem, FREE_ISTIADHA_PREFIX_MAX_COST)
            {
                offset += end;
                saw_istiadha = true;
                continue;
            }
            if !basmala.is_empty()
                && let Some((_, end)) =
                    align_prefix_phrase(&basmala, rem, FREE_BASMALA_PREFIX_MAX_COST)
            {
                basmala_start = Some(offset);
                offset += end;
                continue;
            }
            break;
        }

        (offset, basmala_start, saw_istiadha)
    }

    fn ingest_acquire_tokens(&mut self) {
        let Some(acq) = self.acquire.as_mut() else {
            return;
        };
        for &t in &self.tok_scratch {
            if t.id == WORD_BOUNDARY {
                continue;
            }
            if let Some(last) = acq.buffered_tokens.last_mut()
                && last.id == t.id
                && t.start_frame.saturating_sub(last.end_frame) <= 3
            {
                last.end_frame = t.end_frame;
                last.conf = last.conf.max(t.conf);
                continue;
            }
            acq.buffered_tokens.push(t);
        }
        if acq.buffered_tokens.len() > MAX_ACQUIRE_TOKENS {
            let drop = acq.buffered_tokens.len() - MAX_ACQUIRE_TOKENS;
            acq.buffered_tokens.drain(..drop);
        }
    }

    fn record_recent_locked_tokens(&mut self) {
        let Some(ff) = self.free_follow.as_mut() else {
            return;
        };
        for &t in &self.tok_scratch {
            if t.id == WORD_BOUNDARY {
                continue;
            }
            if let Some(last) = ff.recent_tokens.last_mut()
                && last.id == t.id
                && t.start_frame.saturating_sub(last.end_frame) <= 3
            {
                last.end_frame = t.end_frame;
                last.conf = last.conf.max(t.conf);
                continue;
            }
            ff.recent_tokens.push(t);
        }
        if ff.recent_tokens.len() > MAX_RECENT_LOCKED_TOKENS {
            let drop = ff.recent_tokens.len() - MAX_RECENT_LOCKED_TOKENS;
            ff.recent_tokens.drain(..drop);
        }
    }

    fn recent_tail_ends_with_basmala(&self) -> Option<usize> {
        let ff = self.free_follow.as_ref()?;
        let basmala = self.basmala_phonemes();
        if basmala.is_empty() || ff.recent_tokens.len() * 3 < basmala.len() * 2 {
            return None;
        }
        let ids: Vec<u8> = ff.recent_tokens.iter().map(|t| t.id).collect();
        align_suffix_phrase(&basmala, &ids, 0.28).map(|(_, start)| start)
    }

    fn next_words_start_with_bism(&self) -> bool {
        let basmala = self.basmala_phonemes();
        if basmala.len() < 4 {
            return false;
        }
        let bism_prefix = &basmala[..4];
        let cursor = self.aligner.cursor();
        let n = self.aligner.word_count();
        for w in cursor..(cursor + 2).min(n) {
            let form = self
                .reference
                .primary_form(self.aligner.first_global() + w as u32);
            if form.len() >= 4 && form[..4] == *bism_prefix {
                return true;
            }
        }
        false
    }

    fn matches_basmala_prefix(basmala: &[u8], cand_ids: &[u8]) -> bool {
        if basmala.len() < 4 || cand_ids.len() < 3 || cand_ids.len() > basmala.len() + 2 {
            return false;
        }
        if cand_ids.len() == 3 {
            cand_ids == &basmala[..3]
        } else {
            align_prefix_phrase(cand_ids, basmala, 0.30).is_some()
        }
    }

    fn flush_pending_basmala_into_aligner(&mut self) {
        let held = self
            .free_follow
            .as_mut()
            .map(|ff| std::mem::take(&mut ff.pending_basmala_tokens))
            .unwrap_or_default();
        if !held.is_empty() {
            self.aligner.push_tokens(&held, &mut self.ev_scratch);
        }
    }

    /// Holds streaming mid-take Basmala prefix tokens (`بِسْمِ...`) until the full Basmala
    /// completes (triggering `drop_lock_to_acquire`) or speech diverges (flushing immediately
    /// into `aligner`). Prevents `Aligner::try_restart` on `1:1..` from snapping back to index 0
    /// mid-Basmala and wiping earlier recited ayahs.
    fn filter_or_hold_basmala_prefix(&mut self) -> Vec<DecodedToken> {
        let basmala = self.basmala_phonemes();
        if basmala.len() < 4 {
            return self.tok_scratch.clone();
        }
        let incoming: Vec<DecodedToken> = self
            .tok_scratch
            .iter()
            .copied()
            .filter(|t| t.id != WORD_BOUNDARY)
            .collect();
        if incoming.is_empty() {
            return Vec::new();
        }
        let expecting_bism = self.next_words_start_with_bism();
        let Some(ff) = self.free_follow.as_mut() else {
            return incoming;
        };

        if !ff.pending_basmala_tokens.is_empty() {
            for &t in &incoming {
                if let Some(last) = ff.pending_basmala_tokens.last_mut()
                    && last.id == t.id
                    && t.start_frame.saturating_sub(last.end_frame) <= 3
                {
                    last.end_frame = t.end_frame;
                    last.conf = last.conf.max(t.conf);
                    continue;
                }
                ff.pending_basmala_tokens.push(t);
            }
            let cand_ids: Vec<u8> = ff.pending_basmala_tokens.iter().map(|t| t.id).collect();
            if Self::matches_basmala_prefix(&basmala, &cand_ids) {
                return Vec::new();
            }
            return std::mem::take(&mut ff.pending_basmala_tokens);
        }

        if expecting_bism {
            return incoming;
        }
        for s in 0..incoming.len() {
            if incoming[s].id == basmala[0] && incoming.len() - s >= 3 {
                let cand_ids: Vec<u8> = incoming[s..].iter().map(|t| t.id).collect();
                if Self::matches_basmala_prefix(&basmala, &cand_ids) {
                    ff.pending_basmala_tokens.extend_from_slice(&incoming[s..]);
                    return incoming[..s].to_vec();
                }
            }
        }
        incoming
    }

    fn is_clear_winner(&self, ranked: &[crate::identify::VerifiedSpan], finishing: bool) -> bool {
        let Some(best) = ranked.first() else {
            return false;
        };
        if finishing {
            return true;
        }
        let twins = self.reference.identical_ayat_of(best.surah, best.ayah);
        let second_non_twin = ranked.iter().skip(1).find(|c| {
            (c.surah, c.ayah) != (best.surah, best.ayah) && !twins.contains(&(c.surah, c.ayah))
        });
        second_non_twin.is_none_or(|s| best.tie_score - s.tie_score >= FREE_MIN_SEPARATION)
    }

    fn try_acquire_lock(&mut self, finishing: bool) -> Option<StepDiff> {
        let (hyp_ids, saw_basmala_prev, hint, page_ayat, index) = {
            let acq = self.acquire.as_ref()?;
            let ff = self.free_follow.as_ref()?;
            let min_toks = if finishing { 5 } else { 8 };
            if acq.buffered_tokens.len() < min_toks {
                return None;
            }
            (
                acq.buffered_tokens
                    .iter()
                    .map(|t| t.id)
                    .collect::<Vec<u8>>(),
                acq.saw_basmala,
                ff.hint,
                ff.page_ayat.clone(),
                Arc::clone(&ff.index),
            )
        };

        let min_conf = if finishing {
            0.62
        } else {
            FREE_LOCK_CONFIDENCE
        };
        let (after_opening, basmala_start, _saw_istiadha) = self.strip_opening_phrases(&hyp_ids);
        let saw_basmala_any = basmala_start.is_some() || saw_basmala_prev;
        if basmala_start.is_some()
            && let Some(acq) = self.acquire.as_mut()
        {
            acq.saw_basmala = true;
        }

        // Nothing is placed on an isti'adha still being said: `2:67` and `16:98` hold parts of it.
        if !finishing && after_opening == 0 && istiadha::is_being_said(&hyp_ids) {
            return None;
        }

        // Case 1: Leading Isti'adha and/or Basmala matched at the start of the buffer.
        // NEVER lock onto Al-Fatihah `(1, 1)` from bare Basmala alone while listening — wait for
        // either Al-Fatihah `1:2` OR any other Surah/ayah (e.g. As-Saffat `37:1`) to follow!
        if after_opening > 0 {
            let post = &hyp_ids[after_opening..];
            let min_post = if finishing { 5 } else { 7 };
            if post.len() < min_post {
                if finishing && basmala_start.is_some() && page_ayat.contains(&(1, 1)) {
                    return Some(self.complete_acquire_lock((1, 1), 0, basmala_start.unwrap_or(0)));
                }
                return None;
            }

            let mut post_ranked = index.rank_for_acquire_with_opening(
                &self.reference,
                post,
                hint,
                &page_ayat,
                saw_basmala_any,
            );
            let mut sub_offset = 0usize;
            if post_ranked.first().is_none_or(|b| b.confidence < min_conf) {
                for &tail_len in &[28usize, 18usize, 12usize] {
                    if post.len() <= tail_len {
                        continue;
                    }
                    let s_idx = post.len() - tail_len;
                    let tail_ranked = index.rank_for_acquire_with_opening(
                        &self.reference,
                        &post[s_idx..],
                        hint,
                        &page_ayat,
                        saw_basmala_any,
                    );
                    if tail_ranked.first().is_some_and(|b| {
                        b.confidence >= FREE_LOCK_CONFIDENCE + 0.06
                            && b.matched_indices.len() >= 2
                            && b.start_ref <= 3
                    }) {
                        post_ranked = tail_ranked;
                        sub_offset = s_idx;
                        break;
                    }
                }
            }

            let best = post_ranked.first()?;
            if best.confidence < min_conf {
                return None;
            }
            // Repeated Basmala (reader said Basmala twice) still waits for the actual verse.
            if best.surah == 1
                && best.ayah == 1
                && !(best.active_surah == 1
                    && best.active_ayah == 2
                    && best.active_matched_indices.len() >= 2)
            {
                if finishing && page_ayat.contains(&(1, 1)) {
                    return Some(self.complete_acquire_lock((1, 1), 0, basmala_start.unwrap_or(0)));
                }
                return None;
            }
            let enough_words = best.matched_indices.len() >= 2
                || (best.total_words <= 2 && best.confidence >= 0.72)
                || (finishing && !best.matched_indices.is_empty());
            if !enough_words || !self.is_clear_winner(&post_ranked, finishing) {
                return None;
            }

            // If Basmala was followed by confirmed Al-Fatihah `1:2` (`الْحَمْدُ لِلَّهِ رَبِّ...`),
            // lock onto `(1, 1)` starting at `basmala_start` so BOTH `1:1` and `1:2` reveal cleanly!
            if best.surah == 1 && best.ayah == 2 && basmala_start.is_some() && sub_offset == 0 {
                return Some(self.complete_acquire_lock((1, 1), 0, basmala_start.unwrap_or(0)));
            }
            let start_word = if best.start_ref <= 2 {
                0
            } else {
                best.matched_indices.first().copied().unwrap_or(0)
            };
            return Some(self.complete_acquire_lock(
                (best.surah, best.ayah),
                start_word,
                after_opening + sub_offset,
            ));
        }

        // Case 2: No complete opening phrase matched at index 0. Search full buffer + tail fallback.
        let full_ranked = index.rank_for_acquire_with_opening(
            &self.reference,
            &hyp_ids,
            hint,
            &page_ayat,
            saw_basmala_any,
        );
        let mut chosen_ranked = full_ranked;
        let mut replay_start_tok = 0usize;

        if chosen_ranked
            .first()
            .is_none_or(|b| b.confidence < min_conf)
        {
            for &tail_len in &[28usize, 18usize, 12usize] {
                if hyp_ids.len() <= tail_len {
                    continue;
                }
                let start_idx = hyp_ids.len() - tail_len;
                let tail_ranked = index.rank_for_acquire_with_opening(
                    &self.reference,
                    &hyp_ids[start_idx..],
                    hint,
                    &page_ayat,
                    saw_basmala_any,
                );
                if tail_ranked.first().is_some_and(|b| {
                    b.confidence >= FREE_LOCK_CONFIDENCE + 0.07
                        && b.matched_indices.len() >= 2
                        && b.start_ref <= 3
                }) {
                    chosen_ranked = tail_ranked;
                    replay_start_tok = start_idx;
                    break;
                }
            }
        }

        let best = chosen_ranked.first()?;
        if best.confidence < min_conf {
            return None;
        }

        // Universal bare-Basmala guard: NEVER lock onto Al-Fatihah `(1, 1)` from partial or bare
        // Basmala alone (from ANY Mushaf page!) until Al-Fatihah `1:2` continues (or the take ends
        // while the user is actually on Page 1).
        if best.surah == 1
            && best.ayah == 1
            && !(best.active_surah == 1
                && best.active_ayah == 2
                && best.active_matched_indices.len() >= 2)
        {
            if finishing && page_ayat.contains(&(1, 1)) {
                return Some(self.complete_acquire_lock((1, 1), 0, replay_start_tok));
            }
            return None;
        }

        let enough_words = best.matched_indices.len() >= 2
            || (best.total_words <= 2 && best.confidence >= 0.72)
            || (finishing && !best.matched_indices.is_empty());
        if !enough_words {
            return None;
        }

        if !self.is_clear_winner(&chosen_ranked, finishing) {
            return None;
        }

        let start_word = if best.start_ref <= 2 {
            0
        } else {
            best.matched_indices.first().copied().unwrap_or(0)
        };
        Some(self.complete_acquire_lock((best.surah, best.ayah), start_word, replay_start_tok))
    }

    /// Evaluates whole-Quran relocation while locked in free-recitation mode when local alignment
    /// has degraded (`tracker.js:1267-1297` parity). Never relocates to an ayah within 2 ayahs of
    /// the current locked cursor (those belong to the local aligner), never relocates to bare
    /// Basmala `(1, 1)`, and requires decisive separation & improvement over local cost.
    fn try_relocate_locked(&mut self, force_commit: bool) -> Option<StepDiff> {
        let current_loc = self.session.current_verse_location()?;
        let local_avg_cost = self.aligner.last_avg_cost();
        let pending_len = self.aligner.pending_hyp_len();
        let (recent_tokens, hint, page_ayat, index, hide_text, enable_second_look) = {
            let ff = self.free_follow.as_ref()?;
            if ff.recent_tokens.len() < 10 {
                return None;
            }
            (
                ff.recent_tokens.clone(),
                ff.hint,
                ff.page_ayat.clone(),
                Arc::clone(&ff.index),
                ff.hide_text,
                ff.enable_second_look,
            )
        };

        let all_ids: Vec<u8> = recent_tokens.iter().map(|t| t.id).collect();
        let candidate_lens = [
            pending_len.clamp(10, all_ids.len().min(48)),
            28usize.min(all_ids.len()),
            18usize.min(all_ids.len()),
            12usize.min(all_ids.len()),
        ];

        type RelocMatch = ((u16, u16), u16, usize, f32, usize);
        let mut best_match: Option<RelocMatch> = None;
        for &tail_len in &candidate_lens {
            if tail_len < 10 || tail_len > all_ids.len() {
                continue;
            }
            let base_idx = all_ids.len() - tail_len;
            let raw_tail = &all_ids[base_idx..];
            let (after_open, basmala_start, _) = self.strip_opening_phrases(raw_tail);
            let slice_offset = base_idx + after_open;
            let search_slice = &all_ids[slice_offset..];
            if search_slice.len() < 8 {
                continue;
            }
            let ranked = index.rank_for_acquire_with_opening(
                &self.reference,
                search_slice,
                hint,
                &page_ayat,
                basmala_start.is_some(),
            );
            let Some(top) = ranked.first() else {
                continue;
            };
            // Never relocate onto bare Basmala `(1, 1)` without `1:2` continuation.
            if top.surah == 1
                && top.ayah == 1
                && !(top.active_surah == 1
                    && top.active_ayah == 2
                    && top.active_matched_indices.len() >= 2)
            {
                continue;
            }
            // Nearby ayahs (`same surah && |delta| <= 2`) stay with the local aligner.
            let is_near = top.surah == current_loc.0 && top.ayah.abs_diff(current_loc.1) <= 2;
            if is_near {
                continue;
            }
            let enough_words =
                top.matched_indices.len() >= 2 || (top.total_words <= 2 && top.confidence >= 0.75);
            if !enough_words
                || top.confidence < FREE_RELOCATE_CONFIDENCE
                || top.start_ref > 3
                || !self.is_clear_winner(&ranked, false)
            {
                continue;
            }
            // Destination must decisively outperform the degraded local alignment.
            let dest_cost = 1.0 - top.confidence;
            if dest_cost + 0.18 >= local_avg_cost {
                continue;
            }
            let (dest_ayah, replay_idx) = if top.surah == 1
                && top.ayah == 2
                && let Some(b_rel) = basmala_start
            {
                ((1, 1), base_idx + b_rel)
            } else {
                ((top.surah, top.ayah), slice_offset)
            };
            let start_word = if top.start_ref <= 2 || dest_ayah == (1, 1) {
                0
            } else {
                top.matched_indices.first().copied().unwrap_or(0)
            };
            let replace = best_match
                .as_ref()
                .is_none_or(|prev| top.confidence > prev.3);
            if replace {
                best_match = Some((
                    dest_ayah,
                    start_word,
                    replay_idx,
                    top.confidence,
                    search_slice.len(),
                ));
            }
        }

        let Some((dest_ayah, start_word, replay_idx, conf, slice_len)) = best_match else {
            if let Some(ff) = self.free_follow.as_mut() {
                ff.relocate_candidate = None;
                ff.relocate_streak = 0;
            }
            return None;
        };

        let streak = if let Some(ff) = self.free_follow.as_mut() {
            if ff.relocate_candidate == Some(dest_ayah) {
                ff.relocate_streak = ff.relocate_streak.saturating_add(1);
            } else {
                ff.relocate_candidate = Some(dest_ayah);
                ff.relocate_streak = 1;
            }
            ff.relocate_streak
        } else {
            1
        };

        let should_commit = streak >= 2
            || (slice_len >= 12 && conf >= FREE_RELOCATE_STRONG_CONFIDENCE)
            || (force_commit && conf >= FREE_RELOCATE_CONFIDENCE + 0.02);
        if !should_commit {
            return None;
        }

        let replay = recent_tokens.get(replay_idx..).unwrap_or(&[]);
        if let Some(ff) = self.free_follow.as_mut() {
            ff.relocate_candidate = None;
            ff.relocate_streak = 0;
            ff.pending_basmala_tokens.clear();
            ff.recent_tokens = replay.to_vec();
        }
        let mut diff =
            self.lock_onto_ayah(dest_ayah, start_word, replay, hide_text, enable_second_look);
        diff.restarted_at = Some(0);
        Some(diff)
    }

    /// Archives all settled/attempted words, mistakes, dismissed entries, peeks, active marks, and
    /// monotonic `revealed_through` from the current `self.session` into `self.take_archive`
    /// before switching segments (mid-take Basmala, Surah relocation, or window continuation).
    fn archive_current_session(&mut self) {
        // The session is replaced next, and its log with it.
        self.collect_unreported();
        self.reported_log_len = 0;
        if let Some(r) = self.session.revealed_through() {
            self.take_archive.revealed_through =
                Some(advance_revealed(self.take_archive.revealed_through, r));
        }
        self.take_archive.peeks = self
            .take_archive
            .peeks
            .saturating_add(self.session.peek_count());
        if self.session.is_empty() {
            return;
        }
        for i in 0..self.session.len() {
            let st = self.session.state(i);
            if let Some(status) = self.session.settled_status(i) {
                if !self.take_archive.ayah_order.contains(&(st.surah, st.ayah)) {
                    self.take_archive.ayah_order.push((st.surah, st.ayah));
                }
                self.take_archive
                    .word_outcomes
                    .insert((st.surah, st.ayah, st.word_in_ayah), (status, st.peeked));
            }
        }
        for &entry in self.session.all_log_entries() {
            self.take_archive.upsert_log_entry(entry);
            if entry.dismissed {
                self.take_archive.dismiss_coord(
                    entry.surah,
                    entry.ayah,
                    entry.word_in_ayah,
                    entry.kind == MistakeKind::Added,
                );
            }
        }
        for mark in self.session.active_marks() {
            self.take_archive.upsert_mark(mark);
        }
    }

    fn is_near_free_follow_window_end(&self) -> bool {
        if self.free_follow.is_none() || self.acquire.is_some() {
            return false;
        }
        let n = self.aligner.word_count();
        if n == 0 {
            return false;
        }
        let end_global = self.aligner.first_global() + n as u32;
        if end_global >= self.reference.word_count() as u32 {
            return false;
        }
        let settled = self.aligner.settled();
        let remaining = n.saturating_sub(settled);
        let margin = FREE_FOLLOW_EXTEND_MARGIN_WORDS.min(n / 2).max(1);
        settled > 0 && remaining <= margin
    }

    /// Automatically extends a locked free-recitation follow-along session onto the next Quran
    /// window when `aligner.settled()` nears or reaches the end of the current 60-ayah / 1,500-word
    /// window, archiving prior progress and replaying any pending hypothesis tail so tracking
    /// never freezes across long continuous recitations.
    fn maybe_extend_free_follow_window(&mut self) -> Option<StepDiff> {
        if !self.is_near_free_follow_window_end() {
            return None;
        }
        let n = self.aligner.word_count();
        let first_global = self.aligner.first_global();
        let end_global = first_global + n as u32;
        let settled = self.aligner.settled();
        let remaining = n.saturating_sub(settled);

        // If we still have comfortable runway (> 8 words) and second-look checks are in flight,
        // wait briefly so the judge can finalize them naturally before rolling the window.
        if remaining > 8 && (!self.pending_checks.is_empty() || !self.deferred_checks.is_empty()) {
            return None;
        }

        let (target_ayah, start_word_in_ayah) = if settled < n {
            let wref = self.reference.word_ref(first_global + settled as u32)?;
            if self.first_take_ayah == Some((wref.surah, wref.ayah)) {
                return None;
            }
            ((wref.surah, wref.ayah), wref.word_in_ayah)
        } else {
            let wref = self.reference.word_ref(end_global)?;
            ((wref.surah, wref.ayah), 0)
        };

        // Finalize any still-open judge checks on the outgoing window before archiving so real
        // mistakes near the boundary are preserved (while soft-held suspects release cleanly).
        if !self.deferred_checks.is_empty() || !self.pending_checks.is_empty() {
            let closed = self.fail_open_all_pending();
            self.unreported.extend(closed.new_mistakes);
        }

        let pending_tokens = self.aligner.pending_hyp_tokens();
        let (hide_text, enable_second_look) = self
            .free_follow
            .as_ref()
            .map(|f| (f.hide_text, f.enable_second_look))
            .unwrap_or((self.session.is_hide_text(), false));
        if let Some(ff) = self.free_follow.as_mut() {
            ff.relocate_candidate = None;
            ff.relocate_streak = 0;
        }
        Some(self.lock_onto_ayah(
            target_ayah,
            start_word_in_ayah,
            &pending_tokens,
            hide_text,
            enable_second_look,
        ))
    }

    /// Drops lock cleanly back into `"Finding your place…"` acquiring state after tracking loss
    /// or a mid-take Surah-boundary Basmala.
    ///
    /// After a tracking loss the passage is archived at once, cancelling the untrustworthy
    /// pending suspects from the misfit window
    /// (`RecitationTrackingService.ts::dropWhatTheReaderLeftBehind`). After a basmala it stays in
    /// place until the next lock, so that its checks can still be answered.
    fn drop_lock_to_acquire(&mut self, basmala_start: Option<usize>) -> StepDiff {
        let saw_basmala = basmala_start.is_some();
        let (hide_text, enable_second_look, mut seed_tokens) =
            if let Some(ff) = self.free_follow.as_mut() {
                ff.relocate_candidate = None;
                ff.relocate_streak = 0;
                ff.pending_basmala_tokens.clear();
                let seed = if let Some(start) = basmala_start {
                    let slice_start = start.min(ff.recent_tokens.len());
                    let basmala_toks = ff.recent_tokens[slice_start..].to_vec();
                    ff.recent_tokens.clear();
                    basmala_toks
                } else {
                    let keep = ff.recent_tokens.len().min(24);
                    let start = ff.recent_tokens.len() - keep;
                    ff.recent_tokens[start..].to_vec()
                };
                (ff.hide_text, ff.enable_second_look, seed)
            } else {
                (self.session.is_hide_text(), false, Vec::new())
            };
        seed_tokens.extend(self.istiadha.take());

        if !saw_basmala {
            self.archive_current_session();
            let align_cfg = AlignerConfig {
                check_mistakes: self.check_mistakes,
                hold_for_judge: self.check_mistakes && enable_second_look,
                resolve_on_restart: self.v1_constants.restart.on,
                ..AlignerConfig::default()
            };
            self.aligner = Aligner::new(Arc::clone(&self.reference), 0, 0, align_cfg);
            self.session = HifzSession::new_follow(&self.reference, 0, 0, hide_text);
            self.session
                .set_revealed_through(self.take_archive.revealed_through);
            self.ayah_entered_s.clear();
            self.word_times_s.clear();
            self.timeline_path.clear();
            self.deferred_checks.clear();
            self.pending_checks.clear();
            self.first_take_ayah = None;
        }
        self.acquire = Some(AcquireState {
            buffered_tokens: seed_tokens,
            saw_basmala,
            peeks: Vec::new(),
        });
        // The apps clear the page on this diff and read nothing else in it, so mistakes not yet
        // reported stay for the next one.
        StepDiff {
            word_updates: Vec::new(),
            new_mistakes: Vec::new(),
            judge_requests: Vec::new(),
            restarted_at: None,
            summary: self.summary(),
        }
    }

    fn complete_acquire_lock(
        &mut self,
        locked: (u16, u16),
        start_word_in_ayah: u16,
        replay_start_tok: usize,
    ) -> StepDiff {
        let Some(acq) = self.acquire.take() else {
            return self.noop_step_diff();
        };
        // A passage left at a basmala is still in place: whatever was not answered shows now.
        if !self.session.is_empty() {
            let closed = self.fail_open_all_pending();
            self.unreported.extend(closed.new_mistakes);
        }
        let (hide_text, enable_second_look) = self
            .free_follow
            .as_ref()
            .map(|f| (f.hide_text, f.enable_second_look))
            .unwrap_or((self.session.is_hide_text(), false));
        let replay = if replay_start_tok < acq.buffered_tokens.len() {
            &acq.buffered_tokens[replay_start_tok..]
        } else {
            &[]
        };
        if let Some(ff) = self.free_follow.as_mut() {
            ff.recent_tokens.clear();
            ff.pending_basmala_tokens.clear();
            let keep = replay.len().min(MAX_RECENT_LOCKED_TOKENS);
            ff.recent_tokens
                .extend_from_slice(&replay[replay.len() - keep..]);
            ff.relocate_candidate = None;
            ff.relocate_streak = 0;
        }
        let mut diff = self.lock_onto_ayah(
            locked,
            start_word_in_ayah,
            replay,
            hide_text,
            enable_second_look,
        );
        if !acq.peeks.is_empty() {
            for &(after, through) in &acq.peeks {
                self.session.mark_peeked(after, through);
            }
            diff.word_updates = self.session.snapshot();
            diff.summary = self.summary();
        }
        diff
    }

    fn lock_onto_ayah(
        &mut self,
        locked: (u16, u16),
        start_word_in_ayah: u16,
        replay: &[DecodedToken],
        hide_text: bool,
        enable_second_look: bool,
    ) -> StepDiff {
        let Some(start_ayah_idx) = self.reference.ayah_index(locked.0, locked.1) else {
            return self.noop_step_diff();
        };
        let total_ayahs = self.reference.ayah_count();
        let mut end_ayah_idx = start_ayah_idx;
        let mut word_total = 0usize;
        for idx in start_ayah_idx..total_ayahs.min(start_ayah_idx + FREE_FOLLOW_MAX_AYAT) {
            if let Some((_, _, _, wc)) = self.reference.ayah_meta(idx) {
                let count = idx - start_ayah_idx + 1;
                if count > FREE_FOLLOW_MIN_AYAT
                    && word_total + usize::from(wc) > FREE_FOLLOW_MAX_WORDS
                {
                    break;
                }
                word_total += usize::from(wc);
                end_ayah_idx = idx;
            }
        }
        let end_ayah = self
            .reference
            .ayah_meta(end_ayah_idx)
            .map(|(s, a, _, _)| (s, a))
            .unwrap_or(locked);
        let Some((first, end)) = self.reference.passage_range(locked, end_ayah) else {
            return self.noop_step_diff();
        };

        self.archive_current_session();

        let align_cfg = AlignerConfig {
            check_mistakes: self.check_mistakes,
            hold_for_judge: self.check_mistakes && enable_second_look,
            resolve_on_restart: self.v1_constants.restart.on,
            ..AlignerConfig::default()
        };
        self.aligner = Aligner::new(Arc::clone(&self.reference), first, end, align_cfg);
        self.session = HifzSession::new_follow(&self.reference, first, end, hide_text);
        if start_word_in_ayah > 0 {
            let anchor = usize::from(start_word_in_ayah);
            self.aligner.anchor_settled_at(anchor);
            self.session.anchor_at(anchor);
        }
        self.session
            .set_revealed_through(self.take_archive.revealed_through);
        // A dismissal holds for the whole take.
        for e in self.take_archive.mistake_log.iter().filter(|e| e.dismissed) {
            if let Some((ayah_start, _)) = self.reference.ayah_word_range(e.surah, e.ayah) {
                let global = ayah_start + u32::from(e.word_in_ayah);
                if (first..end).contains(&global) {
                    self.session
                        .seed_dismissed(global - first, e.kind == MistakeKind::Added);
                }
            }
        }
        self.ayah_entered_s.clear();
        self.word_times_s.clear();
        self.timeline_path.clear();
        self.deferred_checks.clear();
        self.pending_checks.clear();
        self.first_take_ayah = Some(locked);

        // Replay the buffered tokens cleanly so opening words turn `Revealed`, `revealed_through`
        // advances, and `word_frames` records true timestamps!
        self.ev_scratch.clear();
        if !replay.is_empty() {
            self.aligner.push_tokens(replay, &mut self.ev_scratch);
        }
        let mut diff = self.apply_events();
        // Deliver the FULL locked passage snapshot so UI replaces any open-page or prior-surah words cleanly.
        diff.word_updates = self.session.snapshot();
        diff
    }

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

    fn record_timeline_events(&mut self, now_ms: u64) {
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

    /// Applies the scratch events without waking the judge for deferred checks: clients read new
    /// judge requests from audio steps only, not from the answer to a check.
    fn apply_answer_events(&mut self) -> StepDiff {
        self.apply_events_inner(None)
    }

    fn apply_events(&mut self) -> StepDiff {
        self.apply_events_inner(Some(false))
    }

    /// `promote` wakes the judge for deferred checks that are ready, or for all when `Some(true)`.
    fn apply_events_inner(&mut self, promote: Option<bool>) -> StepDiff {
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
    fn correct_reread_marks(&mut self) {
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

    fn enqueue_suspects_from_events(&mut self) {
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

        let written = self.frontend.ring.written() as usize;
        let audio_s = written as f64 / SAMPLE_RATE as f64;
        let judge_now_ms = self.judge_clock_ms();

        for (m, kind) in work_items {
            let is_added = kind.is_added();
            if self
                .deferred_checks
                .iter()
                .any(|d| d.event.index == m.index && d.kind.is_added() == is_added)
            {
                continue;
            }
            let global = self.aligner.first_global() + m.index;
            let at = self.reference.word_ref(global).map(|w| WordPlace {
                surah: w.surah,
                ayah: w.ayah,
                word: w.word_in_ayah,
            });
            let t_from_frames = self.frontend.ctc_frame_to_s(m.end_frame.saturating_add(1));
            // In real live streaming (`t_from_frames <= audio_s` and PCM has been pushed), wait
            // `holdSeconds` (or `skipped.afterSeconds` for skipped passages) before slicing so the
            // judge sees trailing context after the word (`v1/session.ts:220-225`). When synthetic
            // tests pump CTC frames ahead of PCM (`t_from_frames > audio_s` or `written == 0`),
            // slice immediately (`ready_at_sample = 0`).
            let ready_at_sample = if written == 0 || t_from_frames > audio_s + 0.05 {
                0
            } else {
                let target_s = match &kind {
                    PendingCheckKind::SkippedPassage { .. } => {
                        let base_t = at
                            .and_then(|p| self.previous_place(p))
                            .and_then(|prev| {
                                self.word_times_s
                                    .get(&(prev.surah, prev.ayah, prev.word))
                                    .map(|&(_, to_s)| to_s)
                            })
                            .unwrap_or(t_from_frames);
                        (base_t + self.v1_constants.skipped.after_seconds).min(audio_s + 2.0)
                    }
                    PendingCheckKind::Word(_) | PendingCheckKind::Added => {
                        let base_t = at
                            .map(|p| self.mark_time_s(p, t_from_frames))
                            .unwrap_or(t_from_frames)
                            .min(audio_s);
                        base_t + self.follower_constants.second_judge.hold_seconds
                    }
                };
                (target_s * SAMPLE_RATE as f64).round().max(0.0) as usize
            };
            let wait_past_word0 = written > 0
                && t_from_frames <= audio_s + 0.05
                && !is_added
                && at.is_some_and(|p| self.may_open_with_basmala(p.surah, p.ayah, p.word));

            self.deferred_checks.push(DeferredJudgeCheck {
                event: m,
                kind,
                ready_at_sample,
                wait_past_word0,
                created_at_ms: judge_now_ms,
            });
        }
    }

    fn promote_deferred_judge_checks(
        &mut self,
        word_updates: &mut Vec<WordState>,
        out: &mut Vec<JudgeRequest>,
        force_now: bool,
    ) {
        if !self.check_mistakes || self.deferred_checks.is_empty() {
            return;
        }
        let written = self.frontend.ring.written() as usize;
        let oldest = self.frontend.ring.oldest() as usize;
        let audio_s = written as f64 / SAMPLE_RATE as f64;
        let audio_now_ms = self.audio_clock_ms();
        let judge_now_ms = self.judge_clock_ms();
        let first_word_wait_ms =
            (self.v1_constants.first_word.wait_seconds * 1000.0).round() as u64;
        let cursor = self.aligner.cursor();
        // A held word stays `Current`, so the cursor alone does not show that later words were read.
        let last_heard = (0..self.aligner.word_count())
            .rev()
            .find(|&w| self.aligner.status(w) == WordStatus::Revealed)
            .unwrap_or(0);

        let mut ready_items: Vec<(MistakeEvent, PendingCheckKind)> = Vec::new();
        let mut i = 0;
        while i < self.deferred_checks.len() {
            let d = &self.deferred_checks[i];
            let audio_ready = force_now || written == 0 || written >= d.ready_at_sample;
            let basmala_ready = force_now
                || !d.wait_past_word0
                || cursor.max(last_heard) > d.event.index as usize
                || judge_now_ms.saturating_sub(d.created_at_ms) >= first_word_wait_ms;
            if audio_ready && basmala_ready {
                let item = self.deferred_checks.remove(i);
                ready_items.push((item.event, item.kind));
            } else {
                i += 1;
            }
        }
        if ready_items.is_empty() {
            return;
        }

        // Hard suspects take the queue's places before borderline ones.
        ready_items.sort_by_key(|(m, kind)| self.is_borderline_check(m.index, kind));

        let mut immediate_fail_open: Vec<(u32, PendingCheckKind)> = Vec::new();
        let mut auto_cancelled_added: Vec<u32> = Vec::new();

        for (m, kind) in ready_items {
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

            // Enforce CHECK_QUEUE_CAP = 4: a waiting borderline check makes way for a hard suspect
            // (`secondLook/checkWord.ts::enqueue`), otherwise overflow fails open immediately. The
            // newest one goes, as the judge may already be working on the oldest.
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
                let make_way = if self.is_borderline_check(m.index, &kind) {
                    None
                } else {
                    self.pending_checks.iter().rposition(|c| {
                        c.pass == JudgePass::FirstPass
                            && self.is_borderline_check(c.word_index, &c.kind)
                    })
                };
                let Some(pos) = make_way else {
                    immediate_fail_open.push((m.index, kind));
                    continue;
                };
                let released = self.pending_checks.remove(pos);
                immediate_fail_open.push((released.word_index, released.kind));
            }

            let t_from_frames = self.frontend.ctc_frame_to_s(m.end_frame.saturating_add(1));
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
                                            self.frontend.ctc_frame_to_s(sf),
                                            self.frontend.ctc_frame_to_s(ef.saturating_add(1)),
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
                            frontend: &self.frontend,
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
                    let start = slice.start.max(oldest);
                    let end = slice.end.min(written);
                    // NOTE: Do NOT expand `start` backward by `first_word.wait_seconds` (8 s):
                    // `judge_word_full` enforces `FIRST_WITHIN_FRAMES = 50` (2.0 s) from `start`
                    // when `left` is empty (`j == 0`), so expanding `start` backward into leading
                    // silence pushed word 0 past frame 50 and caused false confirmations (`checkMark.ts:221`).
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
                if self.is_borderline_check(idx, &kind) {
                    self.judge_stats.cancelled += 1;
                    self.aligner.dismiss_kind(idx, false, &mut fo_events);
                    continue;
                }
                self.judge_stats.failed_open += 1;
                match kind {
                    PendingCheckKind::Word(_) => {
                        self.aligner.confirm_kind(idx, false, &mut fo_events);
                    }
                    PendingCheckKind::Added => {
                        self.aligner.confirm_kind(idx, true, &mut fo_events);
                    }
                    PendingCheckKind::SkippedPassage { word_indices } => {
                        fail_open_skip(&mut self.aligner, &word_indices, &mut fo_events);
                    }
                }
            }
            self.session.apply(&fo_events, audio_now_ms, word_updates);
        }
    }
}

/// A skip nothing verified shows one mark, on its first word, and the other words count as passed
/// (`v1/marks.ts::shownV1` without a `resumedAt`).
fn fail_open_skip(aligner: &mut Aligner, word_indices: &[u32], out: &mut Vec<AlignEvent>) {
    let Some((&first, rest)) = word_indices.split_first() else {
        return;
    };
    aligner.confirm_kind(first, false, out);
    for &idx in rest {
        aligner.dismiss_kind(idx, false, out);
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

    #[test]
    fn free_follow_acquires_fatihah_from_other_page_without_false_mistakes() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));
        // Simulates opening Mushaf on a non-Fatihah page that starts another Surah (`114:1..=114:3`)
        // and reciting Al-Fatihah (`1:1` + `1:2`) instead — must emit ZERO mistakes on `114:1` and
        // seamlessly lock onto `(1, 1)`!
        let mut pipe = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::clone(&id_idx),
            Some((114, 1)),
            vec![(114, 1), (114, 2), (114, 3)],
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        assert!(!pipe.is_locked());
        assert_eq!(pipe.current_verse_location(), None);
        assert!(pipe.active_marks().is_empty());

        let (s1, e2) = ref_idx.passage_range((1, 1), (1, 2)).expect("1:1..1:2");
        let phonemes: Vec<u8> = (s1..e2)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        let logits = ctc_logits_for(&phonemes);
        for chunk in logits.chunks(VOCAB_SIZE * 8) {
            let diff = pipe.push_ctc_logits(chunk);
            assert!(
                diff.new_mistakes.is_empty(),
                "must NEVER emit false mistakes on open page while acquiring or locking: {:?}",
                diff.new_mistakes
            );
        }
        assert!(pipe.is_locked(), "must lock onto Al-Fatihah 1:1");
        assert_eq!(pipe.locked_ayah(), Some((1, 1)));
        assert_eq!(pipe.current_verse_location().map(|(s, _, _)| s), Some(1));
        let fin = pipe.finish();
        assert_eq!(fin.summary.wrong, 0);
        assert_eq!(fin.summary.skipped, 0);
        assert!(pipe.active_marks().is_empty());
        assert_eq!(pipe.snapshot()[0].surah, 1);
        assert_eq!(pipe.snapshot()[0].ayah, 1);
        assert_eq!(pipe.snapshot()[0].status, WordStatus::Revealed);
    }

    #[test]
    fn free_follow_basmala_plus_breath_pause_never_false_locks_fatihah() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));

        let (b0, b1) = ref_idx.ayah_word_range(1, 1).expect("1:1");
        let basmala_ph: Vec<u8> = (b0..b1)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();

        // Case A: Opened on a mid-Surah page (NO surah start on page: `2:3..2:5`), reader says
        // Basmala (`1:1`), pauses 1.5s for breath, and then starts `112:1` (Al-Ikhlas).
        // MUST NOT false-lock onto Al-Fatihah `(1, 1)` during or after the breath pause, and MUST
        // lock cleanly onto `(112, 1)` with ZERO mistakes once `112:1` is spoken!
        let mut pipe_other = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::clone(&id_idx),
            Some((2, 3)),
            vec![(2, 3), (2, 4), (2, 5)],
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        let _ = pipe_other.push_pcm(&voiced_pcm(1.0));
        for chunk in ctc_logits_for(&basmala_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe_other.push_ctc_logits(chunk);
        }
        assert!(
            !pipe_other.is_locked(),
            "bare Basmala alone must NEVER prematurely lock Al-Fatihah"
        );
        let pause_step = pipe_other.push_pcm(&vec![0i16; (SAMPLE_RATE as f32 * 1.6) as usize]);
        assert!(
            !pipe_other.is_locked(),
            "breath pause after Basmala must NEVER false-lock Al-Fatihah"
        );
        assert!(pause_step.word_updates.is_empty());
        assert!(pipe_other.active_marks().is_empty());

        let (i0, i1) = ref_idx.ayah_word_range(112, 1).expect("112:1");
        let ikhlas_ph: Vec<u8> = (i0..i1)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&ikhlas_ph).chunks(VOCAB_SIZE * 8) {
            let diff = pipe_other.push_ctc_logits(chunk);
            assert!(diff.new_mistakes.is_empty(), "{:?}", diff.new_mistakes);
        }
        assert!(
            pipe_other.is_locked(),
            "must lock onto 112:1 after Basmala + pause"
        );
        assert_eq!(pipe_other.locked_ayah(), Some((112, 1)));
        let fin_other = pipe_other.finish();
        assert_eq!(fin_other.summary.wrong, 0);
        assert_eq!(fin_other.summary.skipped, 0);

        // Case B: Opened on page with Surah start `114:1`, reader says Basmala (`1:1`) and
        // immediately continues into `114:1` -> locks onto `(114, 1)` (NOT Page 1!) with 0 mistakes!
        let mut pipe_surah = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::clone(&id_idx),
            Some((114, 1)),
            vec![(114, 1), (114, 2)],
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        let (n0, n1) = ref_idx.ayah_word_range(114, 1).expect("114:1");
        let mut combined = basmala_ph.clone();
        for g in n0..n1 {
            combined.extend_from_slice(ref_idx.primary_form(g));
        }
        for chunk in ctc_logits_for(&combined).chunks(VOCAB_SIZE * 8) {
            let _ = pipe_surah.push_ctc_logits(chunk);
        }
        assert!(pipe_surah.is_locked());
        assert_eq!(
            pipe_surah.locked_ayah(),
            Some((114, 1)),
            "Basmala followed immediately by open-page Surah opening must lock onto 114:1"
        );
        let fin = pipe_surah.finish();
        assert_eq!(fin.summary.wrong, 0);
        assert_eq!(fin.summary.skipped, 0);

        // Case C: Opened on a non-Fatihah page, reader says Basmala + breath pause + Al-Fatihah
        // `1:2` -> locks onto `(1, 1)` with BOTH `1:1` and `1:2` revealed and 0 mistakes!
        let mut pipe_fatihah = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::clone(&id_idx),
            Some((2, 3)),
            vec![(2, 3), (2, 4)],
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        let _ = pipe_fatihah.push_pcm(&voiced_pcm(1.0));
        for chunk in ctc_logits_for(&basmala_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe_fatihah.push_ctc_logits(chunk);
        }
        let _ = pipe_fatihah.push_pcm(&vec![0i16; (SAMPLE_RATE as f32 * 1.2) as usize]);
        assert!(!pipe_fatihah.is_locked());
        let (f20, f21) = ref_idx.ayah_word_range(1, 2).expect("1:2");
        let fatihah2_ph: Vec<u8> = (f20..f21)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&fatihah2_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe_fatihah.push_ctc_logits(chunk);
        }
        assert!(pipe_fatihah.is_locked());
        assert_eq!(pipe_fatihah.locked_ayah(), Some((1, 1)));
        let fin_f = pipe_fatihah.finish();
        assert_eq!(fin_f.summary.wrong, 0);
        assert_eq!(fin_f.summary.skipped, 0);
        assert_eq!(pipe_fatihah.snapshot()[0].status, WordStatus::Revealed);
    }

    #[test]
    fn free_follow_locked_on_fatihah_relocates_to_different_surah_with_zero_false_mistakes() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));

        // 1. Lock genuinely onto Al-Fatihah (`1:1` + `1:2`), then jump forward across Surahs
        //    to `112:1` + `112:2` (even when `112:1` sits in the forward passage of `ref-mini`):
        //    MUST land on Surah 112 with ZERO false mistakes!
        let mut pipe = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::clone(&id_idx),
            Some((1, 1)),
            vec![(1, 1), (1, 2), (1, 3)],
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        let (f0, f2) = ref_idx.passage_range((1, 1), (1, 2)).expect("1:1..1:2");
        let fatihah_ph: Vec<u8> = (f0..f2)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&fatihah_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe.push_ctc_logits(chunk);
        }
        assert!(pipe.is_locked());
        assert_eq!(pipe.locked_ayah(), Some((1, 1)));

        let (i0, i2) = ref_idx
            .passage_range((112, 1), (112, 2))
            .expect("112:1..112:2");
        let ikhlas_ph: Vec<u8> = (i0..i2)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&ikhlas_ph).chunks(VOCAB_SIZE * 8) {
            let diff = pipe.push_ctc_logits(chunk);
            assert!(
                diff.new_mistakes.is_empty(),
                "jumping to another Surah must NEVER emit false mistakes on old Surah: {:?}",
                diff.new_mistakes
            );
        }
        assert!(pipe.is_locked());
        assert_eq!(pipe.current_verse_location().map(|(s, _, _)| s), Some(112));
        let fin = pipe.finish();
        assert_eq!(fin.summary.wrong, 0);
        assert_eq!(fin.summary.skipped, 0);
        assert!(pipe.active_marks().is_empty());

        // 2. Lock onto Surah 114 (`114:1` + `114:2`, at the end of `ref-mini` so `112:1` is
        //    OUTSIDE the locked passage!), then recite `112:1` + `112:2` -> exercises whole-Quran
        //    `try_relocate_locked` directly with ZERO false mistakes!
        let mut pipe_reloc = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::clone(&id_idx),
            Some((114, 1)),
            vec![(114, 1), (114, 2)],
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        let (n0, n2) = ref_idx
            .passage_range((114, 1), (114, 2))
            .expect("114:1..114:2");
        let nas12_ph: Vec<u8> = (n0..n2)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&nas12_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe_reloc.push_ctc_logits(chunk);
        }
        assert_eq!(pipe_reloc.locked_ayah(), Some((114, 1)));
        for chunk in ctc_logits_for(&ikhlas_ph).chunks(VOCAB_SIZE * 8) {
            let diff = pipe_reloc.push_ctc_logits(chunk);
            assert!(
                diff.new_mistakes.is_empty(),
                "out-of-passage relocation must NEVER emit false mistakes: {:?}",
                diff.new_mistakes
            );
        }
        assert!(pipe_reloc.is_locked());
        assert_eq!(
            pipe_reloc.locked_ayah(),
            Some((112, 1)),
            "must relocate out-of-passage from 114:1 onto 112:1"
        );
        assert_eq!(
            pipe_reloc.current_verse_location().map(|(s, _, _)| s),
            Some(112)
        );
        let fin_reloc = pipe_reloc.finish();
        assert_eq!(fin_reloc.summary.wrong, 0);
        assert_eq!(fin_reloc.summary.skipped, 0);
        assert!(pipe_reloc.active_marks().is_empty());

        // 3. Also verify mid-take Basmala while locked drops lock cleanly and locks next Surah!
        let mut pipe_b = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::clone(&id_idx),
            Some((1, 1)),
            vec![(1, 1), (1, 2)],
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        for chunk in ctc_logits_for(&fatihah_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe_b.push_ctc_logits(chunk);
        }
        assert_eq!(pipe_b.locked_ayah(), Some((1, 1)));
        let (b0, b1) = ref_idx.ayah_word_range(1, 1).expect("1:1");
        let basmala_ph: Vec<u8> = (b0..b1)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&basmala_ph).chunks(VOCAB_SIZE * 8) {
            let diff = pipe_b.push_ctc_logits(chunk);
            assert!(diff.new_mistakes.is_empty(), "{:?}", diff.new_mistakes);
        }
        assert!(
            !pipe_b.is_locked(),
            "mid-take Basmala when local fit is poor must drop lock to re-acquire next Surah"
        );
        let (n0, n1) = ref_idx.ayah_word_range(114, 1).expect("114:1");
        let nas_ph: Vec<u8> = (n0..n1)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&nas_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe_b.push_ctc_logits(chunk);
        }
        assert!(pipe_b.is_locked());
        assert_eq!(pipe_b.locked_ayah(), Some((114, 1)));
        assert_eq!(pipe_b.finish().summary.wrong, 0);
    }

    #[test]
    fn free_follow_full_quran_ali_imran_basmala_saffat_user_scenario() {
        let ref_v3_path = std::env::var("BAYAAN_TILAWA_REF_V3_PATH")
            .ok()
            .filter(|v| !v.is_empty())
            .map(std::path::PathBuf::from)
            .or_else(|| {
                std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                    .parent()
                    .and_then(|p| p.parent())
                    .and_then(|p| p.parent())
                    .map(|p| p.join("Bayaan/node_modules/@tilawa/core-v1/assets/ref-v3.json"))
            });
        let Some(ref_v3_path) = ref_v3_path.filter(|p| p.is_file()) else {
            return;
        };
        let bytes = std::fs::read(&ref_v3_path).expect("read full ref-v3.json");
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(&bytes).expect("parse ref-v3"));
        let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));

        // Exact user scenario: open on mid-Ali Imran (Page 63: 3:101..3:108, NO surah start),
        // say Basmala (`1:1`), pause 1.5s for breath, then recite As-Saffat `37:1` + `37:2`!
        let mut pipe = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::clone(&id_idx),
            Some((3, 101)),
            (101..=108).map(|a| (3, a)).collect(),
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        let _ = pipe.push_pcm(&voiced_pcm(1.0));
        let (b0, b1) = ref_idx.ayah_word_range(1, 1).expect("1:1");
        let basmala_ph: Vec<u8> = (b0..b1)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&basmala_ph).chunks(VOCAB_SIZE * 8) {
            let diff = pipe.push_ctc_logits(chunk);
            assert!(diff.new_mistakes.is_empty());
        }
        assert!(
            !pipe.is_locked(),
            "Basmala on Ali Imran page must NOT false-lock onto Al-Fatihah"
        );
        let _ = pipe.push_pcm(&vec![0i16; (SAMPLE_RATE as f32 * 1.5) as usize]);
        assert!(
            !pipe.is_locked(),
            "breath pause after Basmala on Ali Imran page must NOT false-lock onto Al-Fatihah"
        );

        let (s0, s2) = ref_idx.passage_range((37, 1), (37, 2)).expect("37:1..37:2");
        let saffat_ph: Vec<u8> = (s0..s2)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&saffat_ph).chunks(VOCAB_SIZE * 8) {
            let diff = pipe.push_ctc_logits(chunk);
            assert!(
                diff.new_mistakes.is_empty(),
                "reciting As-Saffat after Basmala must have 0 mistakes: {:?}",
                diff.new_mistakes
            );
        }
        assert!(pipe.is_locked(), "must lock onto As-Saffat 37:1");
        assert_eq!(pipe.locked_ayah(), Some((37, 1)));
        assert_eq!(pipe.current_verse_location().map(|(s, _, _)| s), Some(37));
        let fin = pipe.finish();
        assert_eq!(fin.summary.wrong, 0);
        assert_eq!(fin.summary.skipped, 0);
        assert!(pipe.active_marks().is_empty());

        // Scenario 2: Already locked onto Al-Fatihah (`1:1` + `1:2`), user pauses then recites
        // As-Saffat `37:1` + `37:2` -> MUST relocate cleanly to `(37, 1)` with ZERO false mistakes!
        let mut pipe2 = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::clone(&id_idx),
            Some((3, 101)),
            (101..=108).map(|a| (3, a)).collect(),
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        let (f0, f2) = ref_idx.passage_range((1, 1), (1, 2)).expect("1:1..1:2");
        let fatihah_ph: Vec<u8> = (f0..f2)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&fatihah_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe2.push_ctc_logits(chunk);
        }
        assert_eq!(pipe2.locked_ayah(), Some((1, 1)));
        for chunk in ctc_logits_for(&saffat_ph).chunks(VOCAB_SIZE * 8) {
            let diff = pipe2.push_ctc_logits(chunk);
            assert!(
                diff.new_mistakes.is_empty(),
                "switching from Fatihah to As-Saffat must NOT mark Fatihah wrong: {:?}",
                diff.new_mistakes
            );
        }
        assert_eq!(pipe2.locked_ayah(), Some((37, 1)));
        assert_eq!(pipe2.current_verse_location().map(|(s, _, _)| s), Some(37));
        let fin2 = pipe2.finish();
        assert_eq!(fin2.summary.wrong, 0);
        assert_eq!(fin2.summary.skipped, 0);
        assert!(pipe2.active_marks().is_empty());

        // Scenario 3: Shared opening `الْحَمْدُ لِلَّهِ` (`1:2`, `6:1`, `18:1`, `34:1`, `35:1`)
        // waits for the disambiguating word and locks accurately onto `6:1` (Al-An'am)!
        let mut pipe3 = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::clone(&id_idx),
            Some((3, 101)),
            (101..=108).map(|a| (3, a)).collect(),
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        let (a6_0, a6_1) = ref_idx.ayah_word_range(6, 1).expect("6:1");
        let anam_opening: Vec<u8> = (a6_0..(a6_0 + 5).min(a6_1))
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        let mut with_basmala = basmala_ph;
        with_basmala.extend_from_slice(&anam_opening);
        for chunk in ctc_logits_for(&with_basmala).chunks(VOCAB_SIZE * 8) {
            let _ = pipe3.push_ctc_logits(chunk);
        }
        assert_eq!(
            pipe3.locked_ayah(),
            Some((6, 1)),
            "Basmala + Al-An'am 6:1 opening must disambiguate from Fatihah 1:2 and lock onto 6:1"
        );
    }

    #[test]
    fn free_follow_mid_page_start_does_not_mark_preceding_ayah_skipped() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));
        // Page has `112:1..=112:4`; user starts reciting at `112:3` -> locks onto `(112, 3)`
        // without marking `112:1` or `112:2` missed!
        let mut pipe = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            id_idx,
            Some((112, 1)),
            vec![(112, 1), (112, 2), (112, 3), (112, 4)],
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        let (s, e) = ref_idx.passage_range((112, 3), (112, 4)).expect("112:3..4");
        let ph: Vec<u8> = (s..e)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe.push_ctc_logits(chunk);
        }
        let fin = pipe.finish();
        assert_eq!(pipe.locked_ayah(), Some((112, 3)));
        assert_eq!(fin.summary.wrong, 0);
        assert_eq!(fin.summary.skipped, 0);
    }

    #[test]
    fn single_consonant_defect_wakes_second_look_and_forward_skip_is_not_swallowed() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));

        // 1. Single-consonant substitution on a longer word (`العالمين`, word 7) MUST wake the
        //    second-look judge even though `frac >= 0.72` (previously rubber-stamped at 0.60!).
        let mut pipe = HifzPipeline::new_with_assets(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 3),
            PipelineConfig {
                mode: HifzMode::HideAll,
                check_mistakes: true,
                enable_second_look: true,
                hint_after_ms: 4_000,
            },
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        )
        .expect("pipe");
        let _ = pipe.push_pcm(&voiced_pcm(4.0));
        let mut ph = Vec::new();
        for g in 0..10u32 {
            let mut form = ref_idx.primary_form(g).to_vec();
            if g == 7 {
                // Swap a consonant inside `العالمين` (e.g. `م` -> `ق`) so only 1 consonant differs!
                let qaf = crate::tokens::id_of('ق').expect("ق");
                if let Some(slot) = form
                    .iter_mut()
                    .find(|&&mut p| !crate::tokens::is_vowel(p) && p != qaf)
                {
                    *slot = qaf;
                }
            }
            ph.extend_from_slice(&form);
        }
        let mut reqs = Vec::new();
        for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
            reqs.extend(pipe.push_ctc_logits(chunk).judge_requests);
        }
        reqs.extend(pipe.finish().judge_requests);
        assert!(
            reqs.iter().any(|r| r.word_index == 7 && !r.is_added),
            "single-consonant mistake on long word 7 must wake secondLook judge, got: {:?}",
            reqs.iter()
                .map(|r| (r.word_index, r.is_added))
                .collect::<Vec<_>>()
        );

        // 2. Multi-word forward skip (`<= 3` whole ayahs: skip words 2..5 = 3 words) MUST NOT be
        //    silently swallowed by `try_resync` — skipped words MUST be marked `Skipped`!
        let mut skip_pipe = HifzPipeline::new(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 5),
            PipelineConfig {
                mode: HifzMode::HideAll,
                check_mistakes: true,
                enable_second_look: false,
                hint_after_ms: 4_000,
            },
        )
        .expect("skip pipe");
        let mut skip_ph = Vec::new();
        for g in [0u32, 1, 5, 6, 7, 8, 9, 10, 11, 12] {
            skip_ph.extend_from_slice(ref_idx.primary_form(g));
        }
        for chunk in ctc_logits_for(&skip_ph).chunks(VOCAB_SIZE * 8) {
            let _ = skip_pipe.push_ctc_logits(chunk);
        }
        let skip_fin = skip_pipe.finish();
        assert!(
            skip_fin.summary.skipped >= 3,
            "3-word skip (words 2..5) must be reported as skipped (not erased by resync), got {:?}",
            skip_fin.summary
        );
    }

    #[test]
    fn audio_frontend_preserves_ring_sample_timestamps_across_leading_silence_and_vad_pause() {
        let mut fe = AudioFrontend::new();
        // 2.0 seconds of leading digital silence before speech starts (32,000 samples).
        let _ = fe.push_pcm(&vec![0i16; SAMPLE_RATE * 2]);
        assert_eq!(fe.ring.written(), (SAMPLE_RATE * 2) as u64);

        // 1.0 second of speech -> should emit windows whose ring start is ~1.8s (2.0s - 0.2s preroll),
        // NOT 0.0s!
        let step1 = fe.push_pcm(&voiced_pcm(1.0));
        assert!(step1.window_count >= 2);
        let first_s = fe.ctc_frame_to_s(0);
        assert!(
            (1.6..=2.2).contains(&first_s),
            "first CTC frame after 2.0s silence must map to ~1.8s in ring, got {first_s:.3}s"
        );

        // 2.0 seconds of silence (triggers VAD pause at 1.6s), then another 1.0s of speech at ~5.0s!
        let pause_step = fe.push_pcm(&vec![0i16; SAMPLE_RATE * 2]);
        assert!(pause_step.triggered_pause);
        let ctc_before_second = (fe.windows_emitted * 8) as u32;
        let step2 = fe.push_pcm(&voiced_pcm(1.0));
        assert!(step2.window_count >= 2);
        let resumed_s = fe.ctc_frame_to_s(ctc_before_second);
        assert!(
            (4.6..=5.2).contains(&resumed_s),
            "resumed CTC frame after 2.0s VAD pause must map to ~4.8s in ring, got {resumed_s:.3}s"
        );
    }

    #[test]
    fn deferred_second_look_checks_are_not_failed_open_at_2s_timeout_and_promote_to_judge() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("load"));
        let mut pipe = HifzPipeline::new(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 5),
            PipelineConfig {
                mode: HifzMode::HideAll,
                check_mistakes: true,
                enable_second_look: true,
                hint_after_ms: 4_000,
            },
        )
        .expect("pipe");

        // Feed 4s of audio so the ring has valid audio and external clock starts at 1_000 ms.
        let _ = pipe.push_pcm_at(&voiced_pcm(4.0), 1_000);

        // Leave out words 2 and 3: a skipped passage waits `skipped.after_seconds` (4 s) of audio
        // in `deferred_checks` before waking `quran-asr-small`.
        let mut ph = Vec::new();
        for g in [0u32, 1, 4, 5, 6, 7] {
            ph.extend_from_slice(ref_idx.primary_form(g));
        }
        let mut emitted = Vec::new();
        for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
            let d = pipe.push_ctc_logits_at(chunk, 1_500);
            emitted.extend(d.judge_requests);
        }

        assert!(emitted.is_empty(), "the skip check must still be deferred");
        assert!(!pipe.deferred_checks.is_empty());

        // At +2.5s (past `CHECK_TIMEOUT_MS = 2000`, before the skipped passage's own wait ends),
        // `expire_timed_out_checks` MUST NOT fail-open a `deferred_check` into a confirmed mistake!
        let early = pipe.expire_timed_out_checks(4_000);
        assert!(
            early.new_mistakes.is_empty(),
            "deferred check must NEVER fail-open at 2s CHECK_TIMEOUT_MS: {:?}",
            early.new_mistakes
        );
        assert_eq!(
            pipe.judge_stats().failed_open,
            0,
            "deferred check must not increment failed_open before judge even runs"
        );

        // Once the full wait budget (4s + 1.5s) elapses, `expire_timed_out_checks` promotes it
        // into a real `JudgeRequest` instead of blindly marking it red!
        let late = pipe.expire_timed_out_checks(15_000);
        emitted.extend(late.judge_requests);
        assert!(
            !emitted.is_empty(),
            "overdue deferred check must promote to a real JudgeRequest for quran-asr-small"
        );
        assert_eq!(
            pipe.judge_stats().failed_open,
            0,
            "promoted deferred check must still wait for quran-asr-small rather than failing open"
        );
    }

    /// Helper building a valid `ref-v3.json` corpus with `num_ayahs` distinct ayahs of
    /// `words_per_ayah` phonetically distinct words each (for D3-11 window rollover tests).
    fn synthetic_long_corpus_json(surah: u16, num_ayahs: u16, words_per_ayah: usize) -> Vec<u8> {
        const CONS: [char; 12] = ['ب', 'ج', 'د', 'ر', 'ف', 'ل', 'م', 'ن', 'و', 'ي', 'ح', 'ك'];
        const VOWS: [char; 3] = ['a', 'i', 'u'];
        let mut ayahs_json = Vec::with_capacity(usize::from(num_ayahs));
        for a in 1..=num_ayahs {
            let mut w_list = Vec::with_capacity(words_per_ayah);
            let mut p_parts = Vec::with_capacity(words_per_ayah);
            let mut offsets = Vec::with_capacity(words_per_ayah);
            let mut cursor = 0usize;
            for w in 0..words_per_ayah {
                let code = usize::from(a) * 131 + w * 17 + 5;
                let c0 = CONS[code % CONS.len()];
                let c1 = CONS[(code / 12 + 3) % CONS.len()];
                let c2 = CONS[(code / 144 + 7) % CONS.len()];
                let v0 = VOWS[w % VOWS.len()];
                let v1 = VOWS[(usize::from(a) + w) % VOWS.len()];
                let v2 = VOWS[(usize::from(a) + 2) % VOWS.len()];
                let ph = format!("{c0}{v0}{c1}{v1}{c2}{v2}");
                let ar = format!("{c0}{c1}{c2}");
                offsets.push(cursor);
                cursor += ph.chars().count() + 1;
                w_list.push(format!("\"{ar}\""));
                p_parts.push(ph);
            }
            let p_joined = p_parts.join("|");
            let o_joined = offsets
                .iter()
                .map(usize::to_string)
                .collect::<Vec<_>>()
                .join(",");
            ayahs_json.push(format!(
                r#"{{"s":{surah},"a":{a},"w":[{}],"p":"{p_joined}","o":[{o_joined}]}}"#,
                w_list.join(",")
            ));
        }
        format!(
            r#"{{"version":"ref-v3","inventory":{{"id":"tilawa-atomic-v3","size":38,"compact_tokens":"|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"}},"ayahs":[{}]}}"#,
            ayahs_json.join(",")
        )
        .into_bytes()
    }

    #[test]
    fn d3_10_mid_ayah_free_lock_advances_cursor_and_verse_location_across_ayahs() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));
        // `2:4` has 12 words in `MINI`. Start reciting MID-AYAH at word 4 (`إِلَيْكَ`..end of `2:4`),
        // then continue into `2:5`. Before fixing D3-10, `session.status[0]` stayed `Current`
        // forever so `session.cursor()` and `current_verse_location()` froze at `(2, 4, 0)`!
        let mut pipe = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            id_idx,
            Some((2, 3)),
            vec![(2, 3), (2, 4), (2, 5)],
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );

        let (a4_start, a4_end) = ref_idx.ayah_word_range(2, 4).expect("2:4");
        assert!(a4_end - a4_start >= 10);
        let mid_start = a4_start + 4;
        let mid_ph: Vec<u8> = (mid_start..a4_end)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&mid_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe.push_ctc_logits(chunk);
        }
        assert!(pipe.is_locked(), "must lock mid-ayah on 2:4");
        assert_eq!(pipe.locked_ayah(), Some((2, 4)));
        let loc_after_a4 = pipe
            .current_verse_location()
            .expect("locked verse location");
        assert!(
            loc_after_a4 != (2, 4, 0),
            "mid-ayah lock MUST NOT freeze current_verse_location at word 0; got {loc_after_a4:?}"
        );
        // Word 0 of 2:4 must remain Pending (neither Current nor Skipped).
        assert_eq!(pipe.snapshot()[0].status, WordStatus::Pending);

        // Continue into first half of 2:5 -> `current_verse_location()` must advance into 2:5!
        let (a5_start, a5_end) = ref_idx.ayah_word_range(2, 5).expect("2:5");
        let a5_mid = (a5_start + 4).min(a5_end);
        let a5_first_half: Vec<u8> = (a5_start..a5_mid)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&a5_first_half).chunks(VOCAB_SIZE * 8) {
            let _ = pipe.push_ctc_logits(chunk);
        }
        let loc_in_a5 = pipe
            .current_verse_location()
            .expect("verse location in 2:5");
        assert_eq!(
            (loc_in_a5.0, loc_in_a5.1),
            (2, 5),
            "cursor must advance across ayah boundary from mid-ayah 2:4 into 2:5, got {loc_in_a5:?}"
        );
        // Finish rest of 2:5 -> cursor advances smoothly through end of 2:5 / into next ayah.
        let a5_second_half: Vec<u8> = (a5_mid..a5_end)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&a5_second_half).chunks(VOCAB_SIZE * 8) {
            let _ = pipe.push_ctc_logits(chunk);
        }
        let loc_after_a5 = pipe
            .current_verse_location()
            .expect("verse location after 2:5");
        assert!(
            loc_after_a5 > loc_in_a5,
            "cursor must keep advancing past mid-2:5 ({loc_in_a5:?}), got {loc_after_a5:?}"
        );
        let fin = pipe.finish();
        assert_eq!(fin.summary.wrong, 0);
        assert_eq!(fin.summary.skipped, 0);
    }

    #[test]
    fn d3_11_free_follow_continues_past_60_ayah_and_1500_word_window_caps() {
        // 1. 72 ayahs * 4 words = 288 words -> exceeds `FREE_FOLLOW_MAX_AYAT = 60`!
        let bytes_ayah_cap = synthetic_long_corpus_json(2, 72, 4);
        let ref_60 = Arc::new(ReferenceIndex::from_json_bytes(&bytes_ayah_cap).expect("ref 72"));
        let id_60 = Arc::new(IdentifyIndex::build(&ref_60));
        let mut pipe = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_60),
            id_60,
            Some((2, 1)),
            vec![(2, 1), (2, 2)],
            true,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );

        let mut saw_initial_60_cap = false;
        let mut saw_rolled_window = false;
        for a in 1..=72u16 {
            let (s, e) = ref_60.ayah_word_range(2, a).expect("ayah range");
            let ph: Vec<u8> = (s..e)
                .flat_map(|g| ref_60.primary_form(g).iter().copied())
                .collect();
            for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
                let _ = pipe.push_ctc_logits(chunk);
            }
            if pipe.is_locked() {
                let snap = pipe.snapshot();
                if a <= 10 && snap.last().is_some_and(|w| w.ayah == 60) {
                    saw_initial_60_cap = true;
                }
                if snap.last().is_some_and(|w| w.ayah > 60) {
                    saw_rolled_window = true;
                }
            }
        }
        assert!(
            saw_initial_60_cap,
            "initial free-follow window should start capped at 60 ayahs"
        );
        assert!(
            saw_rolled_window,
            "free-follow window MUST automatically extend past ayah 60"
        );
        let loc = pipe.current_verse_location().expect("still locked at end");
        assert!(
            loc.0 == 2 && loc.1 >= 70,
            "tracking must continue through ayah 72 instead of freezing at 60, got {loc:?}"
        );
        let fin = pipe.finish();
        assert_eq!(
            fin.summary.ayahs.len(),
            72,
            "all 72 recited ayahs (pre- and post-rollover) must be preserved"
        );
        assert_eq!(fin.summary.correct, 72 * 4);
        assert_eq!(fin.summary.wrong, 0);
        assert_eq!(fin.summary.skipped, 0);
        assert!(
            pipe.revealed_through()
                .is_some_and(|r| r.surah == 2 && r.ayah == 72),
            "Hide-Text revealed_through must advance continuously to ayah 72, got {:?}",
            pipe.revealed_through()
        );

        // 2. 24 ayahs * 80 words = 1,920 words -> exceeds `FREE_FOLLOW_MAX_WORDS = 1_500`!
        let bytes_word_cap = synthetic_long_corpus_json(3, 24, 80);
        let ref_words =
            Arc::new(ReferenceIndex::from_json_bytes(&bytes_word_cap).expect("ref 1920w"));
        let id_words = Arc::new(IdentifyIndex::build(&ref_words));
        let mut pipe_w = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_words),
            id_words,
            Some((3, 1)),
            vec![(3, 1)],
            false,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        let mut saw_word_cap = false;
        let mut saw_word_roll = false;
        for a in 1..=24u16 {
            let (s, e) = ref_words.ayah_word_range(3, a).expect("ayah range");
            let ph: Vec<u8> = (s..e)
                .flat_map(|g| ref_words.primary_form(g).iter().copied())
                .collect();
            for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 16) {
                let _ = pipe_w.push_ctc_logits(chunk);
            }
            if pipe_w.is_locked() {
                let snap = pipe_w.snapshot();
                if a <= 5 && snap.last().is_some_and(|w| w.ayah < 24) {
                    saw_word_cap = true;
                }
                if snap.last().is_some_and(|w| w.ayah == 24) {
                    saw_word_roll = true;
                }
            }
        }
        assert!(saw_word_cap, "initial window should honor 1,500-word cap");
        assert!(
            saw_word_roll,
            "window must roll forward past 1,500-word cap"
        );
        let loc_w = pipe_w.current_verse_location().expect("locked at 3:24");
        assert_eq!((loc_w.0, loc_w.1), (3, 24));
        let fin_w = pipe_w.finish();
        assert_eq!(fin_w.summary.ayahs.len(), 24);
        assert_eq!(fin_w.summary.wrong, 0);
        assert_eq!(fin_w.summary.skipped, 0);
    }

    #[test]
    fn d3_12_mid_take_basmala_and_relocation_preserve_prior_ayahs_mistakes_peeks_and_hide_text() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));

        // Start with Hide-Text ON and mistake checking ON.
        let mut pipe = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::clone(&id_idx),
            Some((1, 1)),
            vec![(1, 1), (1, 2), (1, 3)],
            true,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );

        // 1. Recite 1:1 + 1:2 cleanly (locks onto 1:1), then peek 1 word, then recite 1:3 with a
        //    real mistake on word 0 (`ٱلرَّحْمَـٰنِ`) + clean word 1 + clean 1:4!
        let (f0, f2) = ref_idx.passage_range((1, 1), (1, 2)).expect("1:1..1:2");
        let f12_ph: Vec<u8> = (f0..f2)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&f12_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe.push_ctc_logits(chunk);
        }
        assert!(pipe.is_locked());
        let peeked = pipe.peek_next_word();
        assert!(!peeked.is_empty());
        assert_eq!(pipe.summary().peeks, 1);

        let (a3_start, a4_end) = ref_idx.passage_range((1, 3), (1, 4)).expect("1:3..1:4");
        let mut a34_ph = Vec::new();
        for g in a3_start..a4_end {
            if g == a3_start + 1 {
                // Deliberately mispronounce word 1 of 1:3 (`ٱلرَّحِيمِ` -> `قaتuفaض`)
                a34_ph.extend("قaتuفaض".chars().filter_map(crate::tokens::id_of));
            } else {
                a34_ph.extend_from_slice(ref_idx.primary_form(g));
            }
        }
        for chunk in ctc_logits_for(&a34_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe.push_ctc_logits(chunk);
        }
        let pre_marks = pipe.active_marks();
        assert!(
            pre_marks.iter().any(|m| m.surah == 1 && m.ayah == 3),
            "expected genuine mistake on 1:3 before Surah switch, got {pre_marks:?}"
        );
        let pre_revealed = pipe.revealed_through();
        assert!(pre_revealed.is_some());

        // 2. Mid-take Basmala drops lock cleanly -> prior Surah 1 ayahs, marks, peeks, and
        //    Hide-Text `revealed_through` MUST ALL SURVIVE!
        let (b0, b1) = ref_idx.ayah_word_range(1, 1).expect("1:1");
        let basmala_ph: Vec<u8> = (b0..b1)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&basmala_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe.push_ctc_logits(chunk);
        }
        assert!(!pipe.is_locked(), "mid-take Basmala must drop lock");
        let mid_summary = pipe.summary();
        assert!(
            mid_summary
                .ayahs
                .iter()
                .any(|a| a.surah == 1 && a.ayah == 1)
                && mid_summary
                    .ayahs
                    .iter()
                    .any(|a| a.surah == 1 && a.ayah == 2)
                && mid_summary
                    .ayahs
                    .iter()
                    .any(|a| a.surah == 1 && a.ayah == 3),
            "prior ayahs MUST NOT be wiped on mid-take Basmala: {:?}",
            mid_summary.ayahs
        );
        assert_eq!(mid_summary.peeks, 1, "peeks must survive mid-take Basmala");
        assert!(
            pipe.active_marks()
                .iter()
                .any(|m| m.surah == 1 && m.ayah == 3),
            "active marks from Surah 1 must survive mid-take Basmala"
        );
        assert_eq!(
            pipe.revealed_through(),
            pre_revealed,
            "Hide-Text revealed_through must survive mid-take Basmala"
        );

        // 3. Continue into Surah 114 (`114:1..=114:2`) -> live snapshot switches to Surah 114,
        //    while take summary, active marks, peeks, and Hide-Text preserve BOTH Surah 1 & 114!
        let (n0, n2) = ref_idx.passage_range((114, 1), (114, 2)).expect("114:1..2");
        let nas_ph: Vec<u8> = (n0..n2)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&nas_ph).chunks(VOCAB_SIZE * 8) {
            let diff = pipe.push_ctc_logits(chunk);
            assert!(
                diff.new_mistakes.is_empty(),
                "must not re-emit archived mistakes as new_mistakes: {:?}",
                diff.new_mistakes
            );
        }
        assert!(pipe.is_locked());
        assert_eq!(pipe.snapshot()[0].surah, 114);
        assert_eq!(pipe.snapshot()[0].ayah, 1);

        // 4. Direct out-of-passage relocation (no Basmala!) from Surah 114 -> Surah 112 (`112:1..2`)
        //    must ALSO preserve Surah 1 + Surah 114 + Surah 112!
        let (i0, i2) = ref_idx.passage_range((112, 1), (112, 2)).expect("112:1..2");
        let ikhlas_ph: Vec<u8> = (i0..i2)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&ikhlas_ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe.push_ctc_logits(chunk);
        }
        assert!(pipe.is_locked());
        assert_eq!(pipe.snapshot()[0].surah, 112);

        let fin = pipe.finish();
        assert!(
            fin.summary
                .ayahs
                .iter()
                .any(|a| a.surah == 1 && a.ayah == 1),
            "Surah 1:1 must survive both Basmala transition & direct relocation: {:?}",
            fin.summary.ayahs
        );
        assert!(
            fin.summary
                .ayahs
                .iter()
                .any(|a| a.surah == 1 && a.ayah == 3),
            "Surah 1:3 must survive: {:?}",
            fin.summary.ayahs
        );
        assert!(
            fin.summary
                .ayahs
                .iter()
                .any(|a| a.surah == 114 && a.ayah == 1),
            "Surah 114:1 must survive direct relocation to 112: {:?}",
            fin.summary.ayahs
        );
        assert!(
            fin.summary
                .ayahs
                .iter()
                .any(|a| a.surah == 112 && a.ayah == 1),
            "Surah 112:1 must be present: {:?}",
            fin.summary.ayahs
        );
        assert_eq!(fin.summary.peeks, 1);
        assert!(
            fin.summary
                .mistake_log
                .iter()
                .any(|m| m.surah == 1 && m.ayah == 3),
            "Surah 1 mistake must remain in final mistake_log"
        );
        assert!(
            pipe.active_marks()
                .iter()
                .any(|m| m.surah == 1 && m.ayah == 3),
            "Surah 1 mistake must remain in final active_marks"
        );
        assert!(
            pipe.revealed_through().is_some_and(|r| r.surah == 114),
            "monotonic Hide-Text revealed_through must remain at Surah 114: {:?}",
            pipe.revealed_through()
        );
    }

    // @ai-start
    fn second_look_pipe(ref_idx: &Arc<ReferenceIndex>, to: (u16, u16)) -> HifzPipeline {
        HifzPipeline::new(
            Arc::clone(ref_idx),
            (1, 1),
            to,
            PipelineConfig {
                mode: HifzMode::HideAll,
                check_mistakes: true,
                enable_second_look: true,
                hint_after_ms: 4_000,
            },
        )
        .expect("pipe")
    }

    /// Phonemes of the passage words `range`, with the words `wrong` says replaced by a word of
    /// 112:3 and the words in `slips` said with one other consonant.
    fn recited(
        ref_idx: &ReferenceIndex,
        range: std::ops::Range<u32>,
        wrong: &[u32],
        slips: &[u32],
    ) -> Vec<u8> {
        let other = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);
        let qaf = crate::tokens::id_of('ق').expect("qaf");
        range
            .flat_map(|g| {
                if wrong.contains(&g) {
                    return other.to_vec();
                }
                let mut form = ref_idx.primary_form(g).to_vec();
                if slips.contains(&g)
                    && let Some(slot) = form
                        .iter_mut()
                        .rev()
                        .find(|p| !crate::tokens::is_soft_token(**p) && **p != qaf)
                {
                    *slot = qaf;
                }
                form
            })
            .collect()
    }

    /// Each phoneme for one frame followed by four blank frames (0.2 s per phoneme).
    fn slow_logits_for(ids: &[u8]) -> Vec<f32> {
        let mut out = Vec::new();
        for &id in ids {
            for hot in [id, 0, 0, 0, 0] {
                let mut row = vec![-12.0f32; VOCAB_SIZE];
                row[usize::from(hot)] = -0.01;
                out.extend(row);
            }
        }
        out
    }

    fn feed(pipe: &mut HifzPipeline, logits: &[f32]) -> Vec<JudgeRequest> {
        logits
            .chunks(VOCAB_SIZE * 8)
            .flat_map(|chunk| pipe.push_ctc_logits(chunk).judge_requests)
            .collect()
    }

    /// Asserts the pending check of `word` has the audio up to the word's own end.
    fn assert_slice_covers(pipe: &HifzPipeline, word: u32) {
        let (from, to) = pipe.aligner.word_frames(word as usize).expect("frames");
        assert!(to > from, "word {word} was heard");
        let check = pipe
            .pending_checks
            .iter()
            .find(|c| c.word_index == word)
            .expect("pending check");
        let word_from = pipe.frontend.ctc_frame_to_sample(from) as usize;
        let word_to = pipe.frontend.ctc_frame_to_sample(to) as usize;
        assert!(
            check.slice_start_sample <= word_from && check.slice_end_sample >= word_to,
            "slice {}..{} must cover word {word} at {word_from}..{word_to}",
            check.slice_start_sample,
            check.slice_end_sample
        );
    }

    #[test]
    fn second_look_slice_reaches_the_end_of_the_wrong_word_itself() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = second_look_pipe(&ref_idx, (1, 5));
        let _ = pipe.push_pcm(&voiced_pcm(20.0));
        let reqs = feed(
            &mut pipe,
            &slow_logits_for(&recited(&ref_idx, 0..9, &[5], &[])),
        );
        assert!(reqs.iter().any(|r| r.word_index == 5), "word 5 is checked");
        assert_slice_covers(&pipe, 5);
    }

    #[test]
    fn second_look_slice_reaches_the_end_of_a_wrong_word_longer_than_the_expected_one() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = second_look_pipe(&ref_idx, (1, 5));
        let _ = pipe.push_pcm(&voiced_pcm(20.0));
        // The last sounds of what is said for word 2 match nothing in it.
        let mut said = recited(&ref_idx, 0..2, &[], &[]);
        said.extend_from_slice(ref_idx.primary_form(14));
        let said_until = said.len() as u32 * 5;
        said.extend(recited(&ref_idx, 3..9, &[], &[]));
        let _ = feed(&mut pipe, &slow_logits_for(&said));
        let (_, matched_until) = pipe.aligner.word_frames(2).expect("frames");
        assert!(matched_until + 12 < said_until);
        let check = pipe
            .pending_checks
            .iter()
            .find(|c| c.word_index == 2)
            .expect("pending check");
        assert!(
            check.slice_end_sample >= pipe.frontend.ctc_frame_to_sample(said_until) as usize,
            "the slice ends before the reader finished the word"
        );
    }

    #[test]
    fn second_look_after_a_restart_listens_to_the_new_reading() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = second_look_pipe(&ref_idx, (1, 5));
        let _ = pipe.push_pcm(&voiced_pcm(40.0));
        let first = slow_logits_for(&recited(&ref_idx, 0..8, &[], &[]));
        let _ = feed(&mut pipe, &first);
        let first_end = pipe.frontend.ctc_frame_to_sample(pipe.ctc.frames()) as usize;
        let again = slow_logits_for(&recited(&ref_idx, 0..9, &[5], &[]));
        let reqs = feed(&mut pipe, &again);
        assert!(reqs.iter().any(|r| r.word_index == 5), "word 5 is checked");
        assert_slice_covers(&pipe, 5);
        let check = pipe
            .pending_checks
            .iter()
            .find(|c| c.word_index == 5)
            .expect("pending check");
        assert!(check.slice_end_sample > first_end);
    }

    #[test]
    fn first_word_is_checked_once_the_reader_has_read_on() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = second_look_pipe(&ref_idx, (1, 5));
        let _ = pipe.push_pcm_at(&voiced_pcm(6.0), 1_000);
        let mut reqs = Vec::new();
        let logits = ctc_logits_for(&recited(&ref_idx, 0..7, &[0], &[]));
        for chunk in logits.chunks(VOCAB_SIZE * 8) {
            reqs.extend(pipe.push_ctc_logits_at(chunk, 1_500).judge_requests);
        }
        reqs.extend(pipe.push_pcm_at(&voiced_pcm(0.6), 2_100).judge_requests);
        assert!(
            reqs.iter()
                .any(|r| r.word_index == 0 && r.pass == JudgePass::FirstPass),
            "the reader is past word 0, so its check must not wait 8 s"
        );
    }

    #[test]
    fn an_ayah_is_entered_when_heard_not_when_expected() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = second_look_pipe(&ref_idx, (1, 3));
        let _ = pipe.push_pcm(&voiced_pcm(4.0));
        let _ = feed(
            &mut pipe,
            &ctc_logits_for(&recited(&ref_idx, 0..4, &[], &[])),
        );
        assert_eq!(pipe.aligner.cursor(), 4);
        assert!(pipe.ayah_entered_s.contains_key(&(1, 1)));
        assert!(!pipe.ayah_entered_s.contains_key(&(1, 2)));
        assert!(pipe.timeline_path.iter().all(|&(_, p)| p.ayah == 1));

        let _ = feed(
            &mut pipe,
            &ctc_logits_for(&recited(&ref_idx, 4..8, &[], &[])),
        );
        assert!(pipe.ayah_entered_s.contains_key(&(1, 2)));
    }

    #[test]
    fn borderline_checks_make_way_for_a_hard_suspect_in_a_full_queue() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = second_look_pipe(&ref_idx, (1, 7));
        let _ = pipe.push_pcm(&voiced_pcm(16.0));
        let slips = [2u32, 4, 7, 9];
        let reqs = feed(
            &mut pipe,
            &ctc_logits_for(&recited(&ref_idx, 0..12, &[], &slips)),
        );
        for w in slips {
            assert!(
                reqs.iter().any(|r| r.word_index == w),
                "word {w} is checked"
            );
            assert!(pipe.aligner.is_soft_held(w), "word {w} is borderline");
        }
        assert_eq!(pipe.pending_judge_count(), CHECK_QUEUE_CAP);

        let reqs = feed(
            &mut pipe,
            &ctc_logits_for(&recited(&ref_idx, 12..18, &[14], &[])),
        );
        assert!(reqs.iter().any(|r| r.word_index == 14 && !r.is_added));
        assert_eq!(pipe.pending_judge_count(), CHECK_QUEUE_CAP);
        assert_eq!(pipe.summary().wrong, 0);
        let snap = pipe.snapshot();
        assert_ne!(snap[14].status, WordStatus::Mistake);
        assert_eq!(snap[9].status, WordStatus::Revealed);
        assert!(!pipe.aligner.is_soft_held(9), "the newest one made way");
    }

    #[test]
    fn an_answer_leaves_deferred_checks_for_the_next_audio_step() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = second_look_pipe(&ref_idx, (1, 5));
        let _ = pipe.push_pcm_at(&voiced_pcm(6.0), 1_000);
        let logits = ctc_logits_for(&recited(&ref_idx, 0..8, &[2], &[]));
        for chunk in logits.chunks(VOCAB_SIZE * 8) {
            let _ = pipe.push_ctc_logits_at(chunk, 1_500);
        }
        let check_id = pipe
            .pending_checks
            .iter()
            .find(|c| c.word_index == 2)
            .expect("pending check")
            .check_id;
        pipe.deferred_checks.push(DeferredJudgeCheck {
            event: MistakeEvent {
                index: 5,
                kind: MistakeKind::Wrong,
                confidence: 0.5,
                start_frame: 40,
                end_frame: 50,
            },
            kind: PendingCheckKind::Word(MistakeKind::Wrong),
            ready_at_sample: 0,
            wait_past_word0: false,
            created_at_ms: 1_500,
        });
        let step = pipe.submit_judge_logits_step_for_check_at(
            2,
            check_id,
            false,
            &vec![-400_000.0; 20 * judge::VOCAB],
            20,
            1_600,
        );
        assert!(step.diff.judge_requests.is_empty());
        assert_eq!(pipe.deferred_checks.len(), 1);

        let next = pipe.push_pcm_at(&voiced_pcm(0.1), 1_700);
        assert!(next.judge_requests.iter().any(|r| r.word_index == 5));
    }

    #[test]
    fn corrupt_padded_look_releases_a_borderline_word() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = second_look_pipe(&ref_idx, (1, 3));
        let _ = pipe.push_pcm(&voiced_pcm(8.0));
        let _ = feed(
            &mut pipe,
            &ctc_logits_for(&recited(&ref_idx, 0..10, &[], &[7])),
        );
        assert!(pipe.aligner.is_soft_held(7));
        let check = pipe
            .pending_checks
            .iter_mut()
            .find(|c| c.word_index == 7)
            .expect("pending check");
        check.pass = JudgePass::PaddedWord;
        check.first_per_letter = Some(-1.0);
        let diff = pipe.submit_padded_judge_logits(7, &vec![-400_000.0; 20 * judge::VOCAB], 20);
        assert_eq!(diff.summary.wrong, 0);
        assert_eq!(pipe.snapshot()[7].status, WordStatus::Revealed);
        assert!(!pipe.aligner.is_soft_held(7));
    }

    #[test]
    fn free_recitation_locked_at_stop_returns_its_judge_requests() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::new(IdentifyIndex::build(&ref_idx)),
            None,
            Vec::new(),
            false,
            true,
            true,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        let _ = pipe.push_pcm(&voiced_pcm(12.0));
        // Decoded but not yet searched, so that the lock comes with the stop.
        let (start, end) = ref_idx.passage_range((1, 6), (1, 7)).expect("range");
        let logits = ctc_logits_for(&recited(&ref_idx, start..end, &[start + 5], &[]));
        for chunk in logits.chunks(VOCAB_SIZE * 8) {
            pipe.tok_scratch.clear();
            pipe.ctc.push_window(chunk, &mut pipe.tok_scratch);
            pipe.ingest_acquire_tokens();
        }
        assert!(!pipe.is_locked());

        let finished = pipe.finish();
        assert!(pipe.is_locked());
        assert!(!pipe.pending_checks.is_empty());
        for check in &pipe.pending_checks {
            assert!(
                finished
                    .judge_requests
                    .iter()
                    .any(|r| r.check_id == check.check_id),
                "the check of word {} has no request",
                check.word_index
            );
        }
    }
    // @ai-end

    // @ai-start
    #[test]
    fn an_unverified_skip_marks_only_its_first_word() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = second_look_pipe(&ref_idx, (1, 5));
        let _ = pipe.push_pcm(&voiced_pcm(20.0));
        let mut said = recited(&ref_idx, 0..4, &[], &[]);
        said.extend(recited(&ref_idx, 7..11, &[], &[]));
        let requests = feed(&mut pipe, &slow_logits_for(&said));
        assert!(
            requests.iter().any(|r| r.word_index == 4),
            "the skip is checked"
        );

        let _ = pipe.expire_timed_out_checks(pipe.audio_clock_ms() + CHECK_TIMEOUT_MS);

        let marks = pipe.active_marks();
        assert_eq!(marks.len(), 1, "{marks:?}");
        assert_eq!(
            (marks[0].ayah, marks[0].word, marks[0].kind),
            (2, 0, WordMarkKind::Missed)
        );
        for word in [5, 6] {
            assert_eq!(pipe.snapshot()[word].status, WordStatus::Revealed);
        }
        assert_eq!(pipe.summary().skipped, 1);
    }
    // @ai-end

    // @ai-start
    /// A checking free-recitation take on the mini corpus, without a second model.
    fn free_take(ref_idx: &Arc<ReferenceIndex>) -> HifzPipeline {
        HifzPipeline::new_free_follow_v1(
            Arc::clone(ref_idx),
            Arc::new(IdentifyIndex::build(ref_idx)),
            Some((1, 1)),
            vec![(1, 1), (1, 2), (1, 3)],
            true,
            true,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        )
    }

    /// Feeds `ids` and returns what every step raised.
    fn say(pipe: &mut HifzPipeline, ids: &[u8]) -> Vec<MistakeLogEntry> {
        ctc_logits_for(ids)
            .chunks(VOCAB_SIZE * 8)
            .flat_map(|chunk| pipe.push_ctc_logits(chunk).new_mistakes)
            .collect()
    }

    /// The words of 112:1..112:4, with word 1 of 112:3 said wrongly when `slip`.
    fn ikhlas(ref_idx: &ReferenceIndex, slip: bool) -> Vec<u8> {
        let (from, to) = ref_idx.passage_range((112, 1), (112, 4)).expect("112");
        let wrong = ref_idx.ayah_word_range(112, 3).expect("112:3").0 + 1;
        (from..to)
            .flat_map(|g| {
                if slip && g == wrong {
                    "قaتuفaض".chars().filter_map(crate::tokens::id_of).collect()
                } else {
                    ref_idx.primary_form(g).to_vec()
                }
            })
            .collect()
    }

    fn basmala(ref_idx: &ReferenceIndex) -> Vec<u8> {
        let (from, to) = ref_idx.ayah_word_range(1, 1).expect("1:1");
        (from..to)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect()
    }

    /// The live passage index of `(surah, ayah, word)`.
    fn passage_index(pipe: &HifzPipeline, surah: u16, ayah: u16, word: u16) -> u32 {
        pipe.snapshot()
            .iter()
            .find(|w| (w.surah, w.ayah, w.word_in_ayah) == (surah, ayah, word))
            .expect("word in passage")
            .index
    }

    #[test]
    fn a_dismissal_holds_after_the_reader_starts_the_surah_again() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = free_take(&ref_idx);
        let _ = say(&mut pipe, &ikhlas(&ref_idx, true));
        let index = passage_index(&pipe, 112, 3, 1);
        let _ = pipe.dismiss_mistake_with_kind(index, false);
        assert_eq!(pipe.dismissed_mistakes().len(), 1);

        let _ = say(&mut pipe, &basmala(&ref_idx));
        assert!(!pipe.is_locked());
        let raised = say(&mut pipe, &ikhlas(&ref_idx, true));
        assert!(pipe.is_locked());

        let slipped =
            |e: &MistakeLogEntry| (e.surah, e.ayah, e.word_in_ayah) == (112, 3, 1) && !e.dismissed;
        assert!(!raised.iter().any(slipped), "{raised:?}");
        let summary = pipe.finish().summary;
        assert!(!summary.mistake_log.iter().any(slipped));
        assert_eq!(pipe.dismissed_mistakes().len(), 1);
    }
    // @ai-end

    // @ai-start
    #[test]
    fn a_mistake_shown_during_a_pcm_step_is_reported_by_the_next_diff() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = second_look_pipe(&ref_idx, (1, 5));
        let _ = pipe.push_pcm(&voiced_pcm(20.0));
        let requests = feed(
            &mut pipe,
            &slow_logits_for(&recited(&ref_idx, 0..9, &[2], &[])),
        );
        assert!(requests.iter().any(|r| r.word_index == 2), "word 2 waits");

        // The check times out inside the next audio step.
        let _ = pipe.push_pcm(&voiced_pcm(2.5));
        assert_eq!(pipe.snapshot()[2].status, WordStatus::Mistake);

        let now = pipe.audio_clock_ms();
        let diff = pipe.expire_timed_out_checks(now);
        assert!(
            diff.new_mistakes.iter().any(|m| m.index == 2),
            "{:?}",
            diff.new_mistakes
        );
        assert!(pipe.expire_timed_out_checks(now).new_mistakes.is_empty());
    }
    // @ai-end

    // @ai-start
    #[test]
    fn reading_a_word_again_in_a_later_passage_corrects_its_mark() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = free_take(&ref_idx);
        let mark_of = |pipe: &HifzPipeline| {
            pipe.active_marks()
                .into_iter()
                .find(|m| (m.surah, m.ayah, m.word) == (112, 3, 1))
                .expect("mark on 112:3 word 1")
                .status
        };
        let _ = say(&mut pipe, &ikhlas(&ref_idx, true));
        assert_eq!(mark_of(&pipe), WordMarkStatus::Mistake);

        let _ = say(&mut pipe, &basmala(&ref_idx));
        assert!(!pipe.is_locked());
        let _ = say(&mut pipe, &ikhlas(&ref_idx, false));
        let summary = pipe.finish().summary;

        assert_eq!(mark_of(&pipe), WordMarkStatus::Corrected);
        let logged = summary
            .mistake_log
            .iter()
            .find(|e| (e.surah, e.ayah, e.word_in_ayah) == (112, 3, 1))
            .expect("log row");
        assert!(logged.resolved);
    }
    // @ai-end

    // @ai-start
    #[test]
    fn a_peek_while_finding_the_place_does_not_lock() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = free_take(&ref_idx);
        let phonemes = |from: (u16, u16), to: (u16, u16)| -> Vec<u8> {
            let (a, b) = ref_idx.passage_range(from, to).expect("range");
            (a..b)
                .flat_map(|g| ref_idx.primary_form(g).iter().copied())
                .collect()
        };
        let _ = say(&mut pipe, &phonemes((112, 1), (112, 2)));
        let _ = say(&mut pipe, &basmala(&ref_idx));
        assert!(!pipe.is_locked());
        let before = pipe.revealed_through();

        assert!(pipe.peek_next_word().is_empty());

        assert!(!pipe.is_locked());
        assert_eq!(pipe.current_verse_location(), None);
        assert!(pipe.revealed_through() > before);
        assert_eq!(pipe.summary().peeks, 1);

        let _ = say(&mut pipe, &phonemes((114, 1), (114, 2)));
        assert!(pipe.is_locked());
        assert_eq!(pipe.snapshot()[0].surah, 114);
        assert_eq!(pipe.summary().peeks, 1);
    }

    #[test]
    fn a_word_peeked_before_the_lock_counts_as_peeked() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = free_take(&ref_idx);
        // The take's hint is 1:1: the whole ayah, then the first word of the next.
        let _ = pipe.peek_next_ayah();
        let _ = pipe.peek_next_word();
        assert!(!pipe.is_locked());

        let (from, to) = ref_idx.passage_range((1, 1), (1, 2)).expect("1:1..1:2");
        let fatiha: Vec<u8> = (from..to)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect();
        let _ = say(&mut pipe, &fatiha);
        assert!(pipe.is_locked());

        let peeked: Vec<bool> = pipe.snapshot().iter().take(6).map(|w| w.peeked).collect();
        assert_eq!(peeked, [true, true, true, true, true, false]);
        assert_eq!(pipe.summary().peeks, 2);
    }
    // @ai-end

    // @ai-start
    /// The words of 112 with its last word replaced, then `after`.
    fn ikhlas_with_a_wrong_end(ref_idx: &ReferenceIndex) -> Vec<u8> {
        let mut said = ikhlas(ref_idx, false);
        let last = ref_idx.ayah_word_range(112, 4).expect("112:4").1 - 1;
        said.truncate(said.len() - ref_idx.primary_form(last).len());
        said.extend("قaتuفaض".chars().filter_map(crate::tokens::id_of));
        said
    }

    fn last_word_of_ikhlas(ref_idx: &ReferenceIndex) -> u16 {
        ref_idx.words_in_ayah(112, 4).expect("112:4") - 1
    }

    fn marked(pipe: &HifzPipeline) -> Vec<(u16, u16, u16)> {
        pipe.active_marks()
            .iter()
            .map(|m| (m.surah, m.ayah, m.word))
            .collect()
    }

    fn nas(ref_idx: &ReferenceIndex) -> Vec<u8> {
        let (from, to) = ref_idx.passage_range((114, 1), (114, 2)).expect("114");
        (from..to)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect()
    }

    #[test]
    fn a_wrong_last_word_is_marked_when_a_basmala_follows_at_once() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = free_take(&ref_idx);
        let mut said = ikhlas_with_a_wrong_end(&ref_idx);
        said.extend(basmala(&ref_idx));
        let raised = say(&mut pipe, &said);
        assert!(!pipe.is_locked());

        let end = (112, 4, last_word_of_ikhlas(&ref_idx));
        assert_eq!(marked(&pipe), [end]);
        assert!(
            raised
                .iter()
                .any(|e| (e.surah, e.ayah, e.word_in_ayah) == end),
            "{raised:?}"
        );
        let _ = say(&mut pipe, &nas(&ref_idx));
        assert!(pipe.is_locked());
        assert_eq!(marked(&pipe), [end]);
    }

    #[test]
    fn sounds_between_a_surah_and_a_basmala_mark_nothing() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = free_take(&ref_idx);
        let mut said = ikhlas(&ref_idx, false);
        said.extend("شuخuغuصuط".chars().filter_map(crate::tokens::id_of));
        said.extend(basmala(&ref_idx));
        let _ = say(&mut pipe, &said);
        assert!(!pipe.is_locked());
        assert_eq!(marked(&pipe), []);
    }

    #[test]
    fn a_check_still_waiting_at_a_basmala_is_not_lost() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        for answered in [true, false] {
            let mut pipe = HifzPipeline::new_free_follow_v1(
                Arc::clone(&ref_idx),
                Arc::new(IdentifyIndex::build(&ref_idx)),
                Some((112, 1)),
                vec![(112, 1)],
                true,
                true,
                true,
                Arc::new(AlternativesTable::default()),
                Arc::new(V1Constants::default()),
                Arc::new(FollowerConstants::default()),
            );
            let _ = pipe.push_pcm(&voiced_pcm(30.0));
            let mut said = ikhlas_with_a_wrong_end(&ref_idx);
            said.extend(basmala(&ref_idx));
            let requests = feed(&mut pipe, &slow_logits_for(&said));
            assert!(!pipe.is_locked());
            let word = last_word_of_ikhlas(&ref_idx);
            let check = requests
                .iter()
                .find(|r| (r.ayah, r.word_in_ayah) == (4, word))
                .expect("the last word is checked");

            if answered {
                let _ = pipe.judge_fail_open(check.word_index);
                assert_eq!(marked(&pipe), [(112, 4, word)]);
            }
            let _ = feed(&mut pipe, &slow_logits_for(&nas(&ref_idx)));
            assert!(pipe.is_locked());
            assert_eq!(marked(&pipe), [(112, 4, word)], "answered {answered}");
        }
    }
    // @ai-end

    // @ai-start
    /// A checking free-recitation take on 112 with a second model whose audio is already in.
    fn judged_free_take(ref_idx: &Arc<ReferenceIndex>) -> HifzPipeline {
        let mut pipe = HifzPipeline::new_free_follow_v1(
            Arc::clone(ref_idx),
            Arc::new(IdentifyIndex::build(ref_idx)),
            Some((112, 1)),
            vec![(112, 1)],
            true,
            true,
            true,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        );
        let _ = pipe.push_pcm(&voiced_pcm(30.0));
        pipe
    }

    fn passage(ref_idx: &ReferenceIndex, from: (u16, u16), to: (u16, u16)) -> Vec<u8> {
        let (a, b) = ref_idx.passage_range(from, to).expect("range");
        (a..b)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect()
    }

    #[test]
    fn dismissing_an_earlier_passages_mark_holds_in_the_current_one() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = free_take(&ref_idx);
        let _ = say(&mut pipe, &ikhlas(&ref_idx, true));
        let _ = say(&mut pipe, &basmala(&ref_idx));
        let _ = say(&mut pipe, &passage(&ref_idx, (112, 1), (112, 2)));
        assert!(pipe.is_locked());
        // The first reading's mark still shows; it is dismissed before the word is read again.
        let index = passage_index(&pipe, 112, 3, 1);
        let _ = pipe.dismiss_mistake_with_kind(index, false);
        assert!(marked(&pipe).is_empty());

        let slipped = ikhlas(&ref_idx, true);
        let rest = slipped[passage(&ref_idx, (112, 1), (112, 2)).len()..].to_vec();
        let raised = say(&mut pipe, &rest);

        assert!(raised.is_empty(), "{raised:?}");
        assert_eq!(pipe.snapshot()[index as usize].status, WordStatus::Revealed);
        assert_eq!(pipe.finish().summary.wrong, 0);
    }

    #[test]
    fn a_mistake_reported_after_the_passage_changed_names_no_other_word() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = judged_free_take(&ref_idx);
        let mut said = ikhlas_with_a_wrong_end(&ref_idx);
        said.extend(basmala(&ref_idx));
        let _ = feed(&mut pipe, &slow_logits_for(&said));
        let end = (112, 4, last_word_of_ikhlas(&ref_idx));

        // The lock on the next surah shows the unanswered check.
        let raised: Vec<MistakeLogEntry> = slow_logits_for(&nas(&ref_idx))
            .chunks(VOCAB_SIZE * 8)
            .flat_map(|chunk| pipe.push_ctc_logits(chunk).new_mistakes)
            .collect();

        let e = raised
            .iter()
            .find(|e| (e.surah, e.ayah, e.word_in_ayah) == end)
            .expect("raised at the lock");
        assert!(
            pipe.snapshot().iter().all(|w| w.index != e.index),
            "index {} is a word of the new passage",
            e.index
        );
    }

    #[test]
    fn a_step_that_loses_the_lock_leaves_its_mistakes_to_the_next() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = free_take(&ref_idx);
        let mut said = ikhlas_with_a_wrong_end(&ref_idx);
        said.extend(basmala(&ref_idx));
        said.extend(nas(&ref_idx));
        let mut raised = Vec::new();
        for chunk in ctc_logits_for(&said).chunks(VOCAB_SIZE * 8) {
            let was_locked = pipe.is_locked();
            let diff = pipe.push_ctc_logits(chunk);
            if was_locked && !pipe.is_locked() {
                // The apps clear the page here and read nothing else of this diff.
                assert!(diff.new_mistakes.is_empty(), "{:?}", diff.new_mistakes);
            }
            raised.extend(diff.new_mistakes);
        }
        let end = (112, 4, last_word_of_ikhlas(&ref_idx));
        assert!(
            raised
                .iter()
                .any(|e| (e.surah, e.ayah, e.word_in_ayah) == end),
            "{raised:?}"
        );
    }

    #[test]
    fn no_words_are_reported_while_the_place_is_being_found() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = judged_free_take(&ref_idx);
        let mut said = ikhlas_with_a_wrong_end(&ref_idx);
        said.extend(basmala(&ref_idx));
        let requests = feed(&mut pipe, &slow_logits_for(&said));
        assert!(!pipe.is_locked());
        let word = last_word_of_ikhlas(&ref_idx);
        let check = requests
            .iter()
            .find(|r| (r.ayah, r.word_in_ayah) == (4, word))
            .expect("the last word is checked");

        // The apps emptied the page at the basmala: an update now would be a lone word on it.
        let answer = pipe.judge_fail_open(check.word_index);
        assert!(answer.word_updates.is_empty(), "{:?}", answer.word_updates);
        assert_eq!(marked(&pipe), [(112, 4, word)]);
        let dismissed = pipe.dismiss_mistake_with_kind(check.word_index, false);
        assert!(dismissed.word_updates.is_empty());
        assert!(marked(&pipe).is_empty());
        assert!(pipe.set_hide_text(false).is_empty());
        assert!(pipe.set_mode(HifzMode::HideAll).is_empty());
    }
    // @ai-end

    // @ai-start
    #[test]
    fn going_back_to_the_first_ayah_keeps_the_later_ones_in_the_take() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = second_look_pipe(&ref_idx, (1, 3));
        let _ = feed(
            &mut pipe,
            &ctc_logits_for(&recited(&ref_idx, 0..10, &[], &[])),
        );
        assert_eq!(pipe.summary().attempted, 10);
        let again = ctc_logits_for(&recited(&ref_idx, 0..4, &[], &[]));
        let mut restarted = false;
        for chunk in again.chunks(VOCAB_SIZE * 8) {
            restarted |= pipe.push_ctc_logits(chunk).restarted_at.is_some();
        }
        assert!(restarted);
        assert_eq!(pipe.snapshot()[9].status, WordStatus::Pending);

        let ayahs = |summary: &SessionSummary| -> Vec<u16> {
            summary.ayahs.iter().map(|a| a.ayah).collect()
        };
        let summary = pipe.finish().summary;
        assert_eq!(ayahs(&summary), [1, 2, 3], "{summary:?}");
        assert_eq!(
            (summary.attempted, summary.correct),
            (10, 10),
            "{summary:?}"
        );

        // With an earlier passage in the take the report is put together from the archive.
        pipe.take_archive.peeks = 1;
        assert_eq!(ayahs(&pipe.summary()), [1, 2, 3]);
        assert_eq!(pipe.summary().attempted, 10);
        pipe.archive_current_session();
        assert_eq!(pipe.take_archive.word_outcomes.len(), 10);
    }

    #[test]
    fn a_later_passage_leaves_a_standing_mark_as_it_was() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = second_look_pipe(&ref_idx, (1, 3));
        let flag = |pipe: &mut HifzPipeline, kind, at_ms| {
            let event = AlignEvent::Mistake(MistakeEvent {
                index: 2,
                kind,
                confidence: 0.9,
                start_frame: 0,
                end_frame: 4,
            });
            pipe.session.apply(&[event], at_ms, &mut Vec::new());
        };
        flag(&mut pipe, MistakeKind::Wrong, 100);
        pipe.archive_current_session();
        pipe.session = HifzSession::new_follow(&ref_idx, 0, 10, true);
        flag(&mut pipe, MistakeKind::Omitted, 200);

        let check = |pipe: &HifzPipeline| {
            let marks = pipe.active_marks();
            assert_eq!(marks.len(), 1, "{marks:?}");
            assert_eq!(
                (marks[0].kind, marks[0].since_ms),
                (WordMarkKind::Wrong, 100)
            );
            let log = pipe.summary().mistake_log;
            assert_eq!(log.len(), 1, "{log:?}");
            assert_eq!(log[0].kind, MistakeKind::Wrong);
        };
        check(&pipe);
        pipe.archive_current_session();
        pipe.session = HifzSession::new_follow(&ref_idx, 0, 10, true);
        check(&pipe);
    }
    // @ai-end

    // @ai-start
    fn places(words: &[WordState]) -> Vec<(u16, u16, u16)> {
        words
            .iter()
            .map(|w| (w.surah, w.ayah, w.word_in_ayah))
            .collect()
    }

    #[test]
    fn word_outcomes_keep_the_words_a_rolled_window_left_behind() {
        let bytes = synthetic_long_corpus_json(2, 72, 4);
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(&bytes).expect("ref"));
        let mut pipe = free_take(&ref_idx);
        let _ = say(&mut pipe, &passage(&ref_idx, (2, 1), (2, 72)));
        let _ = pipe.finish();
        let live = pipe.snapshot();
        assert!(live[0].ayah > 1, "the window rolled");

        let words = pipe.take_word_outcomes();

        assert_eq!(words.len(), 72 * 4);
        assert!(places(&words).is_sorted());
        for w in &words {
            assert_eq!(w.status, WordStatus::Revealed, "{w:?}");
            let on_page = live
                .iter()
                .find(|l| (l.ayah, l.word_in_ayah) == (w.ayah, w.word_in_ayah));
            assert_eq!(w.index, on_page.map_or(u32::MAX, |l| l.index), "{w:?}");
        }
    }

    #[test]
    fn word_outcomes_span_passages_and_leave_out_unread_and_peeked_words() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = free_take(&ref_idx);
        let _ = say(&mut pipe, &ikhlas(&ref_idx, true));
        let _ = say(&mut pipe, &basmala(&ref_idx));
        let _ = say(&mut pipe, &nas(&ref_idx));
        // Shows the first word of 114:3, which is never read.
        let _ = pipe.peek_next_word();

        let words = pipe.take_word_outcomes();

        let count = |from, to| {
            let (a, b) = ref_idx.passage_range(from, to).expect("range");
            (b - a) as usize
        };
        assert_eq!(
            words.len(),
            count((112, 1), (112, 4)) + count((114, 1), (114, 2))
        );
        assert!(places(&words).is_sorted());
        for w in &words {
            let slipped = (w.surah, w.ayah, w.word_in_ayah) == (112, 3, 1);
            assert_eq!(w.status == WordStatus::Mistake, slipped, "{w:?}");
            if w.surah == 112 {
                assert_eq!(w.index, u32::MAX);
            } else {
                assert_eq!(
                    w.index,
                    passage_index(&pipe, w.surah, w.ayah, w.word_in_ayah)
                );
            }
        }
    }

    #[test]
    fn word_outcomes_follow_a_dismissal_and_are_empty_without_checking() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = free_take(&ref_idx);
        let _ = say(&mut pipe, &ikhlas(&ref_idx, true));
        let _ = pipe.dismiss_mistake_with_kind(passage_index(&pipe, 112, 3, 1), false);
        let words = pipe.take_word_outcomes();
        assert!(!words.is_empty());
        assert!(words.iter().all(|w| w.status == WordStatus::Revealed));

        let mut unchecked = HifzPipeline::new_follow_v1_with_checking(
            Arc::clone(&ref_idx),
            (112, 1),
            (112, 4),
            true,
            false,
            false,
            Arc::new(AlternativesTable::default()),
            Arc::new(V1Constants::default()),
            Arc::new(FollowerConstants::default()),
        )
        .expect("passage");
        let _ = say(&mut unchecked, &ikhlas(&ref_idx, false));
        assert!(unchecked.summary().attempted > 0);
        assert!(unchecked.take_word_outcomes().is_empty());
    }

    #[test]
    fn a_page_turn_moves_the_first_peek_and_nothing_locked() {
        let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
        let mut pipe = free_take(&ref_idx);
        pipe.set_page_hint(Some((112, 1)), vec![(112, 1)]);
        let _ = pipe.peek_next_word();
        let shown = pipe.revealed_through().expect("peeked");
        assert_eq!((shown.surah, shown.ayah, shown.position), (112, 1, 1));
        assert!(!pipe.is_locked());

        let _ = say(&mut pipe, &nas(&ref_idx));
        assert!(pipe.is_locked());
        let (snapshot, shown) = (pipe.snapshot(), pipe.revealed_through());
        pipe.set_page_hint(None, vec![(1, 1)]);
        assert_eq!(pipe.snapshot(), snapshot);
        assert_eq!(pipe.revealed_through(), shown);
        assert_eq!(pipe.locked_ayah(), Some((114, 1)));

        // While the next place is looked for, the peek goes on from what is shown.
        let _ = say(&mut pipe, &basmala(&ref_idx));
        assert!(!pipe.is_locked());
        let _ = pipe.peek_next_word();
        assert!(pipe.revealed_through() > shown);

        let mut fixed = second_look_pipe(&ref_idx, (1, 3));
        fixed.set_page_hint(Some((112, 1)), vec![(112, 1)]);
        let _ = fixed.peek_next_word();
        assert_eq!(fixed.revealed_through().map(|r| r.surah), Some(1));
    }
    // @ai-end
}
