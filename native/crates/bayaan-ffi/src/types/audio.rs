//! Audio channels, effects, transitions and timers.

use bayaan_audio::{
    AdhkarItemSpec, AdhkarSession, AmbientMixerState, AmbientSoundId, AmbientTrackState,
    AudioChannel, AudioEffect, AudioSessionMode, RemoteCapabilities, SleepTimer, SleepTimerState,
    UnifiedAudioEffect, UnifiedAudioTransition, WordPlaybackState,
};
use bayaan_db::TimestampMeta;
use bayaan_models::{AudioSourceKind, AudioTrack, LockScreenMetadata, PlaybackState, VerseKey};

use crate::audio_types::{FfiAudioNotice, FfiTrackControls};
use crate::mushaf_native_ffi::{FfiMushafPlaybackSnapshot, FfiMushafPlayerEffect};

/// Millisecond timing bounds for one recited ayah (`timestamps.db`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiAyahTiming {
    pub verse_key: VerseKey,
    pub timestamp_from_ms: u64,
    pub timestamp_to_ms: u64,
    pub duration_ms: u64,
}

impl From<bayaan_db::AyahTiming> for FfiAyahTiming {
    fn from(t: bayaan_db::AyahTiming) -> Self {
        Self {
            verse_key: t.verse_key,
            timestamp_from_ms: t.timestamp_from_ms,
            timestamp_to_ms: t.timestamp_to_ms,
            duration_ms: t.duration_ms,
        }
    }
}

/// Reciter timing-stream metadata from `timestamps.db`.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTimestampMeta {
    pub rewayat_id: String,
    pub slug: String,
    pub source: String,
    pub audio_source: String,
    pub version: u32,
    pub total_ayahs: u32,
    pub has_word_segments: bool,
    pub audio_url_pattern: Option<String>,
    pub url_padding: String,
}

impl From<TimestampMeta> for FfiTimestampMeta {
    fn from(m: TimestampMeta) -> Self {
        Self {
            rewayat_id: m.rewayat_id,
            slug: m.slug,
            source: m.source,
            audio_source: m.audio_source,
            version: m.version,
            total_ayahs: m.total_ayahs,
            has_word_segments: m.has_word_segments,
            audio_url_pattern: m.audio_url_pattern,
            url_padding: m.url_padding,
        }
    }
}

/// OS lock-screen / Bluetooth / CarPlay / Android Auto remote transport capabilities.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, uniffi::Record)]
pub struct FfiRemoteCapabilities {
    pub can_play: bool,
    pub can_pause: bool,
    pub can_next: bool,
    pub can_previous: bool,
    pub can_seek: bool,
    pub can_stop: bool,
}

impl From<RemoteCapabilities> for FfiRemoteCapabilities {
    fn from(caps: RemoteCapabilities) -> Self {
        Self {
            can_play: caps.can_play,
            can_pause: caps.can_pause,
            can_next: caps.can_next,
            can_previous: caps.can_previous,
            can_seek: caps.can_seek,
            can_stop: caps.can_stop,
        }
    }
}

/// Pure imperative side effect returned by Rust's `AudioCoordinator` for Kotlin Media3
/// and Swift AVFoundation / `MPNowPlayingInfoCenter` to execute.
#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiAudioEffect {
    LoadAndPlay {
        source: AudioSourceKind,
        track: AudioTrack,
        start_position_ms: u64,
        playback_rate: f32,
    },
    LoadPaused {
        source: AudioSourceKind,
        track: AudioTrack,
        start_position_ms: u64,
        playback_rate: f32,
    },
    Pause {
        source: AudioSourceKind,
    },
    Resume {
        source: AudioSourceKind,
    },
    SeekToMs {
        source: AudioSourceKind,
        position_ms: u64,
    },
    Stop {
        source: AudioSourceKind,
    },
    SetPlaybackRate {
        source: AudioSourceKind,
        rate: f32,
    },
    SetAmbientVolume {
        volume: f32,
    },
    UpdateLockScreen {
        metadata: LockScreenMetadata,
        capabilities: FfiRemoteCapabilities,
    },
    ClearLockScreen,
}

