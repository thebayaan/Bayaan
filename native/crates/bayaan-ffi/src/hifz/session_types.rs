//! Types of a tracked recitation: words, marks, judge requests and steps.

use bayaan_hifz::aligner::{MistakeKind, WordStatus};
use bayaan_hifz::engine::{
    JudgePass, JudgeRequest, JudgeStats, JudgeStep, PcmStep, PipelineConfig, StepDiff,
};
use bayaan_hifz::identify::TilawaEngineVersion;
use bayaan_hifz::judge::Answer;
use bayaan_hifz::marks::{
    LineWordCharSpan, RecitationLifecycleState, RecitationStopReason, RecitationWordMark,
    RevealedThrough, WordMarkKind, WordMarkStatus, mark_at_char,
};
use bayaan_hifz::session::{
    AyahSummary, HifzMode, MistakeLogEntry, SessionSummary, WordState, WordVisibility,
};
use bayaan_models::BayaanError;

use super::FfiPracticeStopReason;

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
    pub(crate) fn from_core(stats: JudgeStats, pending_count: usize) -> Self {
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
    /// Set by the practice PCM calls once the take should stop, even when no window was decoded
    /// (`PRACTICE_TIMEOUT_MS` of silence). Always `None` for follow-along and Identify.
    #[uniffi(default = None)]
    pub should_stop_reason: Option<FfiPracticeStopReason>,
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
            should_stop_reason: None,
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

pub(crate) fn encode_f32_le(values: &[f32]) -> Vec<u8> {
    let mut out = Vec::with_capacity(values.len().saturating_mul(4));
    for &v in values {
        out.extend_from_slice(&v.to_le_bytes());
    }
    out
}

pub(crate) fn decode_i16_le(bytes: &[u8], field: &str) -> Result<Vec<i16>, BayaanError> {
    if !bytes.len().is_multiple_of(2) {
        return Err(BayaanError::InvalidArgument {
            message: format!(
                "{field} byte length ({}) must be a multiple of 2 (packed i16 LE)",
                bytes.len()
            ),
        });
    }
    let mut out = Vec::with_capacity(bytes.len() / 2);
    for &chunk in bytes.as_chunks::<2>().0 {
        out.push(i16::from_le_bytes(chunk));
    }
    Ok(out)
}

pub(crate) fn decode_f32_le(bytes: &[u8], field: &str) -> Result<Vec<f32>, BayaanError> {
    if !bytes.len().is_multiple_of(4) {
        return Err(BayaanError::InvalidArgument {
            message: format!(
                "{field} byte length ({}) must be a multiple of 4 (packed f32 LE)",
                bytes.len()
            ),
        });
    }
    let mut out = Vec::with_capacity(bytes.len() / 4);
    for &chunk in bytes.as_chunks::<4>().0 {
        out.push(f32::from_le_bytes(chunk));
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
    /// 0-based Tilawa word index within `(surah, ayah)`. Its place on the page is
    /// [`hifz_mushaf_word_position`].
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

/// Finds the recitation mark under tapped character `char_index` on a Mushaf line
/// (`develop-ref/components/mushaf/skia/recitationTap.ts::markAtChar`).
#[uniffi::export]
pub fn hifz_mark_at_char(
    spans: Vec<FfiHifzLineWordCharSpan>,
    char_index: u32,
    marks: Vec<FfiHifzWordMark>,
) -> Option<FfiHifzWordMark> {
    let core_spans: Vec<LineWordCharSpan> = spans.into_iter().map(Into::into).collect();
    // `mark_at_char` compares `word + 1` with the span's Mushaf position.
    let core_marks: Vec<RecitationWordMark> = marks
        .iter()
        .map(|&m| RecitationWordMark {
            word: hifz_mushaf_word_position(m.surah, m.ayah, m.word) - 1,
            ..m.into()
        })
        .collect();
    let hit = mark_at_char(&core_spans, char_index, &core_marks)?;
    let index = core_marks.iter().position(|m| *m == hit)?;
    marks.get(index).copied()
}

/// 1-based Mushaf word position of Tilawa's 0-based `word`, for drawing and tapping marks and the
/// word being recited (`components/mushaf/skia/recitedWord.ts::dkWordPosition`).
///
/// Both count the words of every ayah alike but `37:130`, where Tilawa splits `إِلْ يَاسِينَ` in
/// two: its fourth word is still the Mushaf's third, not the ayah medallion after it.
#[uniffi::export]
pub fn hifz_mushaf_word_position(surah: u16, ayah: u16, word: u16) -> u16 {
    let position = word.saturating_add(1);
    if (surah, ayah) == (37, 130) {
        position.min(3)
    } else {
        position
    }
}
