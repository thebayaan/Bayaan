//! UniFFI exports for `bayaan-hifz`:
//! - [`FfiHifzEngine`]: Stateful streaming Hifz recitation & second-look judge facade
//! - Pure-data Share Card layout planner (`plan_share_card`, `wrap_share_words`,
//!   `list_share_reading_themes`, `share_starburst_path_data`, etc.)

use std::sync::{Arc, Mutex};
use std::time::Instant;

use bayaan_hifz::aligner::{MistakeKind, WordStatus};
use bayaan_hifz::constants::{AlternativesTable, FollowerConstants, V1Constants};
use bayaan_hifz::engine::{
    HifzPipeline, JudgePass, JudgeRequest, JudgeStats, JudgeStep, PcmStep, PipelineConfig, StepDiff,
};
use bayaan_hifz::identify::{
    AyahIdentifyEngine, IDENTIFY_TIMEOUT_MS, IdentifyCandidate, IdentifyConfig, IdentifyIndex,
    IdentifyStatus, IdentifySummary, IdentifyUpdate, IdentifyWordProgress, TilawaEngineVersion,
};
use bayaan_hifz::judge::Answer;
use bayaan_hifz::marks::{
    LineWordCharSpan, RecitationLifecycleState, RecitationStopReason, RecitationWordMark,
    RevealedThrough, SessionLifecycleTracker, WordMarkKind, WordMarkStatus, is_revealed,
    mark_at_char,
};
use bayaan_hifz::practice::{
    PRACTICE_TIMEOUT_MS, PracticeCorrectionFlag, PracticeCorrectionKind, PracticeCorrectionSource,
    PracticeEngine, PracticeMode, PracticeOutcome, PracticeStopReason, PracticeSummary,
    PracticeTarget, PracticeUpdate,
};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::session::{
    AyahSummary, HifzMode, MistakeLogEntry, SessionSummary, WordState, WordVisibility,
};
use bayaan_hifz::share::{
    BasmallahPlan, CanvasSize, CardAspect, CardBackground, CardPalette, CardPlan, CardRequest,
    CardTheme, HeaderPlan, LineBreak, ReadingTheme, ResolvedTheme, ShareUrlContentType,
    StarburstPlacement, StudioBasmallahPlan, StudioCardColors, StudioHostMetrics,
    StudioRewayahLabelPlan, StudioShareCardPlan, StudioShareCardRequest, StudioSurahSectionPlan,
    StudioVerseEntry, StudioVerseTextRun, StudioWatermarkPlan, TextBlockPlan, TextMeasure,
    ThemeMode, WatermarkPlan, adhkar_share_url, anchor_share_url, canvas_size, dhikr_share_url,
    extract_surah_id_from_url, format_citation, format_quran_text_citation,
    format_share_as_text_message, infer_share_content_type, mushaf_share_url, plan_card_ref,
    plan_studio_share_card as core_plan_studio_share_card, reading_themes, recitation_share_url,
    reciter_share_url, resolve_theme, starburst_path_data,
    studio_add_verse_marker as core_studio_add_verse_marker, studio_card_colors,
    studio_qcf_surah_char, surah_share_url, verse_share_url, wrap_words,
};
use bayaan_hifz::tokens::{BLANK, VOCAB_SIZE, id_of};
use bayaan_models::{BayaanError, MushafScript, VerseKey};

use crate::types::FfiRect;

// ── Hifz Engine DTOs ────────────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, uniffi::Enum)]
pub enum FfiHifzMode {
    #[default]
    HideAll,
    BlurWords,
    FirstWordOnly,
    ProgressiveReveal,
}

impl From<FfiHifzMode> for HifzMode {
    fn from(m: FfiHifzMode) -> Self {
        match m {
            FfiHifzMode::HideAll => Self::HideAll,
            FfiHifzMode::BlurWords => Self::BlurWords,
            FfiHifzMode::FirstWordOnly => Self::FirstWordOnly,
            FfiHifzMode::ProgressiveReveal => Self::ProgressiveReveal,
        }
    }
}

