//! Domain DTOs for `RecitationLog` v4 (strictly matching `origin/develop`
//! `services/recitation/{RecitationLogDatabase,take,flags}.ts` & `FFI_SPEC.md` §3.4).

use serde::{Deserialize, Serialize};

/// Session purpose recorded on a recitation take (`services/recitation/activeSession.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
#[serde(rename_all = "lowercase")]
pub enum RecitationPurpose {
    Follow,
    Identify,
    Practice,
}

impl RecitationPurpose {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Follow => "follow",
            Self::Identify => "identify",
            Self::Practice => "practice",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "follow" | "follow_along" | "follow-along" | "memorize" | "memorisation" => {
                Some(Self::Follow)
            }
            "identify" | "which_ayah" | "which-ayah" => Some(Self::Identify),
            "practice" => Some(Self::Practice),
            _ => None,
        }
    }
}

/// Outcome of judging one word during a recitation take (`TakeWord['result']`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
#[serde(rename_all = "lowercase")]
pub enum RecitationWordResultKind {
    Correct,
    Unclear,
    Mistake,
    Corrected,
    Dismissed,
}

impl RecitationWordResultKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Correct => "correct",
            Self::Unclear => "unclear",
            Self::Mistake => "mistake",
            Self::Corrected => "corrected",
            Self::Dismissed => "dismissed",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "correct" => Some(Self::Correct),
            "unclear" => Some(Self::Unclear),
            "mistake" => Some(Self::Mistake),
            "corrected" => Some(Self::Corrected),
            "dismissed" => Some(Self::Dismissed),
            _ => None,
        }
    }
}

/// Classification of a mistake mark (`TakeWord['kind']`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
#[serde(rename_all = "lowercase")]
pub enum RecitationMistakeKind {
    Missed,
    Wrong,
    Added,
}

impl RecitationMistakeKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Missed => "missed",
            Self::Wrong => "wrong",
            Self::Added => "added",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "missed" => Some(Self::Missed),
            "wrong" => Some(Self::Wrong),
            "added" => Some(Self::Added),
            _ => None,
        }
    }
}

/// One ayah matched in a take (`TakeAyah`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct RecitationTakeAyah {
    pub surah: u16,
    pub ayah: u16,
    pub confidence: Option<f64>,
}

/// One engine flag raised in a take (`TakeFlag`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct RecitationTakeFlag {
    pub kind: String,
    pub surah: u16,
    pub ayah: u16,
    pub word: u16,
    /// `"ayah_order" | "similar_verse" | "word"`.
    pub source: String,
}

/// One text peek performed while text was hidden (`TakePeek`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct RecitationTakePeek {
    pub surah: u16,
    pub ayah: u16,
    /// `"word" | "ayah"`.
    pub kind: String,
    #[serde(alias = "at")]
    pub at_ms: i64,
}

/// One hesitation pause (`>= 3000 ms` and `<= 20000 ms`) inside an ayah (`TakeStall`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct RecitationTakeStall {
    pub surah: u16,
    pub ayah: u16,
    /// 0-based word index in Tilawa segmentation.
    #[serde(alias = "wordIndex")]
    pub word_index: u16,
    #[serde(alias = "ms")]
    pub duration_ms: u64,
    #[serde(alias = "at")]
    pub at_ms: i64,
}

/// One judged word of a recitation take (`word_results` v4 row).
///
/// Primary key in `RecitationLogDatabase` v4 is `(take_id, surah, ayah, word, added)` so
/// an `'added'` extra-word mark immediately before `(surah, ayah, word)` coexists beside
/// the word's own judgment row.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct RecitationWordResult {
    #[serde(default)]
    pub take_id: String,
    pub surah: u16,
    pub ayah: u16,
    /// 1-based Hafs word position within the ayah.
    pub word: u16,
    pub result: RecitationWordResultKind,
    pub kind: Option<RecitationMistakeKind>,
    pub hidden: bool,
    #[serde(alias = "at")]
    pub at_ms: i64,
    /// Primary-key discriminator (`true` iff this row represents an `'added'` mark before `word`).
    #[serde(default)]
    pub added: bool,
}

/// Complete persisted recitation take (`TakeRecord`, events only — never audio).
///
/// Serializes with the field names below; also deserializes the React Native
/// `TakeRecord` JSON that the `recitation-log.db` import stores unchanged.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
#[serde(from = "RecitationTakePayload")]
pub struct RecitationTakeRecord {
    pub id: String,
    pub purpose: RecitationPurpose,
    pub started_at_ms: i64,
    pub ended_at_ms: i64,
    pub hidden: bool,
    pub stop_reason: String,
    pub expected_json: Option<String>,
    pub ayat: Vec<RecitationTakeAyah>,
    pub flags: Vec<RecitationTakeFlag>,
    pub peeks: Vec<RecitationTakePeek>,
    pub stalls: Vec<RecitationTakeStall>,
    pub words: Vec<RecitationWordResult>,
}

