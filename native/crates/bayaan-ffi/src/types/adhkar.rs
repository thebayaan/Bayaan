//! Adhkar audio, text segments, periods and playback sessions.

use bayaan_content::{
    AdhkarArabicSegment, AdhkarAudioAudit, AdhkarIllustrationSet, AdhkarIllustrationTheme,
    AdhkarPeriodSpec, AdhkarPlayAllItem, AdhkarPlayAllQueue, AdhkarPlaybackMode,
    AdhkarPlaybackStatus, AdhkarQuranPassages, AdhkarQuranSpan, AdhkarSegmentKind,
    AdhkarSessionEvent, AdhkarSessionState, AdhkarTextRange, AdhkarTranslationSegment,
    AdhkarTranslationSegmentKind, PlayAllButtonState, ResolvedAdhkarAudio,
};
use bayaan_models::AdhkarTimeWindow;

use super::clamp_u32;

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiResolvedAdhkarAudio {
    pub dhikr_id: String,
    pub super_category_id: Option<String>,
    pub audio_file: Option<String>,
    pub default_audio_file: Option<String>,
    pub remote_url: Option<String>,
    pub is_override: bool,
    pub is_bundled: bool,
    pub is_evening_file: bool,
}

impl From<ResolvedAdhkarAudio> for FfiResolvedAdhkarAudio {
    fn from(a: ResolvedAdhkarAudio) -> Self {
        Self {
            dhikr_id: a.dhikr_id,
            super_category_id: a.super_category_id,
            audio_file: a.audio_file,
            default_audio_file: a.default_audio_file,
            remote_url: a.remote_url,
            is_override: a.is_override,
            is_bundled: a.is_bundled,
            is_evening_file: a.is_evening_file,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarAudioAudit {
    pub total_bundled_mp3s: u32,
    pub regular_mp3s: u32,
    pub evening_mp3s: u32,
    pub active_evening_overrides: u32,
    pub evening_variant_row_mp3s: u32,
    pub referenced_unique_mp3s: u32,
    pub dhikr_with_missing_audio_file: Vec<String>,
    pub unbundled_referenced_files: Vec<String>,
    pub unreferenced_bundled_files: Vec<String>,
}

impl From<AdhkarAudioAudit> for FfiAdhkarAudioAudit {
    fn from(a: AdhkarAudioAudit) -> Self {
        Self {
            total_bundled_mp3s: clamp_u32(a.total_bundled_mp3s),
            regular_mp3s: clamp_u32(a.regular_mp3s),
            evening_mp3s: clamp_u32(a.evening_mp3s),
            active_evening_overrides: clamp_u32(a.active_evening_overrides),
            evening_variant_row_mp3s: clamp_u32(a.evening_variant_row_mp3s),
            referenced_unique_mp3s: clamp_u32(a.referenced_unique_mp3s),
            dhikr_with_missing_audio_file: a.dhikr_with_missing_audio_file,
            unbundled_referenced_files: a.unbundled_referenced_files,
            unreferenced_bundled_files: a.unreferenced_bundled_files,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAdhkarIllustrationTheme {
    Dark,
    Light,
}

impl From<FfiAdhkarIllustrationTheme> for AdhkarIllustrationTheme {
    fn from(t: FfiAdhkarIllustrationTheme) -> Self {
        match t {
            FfiAdhkarIllustrationTheme::Dark => Self::Dark,
            FfiAdhkarIllustrationTheme::Light => Self::Light,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarIllustrationSet {
    pub super_category_id: String,
    pub dark_key: String,
    pub light_key: String,
    pub dark_asset_path: String,
    pub light_asset_path: String,
}

impl From<AdhkarIllustrationSet> for FfiAdhkarIllustrationSet {
    fn from(s: AdhkarIllustrationSet) -> Self {
        Self {
            super_category_id: s.super_category_id,
            dark_key: s.dark_key,
            light_key: s.light_key,
            dark_asset_path: s.dark_asset_path,
            light_asset_path: s.light_asset_path,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarPeriodSpec {
    pub period: AdhkarTimeWindow,
    pub super_category_id: String,
    pub title: String,
    pub arabic_title: String,
    pub featured_dhikr_ids: Vec<String>,
}

impl From<AdhkarPeriodSpec> for FfiAdhkarPeriodSpec {
    fn from(s: AdhkarPeriodSpec) -> Self {
        Self {
            period: s.period,
            super_category_id: s.super_category_id,
            title: s.title,
            arabic_title: s.arabic_title,
            featured_dhikr_ids: s.featured_dhikr_ids,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAdhkarSegmentKind {
    Dhikr,
    Narration,
    Addition,
}

impl From<AdhkarSegmentKind> for FfiAdhkarSegmentKind {
    fn from(k: AdhkarSegmentKind) -> Self {
        match k {
            AdhkarSegmentKind::Dhikr => Self::Dhikr,
            AdhkarSegmentKind::Narration => Self::Narration,
            AdhkarSegmentKind::Addition => Self::Addition,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarArabicSegment {
    pub kind: FfiAdhkarSegmentKind,
    pub text: String,
    pub quran_index: Option<u32>,
}

impl From<AdhkarArabicSegment> for FfiAdhkarArabicSegment {
    fn from(s: AdhkarArabicSegment) -> Self {
        Self {
            kind: s.kind.into(),
            text: s.text,
            quran_index: s.quran_index.map(clamp_u32),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Record)]
pub struct FfiAdhkarTextRange {
    pub start: u32,
    pub end: u32,
}

impl From<AdhkarTextRange> for FfiAdhkarTextRange {
    fn from(r: AdhkarTextRange) -> Self {
        Self {
            start: clamp_u32(r.start),
            end: clamp_u32(r.end),
        }
    }
}

impl From<FfiAdhkarTextRange> for AdhkarTextRange {
    fn from(r: FfiAdhkarTextRange) -> Self {
        Self {
            start: r.start as usize,
            end: r.end as usize,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Record)]
pub struct FfiAdhkarQuranSpan {
    pub surah: u16,
    pub ayah_from: u16,
    pub ayah_to: u16,
    pub word_from: Option<u16>,
    pub word_to: Option<u16>,
}

impl From<AdhkarQuranSpan> for FfiAdhkarQuranSpan {
    fn from(s: AdhkarQuranSpan) -> Self {
        Self {
            surah: s.surah,
            ayah_from: s.ayah_from,
            ayah_to: s.ayah_to,
            word_from: s.word_from,
            word_to: s.word_to,
        }
    }
}

impl From<FfiAdhkarQuranSpan> for AdhkarQuranSpan {
    fn from(s: FfiAdhkarQuranSpan) -> Self {
        Self {
            surah: s.surah,
            ayah_from: s.ayah_from,
            ayah_to: s.ayah_to,
            word_from: s.word_from,
            word_to: s.word_to,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarQuranPassages {
    pub dhikr_id: String,
    pub ranges: Vec<FfiAdhkarTextRange>,
    pub spans: Vec<FfiAdhkarQuranSpan>,
}

impl From<AdhkarQuranPassages> for FfiAdhkarQuranPassages {
    fn from(p: AdhkarQuranPassages) -> Self {
        Self {
            dhikr_id: p.dhikr_id,
            ranges: p.ranges.into_iter().map(Into::into).collect(),
            spans: p.spans.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarPlayAllItem {
    pub index: u32,
    pub dhikr_id: String,
    pub category_id: String,
    pub audio_file: Option<String>,
    pub remote_url: Option<String>,
    pub playable: bool,
    pub repeat_count: u16,
    pub preview: String,
}

impl From<AdhkarPlayAllItem> for FfiAdhkarPlayAllItem {
    fn from(i: AdhkarPlayAllItem) -> Self {
        Self {
            index: clamp_u32(i.index),
            dhikr_id: i.dhikr_id,
            category_id: i.category_id,
            audio_file: i.audio_file,
            remote_url: i.remote_url,
            playable: i.playable,
            repeat_count: i.repeat_count,
            preview: i.preview,
        }
    }
}

impl From<FfiAdhkarPlayAllItem> for AdhkarPlayAllItem {
    fn from(i: FfiAdhkarPlayAllItem) -> Self {
        Self {
            index: i.index as usize,
            dhikr_id: i.dhikr_id,
            category_id: i.category_id,
            audio_file: i.audio_file,
            remote_url: i.remote_url,
            playable: i.playable,
            repeat_count: i.repeat_count,
            preview: i.preview,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarPlayAllQueue {
    pub list_id: String,
    pub list_title: String,
    pub list_arabic_title: Option<String>,
    pub items: Vec<FfiAdhkarPlayAllItem>,
    pub playable_count: u32,
    pub first_playable_index: Option<u32>,
}

impl From<AdhkarPlayAllQueue> for FfiAdhkarPlayAllQueue {
    fn from(q: AdhkarPlayAllQueue) -> Self {
        Self {
            list_id: q.list_id,
            list_title: q.list_title,
            list_arabic_title: q.list_arabic_title,
            items: q.items.into_iter().map(Into::into).collect(),
            playable_count: clamp_u32(q.playable_count),
            first_playable_index: q.first_playable_index.map(clamp_u32),
        }
    }
}

impl From<FfiAdhkarPlayAllQueue> for AdhkarPlayAllQueue {
    fn from(q: FfiAdhkarPlayAllQueue) -> Self {
        Self {
            list_id: q.list_id,
            list_title: q.list_title,
            list_arabic_title: q.list_arabic_title,
            items: q.items.into_iter().map(Into::into).collect(),
            playable_count: q.playable_count as usize,
            first_playable_index: q.first_playable_index.map(|i| i as usize),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAdhkarPlaybackMode {
    Single,
    All,
}

impl From<AdhkarPlaybackMode> for FfiAdhkarPlaybackMode {
    fn from(m: AdhkarPlaybackMode) -> Self {
        match m {
            AdhkarPlaybackMode::Single => Self::Single,
            AdhkarPlaybackMode::All => Self::All,
        }
    }
}

impl From<FfiAdhkarPlaybackMode> for AdhkarPlaybackMode {
    fn from(m: FfiAdhkarPlaybackMode) -> Self {
        match m {
            FfiAdhkarPlaybackMode::Single => Self::Single,
            FfiAdhkarPlaybackMode::All => Self::All,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAdhkarPlaybackStatus {
    Loading,
    Playing,
    Paused,
}

impl From<AdhkarPlaybackStatus> for FfiAdhkarPlaybackStatus {
    fn from(s: AdhkarPlaybackStatus) -> Self {
        match s {
            AdhkarPlaybackStatus::Loading => Self::Loading,
            AdhkarPlaybackStatus::Playing => Self::Playing,
            AdhkarPlaybackStatus::Paused => Self::Paused,
        }
    }
}

impl From<FfiAdhkarPlaybackStatus> for AdhkarPlaybackStatus {
    fn from(s: FfiAdhkarPlaybackStatus) -> Self {
        match s {
            FfiAdhkarPlaybackStatus::Loading => Self::Loading,
            FfiAdhkarPlaybackStatus::Playing => Self::Playing,
            FfiAdhkarPlaybackStatus::Paused => Self::Paused,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiPlayAllButtonState {
    Idle,
    Playing,
    Paused,
}

impl From<PlayAllButtonState> for FfiPlayAllButtonState {
    fn from(s: PlayAllButtonState) -> Self {
        match s {
            PlayAllButtonState::Idle => Self::Idle,
            PlayAllButtonState::Playing => Self::Playing,
            PlayAllButtonState::Paused => Self::Paused,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiAdhkarPlaybackSession {
    pub list_id: String,
    pub list_title: String,
    pub items: Vec<FfiAdhkarPlayAllItem>,
    pub index: u32,
    pub mode: FfiAdhkarPlaybackMode,
    pub loop_single: bool,
    pub status: FfiAdhkarPlaybackStatus,
    pub error: bool,
    pub track_token: u64,
    pub position_sec: f64,
    pub duration_sec: Option<f64>,
    pub last_active_at_ms: i64,
}

impl From<AdhkarSessionState> for FfiAdhkarPlaybackSession {
    fn from(s: AdhkarSessionState) -> Self {
        Self {
            list_id: s.list_id,
            list_title: s.list_title,
            items: s.items.into_iter().map(Into::into).collect(),
            index: clamp_u32(s.index),
            mode: s.mode.into(),
            loop_single: s.loop_single,
            status: s.status.into(),
            error: s.error,
            track_token: s.track_token,
            position_sec: s.position_sec,
            duration_sec: s.duration_sec,
            last_active_at_ms: s.last_active_at_ms,
        }
    }
}

impl From<FfiAdhkarPlaybackSession> for AdhkarSessionState {
    fn from(s: FfiAdhkarPlaybackSession) -> Self {
        Self {
            list_id: s.list_id,
            list_title: s.list_title,
            items: s.items.into_iter().map(Into::into).collect(),
            index: s.index as usize,
            mode: s.mode.into(),
            loop_single: s.loop_single,
            status: s.status.into(),
            error: s.error,
            track_token: s.track_token,
            position_sec: s.position_sec,
            duration_sec: s.duration_sec,
            last_active_at_ms: s.last_active_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
#[allow(clippy::large_enum_variant)]
pub enum FfiAdhkarSessionEvent {
    PressCard {
        queue: FfiAdhkarPlayAllQueue,
        index: u32,
        loop_single: bool,
    },
    PressPlayAll {
        queue: FfiAdhkarPlayAllQueue,
    },
    SwipedTo {
        list_id: String,
        dhikr_id: String,
    },
    TrackSkipped {
        list_id: String,
        dhikr_id: String,
    },
    TrackEnded {
        token: u64,
    },
    Toggle,
    Stop,
    ToggleLoop,
    PlayStarted {
        token: u64,
    },
    PlayFailed {
        token: u64,
    },
    PlayerPaused,
    PlayerResumed,
    OtherAudioStarted,
    PositionSaved {
        position_sec: f64,
        duration_sec: Option<f64>,
    },
    Restored {
        session: Option<FfiAdhkarPlaybackSession>,
    },
}

impl From<FfiAdhkarSessionEvent> for AdhkarSessionEvent {
    fn from(e: FfiAdhkarSessionEvent) -> Self {
        match e {
            FfiAdhkarSessionEvent::PressCard {
                queue,
                index,
                loop_single,
            } => Self::PressCard {
                queue: queue.into(),
                index: index as usize,
                loop_single,
            },
            FfiAdhkarSessionEvent::PressPlayAll { queue } => Self::PressPlayAll {
                queue: queue.into(),
            },
            FfiAdhkarSessionEvent::SwipedTo { list_id, dhikr_id } => {
                Self::SwipedTo { list_id, dhikr_id }
            }
            FfiAdhkarSessionEvent::TrackSkipped { list_id, dhikr_id } => {
                Self::TrackSkipped { list_id, dhikr_id }
            }
            FfiAdhkarSessionEvent::TrackEnded { token } => Self::TrackEnded { token },
            FfiAdhkarSessionEvent::Toggle => Self::Toggle,
            FfiAdhkarSessionEvent::Stop => Self::Stop,
            FfiAdhkarSessionEvent::ToggleLoop => Self::ToggleLoop,
            FfiAdhkarSessionEvent::PlayStarted { token } => Self::PlayStarted { token },
            FfiAdhkarSessionEvent::PlayFailed { token } => Self::PlayFailed { token },
            FfiAdhkarSessionEvent::PlayerPaused => Self::PlayerPaused,
            FfiAdhkarSessionEvent::PlayerResumed => Self::PlayerResumed,
            FfiAdhkarSessionEvent::OtherAudioStarted => Self::OtherAudioStarted,
            FfiAdhkarSessionEvent::PositionSaved {
                position_sec,
                duration_sec,
            } => Self::PositionSaved {
                position_sec,
                duration_sec,
            },
            FfiAdhkarSessionEvent::Restored { session } => Self::Restored {
                session: session.map(Into::into),
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiResolvedAdhkarQuranPassages {
    pub dhikr_id: String,
    pub ranges: Vec<FfiAdhkarTextRange>,
    pub spans: Vec<FfiAdhkarQuranSpan>,
    /// 1:1 aligned resolved Hafs Digital Khatt Arabic strings (with ayah-end markers preserved
    /// for whole-ayah spans, matching `utils/adhkarQuran.ts::joinSpanText`). Empty string if
    /// Mushaf DB was unavailable for that span.
    pub resolved_texts: Vec<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAdhkarTranslationSegmentKind {
    Dhikr,
    Narration,
    Reference,
}

impl From<AdhkarTranslationSegmentKind> for FfiAdhkarTranslationSegmentKind {
    fn from(k: AdhkarTranslationSegmentKind) -> Self {
        match k {
            AdhkarTranslationSegmentKind::Dhikr => Self::Dhikr,
            AdhkarTranslationSegmentKind::Narration => Self::Narration,
            AdhkarTranslationSegmentKind::Reference => Self::Reference,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarTranslationSegment {
    pub kind: FfiAdhkarTranslationSegmentKind,
    pub text: String,
}

impl From<AdhkarTranslationSegment> for FfiAdhkarTranslationSegment {
    fn from(s: AdhkarTranslationSegment) -> Self {
        Self {
            kind: s.kind.into(),
            text: s.text,
        }
    }
}