impl From<HifzMode> for FfiHifzMode {
    fn from(m: HifzMode) -> Self {
        match m {
            HifzMode::HideAll => Self::HideAll,
            HifzMode::BlurWords => Self::BlurWords,
            HifzMode::FirstWordOnly => Self::FirstWordOnly,
            HifzMode::ProgressiveReveal => Self::ProgressiveReveal,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHifzWordStatus {
    Pending,
    Revealed,
    Current,
    Mistake,
    Skipped,
}

impl From<WordStatus> for FfiHifzWordStatus {
    fn from(s: WordStatus) -> Self {
        match s {
            WordStatus::Pending => Self::Pending,
            WordStatus::Revealed => Self::Revealed,
            WordStatus::Current => Self::Current,
            WordStatus::Mistake => Self::Mistake,
            WordStatus::Skipped => Self::Skipped,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHifzWordVisibility {
    Hidden,
    Blurred,
    Visible,
}

impl From<WordVisibility> for FfiHifzWordVisibility {
    fn from(v: WordVisibility) -> Self {
        match v {
            WordVisibility::Hidden => Self::Hidden,
            WordVisibility::Blurred => Self::Blurred,
            WordVisibility::Visible => Self::Visible,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiHifzMistakeKind {
    Wrong,
    Omitted,
    Added,
}

impl From<MistakeKind> for FfiHifzMistakeKind {
    fn from(k: MistakeKind) -> Self {
        match k {
            MistakeKind::Wrong => Self::Wrong,
            MistakeKind::Omitted => Self::Omitted,
            MistakeKind::Added => Self::Added,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiHifzWordState {
    pub index: u32,
    pub surah: u16,
    pub ayah: u16,
    pub word_in_ayah: u16,
    pub status: FfiHifzWordStatus,
    pub visibility: FfiHifzWordVisibility,
    pub peeked: bool,
}

impl From<WordState> for FfiHifzWordState {
    fn from(w: WordState) -> Self {
        Self {
            index: w.index,
            surah: w.surah,
            ayah: w.ayah,
            word_in_ayah: w.word_in_ayah,
            status: w.status.into(),
            visibility: w.visibility.into(),
            peeked: w.peeked,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiHifzMistakeLogEntry {
    pub surah: u16,
    pub ayah: u16,
    pub word_in_ayah: u16,
    pub index: u32,
    pub kind: FfiHifzMistakeKind,
    pub confidence: f32,
    pub resolved: bool,
    pub dismissed: bool,
}

impl From<MistakeLogEntry> for FfiHifzMistakeLogEntry {
    fn from(m: MistakeLogEntry) -> Self {
        Self {
            surah: m.surah,
            ayah: m.ayah,
            word_in_ayah: m.word_in_ayah,
            index: m.index,
            kind: m.kind.into(),
            confidence: m.confidence,
            resolved: m.resolved,
            dismissed: m.dismissed,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiHifzAyahSummary {
    pub surah: u16,
    pub ayah: u16,
    pub words: u16,
    pub correct: u16,
    pub mistakes: u16,
    pub peeked: u16,
}

impl From<AyahSummary> for FfiHifzAyahSummary {
    fn from(a: AyahSummary) -> Self {
        Self {
            surah: a.surah,
            ayah: a.ayah,
            words: a.words,
            correct: a.correct,
            mistakes: a.mistakes,
            peeked: a.peeked,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiHifzSessionSummary {
    pub total_words: u32,
    pub attempted: u32,
    pub correct: u32,
    pub wrong: u32,
    pub skipped: u32,
    pub peeks: u32,
    pub accuracy_percent: f32,
    pub progress: f32,
    pub ayahs: Vec<FfiHifzAyahSummary>,
    pub mistake_log: Vec<FfiHifzMistakeLogEntry>,
}

impl From<SessionSummary> for FfiHifzSessionSummary {
    fn from(s: SessionSummary) -> Self {
        Self {
            total_words: s.total_words,
            attempted: s.attempted,
            correct: s.correct,
            wrong: s.wrong,
            skipped: s.skipped,
            peeks: s.peeks,
            accuracy_percent: s.accuracy_percent,
            progress: s.progress,
            ayahs: s.ayahs.into_iter().map(Into::into).collect(),
            mistake_log: s.mistake_log.into_iter().map(Into::into).collect(),
        }
    }
}

/// Which pass of `secondLook` a [`FfiHifzJudgeRequestLe`] belongs to.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, uniffi::Enum)]
pub enum FfiHifzJudgePass {
    #[default]
    FirstPass,
    PaddedWord,
}

impl From<JudgePass> for FfiHifzJudgePass {
    fn from(p: JudgePass) -> Self {
        match p {
            JudgePass::FirstPass => Self::FirstPass,
            JudgePass::PaddedWord => Self::PaddedWord,
        }
    }
}

/// Pass-1 `secondLook` verdict (`judge.ts::JudgeAnswer`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHifzJudgeAnswer {
    Fits,
    Wrong,
    Absent,
    Neither,
}

impl From<Answer> for FfiHifzJudgeAnswer {
    fn from(a: Answer) -> Self {
        match a {
            Answer::Fits => Self::Fits,
            Answer::Wrong => Self::Wrong,
            Answer::Absent => Self::Absent,
            Answer::Neither => Self::Neither,
        }
    }
}

/// Packed Little-Endian `f32` judge request (`FFI_SPEC.md` §1.2 Hot Path 2 & §3.4 2-pass judge).
///
/// Crosses UniFFI as contiguous `Vec<u8>` (`Data` in Swift / `ByteArray` in Kotlin) to
/// avoid element-by-element endian swapping and JVM `List<Float>` boxing.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHifzJudgeRequestLe {
    pub pass: FfiHifzJudgePass,
    pub word_index: u32,
    pub surah: u16,
    pub ayah: u16,
    pub word_in_ayah: u16,
    pub fbank_f32_le: Vec<u8>,
    pub fbank_frames: u32,
    pub timeout_ms: u64,
    #[uniffi(default = 0)]
    pub check_id: u64,
    #[uniffi(default = false)]
    pub is_added: bool,
}

impl From<JudgeRequest> for FfiHifzJudgeRequestLe {
    fn from(r: JudgeRequest) -> Self {
        Self {
            pass: r.pass.into(),
            word_index: r.word_index,
            surah: r.surah,
            ayah: r.ayah,
            word_in_ayah: r.word_in_ayah,
            fbank_f32_le: encode_f32_le(&r.fbank_features),
            fbank_frames: r.fbank_frames,
            timeout_ms: r.timeout_ms,
            check_id: r.check_id,
            is_added: r.is_added,
        }
    }
}

/// Structured output of Pass-1 `submit_judge_logits_step_le` (carrying Pass-2 `padded_request`
/// when `per_letter > -6.0` and the target word has `>= 3` Arabic letters).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiHifzJudgeStep {
    pub diff: FfiHifzStepDiffLe,
    pub answer: FfiHifzJudgeAnswer,
    pub per_letter: Option<f64>,
    pub start_frame: Option<i32>,
    pub end_frame: Option<i32>,
    pub padded_request: Option<FfiHifzJudgeRequestLe>,
}

impl From<JudgeStep> for FfiHifzJudgeStep {
    fn from(step: JudgeStep) -> Self {
        Self {
            diff: step.diff.into(),
            answer: step.answer.into(),
            per_letter: step.per_letter,
            start_frame: step.word_span.map(|(s, _)| s),
            end_frame: step.word_span.map(|(_, e)| e),
            padded_request: step.padded_request.map(Into::into),
        }
    }
}

/// Diagnostics for 2-pass `secondLook` verification during a take (`checkWord.ts::TakeStats`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiHifzJudgeStats {
    pub wakes: u32,
    pub first_passes: u32,
    pub padded_looks: u32,
    pub shown: u32,
    pub cancelled: u32,
    pub failed_open: u32,
    pub timeouts: u32,
    pub dropped_queue_full: u32,
    pub pending_count: u32,
}

impl FfiHifzJudgeStats {
    fn from_core(stats: JudgeStats, pending_count: usize) -> Self {
        Self {
            wakes: stats.wakes,
            first_passes: stats.first_passes,
            padded_looks: stats.padded_looks,
            shown: stats.shown,
            cancelled: stats.cancelled,
            failed_open: stats.failed_open,
            timeouts: stats.timeouts,
            dropped_queue_full: stats.dropped_queue_full,
            pending_count: u32::try_from(pending_count).unwrap_or(u32::MAX),
        }
    }
}

/// Packed Little-Endian `f32` PCM step output (`FFI_SPEC.md` §1.2 / §3.4).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiHifzPcmStepLe {
    pub level: f32,
    pub is_speech: bool,
    pub snr_db: f32,
    pub fbank_windows_f32_le: Vec<u8>,
    pub window_count: u32,
    pub word_updates: Vec<FfiHifzWordState>,
    pub judge_requests: Vec<FfiHifzJudgeRequestLe>,
}

impl From<PcmStep> for FfiHifzPcmStepLe {
    fn from(s: PcmStep) -> Self {
        Self {
            level: s.level,
            is_speech: s.is_speech,
            snr_db: s.snr_db,
            fbank_windows_f32_le: encode_f32_le(&s.fbank_windows),
            window_count: s.window_count,
            word_updates: s.word_updates.into_iter().map(Into::into).collect(),
            judge_requests: s.judge_requests.into_iter().map(Into::into).collect(),
        }
    }
}

/// Trailing padded Tilawa fbank windows drained at end-of-take (`FFI_SPEC.md` §3.4).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHifzTailWindows {
    pub fbank_windows_f32_le: Vec<u8>,
    pub window_count: u32,
}

/// Packed Little-Endian `f32` aligner step diff (`FFI_SPEC.md` §1.2 / §3.4).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiHifzStepDiffLe {
    pub word_updates: Vec<FfiHifzWordState>,
    pub new_mistakes: Vec<FfiHifzMistakeLogEntry>,
    pub judge_requests: Vec<FfiHifzJudgeRequestLe>,
    pub restarted_at: Option<u32>,
    pub summary: FfiHifzSessionSummary,
}

impl From<StepDiff> for FfiHifzStepDiffLe {
    fn from(d: StepDiff) -> Self {
        Self {
            word_updates: d.word_updates.into_iter().map(Into::into).collect(),
            new_mistakes: d.new_mistakes.into_iter().map(Into::into).collect(),
            judge_requests: d.judge_requests.into_iter().map(Into::into).collect(),
            restarted_at: d.restarted_at,
            summary: d.summary.into(),
        }
    }
}

fn encode_f32_le(values: &[f32]) -> Vec<u8> {
    let mut out = Vec::with_capacity(values.len().saturating_mul(4));
    for &v in values {
        out.extend_from_slice(&v.to_le_bytes());
    }
    out
}

fn decode_i16_le(bytes: &[u8], field: &str) -> Result<Vec<i16>, BayaanError> {
    if !bytes.len().is_multiple_of(2) {
        return Err(BayaanError::InvalidArgument {
            message: format!(
                "{field} byte length ({}) must be a multiple of 2 (packed i16 LE)",
                bytes.len()
            ),
        });
    }
    let mut out = Vec::with_capacity(bytes.len() / 2);
    for chunk in bytes.chunks_exact(2) {
        out.push(i16::from_le_bytes([chunk[0], chunk[1]]));
    }
    Ok(out)
}

fn decode_f32_le(bytes: &[u8], field: &str) -> Result<Vec<f32>, BayaanError> {
    if !bytes.len().is_multiple_of(4) {
        return Err(BayaanError::InvalidArgument {
            message: format!(
                "{field} byte length ({}) must be a multiple of 4 (packed f32 LE)",
                bytes.len()
            ),
        });
    }
    let mut out = Vec::with_capacity(bytes.len() / 4);
    for chunk in bytes.chunks_exact(4) {
        out.push(f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]));
    }
    Ok(out)
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiHifzJudgeRequest {
    pub word_index: u32,
    pub surah: u16,
    pub ayah: u16,
    pub word_in_ayah: u16,
    pub fbank_features: Vec<f32>,
    pub fbank_frames: u32,
    #[uniffi(default = 0)]
    pub check_id: u64,
    #[uniffi(default = false)]
    pub is_added: bool,
}

impl From<JudgeRequest> for FfiHifzJudgeRequest {
    fn from(r: JudgeRequest) -> Self {
        Self {
            word_index: r.word_index,
            surah: r.surah,
            ayah: r.ayah,
            word_in_ayah: r.word_in_ayah,
            fbank_features: r.fbank_features,
            fbank_frames: r.fbank_frames,
            check_id: r.check_id,
            is_added: r.is_added,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiHifzPcmStep {
    pub level: f32,
    pub is_speech: bool,
    pub snr_db: f32,
    pub fbank_windows: Vec<f32>,
    pub window_count: u32,
    pub word_updates: Vec<FfiHifzWordState>,
    pub judge_requests: Vec<FfiHifzJudgeRequest>,
}

impl From<PcmStep> for FfiHifzPcmStep {
    fn from(s: PcmStep) -> Self {
        Self {
            level: s.level,
            is_speech: s.is_speech,
            snr_db: s.snr_db,
            fbank_windows: s.fbank_windows,
            window_count: s.window_count,
            word_updates: s.word_updates.into_iter().map(Into::into).collect(),
            judge_requests: s.judge_requests.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiHifzStepDiff {
    pub word_updates: Vec<FfiHifzWordState>,
    pub new_mistakes: Vec<FfiHifzMistakeLogEntry>,
    pub judge_requests: Vec<FfiHifzJudgeRequest>,
    pub restarted_at: Option<u32>,
    pub summary: FfiHifzSessionSummary,
}

impl From<StepDiff> for FfiHifzStepDiff {
    fn from(d: StepDiff) -> Self {
        Self {
            word_updates: d.word_updates.into_iter().map(Into::into).collect(),
            new_mistakes: d.new_mistakes.into_iter().map(Into::into).collect(),
            judge_requests: d.judge_requests.into_iter().map(Into::into).collect(),
            restarted_at: d.restarted_at,
            summary: d.summary.into(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiHifzPipelineConfig {
    pub mode: FfiHifzMode,
    pub enable_second_look: bool,
    pub hint_after_ms: u64,
    #[uniffi(default = true)]
    pub check_mistakes: bool,
}

impl From<FfiHifzPipelineConfig> for PipelineConfig {
    fn from(c: FfiHifzPipelineConfig) -> Self {
        Self {
            mode: c.mode.into(),
            check_mistakes: c.check_mistakes,
            enable_second_look: c.enable_second_look,
            hint_after_ms: c.hint_after_ms,
        }
    }
}

// ── Reveal, Marks, Auto-Turn, Lifecycle, Identify & Practice DTOs ───────────

/// Compact `(surah, ayah)` coordinate record.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Record)]
pub struct FfiHifzVerseRef {
    pub surah: u16,
    pub ayah: u16,
}

impl From<(u16, u16)> for FfiHifzVerseRef {
    fn from((surah, ayah): (u16, u16)) -> Self {
        Self { surah, ayah }
    }
}

/// Completed ayah with confidence score.
#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiHifzRecitedAyah {
    pub surah: u16,
    pub ayah: u16,
    pub confidence: f32,
}

impl From<(u16, u16, f32)> for FfiHifzRecitedAyah {
    fn from((surah, ayah, confidence): (u16, u16, f32)) -> Self {
        Self {
            surah,
            ayah,
            confidence,
        }
    }
}

/// Monotonic forward reveal cursor (`services/recitation/reveal.ts::RevealedThrough`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiHifzRevealedThrough {
    pub surah: u16,
    pub ayah: u16,
    /// Last 1-based word position revealed (`u16::MAX` = whole ayah).
    pub position: u16,
}

impl From<RevealedThrough> for FfiHifzRevealedThrough {
    fn from(r: RevealedThrough) -> Self {
        Self {
            surah: r.surah,
            ayah: r.ayah,
            position: r.position,
        }
    }
}

/// Kind of visible canvas mistake mark (`wordMarks.ts::MarkKind`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHifzWordMarkKind {
    Missed,
    Wrong,
    Added,
}

impl From<WordMarkKind> for FfiHifzWordMarkKind {
    fn from(k: WordMarkKind) -> Self {
        match k {
            WordMarkKind::Missed => Self::Missed,
            WordMarkKind::Wrong => Self::Wrong,
            WordMarkKind::Added => Self::Added,
        }
    }
}

impl From<FfiHifzWordMarkKind> for WordMarkKind {
    fn from(k: FfiHifzWordMarkKind) -> Self {
        match k {
            FfiHifzWordMarkKind::Missed => Self::Missed,
            FfiHifzWordMarkKind::Wrong => Self::Wrong,
            FfiHifzWordMarkKind::Added => Self::Added,
        }
    }
}

/// Lifecycle status of a live mistake mark (`wordMarks.ts::MarkStatus`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHifzWordMarkStatus {
    Suspect,
    Checking,
    Mistake,
    Corrected,
    Noted,
}

impl From<WordMarkStatus> for FfiHifzWordMarkStatus {
    fn from(s: WordMarkStatus) -> Self {
        match s {
            WordMarkStatus::Suspect => Self::Suspect,
            WordMarkStatus::Checking => Self::Checking,
            WordMarkStatus::Mistake => Self::Mistake,
            WordMarkStatus::Corrected => Self::Corrected,
            WordMarkStatus::Noted => Self::Noted,
        }
    }
}

impl From<FfiHifzWordMarkStatus> for WordMarkStatus {
    fn from(s: FfiHifzWordMarkStatus) -> Self {
        match s {
            FfiHifzWordMarkStatus::Suspect => Self::Suspect,
            FfiHifzWordMarkStatus::Checking => Self::Checking,
            FfiHifzWordMarkStatus::Mistake => Self::Mistake,
            FfiHifzWordMarkStatus::Corrected => Self::Corrected,
            FfiHifzWordMarkStatus::Noted => Self::Noted,
        }
    }
}

/// Live canvas mistake mark (`wordMarks.ts::WordMark`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiHifzWordMark {
    pub surah: u16,
    pub ayah: u16,
    /// 0-based Tilawa word index within `(surah, ayah)`.
    pub word: u16,
    pub total_words: u16,
    pub kind: FfiHifzWordMarkKind,
    pub status: FfiHifzWordMarkStatus,
    pub since_ms: u64,
}

impl From<RecitationWordMark> for FfiHifzWordMark {
    fn from(m: RecitationWordMark) -> Self {
        Self {
            surah: m.surah,
            ayah: m.ayah,
            word: m.word,
            total_words: m.total_words,
            kind: m.kind.into(),
            status: m.status.into(),
            since_ms: m.since_ms,
        }
    }
}

impl From<FfiHifzWordMark> for RecitationWordMark {
    fn from(m: FfiHifzWordMark) -> Self {
        Self {
            surah: m.surah,
            ayah: m.ayah,
            word: m.word,
            total_words: m.total_words,
            kind: m.kind.into(),
            status: m.status.into(),
            since_ms: m.since_ms,
        }
    }
}

/// Character span of one Mushaf line word for [`hifz_mark_at_char`] (`recitationTap.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiHifzLineWordCharSpan {
    pub start_char: u32,
    pub word_end_char: u32,
    pub surah: u16,
    pub ayah: u16,
    pub word_position_1based: u16,
}

impl From<FfiHifzLineWordCharSpan> for LineWordCharSpan {
    fn from(s: FfiHifzLineWordCharSpan) -> Self {
        Self {
            start_char: s.start_char,
            word_end_char: s.word_end_char,
            surah: s.surah,
            ayah: s.ayah,
            word_position_1based: s.word_position_1based,
        }
    }
}

/// Emitted when the active recitation cursor crosses onto a different Mushaf page.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiHifzAutoPageTurn {
    pub from_page: u16,
    pub to_page: u16,
    pub surah: u16,
    pub ayah: u16,
    pub word_in_ayah: u16,
}

/// Interruption / hold / watchdog session lifecycle state (`sessionRunner.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHifzLifecycleState {
    Idle,
    Downloading,
    Loading,
    Listening,
    Paused,
    Held,
    Stopping,
    Error,
}

impl From<RecitationLifecycleState> for FfiHifzLifecycleState {
    fn from(s: RecitationLifecycleState) -> Self {
        match s {
            RecitationLifecycleState::Idle => Self::Idle,
            RecitationLifecycleState::Downloading => Self::Downloading,
            RecitationLifecycleState::Loading => Self::Loading,
            RecitationLifecycleState::Listening => Self::Listening,
            RecitationLifecycleState::Paused => Self::Paused,
            RecitationLifecycleState::Held => Self::Held,
            RecitationLifecycleState::Stopping => Self::Stopping,
            RecitationLifecycleState::Error => Self::Error,
        }
    }
}

/// Reason a listening session stopped (`sessionRunner.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHifzStopReason {
    User,
    Completed,
    NotFound,
    MicSilent,
    Interruption,
    Background,
    Superseded,
    ModelRemoved,
}

impl From<RecitationStopReason> for FfiHifzStopReason {
    fn from(r: RecitationStopReason) -> Self {
        match r {
            RecitationStopReason::User => Self::User,
            RecitationStopReason::Completed => Self::Completed,
            RecitationStopReason::NotFound => Self::NotFound,
            RecitationStopReason::MicSilent => Self::MicSilent,
            RecitationStopReason::Interruption => Self::Interruption,
            RecitationStopReason::Background => Self::Background,
            RecitationStopReason::Superseded => Self::Superseded,
            RecitationStopReason::ModelRemoved => Self::ModelRemoved,
        }
    }
}

/// Tilawa engine version selector (`FFI_SPEC.md` §3.4 — `V1` default, `V0` compat).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, uniffi::Enum)]
pub enum FfiTilawaEngineVersion {
    #[default]
    V1,
    V0,
}

impl From<FfiTilawaEngineVersion> for TilawaEngineVersion {
    fn from(v: FfiTilawaEngineVersion) -> Self {
        match v {
            FfiTilawaEngineVersion::V1 => Self::V1,
            FfiTilawaEngineVersion::V0 => Self::V0,
        }
    }
}

impl From<TilawaEngineVersion> for FfiTilawaEngineVersion {
    fn from(v: TilawaEngineVersion) -> Self {
        match v {
            TilawaEngineVersion::V1 => Self::V1,
            TilawaEngineVersion::V0 => Self::V0,
        }
    }
}

/// Configuration for `start_identify_session` ("Which Ayah?").
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiIdentifyConfig {
    pub hint_surah: Option<u16>,
    pub hint_ayah: Option<u16>,
    /// Listening timeout in ms (`0` uses default `20_000` ms).
    pub timeout_ms: u64,
    pub engine_version: FfiTilawaEngineVersion,
}

impl From<FfiIdentifyConfig> for IdentifyConfig {
    fn from(c: FfiIdentifyConfig) -> Self {
        Self {
            hint: match (c.hint_surah, c.hint_ayah) {
                (Some(s), Some(a)) => Some((s, a)),
                _ => None,
            },
            timeout_ms: if c.timeout_ms == 0 {
                IDENTIFY_TIMEOUT_MS
            } else {
                c.timeout_ms
            },
            engine_version: c.engine_version.into(),
        }
    }
}

/// Live status of a "Which Ayah?" session (`AyahIdentifyService.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiIdentifyStatus {
    Listening,
    Found,
    NotFound,
    Stopped,
}

impl From<IdentifyStatus> for FfiIdentifyStatus {
    fn from(s: IdentifyStatus) -> Self {
        match s {
            IdentifyStatus::Listening => Self::Listening,
            IdentifyStatus::Found => Self::Found,
            IdentifyStatus::NotFound => Self::NotFound,
            IdentifyStatus::Stopped => Self::Stopped,
        }
    }
}

/// Ranked `verse_candidate` emitted by `AyahIdentifyEngine`.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiIdentifyCandidate {
    pub surah: u16,
    pub ayah: u16,
    pub confidence: f32,
    pub matched_words: u16,
    pub total_words: u16,
    pub twins: Vec<FfiHifzVerseRef>,
}

impl From<IdentifyCandidate> for FfiIdentifyCandidate {
    fn from(c: IdentifyCandidate) -> Self {
        Self {
            surah: c.surah,
            ayah: c.ayah,
            confidence: c.confidence,
            matched_words: c.matched_words,
            total_words: c.total_words,
            twins: c.twins.into_iter().map(Into::into).collect(),
        }
    }
}

/// Live `word_progress` cursor emitted by Identify / Practice engines.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiIdentifyWordProgress {
    pub surah: u16,
    pub ayah: u16,
    pub word_index: u16,
    pub total_words: u16,
    pub matched_indices: Vec<u16>,
}

impl From<IdentifyWordProgress> for FfiIdentifyWordProgress {
    fn from(wp: IdentifyWordProgress) -> Self {
        Self {
            surah: wp.surah,
            ayah: wp.ayah,
            word_index: wp.word_index,
            total_words: wp.total_words,
            matched_indices: wp.matched_indices,
        }
    }
}

/// Incremental output of `identify_feed_ctc_logits_le`.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiIdentifyUpdate {
    pub status: FfiIdentifyStatus,
    pub verse_candidates: Vec<FfiIdentifyCandidate>,
    pub word_progress: Option<FfiIdentifyWordProgress>,
    pub matched: Option<FfiHifzVerseRef>,
    pub current: Option<FfiHifzVerseRef>,
    pub twins: Vec<FfiHifzVerseRef>,
    pub elapsed_ms: u64,
}

impl From<IdentifyUpdate> for FfiIdentifyUpdate {
    fn from(u: IdentifyUpdate) -> Self {
        Self {
            status: u.status.into(),
            verse_candidates: u.verse_candidates.into_iter().map(Into::into).collect(),
            word_progress: u.word_progress.map(Into::into),
            matched: u.matched.map(Into::into),
            current: u.current.map(Into::into),
            twins: u.twins.into_iter().map(Into::into).collect(),
            elapsed_ms: u.elapsed_ms,
        }
    }
}

/// Final summary returned by `finish_identify_session`.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiIdentifySummary {
    pub status: FfiIdentifyStatus,
    pub matched: Option<FfiHifzVerseRef>,
    pub current: Option<FfiHifzVerseRef>,
    pub twins: Vec<FfiHifzVerseRef>,
    pub candidates: Vec<FfiIdentifyCandidate>,
    pub recited_ayat: Vec<FfiHifzRecitedAyah>,
    pub time_to_match_ms: Option<u64>,
    pub listened_ms: u64,
    pub engine_version: FfiTilawaEngineVersion,
}

impl From<IdentifySummary> for FfiIdentifySummary {
    fn from(s: IdentifySummary) -> Self {
        Self {
            status: s.status.into(),
            matched: s.matched.map(Into::into),
            current: s.current.map(Into::into),
            twins: s.twins.into_iter().map(Into::into).collect(),
            candidates: s.candidates.into_iter().map(Into::into).collect(),
            recited_ayat: s.recited_ayat.into_iter().map(Into::into).collect(),
            time_to_match_ms: s.time_to_match_ms,
            listened_ms: s.listened_ms,
            engine_version: s.engine_version.into(),
        }
    }
}

/// Practice mode (`PracticeTarget['mode']`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, uniffi::Enum)]
pub enum FfiPracticeMode {
    #[default]
    Correction,
    Tracking,
}

impl From<FfiPracticeMode> for PracticeMode {
    fn from(m: FfiPracticeMode) -> Self {
        match m {
            FfiPracticeMode::Correction => Self::Correction,
            FfiPracticeMode::Tracking => Self::Tracking,
        }
    }
}

/// Final verdict of a practice take (`practice/types.ts::PracticeOutcome`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiPracticeOutcome {
    Clean,
    Flagged,
    Partial,
    Other,
    Nothing,
}

impl From<PracticeOutcome> for FfiPracticeOutcome {
    fn from(o: PracticeOutcome) -> Self {
        match o {
            PracticeOutcome::Clean => Self::Clean,
            PracticeOutcome::Flagged => Self::Flagged,
            PracticeOutcome::Partial => Self::Partial,
            PracticeOutcome::Other => Self::Other,
            PracticeOutcome::Nothing => Self::Nothing,
        }
    }
}

/// Reason a practice take should automatically stop (`PracticeService.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiPracticeStopReason {
    NotFound,
    Completed,
    User,
}

impl From<PracticeStopReason> for FfiPracticeStopReason {
    fn from(r: PracticeStopReason) -> Self {
        match r {
            PracticeStopReason::NotFound => Self::NotFound,
            PracticeStopReason::Completed => Self::Completed,
            PracticeStopReason::User => Self::User,
        }
    }
}

/// Origin of a structural or word practice correction flag.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiPracticeCorrectionSource {
    AyahOrder,
    SimilarVerse,
    Word,
}

impl From<PracticeCorrectionSource> for FfiPracticeCorrectionSource {
    fn from(s: PracticeCorrectionSource) -> Self {
        match s {
            PracticeCorrectionSource::AyahOrder => Self::AyahOrder,
            PracticeCorrectionSource::SimilarVerse => Self::SimilarVerse,
            PracticeCorrectionSource::Word => Self::Word,
        }
    }
}

/// Engine correction issue kind (`take.ts::TakeFlag['kind']`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiPracticeCorrectionKind {
    PossibleSkippedAyah,
    PossibleOmission,
    PossibleSubstitution,
}

impl From<PracticeCorrectionKind> for FfiPracticeCorrectionKind {
    fn from(k: PracticeCorrectionKind) -> Self {
        match k {
            PracticeCorrectionKind::PossibleSkippedAyah => Self::PossibleSkippedAyah,
            PracticeCorrectionKind::PossibleOmission => Self::PossibleOmission,
            PracticeCorrectionKind::PossibleSubstitution => Self::PossibleSubstitution,
        }
    }
}

/// Shown correction flag emitted by `PracticeEngine` (`structural: correction` parity).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPracticeCorrectionFlag {
    pub kind: FfiPracticeCorrectionKind,
    pub shown_kind: String,
    pub surah: u16,
    pub ayah: u16,
    pub word: u16,
    pub total_words: u16,
    pub source: FfiPracticeCorrectionSource,
    pub key: String,
}

impl From<PracticeCorrectionFlag> for FfiPracticeCorrectionFlag {
    fn from(f: PracticeCorrectionFlag) -> Self {
        Self {
            kind: f.kind.into(),
            shown_kind: f.shown_kind,
            surah: f.surah,
            ayah: f.ayah,
            word: f.word,
            total_words: f.total_words,
            source: f.source.into(),
            key: f.key,
        }
    }
}

/// Practice session configuration (`practice/types.ts::PracticeTarget`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPracticeTarget {
    pub from_surah: Option<u16>,
    pub from_ayah: Option<u16>,
    pub to_surah: Option<u16>,
    pub to_ayah: Option<u16>,
    pub mode: FfiPracticeMode,
    pub accept: Vec<FfiHifzVerseRef>,
    /// Timeout in ms (`0` uses default `25_000` ms).
    pub timeout_ms: u64,
    pub dismissed_flag_keys: Vec<String>,
    pub engine_version: FfiTilawaEngineVersion,
}

impl From<FfiPracticeTarget> for PracticeTarget {
    fn from(t: FfiPracticeTarget) -> Self {
        let from = match (t.from_surah, t.from_ayah) {
            (Some(s), Some(a)) => Some((s, a)),
            _ => None,
        };
        let to = match (t.to_surah, t.to_ayah) {
            (Some(s), Some(a)) => Some((s, a)),
            _ => None,
        };
        Self {
            from,
            to,
            mode: t.mode.into(),
            accept: t.accept.into_iter().map(|v| (v.surah, v.ayah)).collect(),
            timeout_ms: if t.timeout_ms == 0 {
                PRACTICE_TIMEOUT_MS
            } else {
                t.timeout_ms
            },
            dismissed_flag_keys: t.dismissed_flag_keys,
            engine_version: t.engine_version.into(),
        }
    }
}

/// Incremental output of `practice_feed_ctc_logits_le`.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiPracticeUpdate {
    pub word_updates: Vec<FfiHifzWordState>,
    pub current: Option<FfiHifzVerseRef>,
    pub word_progress: Option<FfiIdentifyWordProgress>,
    pub verse_matches: Vec<FfiHifzRecitedAyah>,
    pub new_flags: Vec<FfiPracticeCorrectionFlag>,
    pub attempt: u32,
    pub completed_grace_started: bool,
    pub should_stop_reason: Option<FfiPracticeStopReason>,
    pub elapsed_ms: u64,
}

impl From<PracticeUpdate> for FfiPracticeUpdate {
    fn from(u: PracticeUpdate) -> Self {
        Self {
            word_updates: u.word_updates.into_iter().map(Into::into).collect(),
            current: u.current.map(Into::into),
            word_progress: u.word_progress.map(Into::into),
            verse_matches: u.verse_matches.into_iter().map(Into::into).collect(),
            new_flags: u.new_flags.into_iter().map(Into::into).collect(),
            attempt: u.attempt,
            completed_grace_started: u.completed_grace_started,
            should_stop_reason: u.should_stop_reason.map(Into::into),
            elapsed_ms: u.elapsed_ms,
        }
    }
}

/// Final verdict & summary returned by `finish_practice_session`.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiPracticeSummary {
    pub outcome: FfiPracticeOutcome,
    pub flags: Vec<FfiPracticeCorrectionFlag>,
    pub recited: Vec<FfiHifzRecitedAyah>,
    pub attempt: u32,
    pub total_words: u32,
    pub correct_words: u32,
    pub accuracy_percent: f32,
    pub listened_ms: u64,
    pub engine_version: FfiTilawaEngineVersion,
}

impl From<PracticeSummary> for FfiPracticeSummary {
    fn from(s: PracticeSummary) -> Self {
        Self {
            outcome: s.outcome.into(),
            flags: s.flags.into_iter().map(Into::into).collect(),
            recited: s.recited.into_iter().map(Into::into).collect(),
            attempt: s.attempt,
            total_words: s.total_words,
            correct_words: s.correct_words,
            accuracy_percent: s.accuracy_percent,
            listened_ms: s.listened_ms,
            engine_version: s.engine_version.into(),
        }
    }
}

/// Finds the recitation mark under tapped character `char_index` on a Mushaf line
/// (`develop-ref/components/mushaf/skia/recitationTap.ts::markAtChar`).
#[uniffi::export]
pub fn hifz_mark_at_char(
    spans: Vec<FfiHifzLineWordCharSpan>,
    char_index: u32,
    marks: Vec<FfiHifzWordMark>,
) -> Option<FfiHifzWordMark> {
    let core_spans: Vec<LineWordCharSpan> = spans.into_iter().map(Into::into).collect();
    let core_marks: Vec<RecitationWordMark> = marks.into_iter().map(Into::into).collect();
    mark_at_char(&core_spans, char_index, &core_marks).map(Into::into)
}

enum ActiveHifzSession {
    FollowAlong(Box<HifzPipeline>),
    Identify(Box<AyahIdentifyEngine>),
    Practice(Box<PracticeEngine>),
}

/// Monotonic wall-clock domain shared by `SessionLifecycleTracker` (`MIC_SILENT_MS`,
/// `INTERRUPTION_GIVE_UP_MS`) and `HifzPipeline` (`CHECK_TIMEOUT_MS`), completely decoupled from
/// the audio sample-count clock (`audio_clock_ms()`) so holds and OS interruptions never trigger
/// false `MicSilent` kills or immediate judge timeouts.
struct SessionWallClock {
    anchor_instant: Instant,
    anchor_ms: u64,
    last_stamped_ms: u64,
}

impl SessionWallClock {
    fn reset() -> Self {
        Self {
            anchor_instant: Instant::now(),
            anchor_ms: 0,
            last_stamped_ms: 0,
        }
    }