/// Stored take payload in either the native or the React Native shape.
#[derive(Deserialize)]
struct RecitationTakePayload {
    id: String,
    purpose: RecitationPurpose,
    #[serde(alias = "startedAt")]
    started_at_ms: i64,
    #[serde(alias = "endedAt")]
    ended_at_ms: i64,
    hidden: bool,
    #[serde(alias = "stopReason")]
    stop_reason: String,
    expected_json: Option<String>,
    expected: Option<RnExpectedPassage>,
    ayat: Vec<RecitationTakeAyah>,
    flags: Vec<RecitationTakeFlag>,
    peeks: Vec<RecitationTakePeek>,
    stalls: Vec<RecitationTakeStall>,
    /// Absent on React Native takes saved before word results existed.
    #[serde(default)]
    words: Vec<RecitationWordResult>,
}

/// `ExpectedPassage` as React Native stores it in `TakeRecord.expected`.
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RnExpectedPassage {
    surah: u16,
    ayah: u16,
    ayah_end: Option<u16>,
}

impl RnExpectedPassage {
    fn to_json(&self) -> String {
        let Self {
            surah,
            ayah,
            ayah_end,
        } = self;
        match ayah_end {
            Some(end) => format!(r#"{{"surah":{surah},"ayah":{ayah},"ayahEnd":{end}}}"#),
            None => format!(r#"{{"surah":{surah},"ayah":{ayah}}}"#),
        }
    }
}

impl From<RecitationTakePayload> for RecitationTakeRecord {
    fn from(payload: RecitationTakePayload) -> Self {
        let mut words = payload.words;
        // React Native words carry neither the take id nor the `added` discriminator.
        for word in &mut words {
            if word.take_id.is_empty() {
                word.take_id.clone_from(&payload.id);
            }
            word.added |= word.kind == Some(RecitationMistakeKind::Added);
        }
        Self {
            id: payload.id,
            purpose: payload.purpose,
            started_at_ms: payload.started_at_ms,
            ended_at_ms: payload.ended_at_ms,
            hidden: payload.hidden,
            stop_reason: payload.stop_reason,
            expected_json: payload
                .expected_json
                .or_else(|| payload.expected.map(|passage| passage.to_json())),
            ayat: payload.ayat,
            flags: payload.flags,
            peeks: payload.peeks,
            stalls: payload.stalls,
            words,
        }
    }
}

/// Summary row for listing recent takes (`TakeSummary`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct RecitationTakeSummary {
    pub id: String,
    pub purpose: RecitationPurpose,
    pub started_at_ms: i64,
    pub ended_at_ms: i64,
    pub hidden: bool,
    pub ayat_count: u32,
    pub flag_count: u32,
    pub peek_count: u32,
    pub stall_count: u32,
}

/// Per-ayah history row across takes (`AyahHistoryRow`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct RecitationAyahHistoryRow {
    pub take_id: String,
    pub recited_at_ms: i64,
    pub recited: bool,
    pub hidden: bool,
    pub flags: u32,
    pub peeks: u32,
    pub stalls: u32,
}

/// Flag shown to the user and dismissible via "I read it correctly" (`ShownFlag`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct RecitationShownFlag {
    /// Stable identity `"<kind>:<surah>:<ayah>:<word>"`.
    pub key: String,
    /// `"skippedAyah" | "skippedWord" | "similarAyah" | "differentWord"`.
    pub kind: String,
    pub surah: u16,
    pub ayah: u16,
    /// 0-based word index (`0` for ayah-level kinds).
    pub word: u16,
    pub total_words: Option<u16>,
}

impl RecitationShownFlag {
    /// Builds the canonical stable dismissal key matching `flags.ts:flagKey`.
    pub fn build_key(kind: &str, surah: u16, ayah: u16, word: u16) -> String {
        format!("{kind}:{surah}:{ayah}:{word}")
    }
}

/// Aggregated offline recitation analytics summary over persisted `RecitationLog` v4 takes.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct RecitationAnalyticsSummary {
    pub total_takes: u32,
    pub follow_takes: u32,
    pub identify_takes: u32,
    pub practice_takes: u32,
    pub total_duration_ms: u64,
    pub total_ayat_recited: u32,
    pub unique_ayat_recited: u32,
    pub total_words_judged: u32,
    pub correct_words: u32,
    pub mistake_words: u32,
    pub corrected_words: u32,
    pub dismissed_words: u32,
    pub added_word_mistakes: u32,
    pub accuracy_percent: f32,
    pub total_peeks: u32,
    pub total_stalls: u32,
    pub dismissed_flags_count: u32,
}