impl From<AudioEffect> for FfiAudioEffect {
    fn from(effect: AudioEffect) -> Self {
        match effect {
            AudioEffect::LoadAndPlay {
                source,
                track,
                start_position_ms,
                playback_rate,
            } => Self::LoadAndPlay {
                source,
                track,
                start_position_ms,
                playback_rate,
            },
            AudioEffect::LoadPaused {
                source,
                track,
                start_position_ms,
                playback_rate,
            } => Self::LoadPaused {
                source,
                track,
                start_position_ms,
                playback_rate,
            },
            AudioEffect::Pause { source } => Self::Pause { source },
            AudioEffect::Resume { source } => Self::Resume { source },
            AudioEffect::SeekToMs {
                source,
                position_ms,
            } => Self::SeekToMs {
                source,
                position_ms,
            },
            AudioEffect::Stop { source } => Self::Stop { source },
            AudioEffect::SetPlaybackRate { source, rate } => Self::SetPlaybackRate { source, rate },
            AudioEffect::SetAmbientVolume { volume } => Self::SetAmbientVolume { volume },
            AudioEffect::UpdateLockScreen {
                metadata,
                capabilities,
            } => Self::UpdateLockScreen {
                metadata,
                capabilities: capabilities.into(),
            },
            AudioEffect::ClearLockScreen => Self::ClearLockScreen,
        }
    }
}

/// Combined audio state-machine transition returned across the FFI boundary.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiAudioTransition {
    pub state: PlaybackState,
    pub capabilities: FfiRemoteCapabilities,
    pub lock_screen: Option<LockScreenMetadata>,
    pub effects: Vec<FfiAudioEffect>,
}

/// Specification for one dhikr audio item in a structured Adhkar playback session.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarItemSpec {
    pub track: AudioTrack,
    pub repeat_count: u16,
}