    fn now_ms(&self) -> u64 {
        let elapsed = u64::try_from(self.anchor_instant.elapsed().as_millis()).unwrap_or(u64::MAX);
        self.anchor_ms
            .saturating_add(elapsed)
            .max(self.last_stamped_ms)
    }

    fn stamp_now_ms(&mut self) -> u64 {
        let now = self.now_ms();
        self.last_stamped_ms = self.last_stamped_ms.max(now);
        now
    }

    fn sync_from_caller(&mut self, caller_ms: u64) -> u64 {
        let aligned = caller_ms.max(self.last_stamped_ms);
        self.anchor_instant = Instant::now();
        self.anchor_ms = aligned;
        self.last_stamped_ms = aligned;
        aligned
    }
}

struct HifzEngineState {
    active: Option<ActiveHifzSession>,
    alternatives: Arc<AlternativesTable>,
    v1_constants: Arc<V1Constants>,
    follower_constants: Arc<FollowerConstants>,
    identify_index: Option<Arc<IdentifyIndex>>,
    lifecycle: SessionLifecycleTracker,
    wall_clock: SessionWallClock,
    current_page: Option<u16>,
}

impl HifzEngineState {
    fn new() -> Self {
        Self {
            active: None,
            alternatives: Arc::new(AlternativesTable::default()),
            v1_constants: Arc::new(V1Constants::default()),
            follower_constants: Arc::new(FollowerConstants::default()),
            identify_index: None,
            lifecycle: SessionLifecycleTracker::new(),
            wall_clock: SessionWallClock::reset(),
            current_page: None,
        }
    }

    fn sync_caller_clock(&mut self, caller_ms: u64) {
        let aligned = self.wall_clock.sync_from_caller(caller_ms);
        if let Some(ActiveHifzSession::FollowAlong(pipe)) = self.active.as_mut() {
            pipe.set_clock_ms(aligned);
        }
    }

    fn ensure_identify_index(&mut self, reference: &ReferenceIndex) -> Arc<IdentifyIndex> {
        if let Some(ref idx) = self.identify_index {
            return Arc::clone(idx);
        }
        let built = Arc::new(IdentifyIndex::build(reference));
        self.identify_index = Some(Arc::clone(&built));
        built
    }

    fn follow_mut(&mut self) -> Result<&mut HifzPipeline, BayaanError> {
        match self.active.as_mut() {
            Some(ActiveHifzSession::FollowAlong(pipe)) => Ok(pipe),
            _ => Err(BayaanError::InvalidArgument {
                message: "no active Hifz follow-along session".to_owned(),
            }),
        }
    }

    fn follow_ref(&self) -> Result<&HifzPipeline, BayaanError> {
        match self.active.as_ref() {
            Some(ActiveHifzSession::FollowAlong(pipe)) => Ok(pipe),
            _ => Err(BayaanError::InvalidArgument {
                message: "no active Hifz follow-along session".to_owned(),
            }),
        }
    }

    fn identify_mut(&mut self) -> Result<&mut AyahIdentifyEngine, BayaanError> {
        match self.active.as_mut() {
            Some(ActiveHifzSession::Identify(engine)) => Ok(engine),
            _ => Err(BayaanError::InvalidArgument {
                message: "no active Identify ('Which Ayah?') session".to_owned(),
            }),
        }
    }

    fn practice_mut(&mut self) -> Result<&mut PracticeEngine, BayaanError> {
        match self.active.as_mut() {
            Some(ActiveHifzSession::Practice(engine)) => Ok(engine),
            _ => Err(BayaanError::InvalidArgument {
                message: "no active Practice session".to_owned(),
            }),
        }
    }

    fn practice_ref(&self) -> Result<&PracticeEngine, BayaanError> {
        match self.active.as_ref() {
            Some(ActiveHifzSession::Practice(engine)) => Ok(engine),
            _ => Err(BayaanError::InvalidArgument {
                message: "no active Practice session".to_owned(),
            }),
        }
    }
}

/// Thread-safe UniFFI facade over `bayaan-hifz` (`ReferenceIndex`, `HifzPipeline`,
/// 2-pass `secondLook`, `AyahIdentifyEngine`, `PracticeEngine`, reveal & lifecycle).
///
/// Lock Hierarchy Invariant (`FFI_SPEC.md` §1.4 Rule 7):
/// `FfiHifzEngine` owns strictly `self.state` and holds NO reference to `BayaanEngine`
/// or `UnifiedAudioState`. Native coordinators MUST drop any `FfiHifzEngine` call before
/// invoking `BayaanEngine::set_mic_active`.
#[derive(uniffi::Object)]
pub struct FfiHifzEngine {
    reference: Arc<ReferenceIndex>,
    state: Mutex<HifzEngineState>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync + 'static>() {}
    assert_send_sync::<FfiHifzEngine>();
};

impl FfiHifzEngine {
    fn lock_state(&self) -> Result<std::sync::MutexGuard<'_, HifzEngineState>, BayaanError> {
        self.state.lock().map_err(|_| BayaanError::DatabaseError {
            message: "Hifz session lock poisoned".to_owned(),
        })
    }

    fn decode_ctc_window(
        logits_f32_le: &[u8],
        frames: u32,
        vocab: u32,
    ) -> Result<Vec<f32>, BayaanError> {
        if vocab as usize != VOCAB_SIZE {
            return Err(BayaanError::InvalidArgument {
                message: format!("expected CTC vocab size {VOCAB_SIZE}, got {vocab}"),
            });
        }
        let mut logits = decode_f32_le(logits_f32_le, "logits_f32_le")?;
        let expected = (frames as usize).saturating_mul(VOCAB_SIZE);
        if frames > 0 && logits.len() < expected {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "CTC logits length {} smaller than frames ({frames}) * vocab ({vocab})",
                    logits.len()
                ),
            });
        }
        if frames > 0 {
            logits.truncate(expected);
        }
        Ok(logits)
    }
}

#[uniffi::export]
impl FfiHifzEngine {
    /// Loads Tilawa's `ref-v3.json` corpus from disk into a compact ~2 MB resident index.
    #[uniffi::constructor]
    pub fn new_from_ref_json(path: String) -> Result<Arc<Self>, BayaanError> {
        let reference =
            ReferenceIndex::from_path(&path).map_err(|e| BayaanError::SerializationError {
                message: e.to_string(),
            })?;
        Ok(Arc::new(Self {
            reference: Arc::new(reference),
            state: Mutex::new(HifzEngineState::new()),
        }))
    }

    /// Loads Tilawa's `ref-v3.json` corpus from raw UTF-8 JSON bytes.
    #[uniffi::constructor]
    pub fn new_from_ref_bytes(bytes: Vec<u8>) -> Result<Arc<Self>, BayaanError> {
        let reference = ReferenceIndex::from_json_bytes(&bytes).map_err(|e| {
            BayaanError::SerializationError {
                message: e.to_string(),
            }
        })?;
        Ok(Arc::new(Self {
            reference: Arc::new(reference),
            state: Mutex::new(HifzEngineState::new()),
        }))
    }

    /// Approximate resident memory of the loaded `ref-v3.json` index in bytes.
    pub fn reference_resident_bytes(&self) -> u64 {
        self.reference.resident_bytes() as u64
    }

    /// Loads bundled `secondLook/alternatives.json` (`1,364,715` B) into the engine for
    /// 2-pass `secondLook` verification and returns the number of indexed word slots.
    pub fn load_second_look_alternatives_json(&self, json: String) -> Result<u32, BayaanError> {
        let table =
            AlternativesTable::from_json(&json).map_err(|e| BayaanError::SerializationError {
                message: e.to_string(),
            })?;
        let slots = u32::try_from(table.word_slot_count()).unwrap_or(u32::MAX);
        let mut guard = self.lock_state()?;
        guard.alternatives = Arc::new(table);
        Ok(slots)
    }

    /// Loads bundled `v1/constants.json` and `followerConstants.npl.json` (preserving NPL-1.2
    /// attribution notice) for tuned 2-pass judge and follower thresholds.
    pub fn load_follower_constants_json(
        &self,
        v1_constants_json: String,
        follower_constants_npl_json: String,
    ) -> Result<(), BayaanError> {
        let v1 = V1Constants::from_json(&v1_constants_json).map_err(|e| {
            BayaanError::SerializationError {
                message: e.to_string(),
            }
        })?;
        let follower = FollowerConstants::from_json(&follower_constants_npl_json).map_err(|e| {
            BayaanError::SerializationError {
                message: e.to_string(),
            }
        })?;
        let mut guard = self.lock_state()?;
        guard.v1_constants = Arc::new(v1);
        guard.follower_constants = Arc::new(follower);
        Ok(())
    }