impl From<FfiAdhkarItemSpec> for AdhkarItemSpec {
    fn from(spec: FfiAdhkarItemSpec) -> Self {
        Self::new(spec.track, spec.repeat_count)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAudioChannel {
    Idle,
    Main,
    Mushaf,
    Adhkar,
    Word,
    MicActive,
}

impl From<AudioChannel> for FfiAudioChannel {
    fn from(c: AudioChannel) -> Self {
        match c {
            AudioChannel::Idle => Self::Idle,
            AudioChannel::Main => Self::Main,
            AudioChannel::Mushaf => Self::Mushaf,
            AudioChannel::Adhkar => Self::Adhkar,
            AudioChannel::Word => Self::Word,
            AudioChannel::MicActive => Self::MicActive,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAudioSessionMode {
    Inactive,
    Playback,
    MicCapture,
}

impl From<AudioSessionMode> for FfiAudioSessionMode {
    fn from(m: AudioSessionMode) -> Self {
        match m {
            AudioSessionMode::Inactive => Self::Inactive,
            AudioSessionMode::Playback => Self::Playback,
            AudioSessionMode::MicCapture => Self::MicCapture,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAmbientSoundId {
    Rain,
    Forest,
    Ocean,
    Stream,
    Thunder,
    Fireplace,
    Wind,
}

impl From<AmbientSoundId> for FfiAmbientSoundId {
    fn from(s: AmbientSoundId) -> Self {
        match s {
            AmbientSoundId::Rain => Self::Rain,
            AmbientSoundId::Forest => Self::Forest,
            AmbientSoundId::Ocean => Self::Ocean,
            AmbientSoundId::Stream => Self::Stream,
            AmbientSoundId::Thunder => Self::Thunder,
            AmbientSoundId::Fireplace => Self::Fireplace,
            AmbientSoundId::Wind => Self::Wind,
        }
    }
}

impl From<FfiAmbientSoundId> for AmbientSoundId {
    fn from(s: FfiAmbientSoundId) -> Self {
        match s {
            FfiAmbientSoundId::Rain => Self::Rain,
            FfiAmbientSoundId::Forest => Self::Forest,
            FfiAmbientSoundId::Ocean => Self::Ocean,
            FfiAmbientSoundId::Stream => Self::Stream,
            FfiAmbientSoundId::Thunder => Self::Thunder,
            FfiAmbientSoundId::Fireplace => Self::Fireplace,
            FfiAmbientSoundId::Wind => Self::Wind,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiAmbientTrackState {
    pub sound_id: FfiAmbientSoundId,
    pub enabled: bool,
    pub playing: bool,
    pub volume: f32,
}

impl From<AmbientTrackState> for FfiAmbientTrackState {
    fn from(t: AmbientTrackState) -> Self {
        Self {
            sound_id: t.sound_id.into(),
            enabled: t.enabled,
            playing: t.playing,
            volume: t.volume,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiAmbientMixerState {
    pub tracks: Vec<FfiAmbientTrackState>,
    pub paused_for_mic: bool,
}

impl From<AmbientMixerState> for FfiAmbientMixerState {
    fn from(m: AmbientMixerState) -> Self {
        Self {
            tracks: m.tracks.into_iter().map(Into::into).collect(),
            paused_for_mic: m.paused_for_mic,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWordPlaybackState {
    pub verse_key: VerseKey,
    pub position: u16,
    pub url: String,
    pub is_playing: bool,
}

impl From<WordPlaybackState> for FfiWordPlaybackState {
    fn from(w: WordPlaybackState) -> Self {
        Self {
            verse_key: w.verse_key,
            position: w.position,
            url: w.url,
            is_playing: w.is_playing,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarSessionState {
    pub category_id: String,
    pub category_title: String,
    pub current_index: u32,
    pub total_items: u32,
    pub repeat_count: u16,
    pub current_repeat: u16,
    pub current_track: Option<AudioTrack>,
}

impl From<AdhkarSession> for FfiAdhkarSessionState {
    fn from(s: AdhkarSession) -> Self {
        let current_track = s.current_track().cloned();
        Self {
            category_id: s.category_id,
            category_title: s.category_title,
            current_index: s.current_index.min(u32::MAX as usize) as u32,
            total_items: s.total_items.min(u32::MAX as usize) as u32,
            repeat_count: s.repeat_count,
            current_repeat: s.current_repeat,
            current_track,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiSleepTimerMode {
    EndOfSurah,
    Minutes { minutes: u32 },
}

impl From<SleepTimer> for FfiSleepTimerMode {
    fn from(t: SleepTimer) -> Self {
        match t {
            SleepTimer::EndOfSurah => Self::EndOfSurah,
            SleepTimer::Minutes(minutes) => Self::Minutes { minutes },
        }
    }
}

impl From<FfiSleepTimerMode> for SleepTimer {
    fn from(t: FfiSleepTimerMode) -> Self {
        match t {
            FfiSleepTimerMode::EndOfSurah => Self::EndOfSurah,
            FfiSleepTimerMode::Minutes { minutes } => Self::Minutes(minutes),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiSleepTimerState {
    pub mode: FfiSleepTimerMode,
    pub remaining_ms: Option<u64>,
}

impl From<SleepTimerState> for FfiSleepTimerState {
    fn from(s: SleepTimerState) -> Self {
        Self {
            mode: s.timer.into(),
            remaining_ms: s.remaining_ms,
        }
    }
}

/// Unified imperative audio/session side effect emitted by `UnifiedAudioState`.
#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiUnifiedAudioEffect {
    ConfigureAudioSession {
        mode: FfiAudioSessionMode,
    },
    PauseChannel {
        channel: FfiAudioChannel,
    },
    StopRecitation {
        reason: String,
    },
    Coordinator {
        effect: FfiAudioEffect,
    },
    MushafPlayer {
        effect: FfiMushafPlayerEffect,
    },
    PlayWord {
        verse_key: VerseKey,
        position: u16,
        url: String,
    },
    StopWord,
    SetAmbientTrack {
        sound_id: FfiAmbientSoundId,
        enabled: bool,
        volume: f32,
    },
    PauseAllAmbient,
    StopAllAmbient,
}

impl From<UnifiedAudioEffect> for FfiUnifiedAudioEffect {
    fn from(e: UnifiedAudioEffect) -> Self {
        match e {
            UnifiedAudioEffect::ConfigureAudioSession { mode } => {
                Self::ConfigureAudioSession { mode: mode.into() }
            }
            UnifiedAudioEffect::PauseChannel { channel } => Self::PauseChannel {
                channel: channel.into(),
            },
            UnifiedAudioEffect::StopRecitation { reason } => Self::StopRecitation { reason },
            UnifiedAudioEffect::Coordinator(effect) => Self::Coordinator {
                effect: effect.into(),
            },
            UnifiedAudioEffect::MushafPlayer(effect) => Self::MushafPlayer {
                effect: effect.into(),
            },
            UnifiedAudioEffect::PlayWord {
                verse_key,
                position,
                url,
            } => Self::PlayWord {
                verse_key,
                position,
                url,
            },
            UnifiedAudioEffect::StopWord => Self::StopWord,
            UnifiedAudioEffect::SetAmbientTrack {
                sound_id,
                enabled,
                volume,
            } => Self::SetAmbientTrack {
                sound_id: sound_id.into(),
                enabled,
                volume,
            },
            UnifiedAudioEffect::PauseAllAmbient => Self::PauseAllAmbient,
            UnifiedAudioEffect::StopAllAmbient => Self::StopAllAmbient,
        }
    }
}

/// Single authoritative unified transition returned by every audio & mic mutation (`FFI_SPEC.md` §3.5).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiUnifiedAudioTransition {
    pub transition_seq: u64,
    pub active_channel: FfiAudioChannel,
    pub playback_state: PlaybackState,
    pub mushaf_state: FfiMushafPlaybackSnapshot,
    pub adhkar_session: Option<FfiAdhkarSessionState>,
    pub word_state: Option<FfiWordPlaybackState>,
    pub ambient_mixer: FfiAmbientMixerState,
    pub mic_active: bool,
    pub session_mode: FfiAudioSessionMode,
    pub lock_screen: Option<LockScreenMetadata>,
    pub capabilities: FfiRemoteCapabilities,
    pub sleep_timer: Option<FfiSleepTimerState>,
    pub car_mode: bool,
    pub adhkar_track_controls: Option<FfiTrackControls>,
    pub notices: Vec<FfiAudioNotice>,
    pub effects: Vec<FfiUnifiedAudioEffect>,
}

impl From<UnifiedAudioTransition> for FfiUnifiedAudioTransition {
    fn from(t: UnifiedAudioTransition) -> Self {
        Self {
            transition_seq: t.transition_seq,
            active_channel: t.active_channel.into(),
            playback_state: t.playback_state,
            mushaf_state: t.mushaf_state.into(),
            adhkar_session: t.adhkar_session.map(Into::into),
            word_state: t.word_state.map(Into::into),
            ambient_mixer: t.ambient_mixer.into(),
            mic_active: t.mic_active,
            session_mode: t.session_mode.into(),
            lock_screen: t.lock_screen,
            capabilities: t.capabilities.into(),
            sleep_timer: t.sleep_timer.map(Into::into),
            car_mode: t.car_mode,
            adhkar_track_controls: t.adhkar_track_controls.map(Into::into),
            notices: t.notices.into_iter().map(Into::into).collect(),
            effects: t.effects.into_iter().map(Into::into).collect(),
        }
    }
}