    /// Starts a single-surah Hifz recitation session (`surah:start_ayah..=surah:end_ayah`).
    pub fn start_session(
        &self,
        surah: u16,
        start_ayah: u16,
        end_ayah: u16,
        mode: FfiHifzMode,
    ) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        self.start_session_range(
            surah,
            start_ayah,
            surah,
            end_ayah,
            FfiHifzPipelineConfig {
                mode,
                enable_second_look: false,
                hint_after_ms: 4_000,
                check_mistakes: true,
            },
        )
    }

    /// Starts a Hifz recitation session over an arbitrary cross-surah range with full config.
    pub fn start_session_range(
        &self,
        from_surah: u16,
        from_ayah: u16,
        to_surah: u16,
        to_ayah: u16,
        config: FfiHifzPipelineConfig,
    ) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let mut pipeline = HifzPipeline::new_with_assets(
            Arc::clone(&self.reference),
            (from_surah, from_ayah),
            (to_surah, to_ayah),
            config.into(),
            Arc::clone(&guard.alternatives),
            Arc::clone(&guard.v1_constants),
            Arc::clone(&guard.follower_constants),
        )
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!(
                "invalid Hifz passage {from_surah}:{from_ayah}..={to_surah}:{to_ayah}"
            ),
        })?;
        pipeline.set_clock_ms(0);
        let snap = pipeline.snapshot().into_iter().map(Into::into).collect();
        guard.active = Some(ActiveHifzSession::FollowAlong(Box::new(pipeline)));
        guard.wall_clock = SessionWallClock::reset();
        guard.lifecycle.start_listening(0);
        Ok(snap)
    }

    /// Starts an `origin/develop` follow-along session using the single `hide_text` boolean
    /// (`recitationHideText`), `check_mistakes` (`recitationCheckMistakes`), and loaded 2-pass
    /// `secondLook` assets over a cross-surah range.
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(default(check_mistakes = true))]
    pub fn start_follow_session_v1(
        &self,
        from_surah: u16,
        from_ayah: u16,
        to_surah: u16,
        to_ayah: u16,
        hide_text: bool,
        enable_second_look: bool,
        check_mistakes: bool,
    ) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let mut pipeline = HifzPipeline::new_follow_v1_with_checking(
            Arc::clone(&self.reference),
            (from_surah, from_ayah),
            (to_surah, to_ayah),
            hide_text,
            check_mistakes,
            enable_second_look,
            Arc::clone(&guard.alternatives),
            Arc::clone(&guard.v1_constants),
            Arc::clone(&guard.follower_constants),
        )
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!(
                "invalid follow-along passage {from_surah}:{from_ayah}..={to_surah}:{to_ayah}"
            ),
        })?;
        pipeline.set_clock_ms(0);
        let snap = pipeline.snapshot().into_iter().map(Into::into).collect();
        guard.active = Some(ActiveHifzSession::FollowAlong(Box::new(pipeline)));
        guard.wall_clock = SessionWallClock::reset();
        guard.lifecycle.start_listening(0);
        Ok(snap)
    }

    /// Starts a whole-Quran Free-Recitation follow-along session matching `origin/develop`
    /// (`services/recitation/v1/engine.ts::startFreeRecitation`):
    ///
    /// Starts unlocked ("Finding your place…") over all 6,236 ayahs using `hint_surah`/`hint_ayah`
    /// and `page_ayat` strictly as soft tie-breakers, emitting zero mistakes until locked onto
    /// the reader's actual starting ayah, then seamlessly transitioning into locked follow-along
    /// + 2-pass `secondLook` checking + auto page-turn.
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(default(check_mistakes = true))]
    pub fn start_free_follow_session_v1(
        &self,
        hint_surah: Option<u16>,
        hint_ayah: Option<u16>,
        page_ayat: Vec<FfiHifzVerseRef>,
        hide_text: bool,
        enable_second_look: bool,
        check_mistakes: bool,
    ) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let index = guard.ensure_identify_index(&self.reference);
        let hint = match (hint_surah, hint_ayah) {
            (Some(s), Some(a)) => Some((s, a)),
            _ => None,
        };
        let page_pairs: Vec<(u16, u16)> =
            page_ayat.into_iter().map(|v| (v.surah, v.ayah)).collect();
        let mut pipeline = HifzPipeline::new_free_follow_v1(
            Arc::clone(&self.reference),
            index,
            hint,
            page_pairs,
            hide_text,
            check_mistakes,
            enable_second_look,
            Arc::clone(&guard.alternatives),
            Arc::clone(&guard.v1_constants),
            Arc::clone(&guard.follower_constants),
        );
        pipeline.set_clock_ms(0);
        let snap = pipeline.snapshot().into_iter().map(Into::into).collect();
        guard.active = Some(ActiveHifzSession::FollowAlong(Box::new(pipeline)));
        guard.wall_clock = SessionWallClock::reset();
        guard.lifecycle.start_listening(0);
        Ok(snap)
    }

    /// Returns `true` when the active follow-along session is locked onto a passage (`false` while
    /// still searching / "Finding your place…" in free-recitation mode).
    pub fn is_follow_locked(&self) -> Result<bool, BayaanError> {
        let guard = self.lock_state()?;
        Ok(guard.follow_ref()?.is_locked())
    }

    /// Returns whether mistake checking (`recitationCheckMistakes`) is enabled for the active
    /// follow-along take.
    pub fn is_check_mistakes(&self) -> Result<bool, BayaanError> {
        let guard = self.lock_state()?;
        Ok(guard.follow_ref()?.check_mistakes())
    }

    /// Feeds 16 kHz mono `i16` PCM audio chunks as packed Little-Endian bytes (`len % 2 == 0`).
    ///
    /// Preferred hot-path entrypoint (`FFI_SPEC.md` §1.2): triggers `FfiConverterData` bulk copy
    /// in Swift and unboxed `ByteArray` in Kotlin with zero element-by-element byte-swapping.
    /// Stamps watchdog and judge timeout clocks with the unified monotonic wall clock (NOT the
    /// audio sample clock) so holds and interruptions never trigger false `MicSilent` kills.
    pub fn feed_pcm_chunk_le(&self, pcm_i16_le: Vec<u8>) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let pcm = decode_i16_le(&pcm_i16_le, "pcm_i16_le")?;
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let step = guard.follow_mut()?.push_pcm_at(&pcm, wall_ms);
        guard.lifecycle.on_pcm_chunk(wall_ms);
        Ok(step.into())
    }

    /// Explicit wall-clock variant of [`feed_pcm_chunk_le`] allowing callers to supply their
    /// monotonic session clock (`now_ms`) directly.
    pub fn feed_pcm_chunk_le_at(
        &self,
        pcm_i16_le: Vec<u8>,
        now_ms: u64,
    ) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let pcm = decode_i16_le(&pcm_i16_le, "pcm_i16_le")?;
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let step = guard.follow_mut()?.push_pcm_at(&pcm, wall_ms);
        guard.lifecycle.on_pcm_chunk(wall_ms);
        Ok(step.into())
    }

    /// Drains any trailing padded Tilawa fbank windows at end-of-take (`FFI_SPEC.md` §3.4)
    /// so the final ~320–450 ms of every take are decoded before `finish_session()`.
    pub fn drain_tail_windows(&self) -> Result<FfiHifzTailWindows, BayaanError> {
        let mut guard = self.lock_state()?;
        let (windows, window_count) = match guard.active.as_mut() {
            Some(ActiveHifzSession::FollowAlong(pipe)) => pipe.drain_tail_windows(),
            Some(ActiveHifzSession::Identify(engine)) => engine.drain_tail_windows(),
            Some(ActiveHifzSession::Practice(engine)) => engine.drain_tail_windows(),
            None => {
                return Err(BayaanError::InvalidArgument {
                    message: "no active Hifz session".to_owned(),
                });
            }
        };
        Ok(FfiHifzTailWindows {
            fbank_windows_f32_le: encode_f32_le(&windows),
            window_count,
        })
    }

    /// Feeds Tilawa ONNX CTC `log_probs` (`[frames, vocab]` flattened) as packed Little-Endian
    /// `f32` bytes (`len % 4 == 0`; expects `vocab == 38`).
    pub fn feed_ctc_logits_le(
        &self,
        logits_f32_le: Vec<u8>,
        frames: u32,
        vocab: u32,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let logits = Self::decode_ctc_window(&logits_f32_le, frames, vocab)?;
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .push_ctc_logits_at(&logits, wall_ms)
            .into())
    }

    /// Explicit wall-clock variant of [`feed_ctc_logits_le`].
    pub fn feed_ctc_logits_le_at(
        &self,
        logits_f32_le: Vec<u8>,
        frames: u32,
        vocab: u32,
        now_ms: u64,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let logits = Self::decode_ctc_window(&logits_f32_le, frames, vocab)?;
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .push_ctc_logits_at(&logits, wall_ms)
            .into())
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` flattened) as packed LE
    /// `f32` bytes for `word_index`. If Pass 2 padded-look is required, the returned
    /// `diff.judge_requests` carries the `FfiHifzJudgePass::PaddedWord` request.
    pub fn submit_judge_logits_le(
        &self,
        word_index: u32,
        log_probs_f32_le: Vec<u8>,
        frames: u32,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let log_probs = decode_f32_le(&log_probs_f32_le, "log_probs_f32_le")?;
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .submit_judge_logits_step_at(word_index, &log_probs, frames, wall_ms)
            .diff
            .into())
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` packed LE `f32`) and returns
    /// structured diagnostics (`answer`, `per_letter`, `start_frame`, `end_frame`, and any Pass-2
    /// `padded_request`).
    pub fn submit_judge_logits_step_le(
        &self,
        word_index: u32,
        log_probs_f32_le: Vec<u8>,
        frames: u32,
    ) -> Result<FfiHifzJudgeStep, BayaanError> {
        let log_probs = decode_f32_le(&log_probs_f32_le, "log_probs_f32_le")?;
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .submit_judge_logits_step_at(word_index, &log_probs, frames, wall_ms)
            .into())
    }

    /// Explicit wall-clock variant of [`submit_judge_logits_step_le`].
    pub fn submit_judge_logits_step_le_at(
        &self,
        word_index: u32,
        log_probs_f32_le: Vec<u8>,
        frames: u32,
        now_ms: u64,
    ) -> Result<FfiHifzJudgeStep, BayaanError> {
        let log_probs = decode_f32_le(&log_probs_f32_le, "log_probs_f32_le")?;
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .submit_judge_logits_step_at(word_index, &log_probs, frames, wall_ms)
            .into())
    }

    /// Discriminator-aware Pass-1 `quran-asr-small` judge submission using `(check_id, is_added)`
    /// from [`FfiHifzJudgeRequestLe`] so coexisting `(word_index, Word)` + `(word_index, Added)`
    /// checks never collide and stale post-timeout/post-restart/post-dismissal replies are ignored.
    pub fn submit_judge_logits_step_for_check_le(
        &self,
        word_index: u32,
        check_id: u64,
        is_added: bool,
        log_probs_f32_le: Vec<u8>,
        frames: u32,
        now_ms: u64,
    ) -> Result<FfiHifzJudgeStep, BayaanError> {
        let log_probs = decode_f32_le(&log_probs_f32_le, "log_probs_f32_le")?;
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .submit_judge_logits_step_for_check_at(
                word_index, check_id, is_added, &log_probs, frames, wall_ms,
            )
            .into())
    }

    /// Submits Pass-2 padded-look `quran-asr-small` judge output (`[frames, 31]` packed LE `f32`)
    /// for `word_index` and evaluates `cancel_keeps(Some(per_letter), Some(inner_gap))` with the
    /// exact `inner_gap <= -3.34` threshold.
    pub fn submit_padded_judge_logits_le(
        &self,
        word_index: u32,
        log_probs_f32_le: Vec<u8>,
        frames: u32,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let log_probs = decode_f32_le(&log_probs_f32_le, "log_probs_f32_le")?;
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe
            .submit_padded_judge_logits(word_index, &log_probs, frames)
            .into())
    }

    /// Discriminator-aware Pass-2 padded-look submission using `check_id` from the Pass-2
    /// [`FfiHifzJudgeRequestLe`] so late post-timeout/post-restart/post-dismissal Pass-2 replies
    /// are cleanly ignored as "too late to count".
    pub fn submit_padded_judge_logits_for_check_le(
        &self,
        word_index: u32,
        check_id: u64,
        log_probs_f32_le: Vec<u8>,
        frames: u32,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let log_probs = decode_f32_le(&log_probs_f32_le, "log_probs_f32_le")?;
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe
            .submit_padded_judge_logits_for_check(word_index, check_id, &log_probs, frames)
            .into())
    }

    /// Expires any pending `secondLook` checks older than `CHECK_TIMEOUT_MS` (2000 ms) using
    /// fail-open semantics (`checkWord.ts`).
    pub fn tick_judge_timeouts_le(
        &self,
        elapsed_ms: u64,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(elapsed_ms);
        let pipe = guard.follow_mut()?;
        Ok(pipe.expire_timed_out_checks(elapsed_ms).into())
    }

    /// Fails open every currently pending `secondLook` check and any remaining held suspects
    /// (e.g. after `finish_session_le` and the `V1_SETTLE_CHECKS_MS` settle window).
    pub fn fail_open_all_pending_judges_le(&self) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.fail_open_all_pending().into())
    }

    /// Returns 2-pass `secondLook` verification statistics for the active follow-along take.
    pub fn judge_stats(&self) -> Result<FfiHifzJudgeStats, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        Ok(FfiHifzJudgeStats::from_core(
            pipe.judge_stats(),
            pipe.pending_judge_count(),
        ))
    }

    /// Fails open when the judge model times out or is unavailable, returning packed LE diff.
    pub fn judge_fail_open_le(&self, word_index: u32) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.judge_fail_open(word_index).into())
    }

    /// Fails open a single specific pending judge check identified by `(word_index, check_id,
    /// is_added)` without disturbing coexisting opposite-kind checks on the same word.
    pub fn judge_fail_open_for_check_le(
        &self,
        word_index: u32,
        check_id: u64,
        is_added: bool,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe
            .judge_fail_open_for_check(word_index, check_id, is_added)
            .into())
    }

    /// Dismisses a live mistake mark ("I read it correctly") in the active follow-along take.
    pub fn dismiss_mistake(&self, word_index: u32) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.dismiss_mistake(word_index).into())
    }

    /// Dismisses a live mistake mark ("I read it correctly") filtered strictly by `added`
    /// (`true` for an `Added` gap mark, `false` for a regular `Wrong`/`Omitted` mark), never
    /// collapsing coexisting marks on the same word and never marking them `.corrected`.
    pub fn dismiss_mistake_with_kind(
        &self,
        word_index: u32,
        added: bool,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.dismiss_mistake_with_kind(word_index, added).into())
    }

    /// Returns all mistakes explicitly dismissed by the reader during the active follow-along
    /// take (for persisting `result: .dismissed` rows in `RecitationLog` v4).
    pub fn dismissed_mistakes(&self) -> Result<Vec<FfiHifzMistakeLogEntry>, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        Ok(pipe
            .dismissed_mistakes()
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Finalizes the active Hifz session, settling trailing aligner words and emitting any
    /// Pass-1 `judge_requests` for final-word suspects before `fail_open_all_pending_judges_le`.
    pub fn finish_session_le(&self) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let diff = guard.follow_mut()?.finish_at(wall_ms).into();
        guard.lifecycle.stop();
        Ok(diff)
    }

    /// Single-boolean `origin/develop` text hiding toggle (`recitationHideText`).
    ///
    /// When `hidden == false`, reveals EVERY word (`WordVisibility::Visible`) — no invented modes.
    pub fn set_hide_text(&self, hidden: bool) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe
            .set_hide_text(hidden)
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns the monotonic `RevealedThrough` cursor for the active follow-along session.
    pub fn revealed_through(&self) -> Result<Option<FfiHifzRevealedThrough>, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        Ok(pipe.revealed_through().map(Into::into))
    }

    /// Returns whether `(surah, ayah, position_1based)` is revealed under `recitationHideText`.
    pub fn is_word_revealed(
        &self,
        surah: u16,
        ayah: u16,
        position_1based: u16,
    ) -> Result<bool, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        if !pipe.is_hide_text() {
            return Ok(true);
        }
        Ok(is_revealed(
            pipe.revealed_through(),
            surah,
            ayah,
            position_1based,
        ))
    }

    /// Returns all active canvas mistake marks (`Missed`, `Wrong`, `Added`) in the follow session.
    pub fn active_marks(&self) -> Result<Vec<FfiHifzWordMark>, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        Ok(pipe.active_marks().into_iter().map(Into::into).collect())
    }

    /// Sets the currently displayed Mushaf page (1..=604) used by [`check_auto_page_turn`].
    pub fn set_current_mushaf_page(&self, page: u16) -> Result<(), BayaanError> {
        let mut guard = self.lock_state()?;
        guard.current_page = Some(page);
        Ok(())
    }

    /// Checks whether the active locked recitation cursor crossed onto a different Mushaf page
    /// and emits an [`FfiHifzAutoPageTurn`] event when it did.
    pub fn check_auto_page_turn(
        &self,
        script: MushafScript,
    ) -> Result<Option<FfiHifzAutoPageTurn>, BayaanError> {
        let mut guard = self.lock_state()?;
        let loc = match guard.active.as_ref() {
            Some(ActiveHifzSession::FollowAlong(pipe)) => pipe.current_verse_location(),
            Some(ActiveHifzSession::Identify(engine)) => engine.current_verse_location(),
            Some(ActiveHifzSession::Practice(engine)) => engine.current_verse_location(),
            None => None,
        };
        let Some((surah, ayah, word_in_ayah)) = loc else {
            return Ok(None);
        };
        let key = VerseKey::new(surah, ayah)?;
        let to_page = resolve_page_for_word(&self.reference, script, key, word_in_ayah)?;
        match guard.current_page {
            Some(from_page) if from_page != to_page => {
                guard.current_page = Some(to_page);
                Ok(Some(FfiHifzAutoPageTurn {
                    from_page,
                    to_page,
                    surah,
                    ayah,
                    word_in_ayah,
                }))
            }
            Some(_) => Ok(None),
            None => {
                guard.current_page = Some(to_page);
                Ok(None)
            }
        }
    }

    /// Returns all other ayahs in Mushaf order with identical wording (`identicalAyat.ts`).
    pub fn identical_ayat_of(&self, surah: u16, ayah: u16) -> Vec<FfiHifzVerseRef> {
        self.reference
            .identical_ayat_of(surah, ayah)
            .into_iter()
            .map(Into::into)
            .collect()
    }

    // ── Session Interruption / Hold / Watchdog Lifecycle (`sessionRunner.ts`) ──

    pub fn on_interruption_began(&self, now_ms: u64) -> Result<bool, BayaanError> {
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        Ok(guard.lifecycle.on_interruption_began(now_ms))
    }

    pub fn on_interruption_ended(
        &self,
        now_ms: u64,
        mic_resumed: bool,
    ) -> Result<Option<FfiHifzStopReason>, BayaanError> {
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        Ok(guard
            .lifecycle
            .on_interruption_ended(now_ms, mic_resumed)
            .map(Into::into))
    }

    pub fn hold_session(&self) -> Result<bool, BayaanError> {
        let mut guard = self.lock_state()?;
        Ok(guard.lifecycle.hold())
    }

    pub fn release_session(&self, now_ms: u64) -> Result<bool, BayaanError> {
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        Ok(guard.lifecycle.release(now_ms))
    }

    pub fn check_watchdog(&self, now_ms: u64) -> Result<Option<FfiHifzStopReason>, BayaanError> {
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        Ok(guard.lifecycle.check_watchdog(now_ms).map(Into::into))
    }

    pub fn session_lifecycle_state(&self) -> Result<FfiHifzLifecycleState, BayaanError> {
        let guard = self.lock_state()?;
        Ok(guard.lifecycle.state().into())
    }

    // ── Whole-Quran "Which Ayah?" Identify Streaming (`AyahIdentifyService.ts`) ──

    /// Starts a whole-Quran "Which Ayah?" identification session (no passage pipeline required).
    pub fn start_identify_session(&self, config: FfiIdentifyConfig) -> Result<(), BayaanError> {
        let mut guard = self.lock_state()?;
        let index = guard.ensure_identify_index(&self.reference);
        let engine = AyahIdentifyEngine::new(Arc::clone(&self.reference), index, config.into());
        guard.active = Some(ActiveHifzSession::Identify(Box::new(engine)));
        guard.wall_clock = SessionWallClock::reset();
        guard.lifecycle.start_listening(0);
        Ok(())
    }

    /// Feeds 16 kHz mono `i16` LE PCM into the active Identify session and returns Tilawa fbank windows.
    pub fn identify_feed_pcm_chunk_le(
        &self,
        pcm_i16_le: Vec<u8>,
    ) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let pcm = decode_i16_le(&pcm_i16_le, "pcm_i16_le")?;
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let step = guard.identify_mut()?.push_pcm(&pcm);
        guard.lifecycle.on_pcm_chunk(wall_ms);
        Ok(step.into())
    }

    /// Explicit wall-clock variant of [`identify_feed_pcm_chunk_le`].
    pub fn identify_feed_pcm_chunk_le_at(
        &self,
        pcm_i16_le: Vec<u8>,
        now_ms: u64,
    ) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let pcm = decode_i16_le(&pcm_i16_le, "pcm_i16_le")?;
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let step = guard.identify_mut()?.push_pcm(&pcm);
        guard.lifecycle.on_pcm_chunk(wall_ms);
        Ok(step.into())
    }

    /// Drains trailing padded Tilawa fbank windows from the active Identify session.
    pub fn identify_drain_tail_windows(&self) -> Result<FfiHifzTailWindows, BayaanError> {
        let mut guard = self.lock_state()?;
        let (windows, window_count) = guard.identify_mut()?.drain_tail_windows();
        Ok(FfiHifzTailWindows {
            fbank_windows_f32_le: encode_f32_le(&windows),
            window_count,
        })
    }

    /// Feeds Tilawa CTC logits (packed LE `f32`, `[frames, vocab]`) into the active Identify session
    /// and emits ranked `verse_candidates` + `word_progress` + `twins`.
    pub fn identify_feed_ctc_logits_le(
        &self,
        logits_f32_le: Vec<u8>,
        frames: u32,
        vocab: u32,
    ) -> Result<FfiIdentifyUpdate, BayaanError> {
        let logits = Self::decode_ctc_window(&logits_f32_le, frames, vocab)?;
        let mut guard = self.lock_state()?;
        Ok(guard.identify_mut()?.push_ctc_logits(&logits).into())
    }

    /// Finalizes the active Identify session and returns the summary with `twins` & `recited_ayat`.
    pub fn finish_identify_session(&self) -> Result<FfiIdentifySummary, BayaanError> {
        let mut guard = self.lock_state()?;
        let summary = guard.identify_mut()?.finish().into();
        guard.lifecycle.stop();
        Ok(summary)
    }

    // ── Targeted Ayah Practice Streaming (`PracticeService.ts`) ─────────────

    /// Starts a targeted Ayah Practice session (`Correction` with `structural: true` retry loops,
    /// or `Tracking` with `accept` targets).
    pub fn start_practice_session(
        &self,
        target: FfiPracticeTarget,
    ) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let index = guard.ensure_identify_index(&self.reference);
        let engine = PracticeEngine::new(Arc::clone(&self.reference), index, target.into())
            .ok_or_else(|| BayaanError::InvalidArgument {
                message: "invalid practice target passage".to_owned(),
            })?;
        let snap = engine.snapshot().into_iter().map(Into::into).collect();
        guard.active = Some(ActiveHifzSession::Practice(Box::new(engine)));
        guard.wall_clock = SessionWallClock::reset();
        guard.lifecycle.start_listening(0);
        Ok(snap)
    }

    /// Feeds 16 kHz mono `i16` LE PCM into the active Practice session and returns Tilawa fbank windows.
    pub fn practice_feed_pcm_chunk_le(
        &self,
        pcm_i16_le: Vec<u8>,
    ) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let pcm = decode_i16_le(&pcm_i16_le, "pcm_i16_le")?;
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let step = guard.practice_mut()?.push_pcm(&pcm);
        guard.lifecycle.on_pcm_chunk(wall_ms);
        Ok(step.into())
    }

    /// Explicit wall-clock variant of [`practice_feed_pcm_chunk_le`].
    pub fn practice_feed_pcm_chunk_le_at(
        &self,
        pcm_i16_le: Vec<u8>,
        now_ms: u64,
    ) -> Result<FfiHifzPcmStepLe, BayaanError> {
        let pcm = decode_i16_le(&pcm_i16_le, "pcm_i16_le")?;
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let step = guard.practice_mut()?.push_pcm(&pcm);
        guard.lifecycle.on_pcm_chunk(wall_ms);
        Ok(step.into())
    }

    /// Drains trailing padded Tilawa fbank windows from the active Practice session.
    pub fn practice_drain_tail_windows(&self) -> Result<FfiHifzTailWindows, BayaanError> {
        let mut guard = self.lock_state()?;
        let (windows, window_count) = guard.practice_mut()?.drain_tail_windows();
        Ok(FfiHifzTailWindows {
            fbank_windows_f32_le: encode_f32_le(&windows),
            window_count,
        })
    }

    /// Feeds Tilawa CTC logits (packed LE `f32`, `[frames, vocab]`) into the active Practice session
    /// and emits word updates, verse matches, and `structural: correction` flags.
    pub fn practice_feed_ctc_logits_le(
        &self,
        logits_f32_le: Vec<u8>,
        frames: u32,
        vocab: u32,
    ) -> Result<FfiPracticeUpdate, BayaanError> {
        let logits = Self::decode_ctc_window(&logits_f32_le, frames, vocab)?;
        let mut guard = self.lock_state()?;
        Ok(guard.practice_mut()?.push_ctc_logits(&logits).into())
    }

    /// Resets the active Practice session for a fresh retry attempt, incrementing `attempt`
    /// and returning the reset passage word snapshot (empty in `Tracking` mode).
    pub fn practice_retry_attempt(&self) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let snap = guard
            .practice_mut()?
            .retry_attempt()
            .into_iter()
            .map(Into::into)
            .collect();
        guard.wall_clock = SessionWallClock::reset();
        guard.lifecycle.start_listening(0);
        Ok(snap)
    }

    /// Returns the active Practice session's authoritative 1-based attempt counter (works in
    /// both `Correction` and `Tracking` modes).
    pub fn practice_attempt(&self) -> Result<u32, BayaanError> {
        let guard = self.lock_state()?;
        Ok(guard.practice_ref()?.attempt())
    }

    /// Finalizes the active Practice session and returns the verdict (`Clean`/`Flagged`/`Partial`/`Other`/`Nothing`).
    pub fn finish_practice_session(&self) -> Result<FfiPracticeSummary, BayaanError> {
        let mut guard = self.lock_state()?;
        let summary = guard.practice_mut()?.finish().into();
        guard.lifecycle.stop();
        Ok(summary)
    }

    /// Legacy `Vec<i16>` PCM entrypoint retained for Android/Swift transitional compatibility.
    /// Prefer [`feed_pcm_chunk_le`] on hot paths.
    pub fn feed_pcm_chunk(&self, pcm_i16: Vec<i16>) -> Result<FfiHifzPcmStep, BayaanError> {
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let step = guard.follow_mut()?.push_pcm_at(&pcm_i16, wall_ms);
        guard.lifecycle.on_pcm_chunk(wall_ms);
        Ok(step.into())
    }

    /// Legacy `Vec<f32>` CTC entrypoint retained for transitional compatibility.
    /// Prefer [`feed_ctc_logits_le`] on hot paths.
    pub fn feed_ctc_logits(
        &self,
        logits: Vec<f32>,
        frames: u32,
        vocab: u32,
    ) -> Result<FfiHifzStepDiff, BayaanError> {
        if vocab as usize != VOCAB_SIZE {
            return Err(BayaanError::InvalidArgument {
                message: format!("expected CTC vocab size {VOCAB_SIZE}, got {vocab}"),
            });
        }
        let expected = (frames as usize).saturating_mul(VOCAB_SIZE);
        if frames > 0 && logits.len() < expected {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "CTC logits length {} smaller than frames ({frames}) * vocab ({vocab})",
                    logits.len()
                ),
            });
        }
        let slice = if frames > 0 {
            &logits[..expected]
        } else {
            &logits
        };

        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .push_ctc_logits_at(slice, wall_ms)
            .into())
    }

    /// Feeds recognized Arabic text (e.g. from OS speech recognition or text-driven tests)
    /// into the live Tilawa aligner and session tracker.
    pub fn feed_recognized_text(
        &self,
        arabic_text: String,
    ) -> Result<FfiHifzStepDiff, BayaanError> {
        let tokens = arabic_text_to_tilawa_tokens(&arabic_text);
        let logits = synthetic_ctc_logits_for(&tokens);
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .push_ctc_logits_at(&logits, wall_ms)
            .into())
    }

    /// Legacy `Vec<f32>` judge entrypoint retained for transitional compatibility.
    /// Prefer [`submit_judge_logits_step_le`] on hot paths.
    pub fn submit_judge_logits(
        &self,
        word_index: u32,
        log_probs: Vec<f32>,
        frames: u32,
    ) -> Result<FfiHifzStepDiff, BayaanError> {
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .submit_judge_logits_step_at(word_index, &log_probs, frames, wall_ms)
            .diff
            .into())
    }

    /// Legacy non-LE fail-open entrypoint retained for transitional compatibility.
    /// Prefer [`judge_fail_open_le`] on hot paths.
    pub fn judge_fail_open(&self, word_index: u32) -> Result<FfiHifzStepDiff, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.judge_fail_open(word_index).into())
    }

    /// Changes masking mode mid-session and returns changed words.
    pub fn set_mode(&self, mode: FfiHifzMode) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe
            .set_mode(mode.into())
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Reveals the next unrecited word as a peek (half accuracy credit).
    pub fn peek_next_word(&self) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.peek_next_word().into_iter().map(Into::into).collect())
    }

    /// Reveals the rest of the current ayah as a peek.
    pub fn peek_next_ayah(&self) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.peek_next_ayah().into_iter().map(Into::into).collect())
    }

    /// Returns the full snapshot of all words in the active session.
    pub fn snapshot(&self) -> Result<Vec<FfiHifzWordState>, BayaanError> {
        let guard = self.lock_state()?;
        let snap = match guard.active.as_ref() {
            Some(ActiveHifzSession::FollowAlong(pipe)) => pipe.snapshot(),
            Some(ActiveHifzSession::Practice(engine)) => engine.snapshot(),
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: "no active passage Hifz/Practice session".to_owned(),
                });
            }
        };
        Ok(snap.into_iter().map(Into::into).collect())
    }

    /// Returns the live summary for the active session.
    pub fn summary(&self) -> Result<FfiHifzSessionSummary, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        Ok(pipe.summary().into())
    }

    /// Legacy non-LE session finalize entrypoint retained for transitional compatibility.
    /// Prefer [`finish_session_le`] on hot paths.
    pub fn finish_session(&self) -> Result<FfiHifzStepDiff, BayaanError> {
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        let diff = guard.follow_mut()?.finish_at(wall_ms).into();
        guard.lifecycle.stop();
        Ok(diff)
    }
}

fn arabic_text_to_tilawa_tokens(text: &str) -> Vec<u8> {
    let mut out = Vec::new();
    for word in text.split_whitespace() {
        let chars: Vec<char> = word.chars().collect();
        let mut prev_mark = '\0';
        for (idx, &ch) in chars.iter().enumerate() {
            match ch {
                // Vowel marks
                '\u{064E}' => {
                    if let Some(id) = id_of('a') {
                        out.push(id);
                    }
                    prev_mark = 'a';
                }
                '\u{0650}' => {
                    if let Some(id) = id_of('i') {
                        out.push(id);
                    }
                    prev_mark = 'i';
                }
                '\u{064F}' => {
                    if let Some(id) = id_of('u') {
                        out.push(id);
                    }
                    prev_mark = 'u';
                }
                '\u{064B}' => {
                    if let Some(id) = id_of('a') {
                        out.push(id);
                    }
                    if let Some(id) = id_of('ن') {
                        out.push(id);
                    }
                    prev_mark = 'a';
                }
                '\u{064D}' => {
                    if let Some(id) = id_of('i') {
                        out.push(id);
                    }
                    if let Some(id) = id_of('ن') {
                        out.push(id);
                    }
                    prev_mark = 'i';
                }
                '\u{064C}' => {
                    if let Some(id) = id_of('u') {
                        out.push(id);
                    }
                    if let Some(id) = id_of('ن') {
                        out.push(id);
                    }
                    prev_mark = 'u';
                }
                // Ignored diacritics, tatweel, and Quranic stop marks
                '\u{0651}'
                | '\u{0652}'
                | '\u{0653}'
                | '\u{0654}'
                | '\u{0655}'
                | '\u{0640}'
                | '\u{06DF}'
                | '\u{06E0}'
                | '\u{06E1}'
                | '\u{06E2}'
                | '\u{06E5}'
                | '\u{06E6}'
                | '\u{06D6}'..='\u{06DD}'
                | '\u{06E9}' => {}
                // Hamza carriers
                'أ' | 'إ' | 'ء' | 'ئ' | 'ؤ' => {
                    if let Some(id) = id_of('ء') {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                'آ' => {
                    if let Some(id) = id_of('ء') {
                        out.push(id);
                    }
                    if let Some(id) = id_of('A') {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                // Alif / Alif Wasl / Dagger Alif
                'ا' | 'ٱ' => {
                    if idx == 0 {
                        if let Some(id) = id_of('ء') {
                            out.push(id);
                        }
                    } else if let Some(id) = id_of('A') {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                '\u{0670}' => {
                    if let Some(id) = id_of('A') {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                'ى' => {
                    let target = if prev_mark == 'i' { 'I' } else { 'A' };
                    if let Some(id) = id_of(target) {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                'ي' => {
                    let target = if prev_mark == 'i' { 'I' } else { 'ي' };
                    if let Some(id) = id_of(target) {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                'و' => {
                    let target = if prev_mark == 'u' { 'U' } else { 'و' };
                    if let Some(id) = id_of(target) {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                'ة' => {
                    if let Some(id) = id_of('ه') {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
                other => {
                    if let Some(id) = id_of(other) {
                        out.push(id);
                    }
                    prev_mark = '\0';
                }
            }
        }
    }
    out
}

fn synthetic_ctc_logits_for(ids: &[u8]) -> Vec<f32> {
    let mut out = Vec::with_capacity(ids.len() * 2 * VOCAB_SIZE);
    for &id in ids {
        let mut row = vec![-12.0f32; VOCAB_SIZE];
        let idx = usize::from(id).min(VOCAB_SIZE - 1);
        row[idx] = -0.01;
        out.extend(row);

        let mut blank = vec![-12.0f32; VOCAB_SIZE];
        blank[usize::from(BLANK)] = -0.01;
        out.extend(blank);
    }
    out
}

// ── Share Card Layout DTOs & Exports ────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiShareCardAspect {
    Square1x1,
    Story9x16,
    Landscape16x9,
}

impl From<FfiShareCardAspect> for CardAspect {
    fn from(a: FfiShareCardAspect) -> Self {
        match a {
            FfiShareCardAspect::Square1x1 => Self::Square1x1,
            FfiShareCardAspect::Story9x16 => Self::Story9x16,
            FfiShareCardAspect::Landscape16x9 => Self::Landscape16x9,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiShareThemeMode {
    Light,
    Dark,
}

impl From<FfiShareThemeMode> for ThemeMode {
    fn from(m: FfiShareThemeMode) -> Self {
        match m {
            FfiShareThemeMode::Light => Self::Light,
            FfiShareThemeMode::Dark => Self::Dark,
        }
    }
}

impl From<ThemeMode> for FfiShareThemeMode {
    fn from(m: ThemeMode) -> Self {
        match m {
            ThemeMode::Light => Self::Light,
            ThemeMode::Dark => Self::Dark,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiShareCardTheme {
    Classic { mode: FfiShareThemeMode },
    Reading { theme_id: String },
    CustomGradient { from: u32, to: u32, angle_deg: f32 },
}

impl From<FfiShareCardTheme> for CardTheme {
    fn from(t: FfiShareCardTheme) -> Self {
        match t {
            FfiShareCardTheme::Classic { mode } => Self::Classic { mode: mode.into() },
            FfiShareCardTheme::Reading { theme_id } => Self::Reading { theme_id },
            FfiShareCardTheme::CustomGradient {
                from,
                to,
                angle_deg,
            } => Self::CustomGradient {
                from,
                to,
                angle_deg,
            },
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Enum)]
pub enum FfiShareCardBackground {
    Solid { color: u32 },
    Linear { from: u32, to: u32, angle_deg: f32 },
}

impl From<CardBackground> for FfiShareCardBackground {
    fn from(b: CardBackground) -> Self {
        match b {
            CardBackground::Solid { color } => Self::Solid { color },
            CardBackground::Linear {
                from,
                to,
                angle_deg,
            } => Self::Linear {
                from,
                to,
                angle_deg,
            },
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareCardPalette {
    pub mode: FfiShareThemeMode,
    pub text: u32,
    pub secondary: u32,
    pub divider: u32,
}

impl From<CardPalette> for FfiShareCardPalette {
    fn from(p: CardPalette) -> Self {
        Self {
            mode: p.mode.into(),
            text: p.text,
            secondary: p.secondary,
            divider: p.divider,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareReadingTheme {
    pub id: String,
    pub name: String,
    pub mode: FfiShareThemeMode,
    pub background: u32,
    pub background_secondary: u32,
    pub text: u32,
    pub text_secondary: u32,
    pub card: u32,
}

impl From<ReadingTheme> for FfiShareReadingTheme {
    fn from(t: ReadingTheme) -> Self {
        Self {
            id: t.id,
            name: t.name,
            mode: t.mode.into(),
            background: t.background,
            background_secondary: t.background_secondary,
            text: t.text,
            text_secondary: t.text_secondary,
            card: t.card,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiShareResolvedTheme {
    pub background: FfiShareCardBackground,
    pub palette: FfiShareCardPalette,
}

impl From<ResolvedTheme> for FfiShareResolvedTheme {
    fn from(r: ResolvedTheme) -> Self {
        Self {
            background: r.background.into(),
            palette: r.palette.into(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareCanvasSize {
    pub width: u32,
    pub height: u32,
}

impl From<CanvasSize> for FfiShareCanvasSize {
    fn from(s: CanvasSize) -> Self {
        Self {
            width: s.width,
            height: s.height,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiShareLineBreak {
    pub start: u32,
    pub end: u32,
    pub width: f32,
}

impl From<LineBreak> for FfiShareLineBreak {
    fn from(b: LineBreak) -> Self {
        Self {
            start: b.start,
            end: b.end,
            width: b.width,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct FfiShareTextMeasure {
    pub word_widths: Vec<f32>,
    pub space_width: f32,
}

impl From<FfiShareTextMeasure> for TextMeasure {
    fn from(m: FfiShareTextMeasure) -> Self {
        Self {
            word_widths: m.word_widths,
            space_width: m.space_width,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiShareStarburstPlacement {
    pub x: f32,
    pub y: f32,
    pub scale: f32,
    pub width: f32,
    pub height: f32,
}

impl From<StarburstPlacement> for FfiShareStarburstPlacement {
    fn from(p: StarburstPlacement) -> Self {
        Self {
            x: p.x,
            y: p.y,
            scale: p.scale,
            width: p.width,
            height: p.height,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiShareHeaderPlan {
    pub citation_font_size: f32,
    pub citation_rect: FfiRect,
    pub rule_rect: FfiRect,
}

impl From<HeaderPlan> for FfiShareHeaderPlan {
    fn from(h: HeaderPlan) -> Self {
        Self {
            citation_font_size: h.citation_font_size,
            citation_rect: FfiRect {
                x: h.citation_rect.x,
                y: h.citation_rect.y,
                width: h.citation_rect.width,
                height: h.citation_rect.height,
            },
            rule_rect: FfiRect {
                x: h.rule_rect.x,
                y: h.rule_rect.y,
                width: h.rule_rect.width,
                height: h.rule_rect.height,
            },
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiShareBasmallahPlan {
    pub font_size: f32,
    pub rect: FfiRect,
}

impl From<BasmallahPlan> for FfiShareBasmallahPlan {
    fn from(b: BasmallahPlan) -> Self {
        Self {
            font_size: b.font_size,
            rect: FfiRect {
                x: b.rect.x,
                y: b.rect.y,
                width: b.rect.width,
                height: b.rect.height,
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiShareTextBlockPlan {
    pub font_size: f32,
    pub line_height: f32,
    pub rect: FfiRect,
    pub lines: Vec<FfiShareLineBreak>,
}

impl From<TextBlockPlan> for FfiShareTextBlockPlan {
    fn from(t: TextBlockPlan) -> Self {
        Self {
            font_size: t.font_size,
            line_height: t.line_height,
            rect: FfiRect {
                x: t.rect.x,
                y: t.rect.y,
                width: t.rect.width,
                height: t.rect.height,
            },
            lines: t.lines.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiShareWatermarkPlan {
    pub icon: FfiShareStarburstPlacement,
    pub text_font_size: f32,
    pub text_rect: FfiRect,
}

impl From<WatermarkPlan> for FfiShareWatermarkPlan {
    fn from(w: WatermarkPlan) -> Self {
        Self {
            icon: w.icon.into(),
            text_font_size: w.text_font_size,
            text_rect: FfiRect {
                x: w.text_rect.x,
                y: w.text_rect.y,
                width: w.text_rect.width,
                height: w.text_rect.height,
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiShareCardRequest {
    pub aspect: FfiShareCardAspect,
    pub theme: FfiShareCardTheme,
    pub surah_number: u32,
    pub surah_name: String,
    pub ayah_start: u32,
    pub ayah_end: u32,
    pub verse: FfiShareTextMeasure,
    pub translations: Vec<FfiShareTextMeasure>,
    pub basmallah_width: f32,
    pub surah_name_width: f32,
    pub show_watermark: bool,
    pub watermark_text_width: f32,
}

impl From<FfiShareCardRequest> for CardRequest {
    fn from(r: FfiShareCardRequest) -> Self {
        Self {
            aspect: r.aspect.into(),
            theme: r.theme.into(),
            surah_number: r.surah_number,
            surah_name: r.surah_name,
            ayah_start: r.ayah_start,
            ayah_end: r.ayah_end,
            verse: r.verse.into(),
            translations: r.translations.into_iter().map(Into::into).collect(),
            basmallah_width: r.basmallah_width,
            surah_name_width: r.surah_name_width,
            show_watermark: r.show_watermark,
            watermark_text_width: r.watermark_text_width,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiShareCardPlan {
    pub width: u32,
    pub height: u32,
    pub padding: f32,
    pub content_rect: FfiRect,
    pub background: FfiShareCardBackground,
    pub palette: FfiShareCardPalette,
    pub citation: String,
    pub header: FfiShareHeaderPlan,
    pub basmallah: Option<FfiShareBasmallahPlan>,
    pub verse: FfiShareTextBlockPlan,
    pub translations: Vec<FfiShareTextBlockPlan>,
    pub watermark: Option<FfiShareWatermarkPlan>,
    pub backdrop: FfiShareStarburstPlacement,
    pub backdrop_alpha: f32,
    pub overflow: bool,
}

impl From<CardPlan> for FfiShareCardPlan {
    fn from(p: CardPlan) -> Self {
        Self {
            width: p.width,
            height: p.height,
            padding: p.padding,
            content_rect: FfiRect {
                x: p.content_rect.x,
                y: p.content_rect.y,
                width: p.content_rect.width,
                height: p.content_rect.height,
            },
            background: p.background.into(),
            palette: p.palette.into(),
            citation: p.citation,
            header: p.header.into(),
            basmallah: p.basmallah.map(Into::into),
            verse: p.verse.into(),
            translations: p.translations.into_iter().map(Into::into).collect(),
            watermark: p.watermark.map(Into::into),
            backdrop: p.backdrop.into(),
            backdrop_alpha: p.backdrop_alpha,
            overflow: p.overflow,
        }
    }
}

/// Plans a complete Share Card layout from host-measured word widths (at 100 px reference size).
#[uniffi::export]
pub fn plan_share_card(request: FfiShareCardRequest) -> FfiShareCardPlan {
    let req: CardRequest = request.into();
    plan_card_ref(&req).into()
}

/// Greedy RTL/LTR word wrapper operating on Paint-measured advance widths.
#[uniffi::export]
pub fn wrap_share_words(
    advance_widths: Vec<f32>,
    space_width: f32,
    max_width: f32,
) -> Vec<FfiShareLineBreak> {
    wrap_words(&advance_widths, space_width, max_width)
        .into_iter()
        .map(Into::into)
        .collect()
}

/// Returns all 14 reading themes available for Share Cards in picker order.
#[uniffi::export]
pub fn list_share_reading_themes() -> Vec<FfiShareReadingTheme> {
    reading_themes().into_iter().map(Into::into).collect()
}

/// Returns the SVG path data `d` for the Bayaan starburst watermark (`0 0 1023 872`).
#[uniffi::export]
pub fn share_starburst_path_data() -> String {
    starburst_path_data()
}

/// Returns pixel dimensions for a Share Card aspect preset.
#[uniffi::export]
pub fn share_canvas_size(aspect: FfiShareCardAspect) -> FfiShareCanvasSize {
    canvas_size(aspect.into()).into()
}

/// Formats a Share Card citation (`"Al-Baqarah 2:255"` or `"Al-Baqarah 2:255–257"`).
#[uniffi::export]
pub fn share_format_citation(
    surah_name: String,
    surah_number: u32,
    ayah_start: u32,
    ayah_end: u32,
) -> String {
    format_citation(surah_name, surah_number, ayah_start, ayah_end)
}

/// Resolves a [`FfiShareCardTheme`] to concrete background & foreground palette colors.
#[uniffi::export]
pub fn share_resolve_theme(theme: FfiShareCardTheme) -> FfiShareResolvedTheme {
    resolve_theme(theme.into()).into()
}

// ── M7 Share Card Studio (2-Theme Dynamic-Height 1080px) & URL Sharing ──────

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiStudioCardColors {
    pub mode: FfiShareThemeMode,
    pub is_dark_mode: bool,
    pub background: u32,
    pub text: u32,
    pub secondary: u32,
    pub divider: u32,
    pub background_hex: String,
    pub text_hex: String,
    pub secondary_hex: String,
    pub divider_hex: String,
}

impl From<StudioCardColors> for FfiStudioCardColors {
    fn from(c: StudioCardColors) -> Self {
        Self {
            mode: c.mode.into(),
            is_dark_mode: c.is_dark_mode,
            background: c.background,
            text: c.text,
            secondary: c.secondary,
            divider: c.divider,
            background_hex: c.background_hex,
            text_hex: c.text_hex,
            secondary_hex: c.secondary_hex,
            divider_hex: c.divider_hex,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioVerseTextRun {
    pub text: String,
    pub letter_spacing: f32,
    pub is_ayah_space: bool,
}

impl From<StudioVerseTextRun> for FfiStudioVerseTextRun {
    fn from(r: StudioVerseTextRun) -> Self {
        Self {
            text: r.text,
            letter_spacing: r.letter_spacing,
            is_ayah_space: r.is_ayah_space,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiStudioVerseEntry {
    pub surah_number: u16,
    pub verse_key: String,
    pub text: String,
    pub basmallah_text: Option<String>,
}

impl From<FfiStudioVerseEntry> for StudioVerseEntry {
    fn from(e: FfiStudioVerseEntry) -> Self {
        Self {
            surah_number: e.surah_number,
            verse_key: e.verse_key,
            text: e.text,
            basmallah_text: e.basmallah_text,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct FfiStudioHostMetrics {
    pub divider_glyph_width_at_100: f32,
    pub divider_height: f32,
    pub name_height: f32,
    pub section_basmallah_heights: Vec<f32>,
    pub section_verse_heights: Vec<f32>,
    pub section_verse_measures: Vec<FfiShareTextMeasure>,
    pub rewayah_label_height: f32,
    pub watermark_text_width: f32,
    pub watermark_text_height: f32,
}

impl From<FfiStudioHostMetrics> for StudioHostMetrics {
    fn from(m: FfiStudioHostMetrics) -> Self {
        Self {
            divider_glyph_width_at_100: m.divider_glyph_width_at_100,
            divider_height: m.divider_height,
            name_height: m.name_height,
            section_basmallah_heights: m.section_basmallah_heights,
            section_verse_heights: m.section_verse_heights,
            section_verse_measures: m
                .section_verse_measures
                .into_iter()
                .map(Into::into)
                .collect(),
            rewayah_label_height: m.rewayah_label_height,
            watermark_text_width: m.watermark_text_width,
            watermark_text_height: m.watermark_text_height,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioShareCardRequest {
    pub verses: Vec<FfiStudioVerseEntry>,
    pub canvas_width: f32,
    pub is_dark_mode: bool,
    pub show_watermark: bool,
    pub show_basmallah: bool,
    pub rewayah_slug: String,
    pub rewayah_short_label: Option<String>,
    pub watermark_text: String,
    pub metrics: FfiStudioHostMetrics,
}

impl From<FfiStudioShareCardRequest> for StudioShareCardRequest {
    fn from(r: FfiStudioShareCardRequest) -> Self {
        Self {
            verses: r.verses.into_iter().map(Into::into).collect(),
            canvas_width: r.canvas_width,
            is_dark_mode: r.is_dark_mode,
            show_watermark: r.show_watermark,
            show_basmallah: r.show_basmallah,
            rewayah_slug: r.rewayah_slug,
            rewayah_short_label: r.rewayah_short_label,
            watermark_text: r.watermark_text,
            metrics: r.metrics.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioBasmallahPlan {
    pub text: String,
    pub font_size: f32,
    pub opentype_basm_feature: bool,
    pub rect: FfiRect,
}

impl From<StudioBasmallahPlan> for FfiStudioBasmallahPlan {
    fn from(b: StudioBasmallahPlan) -> Self {
        Self {
            text: b.text,
            font_size: b.font_size,
            opentype_basm_feature: b.opentype_basm_feature,
            rect: FfiRect {
                x: b.rect.x,
                y: b.rect.y,
                width: b.rect.width,
                height: b.rect.height,
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioSurahSectionPlan {
    pub surah_number: u16,
    pub verse_keys: Vec<String>,
    pub divider_char: String,
    pub divider_font_size: f32,
    pub divider_rect: FfiRect,
    pub qcf_surah_char: String,
    pub name_font_size: f32,
    pub name_rect: FfiRect,
    pub name_recolor_src_in: bool,
    pub basmallah: Option<FfiStudioBasmallahPlan>,
    pub verse_text: String,
    pub verse_runs: Vec<FfiStudioVerseTextRun>,
    pub verse_font_size: f32,
    pub verse_line_height: f32,
    pub verse_rect: FfiRect,
    pub verse_lines: Vec<FfiShareLineBreak>,
}

impl From<StudioSurahSectionPlan> for FfiStudioSurahSectionPlan {
    fn from(s: StudioSurahSectionPlan) -> Self {
        Self {
            surah_number: s.surah_number,
            verse_keys: s.verse_keys,
            divider_char: s.divider_char,
            divider_font_size: s.divider_font_size,
            divider_rect: FfiRect {
                x: s.divider_rect.x,
                y: s.divider_rect.y,
                width: s.divider_rect.width,
                height: s.divider_rect.height,
            },
            qcf_surah_char: s.qcf_surah_char,
            name_font_size: s.name_font_size,
            name_rect: FfiRect {
                x: s.name_rect.x,
                y: s.name_rect.y,
                width: s.name_rect.width,
                height: s.name_rect.height,
            },
            name_recolor_src_in: s.name_recolor_src_in,
            basmallah: s.basmallah.map(Into::into),
            verse_text: s.verse_text,
            verse_runs: s.verse_runs.into_iter().map(Into::into).collect(),
            verse_font_size: s.verse_font_size,
            verse_line_height: s.verse_line_height,
            verse_rect: FfiRect {
                x: s.verse_rect.x,
                y: s.verse_rect.y,
                width: s.verse_rect.width,
                height: s.verse_rect.height,
            },
            verse_lines: s.verse_lines.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioRewayahLabelPlan {
    pub text: String,
    pub font_size: f32,
    pub rect: FfiRect,
}

impl From<StudioRewayahLabelPlan> for FfiStudioRewayahLabelPlan {
    fn from(r: StudioRewayahLabelPlan) -> Self {
        Self {
            text: r.text,
            font_size: r.font_size,
            rect: FfiRect {
                x: r.rect.x,
                y: r.rect.y,
                width: r.rect.width,
                height: r.rect.height,
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioWatermarkPlan {
    pub icon: FfiShareStarburstPlacement,
    pub text: String,
    pub text_font_size: f32,
    pub text_rect: FfiRect,
    pub block_height: f32,
    pub gap: f32,
}

impl From<StudioWatermarkPlan> for FfiStudioWatermarkPlan {
    fn from(w: StudioWatermarkPlan) -> Self {
        Self {
            icon: w.icon.into(),
            text: w.text,
            text_font_size: w.text_font_size,
            text_rect: FfiRect {
                x: w.text_rect.x,
                y: w.text_rect.y,
                width: w.text_rect.width,
                height: w.text_rect.height,
            },
            block_height: w.block_height,
            gap: w.gap,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioShareCardPlan {
    pub width: f32,
    pub total_height: f32,
    pub padding: f32,
    pub content_width: f32,
    pub scale: f32,
    pub is_dark_mode: bool,
    pub colors: FfiStudioCardColors,
    pub sections: Vec<FfiStudioSurahSectionPlan>,
    pub rewayah_label: Option<FfiStudioRewayahLabelPlan>,
    pub watermark: Option<FfiStudioWatermarkPlan>,
}

impl From<StudioShareCardPlan> for FfiStudioShareCardPlan {
    fn from(p: StudioShareCardPlan) -> Self {
        Self {
            width: p.width,
            total_height: p.total_height,
            padding: p.padding,
            content_width: p.content_width,
            scale: p.scale,
            is_dark_mode: p.is_dark_mode,
            colors: p.colors.into(),
            sections: p.sections.into_iter().map(Into::into).collect(),
            rewayah_label: p.rewayah_label.map(Into::into),
            watermark: p.watermark.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiShareUrlContentType {
    Verse,
    Surah,
    Mushaf,
    Reciter,
    Adhkar,
}

impl From<ShareUrlContentType> for FfiShareUrlContentType {
    fn from(c: ShareUrlContentType) -> Self {
        match c {
            ShareUrlContentType::Verse => Self::Verse,
            ShareUrlContentType::Surah => Self::Surah,
            ShareUrlContentType::Mushaf => Self::Mushaf,
            ShareUrlContentType::Reciter => Self::Reciter,
            ShareUrlContentType::Adhkar => Self::Adhkar,
        }
    }
}

/// Plans an authoritative `origin/develop` dynamic-height 1080px 2-theme Share Card Studio layout.
#[uniffi::export]
pub fn plan_studio_share_card(request: FfiStudioShareCardRequest) -> FfiStudioShareCardPlan {
    let req: StudioShareCardRequest = request.into();
    core_plan_studio_share_card(&req).into()
}

/// Returns strictly Light (`#f4f3ec`) or Dark (`#050b10`) Share Card Studio colors.
#[uniffi::export]
pub fn studio_share_card_colors(is_dark_mode: bool) -> FfiStudioCardColors {
    studio_card_colors(is_dark_mode).into()
}

/// Returns the `SurahNameQCF` calligraphy glyph string for `surah_number` (`1..=114`).
#[uniffi::export]
pub fn studio_qcf_surah_name_char(surah_number: u16) -> Option<String> {
    studio_qcf_surah_char(surah_number).map(|ch| ch.to_string())
}

/// Prepends `U+06DD` before trailing Arabic-Indic digits ONLY when not already preceded by `U+06DD`.
#[uniffi::export]
pub fn studio_add_verse_marker(text: String) -> String {
    core_studio_add_verse_marker(&text)
}

/// Builds `https://app.thebayaan.com/reciter/{slug}`.
#[uniffi::export]
pub fn share_reciter_url(slug: String) -> String {
    reciter_share_url(&slug)
}

/// Builds `https://app.thebayaan.com/reciter/{slug}/{surahNum}[?rewayah=...][&t=...]`.
#[uniffi::export]
pub fn share_recitation_url(
    reciter_slug: String,
    surah_num: u16,
    rewayah_id: Option<String>,
    timestamp_sec: Option<u64>,
) -> String {
    recitation_share_url(
        &reciter_slug,
        surah_num,
        rewayah_id.as_deref(),
        timestamp_sec,
    )
}

/// Builds `https://app.thebayaan.com/quran/{surah}[?v={ayah}]`.
#[uniffi::export]
pub fn share_surah_url(surah: u16, ayah: Option<u16>) -> String {
    surah_share_url(surah, ayah)
}

/// Builds `https://app.thebayaan.com/quran/{surah}/{ayah}[?theme=light][&rewayah=...]`.
#[uniffi::export]
pub fn share_verse_url(
    surah: u16,
    ayah: u16,
    is_light_theme: bool,
    rewayah: Option<String>,
) -> String {
    verse_share_url(surah, ayah, is_light_theme, rewayah.as_deref())
}

/// Builds a Hafs-anchor verse URL (`&word=W` appended for non-Hafs split anchors with `W > 1`).
#[uniffi::export]
pub fn share_anchor_url(
    anchor_key: String,
    is_light_theme: bool,
    rewayah: Option<String>,
) -> Option<String> {
    anchor_share_url(&anchor_key, is_light_theme, rewayah.as_deref())
}

/// Builds `https://app.thebayaan.com/mushaf/{page}[?theme=light]`.
#[uniffi::export]
pub fn share_mushaf_url(page: u16, is_light_theme: bool) -> String {
    mushaf_share_url(page, is_light_theme)
}

/// Builds `https://app.thebayaan.com/adhkar/{superId}`.
#[uniffi::export]
pub fn share_adhkar_url(super_id: String) -> String {
    adhkar_share_url(&super_id)
}

/// Builds `https://app.thebayaan.com/adhkar/{superId}/{dhikrId}`.
#[uniffi::export]
pub fn share_dhikr_url(super_id: String, dhikr_id: String) -> String {
    dhikr_share_url(&super_id, &dhikr_id)
}

/// Infers analytics content type from a Bayaan share URL.
#[uniffi::export]
pub fn share_infer_content_type(url: String) -> FfiShareUrlContentType {
    infer_share_content_type(&url).into()
}

/// Extracts surah ID from `/quran/{surah}` or `/reciter/{slug}/{surah}`.
#[uniffi::export]
pub fn share_extract_surah_id_from_url(url: String) -> Option<u16> {
    extract_surah_id_from_url(&url)
}

/// Formats `"Quran {ref}"` (Hafs) or `"Quran {ref} · {rewayah}"` (non-Hafs).
#[uniffi::export]
pub fn share_format_quran_text_citation(
    verse_ref: String,
    rewayah_slug: Option<String>,
    rewayah_short_label: Option<String>,
) -> String {
    format_quran_text_citation(
        &verse_ref,
        rewayah_slug.as_deref(),
        rewayah_short_label.as_deref(),
    )
}

/// Formats a complete Share-as-Text payload (`[joined_verses, translation?, "-- " + citation].join("\n\n")`).
#[uniffi::export]
pub fn share_format_as_text_message(
    verse_texts: Vec<String>,
    translation: Option<String>,
    verse_ref: String,
    rewayah_slug: Option<String>,
    rewayah_short_label: Option<String>,
) -> String {
    format_share_as_text_message(
        &verse_texts,
        translation.as_deref(),
        &verse_ref,
        rewayah_slug.as_deref(),
        rewayah_short_label.as_deref(),
    )
}

/// Resolves the 1-based Mushaf page for `(key, word_in_ayah)`.
///
/// For single-page ayahs (all 6,236 ayahs across the 604-page Khatm-al-Ayah scripts), this
/// returns `bayaan_quran::page_for_verse(script, key)`. When a script's `page_bounds` spans
/// `key` across multiple consecutive pages (`end_page > start_page`), `word_in_ayah` and the
/// ayah's word count advance the page proportionally across `start_page..=end_page`.
fn resolve_page_for_word(
    reference: &ReferenceIndex,
    script: MushafScript,
    key: VerseKey,
    word_in_ayah: u16,
) -> Result<u16, BayaanError> {
    let start_page = bayaan_quran::page_for_verse(script, key)?;
    let mut end_page = start_page;
    let total_pages = script.total_pages();
    while end_page < total_pages {
        if let Ok(next_bounds) = bayaan_quran::page_bounds(script, end_page + 1)
            && next_bounds.first_verse == key
        {
            end_page += 1;
        } else {
            break;
        }
    }
    if end_page == start_page {
        return Ok(start_page);
    }
    let total_words = reference.words_in_ayah(key.surah, key.ayah).unwrap_or(1);
    Ok(resolve_page_for_word_span(
        start_page,
        end_page,
        total_words,
        word_in_ayah,
    ))
}

fn resolve_page_for_word_span(
    start_page: u16,
    end_page: u16,
    total_words: u16,
    word_in_ayah: u16,
) -> u16 {
    if end_page <= start_page {
        return start_page;
    }
    let span = u32::from(end_page - start_page) + 1;
    let total = u32::from(total_words.max(1));
    let clamped_word = u32::from(word_in_ayah).min(total.saturating_sub(1));
    let offset = (clamped_word * span / total).min(span - 1) as u16;
    start_page.saturating_add(offset)
}

#[cfg(test)]
mod page_turn_tests {
    use super::*;

    #[test]
    fn multi_page_ayah_word_index_advances_page_proportionally() {
        // Synthetic 2-page ayah (pages 48..=49, 128 words): words 0..64 -> page 48, 64..128 -> page 49.
        assert_eq!(resolve_page_for_word_span(48, 49, 128, 0), 48);
        assert_eq!(resolve_page_for_word_span(48, 49, 128, 63), 48);
        assert_eq!(resolve_page_for_word_span(48, 49, 128, 64), 49);
        assert_eq!(resolve_page_for_word_span(48, 49, 128, 127), 49);
        // Out-of-range word index clamps cleanly to end_page.
        assert_eq!(resolve_page_for_word_span(48, 49, 128, 500), 49);
        // Single-page ayah always stays on start_page.
        assert_eq!(resolve_page_for_word_span(48, 48, 128, 0), 48);
        assert_eq!(resolve_page_for_word_span(48, 48, 128, 127), 48);
    }
}
