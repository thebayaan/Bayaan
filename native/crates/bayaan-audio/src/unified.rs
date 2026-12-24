//! Unified single-lock audio & microphone arbitration seam (`UnifiedAudioState`).
//!
//! Unifies all Bayaan audio domains behind one deterministic pure-Rust state machine:
//! - [`AudioChannel::Main`]: Primary Surah / playlist / upload playback
//! - [`AudioChannel::Mushaf`]: Verse-by-verse / follow-along recitation playback
//! - [`AudioChannel::Adhkar`]: Hisnul Muslim Adhkar playback sessions
//! - [`AudioChannel::Word`]: Ephemeral Word Study pronunciation playback
//! - [`AudioChannel::MicActive`]: Exclusive Tilawa / Hifz microphone capture
//! - [`AmbientMixerState`]: Concurrent 7-track ambient soundscape overlay
//!   (`rain`, `forest`, `ocean`, `stream`, `thunder`, `fireplace`, `wind`)
//!
//! Structural guarantees (ADR-003, ADR-006):
//! 1. **Atomic cross-channel transitions:** Starting any primary channel (`Main`, `Mushaf`,
//!    `Adhkar`, `Word`) atomically pauses other active playback and stops any open mic session.
//! 2. **Strict mic/audio mutual exclusion:** `set_mic_active(true)` atomically pauses `Main`,
//!    `Mushaf`, `Adhkar`, stops `Word`, pauses active `Ambient` tracks, and emits
//!    `ConfigureAudioSession { mode: AudioSessionMode::MicCapture }` so Quran audio never
//!    bleeds into the Tilawa recognizer.
//! 3. **Ambient overlay isolation:** Toggling or adjusting any of the 7 ambient tracks NEVER
//!    steals `active_channel` or lock-screen ownership, and never starts audio into an open mic.
//! 4. **Offline cross-surah Mushaf transitions:** All Mushaf stepping/ending/looping methods
//!    accept a local timestamp lookup callback (`FnMut(&str, u16) -> Option<SurahTimings>`)
//!    consulted BEFORE CDN `FetchTimestamps`.

use std::collections::HashMap;
use std::sync::Arc;

use bayaan_models::{
    AudioSourceKind, AudioTrack, BayaanError, BayaanResult, LockScreenMetadata, PlaybackState,
    PlaybackStatus, PlayerCommand, RepeatMode, RewayahId, VerseKey,
};
use serde::{Deserialize, Serialize};

use crate::coordinator::{
    AdhkarItemSpec, AdhkarSession, AdhkarTrackControls, AudioCoordinator, AudioEffect,
    RemoteCapabilities,
};
use crate::mushaf_player::{
    MushafPlaybackConfig, MushafPlaybackController, MushafPlaybackSnapshot, MushafPlayerEffect,
    MushafVerseEndpoint, SurahTimings, parse_cdn_timestamps_json,
};
use crate::queue::{SleepTimer, SleepTimerState};
use crate::repeat_studio::{
    RepeatStudioAction, RepeatStudioConfig, RepeatStudioController, RepeatStudioSnapshot,
};
use crate::timing_numbering::{
    CanonicalRewayah, TimingNumbering, TimingNumberingMode, TimingSetClass, resolve_track_rewayah,
};

/// Default volume for each ambient overlay track (`30%`, matching `origin/develop` `ambient.ts`).
pub const DEFAULT_AMBIENT_TRACK_VOLUME: f32 = 0.3;

/// Authoritative exclusive audio owner channel across Bayaan.
///
/// Note: `Ambient` is a concurrent 7-track overlay and is intentionally NOT a variant of
/// `AudioChannel` — ambient soundscapes never steal lock-screen ownership or pause playback.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub enum AudioChannel {
    /// No active playback or microphone capture.
    #[default]
    Idle,
    /// Primary surah / playlist / upload audio player.
    Main,
    /// Verse-by-verse / follow-along Mushaf player.
    Mushaf,
    /// Hisnul Muslim Adhkar audio session.
    Adhkar,
    /// Ephemeral Word Study pronunciation playback (does not hijack lock screen).
    Word,
    /// Exclusive Tilawa / Hifz microphone capture (pauses/stops all playback & ambient).
    MicActive,
}

/// Platform OS audio session mode emitted for `AVAudioSession` / Android `AudioFocus`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub enum AudioSessionMode {
    /// No active audio session required.
    #[default]
    Inactive,
    /// Standard background-capable media playback (`AVAudioSession.Category.playback`).
    Playback,
    /// Exclusive Tilawa microphone capture (`AVAudioSession.Category.playAndRecord` / `.record`).
    MicCapture,
}

/// The 7 canonical `origin/develop` ambient soundscape overlay tracks (`assets/audio/ambient/*.mp3`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AmbientSoundId {
    Rain,
    Forest,
    Ocean,
    Stream,
    Thunder,
    Fireplace,
    Wind,
}

impl AmbientSoundId {
    /// Canonical display order matching `origin/develop` `AMBIENT_SOUND_LIST`.
    pub const ALL: [Self; 7] = [
        Self::Rain,
        Self::Forest,
        Self::Ocean,
        Self::Stream,
        Self::Thunder,
        Self::Fireplace,
        Self::Wind,
    ];

    /// Canonical identifier slug (`"rain"`, `"forest"`, ...).
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Rain => "rain",
            Self::Forest => "forest",
            Self::Ocean => "ocean",
            Self::Stream => "stream",
            Self::Thunder => "thunder",
            Self::Fireplace => "fireplace",
            Self::Wind => "wind",
        }
    }

    /// Bundled MP3 filename under `audio/ambient/`.
    pub const fn asset_filename(self) -> &'static str {
        match self {
            Self::Rain => "rain.mp3",
            Self::Forest => "forest.mp3",
            Self::Ocean => "ocean.mp3",
            Self::Stream => "stream.mp3",
            Self::Thunder => "thunder.mp3",
            Self::Fireplace => "fireplace.mp3",
            Self::Wind => "wind.mp3",
        }
    }

    /// Zero-based index inside [`AmbientMixerState::tracks`].
    pub const fn index(self) -> usize {
        match self {
            Self::Rain => 0,
            Self::Forest => 1,
            Self::Ocean => 2,
            Self::Stream => 3,
            Self::Thunder => 4,
            Self::Fireplace => 5,
            Self::Wind => 6,
        }
    }

    /// Parses a canonical slug (case-insensitive) into an [`AmbientSoundId`].
    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "rain" => Some(Self::Rain),
            "forest" => Some(Self::Forest),
            "ocean" => Some(Self::Ocean),
            "stream" => Some(Self::Stream),
            "thunder" => Some(Self::Thunder),
            "fireplace" => Some(Self::Fireplace),
            "wind" => Some(Self::Wind),
            _ => None,
        }
    }
}

/// Live state for one of the 7 ambient overlay tracks.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct AmbientTrackState {
    pub sound_id: AmbientSoundId,
    /// User-enabled toggle for this overlay track.
    pub enabled: bool,
    /// Whether audio is currently audible (`false` while paused for `MicActive`).
    pub playing: bool,
    /// Track volume clamped to `0.0..=1.0`.
    pub volume: f32,
}

impl AmbientTrackState {
    const fn new(sound_id: AmbientSoundId) -> Self {
        Self {
            sound_id,
            enabled: false,
            playing: false,
            volume: DEFAULT_AMBIENT_TRACK_VOLUME,
        }
    }
}

/// Concurrent 7-track ambient soundscape mixer overlay state.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AmbientMixerState {
    pub tracks: [AmbientTrackState; 7],
    pub paused_for_mic: bool,
}

impl Default for AmbientMixerState {
    fn default() -> Self {
        Self {
            tracks: [
                AmbientTrackState::new(AmbientSoundId::Rain),
                AmbientTrackState::new(AmbientSoundId::Forest),
                AmbientTrackState::new(AmbientSoundId::Ocean),
                AmbientTrackState::new(AmbientSoundId::Stream),
                AmbientTrackState::new(AmbientSoundId::Thunder),
                AmbientTrackState::new(AmbientSoundId::Fireplace),
                AmbientTrackState::new(AmbientSoundId::Wind),
            ],
            paused_for_mic: false,
        }
    }
}

impl AmbientMixerState {
    /// Returns the state of a specific ambient track.
    pub const fn track(&self, id: AmbientSoundId) -> &AmbientTrackState {
        &self.tracks[id.index()]
    }

    /// Returns `true` if any ambient track is currently playing.
    pub fn any_playing(&self) -> bool {
        self.tracks.iter().any(|t| t.playing)
    }

    /// Returns `true` if any ambient track is enabled.
    pub fn any_enabled(&self) -> bool {
        self.tracks.iter().any(|t| t.enabled)
    }
}

/// State of an ephemeral Word Study pronunciation clip.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WordPlaybackState {
    pub verse_key: VerseKey,
    pub position: u16,
    pub url: String,
    pub is_playing: bool,
}

/// Builds the canonical Hafs Word-by-Word audio URL from 1-based word-only `position`
/// (`https://audio.qurancdn.com/wbw/{surah:03}_{ayah:03}_{position:03}.mp3`, matching
/// `origin/develop` `services/wbw/wordAudio.ts:6-31`).
pub fn build_hafs_word_audio_url(verse_key: VerseKey, position: u16) -> BayaanResult<String> {
    verse_key.validate()?;
    if position == 0 {
        return Err(BayaanError::InvalidArgument {
            message: "word position must be >= 1".to_owned(),
        });
    }
    Ok(format!(
        "https://audio.qurancdn.com/wbw/{:03}_{:03}_{:03}.mp3",
        verse_key.surah, verse_key.ayah, position
    ))
}

/// Unified imperative side effect returned by [`UnifiedAudioState`] for thin native
/// audio & session coordinators (`AVAudioSession`/`AVPlayer` on iOS, `Media3` on Android).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum UnifiedAudioEffect {
    /// Reconfigure OS audio session (`Playback`, `MicCapture`, or `Inactive`).
    ConfigureAudioSession { mode: AudioSessionMode },
    /// Explicitly pause an audio channel during atomic cross-channel arbitration.
    PauseChannel { channel: AudioChannel },
    /// Stop active Tilawa/Hifz recitation session before any Quran/Adhkar/Word audio plays.
    StopRecitation { reason: String },
    /// Side effect from the multi-source queue/Adhkar [`AudioCoordinator`].
    Coordinator(AudioEffect),
    /// Side effect from the ayah-by-ayah [`MushafPlaybackController`].
    MushafPlayer(MushafPlayerEffect),
    /// Play a single Word Study pronunciation clip.
    PlayWord {
        verse_key: VerseKey,
        position: u16,
        url: String,
    },
    /// Stop any in-flight Word Study clip.
    StopWord,
    /// Configure one of the 7 concurrent ambient overlay tracks.
    SetAmbientTrack {
        sound_id: AmbientSoundId,
        enabled: bool,
        volume: f32,
    },
    /// Pause all currently audible ambient overlay tracks (e.g. when `MicActive` begins).
    PauseAllAmbient,
    /// Stop and unload all ambient overlay tracks.
    StopAllAmbient,
}

/// Toast visual preset matching `origin/develop` `utils/toastUtils.ts`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AudioNoticePreset {
    Done,
    Error,
    None,
}

/// Structured user-facing audio toast / notice kind emitted for Swift/Kotlin UI.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AudioNoticeKind {
    /// Track switched to a bundled rewayah (`"Now reading"` / `"Warsh"`).
    PlayingRewayahSwitch,
    /// Track declared a rewayah without bundled text data (`"Showing in Hafs"`).
    PlayingRewayahFallbackToHafs,
    /// Saved non-Hafs Mushaf rewayah failed to load at startup (`"Couldn't load {{rewayah}}"`).
    SavedRewayahFallback,
    /// Mushaf surah plays without verse highlighting/tracking (`"Verse tracking unavailable"`).
    MushafUntrackedSurah,
    /// Playback failure toast (`"Couldn't play this recitation"`).
    PlaybackFailure,
}

/// User-facing toast / notice emitted on discrete audio transitions (`usePlayingRewayahObserver`,
/// `rewayahFallbackNotice`, `PlaybackFailureNotice`, `MushafPlayerBar`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AudioNotice {
    pub kind: AudioNoticeKind,
    pub preset: AudioNoticePreset,
    pub title: String,
    pub message: Option<String>,
    pub rewayah: Option<RewayahId>,
    pub surah: Option<u16>,
    pub dedupe_key: String,
}

/// Authoritative unified snapshot + imperative effect list returned by every mutation on
/// [`UnifiedAudioState`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct UnifiedAudioTransition {
    /// Monotonically increasing sequence ID incremented on every discrete audio mutation
    /// (unchanged on read-only snapshots / position-only syncs), enabling native observer
    /// bridges to deterministically suppress duplicate async echoes (`seq <= lastAppliedSeq`).
    #[serde(default)]
    pub transition_seq: u64,
    pub active_channel: AudioChannel,
    pub playback_state: PlaybackState,
    pub mushaf_state: MushafPlaybackSnapshot,
    pub adhkar_session: Option<AdhkarSession>,
    pub word_state: Option<WordPlaybackState>,
    pub ambient_mixer: AmbientMixerState,
    pub mic_active: bool,
    pub session_mode: AudioSessionMode,
    pub lock_screen: Option<LockScreenMetadata>,
    pub capabilities: RemoteCapabilities,
    pub sleep_timer: Option<SleepTimerState>,
    pub car_mode: bool,
    pub adhkar_track_controls: Option<AdhkarTrackControls>,
    pub notices: Vec<AudioNotice>,
    pub effects: Vec<UnifiedAudioEffect>,
}

/// Single-lock deterministic audio & microphone state machine unifying `Main`, `Mushaf`,
/// `Adhkar`, `Word`, `MicActive`, and the 7-track `Ambient` overlay.
#[derive(Debug, Clone)]
pub struct UnifiedAudioState {
    coordinator: AudioCoordinator,
    mushaf_player: MushafPlaybackController,
    repeat_studio: RepeatStudioController,
    active_channel: AudioChannel,
    /// Prior primary owner to restore cleanly if a Mushaf surah load fails (`#503` Invariant 5).
    pending_mushaf_restore: Option<AudioSourceKind>,
    word: Option<WordPlaybackState>,
    ambient: AmbientMixerState,
    mic_active: bool,
    session_mode: AudioSessionMode,
    /// Monotonic sequence number bumped on every discrete state transition.
    transition_seq: u64,
    /// Optional catalog `rewayat_id -> raw_name` cache so numeric `moshaf_id` tracks resolve cleanly.
    rewayat_names: HashMap<String, String>,
    /// Last announced track rewayah dedupe key (`"{slug}|{fb|ok}"`), suppressing cold-start first toast.
    last_announced_rewayah_key: Option<String>,
}

impl Default for UnifiedAudioState {
    fn default() -> Self {
        Self::new()
    }
}

impl UnifiedAudioState {
    /// Creates an idle unified audio state machine.
    pub fn new() -> Self {
        Self {
            coordinator: AudioCoordinator::new(),
            mushaf_player: MushafPlaybackController::new(),
            repeat_studio: RepeatStudioController::new(),
            active_channel: AudioChannel::Idle,
            pending_mushaf_restore: None,
            word: None,
            ambient: AmbientMixerState::default(),
            mic_active: false,
            session_mode: AudioSessionMode::Inactive,
            transition_seq: 0,
            rewayat_names: HashMap::new(),
            last_announced_rewayah_key: None,
        }
    }

    /// Registers a catalog `rewayat_id -> raw_name` mapping so Main tracks carrying numeric
    /// `rewayah_id`s (e.g. `"101"` for Hafs) resolve without triggering false fallback toasts.
    pub fn register_rewayat_name(
        &mut self,
        rewayat_id: impl Into<String>,
        raw_name: impl Into<String>,
    ) {
        let id = rewayat_id.into();
        let name = raw_name.into();
        if !id.trim().is_empty() && !name.trim().is_empty() {
            self.rewayat_names.insert(id, name);
        }
    }

    /// Returns the latest monotonic transition sequence number.
    pub const fn transition_seq(&self) -> u64 {
        self.transition_seq
    }

    /// Returns an immutable view of a primary channel's queue and repeat mode (`Main` or `Mushaf`).
    pub fn queue_for(
        &self,
        source: AudioSourceKind,
    ) -> Option<(&crate::AudioQueue, bayaan_models::RepeatMode)> {
        self.coordinator.queue_for(source)
    }

    /// Attaches a set-voted [`TimingNumbering`] to the active Mushaf session and refreshes
    /// lock-screen metadata when Mushaf owns the active channel.
    pub fn mushaf_set_resolved_numbering(
        &mut self,
        numbering: crate::TimingNumbering,
    ) -> UnifiedAudioTransition {
        self.mushaf_player.set_resolved_numbering(numbering);
        let mut effects = Vec::new();
        let mut notices = Vec::new();
        if self.active_channel == AudioChannel::Mushaf && self.mushaf_player.is_active() {
            self.push_mushaf_lock_screen_if_active(&mut effects);
            self.maybe_push_untracked_mushaf_notice(&mut notices);
        }
        self.build_transition_with_notices(effects, notices)
    }

    /// Caches a set-level [`crate::TimingSetClass`] for `rewayat_id` on the Mushaf controller.
    pub fn mushaf_set_timing_set_class(
        &mut self,
        rewayat_id: impl Into<String>,
        set_class: Option<crate::TimingSetClass>,
    ) {
        self.mushaf_player
            .set_timing_set_class(rewayat_id, set_class);
    }

    /// Caches the catalog surah allow-list for `rewayat_id` on the Mushaf controller (`MAJOR-4`).
    pub fn mushaf_set_available_surahs(
        &mut self,
        rewayat_id: impl Into<String>,
        surahs: Option<Vec<u16>>,
    ) {
        self.mushaf_player.set_available_surahs(rewayat_id, surahs);
    }

    /// Returns an immutable snapshot of the Rust-owned Main/Queue Verse Repeat Studio.
    pub fn repeat_studio_snapshot(&self) -> RepeatStudioSnapshot {
        self.repeat_studio.snapshot()
    }

    /// Starts or reconfigures the Rust-owned Main/Queue Verse A-B Repeat Studio (`MAJOR-3`).
    ///
    /// - Sets coordinator repeat policy on `config.source` to `RepeatMode::AyahRange` with exact
    ///   infinite (`0 -> u32::MAX`) / finite (`N -> N - 1`) mapping.
    /// - When `seek_to_start` is `true` and timings resolved a start entry, emits `AudioEffect::SeekToMs`
    ///   and arms the 2,000 ms seek-settle window.
    pub fn start_repeat_studio(
        &mut self,
        config: RepeatStudioConfig,
        numbering: Option<Arc<TimingNumbering>>,
        seek_to_start: bool,
        now_ms: Option<u64>,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let target_source = if matches!(
            config.source,
            AudioSourceKind::Main | AudioSourceKind::Mushaf
        ) {
            config.source
        } else {
            AudioSourceKind::Main
        };
        let initial_seek_ms = self
            .repeat_studio
            .start(config, numbering, seek_to_start, now_ms);
        let snap = self.repeat_studio.snapshot();
        let mapped_remaining = if snap.range_repeat_count == 0 {
            u32::MAX
        } else {
            snap.range_repeat_count.saturating_sub(1)
        };
        let mut effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .set_verse_repeat_range(
                target_source,
                VerseKey {
                    surah: snap.surah,
                    ayah: snap.from_ayah,
                },
                VerseKey {
                    surah: snap.surah,
                    ayah: snap.to_ayah,
                },
                mapped_remaining,
            )?
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        if let Some(pos_ms) = initial_seek_ms {
            effects.extend(
                self.coordinator
                    .seek_source(target_source, pos_ms)
                    .into_iter()
                    .map(UnifiedAudioEffect::Coordinator),
            );
        }
        Ok(self.build_transition(effects))
    }

    /// Attaches or refreshes resolved [`TimingNumbering`] on an active Repeat Studio session.
    ///
    /// Leaves any pending deferred initial seek (`from_ayah > 1`, `MAJOR-4`) intact so the next
    /// `sync_position_ms_at` tick emits `SeekToMs`, or call [`Self::set_repeat_studio_timings_with_seek`]
    /// to emit the deferred initial seek immediately on timestamp arrival.
    pub fn set_repeat_studio_timings(
        &mut self,
        numbering: Arc<TimingNumbering>,
    ) -> RepeatStudioSnapshot {
        self.repeat_studio.attach_numbering(numbering);
        self.repeat_studio.snapshot()
    }

    /// Attaches or refreshes resolved [`TimingNumbering`] on an active Repeat Studio session and
    /// immediately emits `AudioEffect::SeekToMs` if a deferred initial seek (`from_ayah > 1` on an
    /// uncached surah, `MAJOR-4`) was pending.
    pub fn set_repeat_studio_timings_with_seek(
        &mut self,
        numbering: Arc<TimingNumbering>,
        now_ms: Option<u64>,
    ) -> UnifiedAudioTransition {
        let source = self.repeat_studio.source();
        match self
            .repeat_studio
            .attach_numbering_with_seek(numbering, now_ms)
        {
            RepeatStudioAction::SeekToMs { position_ms, .. } => {
                let effects: Vec<UnifiedAudioEffect> = self
                    .coordinator
                    .seek_source(source, position_ms)
                    .into_iter()
                    .map(UnifiedAudioEffect::Coordinator)
                    .collect();
                self.build_transition(effects)
            }
            RepeatStudioAction::None | RepeatStudioAction::CompleteAndPause => {
                self.build_snapshot(Vec::new(), Vec::new())
            }
        }
    }

    /// Stops the Rust-owned Main/Queue Verse A-B Repeat Studio and clears `RepeatMode::AyahRange`.
    pub fn stop_repeat_studio(&mut self) -> UnifiedAudioTransition {
        let source = self.repeat_studio.source();
        self.repeat_studio.stop();
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .clear_repeat_mode_if_ayah_range(source)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Clear cache: puts the `Main` player's speed and repeat mode back to their defaults and
    /// cancels the sleep timer, whether or not a source is active.
    pub fn reset_playback_settings(&mut self) -> UnifiedAudioTransition {
        if self.repeat_studio.source() == AudioSourceKind::Main {
            self.end_repeat_studio();
        }
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .reset_playback_settings()
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Stops the Repeat Studio and takes its verse range off the queue it repeated, on behalf of
    /// a command that ends it and publishes its own state.
    fn end_repeat_studio(&mut self) {
        if !self.repeat_studio.is_active() {
            return;
        }
        let source = self.repeat_studio.source();
        self.repeat_studio.stop();
        // The lock screen does not show the repeat mode.
        let _ = self.coordinator.clear_repeat_mode_if_ayah_range(source);
    }

    /// Whether the Mushaf player, rather than a coordinator queue, is what is heard. A paused
    /// session stays active while another source owns the channel.
    fn mushaf_owns_channel(&self) -> bool {
        self.active_channel == AudioChannel::Mushaf && self.mushaf_player.is_active()
    }

    /// Returns the currently authoritative exclusive audio channel.
    pub const fn active_channel(&self) -> AudioChannel {
        self.active_channel
    }

    /// Returns `true` when exclusive Tilawa microphone capture is active.
    pub const fn is_mic_active(&self) -> bool {
        self.mic_active
    }

    /// Returns the active OS audio session mode.
    pub const fn session_mode(&self) -> AudioSessionMode {
        self.session_mode
    }

    /// Immutable access to the underlying [`AudioCoordinator`].
    pub const fn coordinator(&self) -> &AudioCoordinator {
        &self.coordinator
    }

    /// Immutable access to the underlying [`MushafPlaybackController`].
    pub const fn mushaf_player(&self) -> &MushafPlaybackController {
        &self.mushaf_player
    }

    /// Immutable access to the 7-track [`AmbientMixerState`].
    pub const fn ambient_mixer(&self) -> &AmbientMixerState {
        &self.ambient
    }

    /// Immutable access to active Word Study playback state, if any.
    pub const fn word_state(&self) -> Option<&WordPlaybackState> {
        self.word.as_ref()
    }

    /// Projects current playback state across all unified channels.
    pub fn playback_state(&self) -> PlaybackState {
        if self.active_channel == AudioChannel::Mushaf && self.mushaf_player.is_active() {
            let status = if self.mushaf_player.is_paused() {
                PlaybackStatus::Paused
            } else if self.mushaf_player.is_buffering() {
                PlaybackStatus::Buffering
            } else if self.mushaf_player.snapshot().has_timestamps {
                PlaybackStatus::Playing
            } else {
                PlaybackStatus::Loading
            };
            return PlaybackState {
                active_source: Some(AudioSourceKind::Mushaf),
                status,
                current_track: None,
                position_ms: self.mushaf_player.position_ms(),
                duration_ms: self.mushaf_player.duration_ms(),
                playback_rate: self.mushaf_player.rate(),
                repeat_mode: bayaan_models::RepeatMode::Off,
                queue_index: 0,
                queue_len: 1,
                error_message: None,
            };
        }
        self.coordinator.playback_state()
    }

    /// Computes authoritative lock-screen metadata across all channels.
    ///
    /// Returns `None` during `Idle`, `Word`, and `MicActive` (ephemeral word clips and
    /// microphone capture never hijack lock-screen playback controls).
    pub fn lock_screen_metadata(&self) -> Option<LockScreenMetadata> {
        match self.active_channel {
            AudioChannel::Idle | AudioChannel::Word | AudioChannel::MicActive => None,
            AudioChannel::Mushaf => {
                if self.mushaf_player.is_active() {
                    let reciter = self.mushaf_player.reciter_name();
                    let artist = if reciter.trim().is_empty() {
                        "Quran".to_owned()
                    } else {
                        reciter.to_owned()
                    };
                    let caps = self.remote_capabilities();
                    Some(LockScreenMetadata {
                        source: AudioSourceKind::Mushaf,
                        title: self.mushaf_player.lock_screen_title(),
                        artist,
                        album: String::new(),
                        artwork_url: None,
                        duration_ms: self.mushaf_player.duration_ms(),
                        position_ms: self.mushaf_player.position_ms(),
                        is_playing: self.mushaf_player.is_running(),
                        playback_rate: self.mushaf_player.rate(),
                        can_skip_next: caps.can_next,
                        can_skip_previous: caps.can_previous,
                    })
                } else {
                    self.coordinator.lock_screen_metadata()
                }
            }
            AudioChannel::Main | AudioChannel::Adhkar => self.coordinator.lock_screen_metadata(),
        }
    }

    /// Computes authoritative OS remote transport capabilities.
    pub fn remote_capabilities(&self) -> RemoteCapabilities {
        match self.active_channel {
            AudioChannel::Idle | AudioChannel::Word | AudioChannel::MicActive => {
                RemoteCapabilities::default()
            }
            AudioChannel::Mushaf if self.mushaf_player.is_active() => {
                let tracking_enabled = self.mushaf_player.numbering_mode()
                    != TimingNumberingMode::Disabled
                    && !self.mushaf_player.is_loading();
                RemoteCapabilities {
                    can_play: self.mushaf_player.is_paused(),
                    can_pause: !self.mushaf_player.is_paused(),
                    can_next: tracking_enabled,
                    can_previous: tracking_enabled,
                    can_seek: false,
                    can_stop: true,
                }
            }
            AudioChannel::Main | AudioChannel::Mushaf | AudioChannel::Adhkar => {
                self.coordinator.remote_capabilities()
            }
        }
    }

    /// Captures a read-only [`UnifiedAudioTransition`] snapshot with zero effects (preserves `transition_seq`).
    pub fn snapshot(&self) -> UnifiedAudioTransition {
        self.build_snapshot(Vec::new(), Vec::new())
    }

    // ── Exclusive Tilawa Mic Arbitration ─────────────────────────────────────

    /// Enters or exits exclusive Tilawa / Hifz microphone capture.
    ///
    /// - `active == true`: Atomically pauses any active `Main`, `Mushaf`, or `Adhkar` playback,
    ///   stops any `Word` clip, pauses audible `Ambient` overlay tracks, switches
    ///   `active_channel` to [`AudioChannel::MicActive`], and emits
    ///   `ConfigureAudioSession { mode: AudioSessionMode::MicCapture }`.
    /// - `active == false`: Leaves `MicActive` for the channel that still holds paused audio
    ///   (or [`AudioChannel::Idle`]) without auto-resuming it, and restores
    ///   `ConfigureAudioSession { mode: AudioSessionMode::Playback }`.
    pub fn set_mic_active(&mut self, active: bool) -> UnifiedAudioTransition {
        if active == self.mic_active {
            return self.build_snapshot(Vec::new(), Vec::new());
        }

        let mut effects = Vec::new();
        if active {
            self.pause_coordinator_if_running(&mut effects);
            self.pause_mushaf_player_if_running(&mut effects);
            self.stop_word_if_playing(&mut effects);

            if self.ambient.any_playing() {
                for track in &mut self.ambient.tracks {
                    track.playing = false;
                }
                self.ambient.paused_for_mic = true;
                effects.push(UnifiedAudioEffect::PauseAllAmbient);
            }

            self.mic_active = true;
            self.active_channel = AudioChannel::MicActive;
            self.set_session_mode(AudioSessionMode::MicCapture, &mut effects);
            effects.push(UnifiedAudioEffect::Coordinator(
                AudioEffect::ClearLockScreen,
            ));
        } else {
            self.mic_active = false;
            self.ambient.paused_for_mic = false;
            self.set_session_mode(AudioSessionMode::Playback, &mut effects);
            if self.active_channel == AudioChannel::MicActive {
                self.return_to_paused_owner(&mut effects);
            }
        }

        self.build_transition(effects)
    }

    // ── Coordinator (Main / Adhkar / Queue) Dispatch ─────────────────────────

    /// Dispatches a [`PlayerCommand`] atomically across the unified state machine.
    pub fn dispatch_command(&mut self, command: PlayerCommand) -> UnifiedAudioTransition {
        self.dispatch_command_with_lookup(command, |_, _| None)
    }

    /// Dispatches a [`PlayerCommand`] with an offline local timestamp lookup callback in case
    /// `Mushaf` owns the active channel and receives `SkipNext`/`SkipPrevious`.
    pub fn dispatch_command_with_lookup<F>(
        &mut self,
        command: PlayerCommand,
        local_lookup: F,
    ) -> UnifiedAudioTransition
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        // Route remote transport buttons to `mushaf_player` when it owns the active channel. Play
        // also reaches a session paused for a word clip or the microphone.
        let plays_interrupted_mushaf = self.coordinator.has_external_owner()
            && matches!(
                command,
                PlayerCommand::Play | PlayerCommand::TogglePlayPause
            );
        if (self.active_channel == AudioChannel::Mushaf || plays_interrupted_mushaf)
            && self.mushaf_player.is_active()
        {
            match command {
                PlayerCommand::Play => return self.mushaf_resume(),
                PlayerCommand::Pause => return self.mushaf_pause(),
                PlayerCommand::TogglePlayPause => {
                    return if self.mushaf_player.is_paused() {
                        self.mushaf_resume()
                    } else {
                        self.mushaf_pause()
                    };
                }
                PlayerCommand::Stop => return self.mushaf_stop(),
                PlayerCommand::SkipNext => return self.mushaf_next_verse_with_lookup(local_lookup),
                PlayerCommand::SkipPrevious => {
                    return self.mushaf_previous_verse_with_lookup(local_lookup);
                }
                PlayerCommand::SetRate { rate } => return self.mushaf_set_rate(rate),
                _ => {}
            }
        }

        let mut effects = Vec::new();
        let will_claim_playback = self.command_starts_playback(&command);
        let target_is_non_mushaf = !matches!(
            command,
            PlayerCommand::LoadQueue {
                source: AudioSourceKind::Mushaf | AudioSourceKind::Ambient,
                ..
            } | PlayerCommand::ActivateSource {
                source: AudioSourceKind::Mushaf | AudioSourceKind::Ambient,
            }
        );

        if will_claim_playback {
            self.stop_mic_for_playback(&mut effects);
            self.stop_word_if_playing(&mut effects);
            if target_is_non_mushaf {
                self.pause_mushaf_player_for_handover(&mut effects);
                self.pending_mushaf_restore = None;
            }
            self.set_session_mode(AudioSessionMode::Playback, &mut effects);
        }

        let was_adhkar_stop = matches!(
            command,
            PlayerCommand::Stop
                | PlayerCommand::ReleaseSource {
                    source: AudioSourceKind::Adhkar
                }
        ) && self.active_channel == AudioChannel::Adhkar;
        let was_mushaf_queue_stop = matches!(
            command,
            PlayerCommand::Stop
                | PlayerCommand::ReleaseSource {
                    source: AudioSourceKind::Mushaf
                }
        ) && self.active_channel == AudioChannel::Mushaf;

        let track_before = if self.repeat_studio.is_active() {
            self.coordinator
                .queue_for(self.repeat_studio.source())
                .and_then(|(q, _)| q.current_track().map(|t| t.id.clone()))
        } else {
            None
        };
        let repeat_studio_cmd_action = match &command {
            PlayerCommand::LoadQueue { source, .. }
                if self.repeat_studio.is_active() && *source == self.repeat_studio.source() =>
            {
                Some(0u8) // stop
            }
            PlayerCommand::Stop => Some(0),
            PlayerCommand::ReleaseSource { source }
                if self.repeat_studio.is_active() && *source == self.repeat_studio.source() =>
            {
                Some(0)
            }
            PlayerCommand::SetRepeatMode { mode }
                if self.repeat_studio.is_active() && *mode != RepeatMode::AyahRange =>
            {
                Some(0)
            }
            PlayerCommand::SeekTo { position_ms } if self.repeat_studio.is_active() => {
                self.repeat_studio.on_manual_seek(*position_ms);
                None
            }
            PlayerCommand::SkipNext | PlayerCommand::SkipPrevious
                if self.repeat_studio.is_active() =>
            {
                Some(1) // stop if track changed, else on_manual_seek(0)
            }
            PlayerCommand::Play | PlayerCommand::TogglePlayPause
                if self.repeat_studio.is_active() =>
            {
                Some(2) // stop if track changed (Play on a finished track moves the queue)
            }
            _ => None,
        };
        if repeat_studio_cmd_action == Some(0) {
            self.end_repeat_studio();
        }

        let coord_effects = self.coordinator.handle_remote_command(command);
        effects.extend(
            coord_effects
                .into_iter()
                .map(UnifiedAudioEffect::Coordinator),
        );

        if matches!(repeat_studio_cmd_action, Some(1 | 2)) && self.repeat_studio.is_active() {
            let track_after = self
                .coordinator
                .queue_for(self.repeat_studio.source())
                .and_then(|(q, _)| q.current_track().map(|t| t.id.clone()));
            if track_after != track_before {
                self.end_repeat_studio();
            } else if repeat_studio_cmd_action == Some(1) {
                self.repeat_studio.on_manual_seek(0);
            }
        }

        self.sync_active_channel_from_coordinator(will_claim_playback);

        if was_adhkar_stop || was_mushaf_queue_stop {
            self.restore_main_if_idle(&mut effects);
        }

        let mut notices = Vec::new();
        self.observe_main_track_rewayah(&mut notices);
        self.build_transition_with_notices(effects, notices)
    }

    /// Convenience helper loading a track queue onto `source`.
    pub fn load_queue(
        &mut self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
        start_index: u32,
        auto_play: bool,
    ) -> UnifiedAudioTransition {
        self.dispatch_command(PlayerCommand::LoadQueue {
            source,
            tracks,
            start_index,
            auto_play,
        })
    }

    /// Starts a structured Hisnul Muslim Adhkar playback session atomically.
    pub fn start_adhkar_session(
        &mut self,
        category_id: impl Into<String>,
        category_title: impl Into<String>,
        items: Vec<AdhkarItemSpec>,
        start_index: usize,
        auto_play: bool,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let mut effects = Vec::new();
        if auto_play {
            self.stop_mic_for_playback(&mut effects);
            self.stop_word_if_playing(&mut effects);
            self.pause_mushaf_player_for_handover(&mut effects);
            self.pending_mushaf_restore = None;
            self.set_session_mode(AudioSessionMode::Playback, &mut effects);
        }

        let coord_effects = self.coordinator.start_adhkar_session(
            category_id,
            category_title,
            items,
            start_index,
            auto_play,
        )?;
        effects.extend(
            coord_effects
                .into_iter()
                .map(UnifiedAudioEffect::Coordinator),
        );

        if (auto_play || self.active_channel == AudioChannel::Idle)
            && self.coordinator.active_source() == Some(AudioSourceKind::Adhkar)
        {
            self.active_channel = AudioChannel::Adhkar;
        }
        Ok(self.build_transition(effects))
    }

    /// Syncs current playback position (ms) into the coordinator or active Mushaf controller
    /// (preserves `transition_seq` without emitting observer spam).
    pub fn sync_position_ms(
        &mut self,
        source: AudioSourceKind,
        position_ms: u64,
    ) -> UnifiedAudioTransition {
        self.sync_position_ms_at(source, position_ms, None, true)
    }

    /// Syncs current playback position (ms) with explicit clock timestamp and seek-settle control,
    /// evaluating Rust-owned [`RepeatStudioController`] when active on `source` (`MAJOR-3`).
    pub fn sync_position_ms_at(
        &mut self,
        source: AudioSourceKind,
        position_ms: u64,
        now_ms: Option<u64>,
        enforce_seek_settle: bool,
    ) -> UnifiedAudioTransition {
        if source == AudioSourceKind::Mushaf && self.mushaf_player.is_active() {
            self.mushaf_player.set_position_ms(position_ms);
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let mut effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .on_position_update(source, position_ms)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();

        if self.repeat_studio.is_active()
            && !self.mushaf_owns_channel()
            && !self.coordinator.ignores_position(source)
        {
            match self
                .repeat_studio
                .tick(source, position_ms, now_ms, enforce_seek_settle)
            {
                RepeatStudioAction::None => {}
                RepeatStudioAction::SeekToMs { position_ms, .. } => {
                    effects.extend(
                        self.coordinator
                            .seek_source(source, position_ms)
                            .into_iter()
                            .map(UnifiedAudioEffect::Coordinator),
                    );
                }
                RepeatStudioAction::CompleteAndPause => {
                    // Primary pause transition (`PlaybackStatus::Paused`, matching `PlayerCommand::Pause`):
                    // do NOT unconditionally emit `PauseAllAmbient` so native ambient sync honors
                    // `ambientMixer.pauseWithMain` (`MINOR-2`).
                    effects.extend(
                        self.coordinator
                            .complete_repeat_studio_and_pause(source)
                            .into_iter()
                            .map(UnifiedAudioEffect::Coordinator),
                    );
                }
            }
        }

        self.build_snapshot(effects, Vec::new())
    }

    /// Notifies the coordinator (or active Mushaf controller) that `source` finished loading and is ready/playing.
    pub fn on_track_ready(
        &mut self,
        source: AudioSourceKind,
        duration_ms: u64,
    ) -> UnifiedAudioTransition {
        if source == AudioSourceKind::Mushaf && self.mushaf_player.is_active() {
            self.mushaf_player.set_duration_ms(duration_ms);
            self.mushaf_player.set_buffering(false);
            let mut effects = Vec::new();
            self.push_mushaf_lock_screen_if_active(&mut effects);
            return self.build_transition(effects);
        }
        let coord_effects = self.coordinator.on_track_ready(source, duration_ms);
        let effects = coord_effects
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Notifies the unified state machine of native buffering transitions on `source`.
    ///
    /// Returns an unchanged snapshot (`transition_seq` preserved) when buffering status did not change.
    pub fn on_buffering(
        &mut self,
        source: AudioSourceKind,
        buffering: bool,
    ) -> UnifiedAudioTransition {
        if source == AudioSourceKind::Mushaf && self.mushaf_player.is_active() {
            if !self.mushaf_player.set_buffering(buffering) {
                return self.build_snapshot(Vec::new(), Vec::new());
            }
            let mut effects = Vec::new();
            self.push_mushaf_lock_screen_if_active(&mut effects);
            return self.build_transition(effects);
        }
        let before = self.coordinator.playback_state().status;
        let coord_effects = self.coordinator.on_buffering(source, buffering);
        let after = self.coordinator.playback_state().status;
        if before == after && coord_effects.is_empty() {
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let effects = coord_effects
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Records an unexpected external OS pause (headphones unplugged, call, another app) on `source`
    /// without emitting a redundant imperative `Pause` effect (`audio_contract_reference.json:157`).
    pub fn on_external_pause(&mut self, source: AudioSourceKind) -> UnifiedAudioTransition {
        if source == AudioSourceKind::Mushaf && self.mushaf_player.is_active() {
            let mfx = self.mushaf_player.on_external_pause();
            if mfx.is_empty() {
                return self.build_snapshot(Vec::new(), Vec::new());
            }
            let mut effects: Vec<UnifiedAudioEffect> = mfx
                .into_iter()
                .map(UnifiedAudioEffect::MushafPlayer)
                .collect();
            self.push_mushaf_lock_screen_if_active(&mut effects);
            return self.build_transition(effects);
        }
        let before = self.coordinator.playback_state().status;
        let coord_effects = self.coordinator.on_external_pause(source);
        let after = self.coordinator.playback_state().status;
        if before == after && coord_effects.is_empty() {
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let effects = coord_effects
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Notifies the coordinator that the active track on `source` ended naturally.
    pub fn on_track_ended(&mut self, source: AudioSourceKind) -> UnifiedAudioTransition {
        self.on_track_ended_at(source, None)
    }

    /// Notifies the coordinator that the active track on `source` ended naturally, evaluating
    /// `SleepTimer::EndOfSurah` and Rust-owned [`RepeatStudioController`] EOF loops cleanly.
    pub fn on_track_ended_at(
        &mut self,
        source: AudioSourceKind,
        now_ms: Option<u64>,
    ) -> UnifiedAudioTransition {
        if self.repeat_studio.is_active()
            && self.repeat_studio.source() == source
            && !self.mushaf_owns_channel()
        {
            if self.coordinator.consume_end_of_surah_sleep_timer() {
                self.repeat_studio.stop();
                let mut effects: Vec<UnifiedAudioEffect> = self
                    .coordinator
                    .complete_repeat_studio_at_track_end(source)
                    .into_iter()
                    .map(UnifiedAudioEffect::Coordinator)
                    .collect();
                if self.ambient.any_playing() {
                    self.pause_all_ambient_tracks(&mut effects);
                }
                return self.build_transition(effects);
            }
            match self.repeat_studio.on_track_ended(source, now_ms) {
                RepeatStudioAction::SeekToMs { position_ms, .. } => {
                    let effects: Vec<UnifiedAudioEffect> = self
                        .coordinator
                        .seek_and_resume_source(source, position_ms)
                        .into_iter()
                        .map(UnifiedAudioEffect::Coordinator)
                        .collect();
                    return self.build_transition(effects);
                }
                RepeatStudioAction::CompleteAndPause => {
                    // Leave ambient to the native sync, which fades it out on `Ended`.
                    let effects: Vec<UnifiedAudioEffect> = self
                        .coordinator
                        .complete_repeat_studio_at_track_end(source)
                        .into_iter()
                        .map(UnifiedAudioEffect::Coordinator)
                        .collect();
                    return self.build_transition(effects);
                }
                RepeatStudioAction::None => {}
            }
        }

        let coord_effects = self.coordinator.on_track_ended(source);
        let mut effects: Vec<UnifiedAudioEffect> = coord_effects
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.sync_active_channel_from_coordinator(false);

        // Per `ExpoAudioProvider.tsx:646-700`, when Main reaches Ended (end of queue or sleep timer),
        // pause active ambient overlay tracks so nature sounds don't loop forever over silence.
        if source == AudioSourceKind::Main
            && matches!(
                self.coordinator.playback_state().status,
                PlaybackStatus::Ended | PlaybackStatus::Paused
            )
            && self.ambient.any_playing()
        {
            self.pause_all_ambient_tracks(&mut effects);
        }

        let mut notices = Vec::new();
        self.observe_main_track_rewayah(&mut notices);
        self.build_transition_with_notices(effects, notices)
    }

    /// Notifies the coordinator that `source` failed to load.
    pub fn on_load_failed(
        &mut self,
        source: AudioSourceKind,
        error_message: String,
    ) -> UnifiedAudioTransition {
        let silent = self.coordinator.failure_is_silent(source);
        let coord_effects = self
            .coordinator
            .on_load_failed(source, error_message.clone());
        let mut effects: Vec<UnifiedAudioEffect> = coord_effects
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.sync_active_channel_from_coordinator(false);
        if source == AudioSourceKind::Mushaf {
            self.restore_main_if_idle(&mut effects);
        }
        let notices = if source != AudioSourceKind::Ambient && !silent {
            vec![playback_failure_notice(&error_message)]
        } else {
            Vec::new()
        };
        self.build_transition_with_notices(effects, notices)
    }

    // ── Queue Management, Shuffle, Repeat, CarPlay & Rewayah Notices ─────────

    /// Inserts `track` immediately after the currently active track on `source`.
    pub fn queue_play_next(
        &mut self,
        source: AudioSourceKind,
        track: AudioTrack,
    ) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_play_next(source, track)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.sync_active_channel_from_coordinator(false);
        let mut notices = Vec::new();
        self.observe_main_track_rewayah(&mut notices);
        self.build_transition_with_notices(effects, notices)
    }

    /// Appends `tracks` to `source`'s queue.
    pub fn queue_add(
        &mut self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
    ) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_add(source, tracks)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.sync_active_channel_from_coordinator(false);
        let mut notices = Vec::new();
        self.observe_main_track_rewayah(&mut notices);
        self.build_transition_with_notices(effects, notices)
    }

    /// Removes the track at `index` from `source`'s queue.
    pub fn queue_remove(
        &mut self,
        source: AudioSourceKind,
        index: usize,
    ) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_remove(source, index)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.sync_active_channel_from_coordinator(false);
        let mut notices = Vec::new();
        self.observe_main_track_rewayah(&mut notices);
        self.build_transition_with_notices(effects, notices)
    }

    /// Reorders item `from` to `to` in `source`'s queue while keeping the active track pinned.
    pub fn queue_reorder(
        &mut self,
        source: AudioSourceKind,
        from: usize,
        to: usize,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_reorder(source, from, to)?
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        Ok(self.build_transition(effects))
    }

    /// Jumps directly to `index` in `source`'s queue.
    pub fn queue_jump_to(
        &mut self,
        source: AudioSourceKind,
        index: usize,
        auto_play: bool,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let mut effects = Vec::new();
        if auto_play && source != AudioSourceKind::Ambient {
            self.stop_mic_for_playback(&mut effects);
            self.stop_word_if_playing(&mut effects);
            if source != AudioSourceKind::Mushaf {
                self.pause_mushaf_player_for_handover(&mut effects);
                self.pending_mushaf_restore = None;
            }
            self.set_session_mode(AudioSessionMode::Playback, &mut effects);
        }
        let coord_fx = self.coordinator.queue_jump_to(source, index, auto_play)?;
        if self.repeat_studio.source() == source {
            self.end_repeat_studio();
        }
        effects.extend(coord_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
        self.sync_active_channel_from_coordinator(auto_play);
        let mut notices = Vec::new();
        self.observe_main_track_rewayah(&mut notices);
        Ok(self.build_transition_with_notices(effects, notices))
    }

    /// Clears `source`'s queue cleanly without disturbing other active channels (`#503`).
    pub fn queue_clear(&mut self, source: AudioSourceKind) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_clear(source)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        if self.repeat_studio.source() == source {
            self.end_repeat_studio();
        }
        if source == AudioSourceKind::Main {
            self.last_announced_rewayah_key = None;
        }
        self.sync_active_channel_from_coordinator(false);
        self.build_transition(effects)
    }

    /// Removes all upcoming tracks strictly after the currently active track ("Clear Up Next").
    pub fn queue_clear_up_next(&mut self, source: AudioSourceKind) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_clear_up_next(source)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Deterministically shuffles `source`'s queue keeping the current track at index `0`.
    pub fn queue_shuffle(&mut self, source: AudioSourceKind, seed: u64) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_shuffle(source, seed)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Restores the pre-shuffle track order on `source`.
    pub fn queue_unshuffle(&mut self, source: AudioSourceKind) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_unshuffle(source)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// One-shot Fisher-Yates shuffle of upcoming tracks (`current_index + 1..`), keeping
    /// `0..=current_index` untouched (`playerStore.ts::shuffleUpNext`).
    pub fn queue_shuffle_up_next(
        &mut self,
        source: AudioSourceKind,
        seed: u64,
    ) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_shuffle_up_next(source, seed)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Cycles repeat mode (`Off -> All -> One -> Off`).
    pub fn cycle_repeat_mode(&mut self) -> UnifiedAudioTransition {
        if self.repeat_studio.is_active() {
            self.repeat_studio.stop();
        }
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .cycle_repeat_mode()
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Configures a Hifz verse A-B repeat range on `source`.
    pub fn set_verse_repeat_range(
        &mut self,
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remaining_repeats: u32,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .set_verse_repeat_range(source, start, end, remaining_repeats)?
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        Ok(self.build_transition(effects))
    }

    /// Toggles CarPlay / car mode (`LockScreenService.setCarMode`).
    pub fn set_car_mode(&mut self, enabled: bool) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .set_car_mode(enabled)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Sets the CarPlay Now Playing ayah label for the Main player (`LockScreenService.setCarAyahLabel`).
    pub fn set_car_ayah_label(&mut self, label: Option<String>) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .set_car_ayah_label(label)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Routes iOS CarPlay Next/Previous to Mushaf verse stepping while Mushaf holds lock screen
    /// (`LockScreenService.skipMushafVerseIfHeld`). Returns `None` when Mushaf does not hold it.
    pub fn skip_mushaf_verse_if_held<F>(
        &mut self,
        forward: bool,
        local_lookup: F,
    ) -> Option<UnifiedAudioTransition>
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if self.active_channel != AudioChannel::Mushaf || !self.mushaf_player.is_active() {
            return None;
        }
        let transition = if forward {
            self.mushaf_next_verse_with_lookup(local_lookup)
        } else {
            self.mushaf_previous_verse_with_lookup(local_lookup)
        };
        Some(transition)
    }

    /// Emits a startup saved-rewayah fallback notice (`rewayahFallbackNotice.ts`) for Swift UI.
    pub fn report_saved_rewayah_fallback(
        &mut self,
        from_rewayah: RewayahId,
    ) -> UnifiedAudioTransition {
        let label = CanonicalRewayah::from_rewayah_id(from_rewayah).short_label_en();
        let notice = AudioNotice {
            kind: AudioNoticeKind::SavedRewayahFallback,
            preset: AudioNoticePreset::Error,
            title: format!("Couldn't load {label}"),
            message: Some("Showing Hafs instead.".to_owned()),
            rewayah: Some(from_rewayah),
            surah: None,
            dedupe_key: format!("saved-fallback|{}", from_rewayah.canonical_slug()),
        };
        self.build_transition_with_notices(Vec::new(), vec![notice])
    }

    // ── Mushaf Ayah-by-Ayah / Follow-Along Channel ───────────────────────────

    /// Starts Mushaf ayah-by-ayah playback atomically, consulting `local_lookup(rewayat_id, surah)`
    /// BEFORE falling back to CDN `FetchTimestamps`.
    ///
    /// Atomically stops any active mic session, stops any Word clip, and pauses `Main`/`Adhkar`.
    pub fn mushaf_start_with_lookup<F>(
        &mut self,
        config: MushafPlaybackConfig,
        mut local_lookup: F,
    ) -> UnifiedAudioTransition
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        let surah = config.surah.clamp(1, 114);
        let preloaded = local_lookup(&config.rewayat_id, surah);
        self.mushaf_start(config, preloaded)
    }

    /// Starts Mushaf ayah-by-ayah playback with optional preloaded local timings.
    pub fn mushaf_start(
        &mut self,
        config: MushafPlaybackConfig,
        preloaded_timings: Option<SurahTimings>,
    ) -> UnifiedAudioTransition {
        let mut effects = Vec::new();
        let prior_owner = match self.active_channel {
            AudioChannel::Main => Some(AudioSourceKind::Main),
            AudioChannel::Adhkar => Some(AudioSourceKind::Adhkar),
            _ => self.coordinator.active_source(),
        };

        self.stop_mic_for_playback(&mut effects);
        self.stop_word_if_playing(&mut effects);
        self.end_repeat_studio();
        // #503 Invariant 1: pause prior owner directly WITHOUT flashing outgoing lock-screen metadata
        // (and NEVER flashing Main during Adhkar -> Mushaf takeover).
        self.pause_coordinator_silently_for_handover(&mut effects);
        self.coordinator
            .relinquish_active_source_for_external_owner();
        self.set_session_mode(AudioSessionMode::Playback, &mut effects);

        let mushaf_effects = self.mushaf_player.start(config, preloaded_timings);
        effects.extend(
            mushaf_effects
                .into_iter()
                .map(UnifiedAudioEffect::MushafPlayer),
        );

        let mut notices = Vec::new();
        if self.mushaf_player.is_active() {
            self.active_channel = AudioChannel::Mushaf;
            self.pending_mushaf_restore = if self.mushaf_player.is_loading() {
                prior_owner
            } else {
                None
            };
            self.push_mushaf_lock_screen_if_active(&mut effects);
            self.maybe_push_untracked_mushaf_notice(&mut notices);
        } else {
            self.pending_mushaf_restore = None;
            self.restore_after_mushaf_ended(prior_owner, &mut effects);
        }
        self.build_transition_with_notices(effects, notices)
    }

    /// Feeds CDN or locally loaded ayah timings into the active Mushaf session.
    pub fn mushaf_provide_timestamps(
        &mut self,
        rewayat_id: &str,
        surah: u16,
        timings: SurahTimings,
    ) -> UnifiedAudioTransition {
        // #503 Invariant 2: if another channel took ownership while Mushaf was loading, do not
        // load over it. The session stays paused and loading, and resuming asks for them again.
        if self.active_channel != AudioChannel::Mushaf {
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .provide_timestamps(rewayat_id, surah, timings)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();

        let mut notices = Vec::new();
        if !self.mushaf_player.is_active() {
            let restore = self.pending_mushaf_restore.take();
            self.restore_after_mushaf_ended(restore, &mut effects);
        } else {
            self.pending_mushaf_restore = None;
            self.push_mushaf_lock_screen_if_active(&mut effects);
            self.maybe_push_untracked_mushaf_notice(&mut notices);
        }
        self.build_transition_with_notices(effects, notices)
    }

    /// Completes a pending set-level timing vote for `rewayat_id` and activates any Mushaf
    /// surah that was awaiting the vote verdict (`MAJOR-1`).
    pub fn mushaf_complete_timing_vote(
        &mut self,
        rewayat_id: &str,
        set_class: TimingSetClass,
    ) -> UnifiedAudioTransition {
        if self.active_channel != AudioChannel::Mushaf {
            self.mushaf_player
                .set_timing_set_class(rewayat_id, Some(set_class));
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .complete_timing_vote(rewayat_id, set_class)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();

        let mut notices = Vec::new();
        if !self.mushaf_player.is_active() {
            let restore = self.pending_mushaf_restore.take();
            self.restore_after_mushaf_ended(restore, &mut effects);
        } else if !effects.is_empty() {
            self.pending_mushaf_restore = None;
            self.push_mushaf_lock_screen_if_active(&mut effects);
            self.maybe_push_untracked_mushaf_notice(&mut notices);
        }
        self.build_transition_with_notices(effects, notices)
    }

    /// Handles a native audio/timestamps load failure on the Mushaf channel (`#503` Invariant 5).
    ///
    /// Stops the failed Mushaf player cleanly and restores the prior owner (`Main` or `Adhkar`)
    /// in `Paused` state when available — or falls back to `Idle` + `ClearLockScreen`.
    pub fn mushaf_on_load_failed(&mut self, error_message: String) -> UnifiedAudioTransition {
        let owns_channel = self.active_channel == AudioChannel::Mushaf;
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .stop()
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        let restore = self.pending_mushaf_restore.take();
        if owns_channel {
            self.restore_after_mushaf_ended(restore, &mut effects);
        }
        let notices = vec![playback_failure_notice(&error_message)];
        self.build_transition_with_notices(effects, notices)
    }

    /// Updates verse and range repeat counts on the Mushaf A-B repeat studio (cleanly resetting
    /// play counters).
    pub fn mushaf_set_repeat_counts(
        &mut self,
        verse_repeat: u32,
        range_repeat: u32,
    ) -> UnifiedAudioTransition {
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .set_repeat_counts(verse_repeat, range_repeat)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        if !self.mushaf_player.is_active() && self.active_channel == AudioChannel::Mushaf {
            let restore = self.pending_mushaf_restore.take();
            self.restore_after_mushaf_ended(restore, &mut effects);
        }
        self.build_transition(effects)
    }

    /// Updates or clears the inclusive A-B verse range on the Mushaf player (cleanly resetting
    /// play counters).
    pub fn mushaf_set_range(
        &mut self,
        start: Option<MushafVerseEndpoint>,
        end: Option<MushafVerseEndpoint>,
    ) -> UnifiedAudioTransition {
        self.mushaf_player.set_range(start, end);
        self.build_transition(Vec::new())
    }

    /// Parses CDN timestamp JSON and feeds it into the active Mushaf session.
    pub fn mushaf_provide_timestamps_json(
        &mut self,
        rewayat_id: &str,
        surah: u16,
        json: &str,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let timings = parse_cdn_timestamps_json(json)?;
        Ok(self.mushaf_provide_timestamps(rewayat_id, surah, timings))
    }

    /// Advances the Mushaf follow-along tick, consulting `local_lookup` on cross-surah range loops.
    pub fn mushaf_tick_with_lookup<F>(
        &mut self,
        position_ms: u64,
        local_lookup: F,
    ) -> UnifiedAudioTransition
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if self.active_channel != AudioChannel::Mushaf {
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let prev_ayah = self.mushaf_player.current_ayah();
        let prev_surah = self.mushaf_player.current_surah();
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .tick_with_lookup(position_ms, local_lookup)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        if !self.mushaf_player.is_active() && self.active_channel == AudioChannel::Mushaf {
            let restore = self.pending_mushaf_restore.take();
            self.restore_after_mushaf_ended(restore, &mut effects);
        } else if self.mushaf_player.current_ayah() != prev_ayah
            || self.mushaf_player.current_surah() != prev_surah
        {
            self.push_mushaf_lock_screen_if_active(&mut effects);
        }
        let notices = self.untracked_notices_on_entry(prev_surah);
        if effects.is_empty() {
            self.build_snapshot(Vec::new(), Vec::new())
        } else {
            self.build_transition_with_notices(effects, notices)
        }
    }

    /// Advances Mushaf playback to the next verse, consulting `local_lookup` on surah boundaries.
    pub fn mushaf_next_verse_with_lookup<F>(&mut self, local_lookup: F) -> UnifiedAudioTransition
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        // #503 Invariant 2: a paused Mushaf that no longer owns the channel must never steal lock screen.
        if self.active_channel != AudioChannel::Mushaf {
            return self.build_transition(Vec::new());
        }
        let prev_surah = self.mushaf_player.current_surah();
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .next_verse_with_lookup(local_lookup)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        if !self.mushaf_player.is_active() && self.active_channel == AudioChannel::Mushaf {
            let restore = self.pending_mushaf_restore.take();
            self.restore_after_mushaf_ended(restore, &mut effects);
        } else {
            self.push_mushaf_lock_screen_if_active(&mut effects);
        }
        let notices = self.untracked_notices_on_entry(prev_surah);
        self.build_transition_with_notices(effects, notices)
    }

    /// Steps Mushaf playback to the previous verse, consulting `local_lookup` on surah boundaries.
    pub fn mushaf_previous_verse_with_lookup<F>(
        &mut self,
        local_lookup: F,
    ) -> UnifiedAudioTransition
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if self.active_channel != AudioChannel::Mushaf {
            return self.build_transition(Vec::new());
        }
        let prev_surah = self.mushaf_player.current_surah();
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .previous_verse_with_lookup(local_lookup)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        self.push_mushaf_lock_screen_if_active(&mut effects);
        let notices = self.untracked_notices_on_entry(prev_surah);
        self.build_transition_with_notices(effects, notices)
    }

    /// Handles natural end-of-surah in Mushaf playback, consulting `local_lookup` BEFORE CDN fallback.
    pub fn mushaf_on_surah_ended_with_lookup<F>(
        &mut self,
        local_lookup: F,
    ) -> UnifiedAudioTransition
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if self.active_channel != AudioChannel::Mushaf || !self.mushaf_player.is_active() {
            return self.build_transition(Vec::new());
        }

        // Check `SleepTimer::EndOfSurah` before repeating or advancing to the next surah!
        if self.coordinator.consume_end_of_surah_sleep_timer() {
            let mut effects: Vec<UnifiedAudioEffect> = self
                .mushaf_player
                .pause()
                .into_iter()
                .map(UnifiedAudioEffect::MushafPlayer)
                .collect();
            self.pause_all_ambient_tracks(&mut effects);
            self.push_mushaf_lock_screen_if_active(&mut effects);
            return self.build_transition(effects);
        }

        let prev_surah = self.mushaf_player.current_surah();
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .on_surah_ended_with_lookup(local_lookup)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        if !self.mushaf_player.is_active() && self.active_channel == AudioChannel::Mushaf {
            let restore = self.pending_mushaf_restore.take();
            self.restore_after_mushaf_ended(restore, &mut effects);
        } else {
            self.push_mushaf_lock_screen_if_active(&mut effects);
        }
        let notices = self.untracked_notices_on_entry(prev_surah);
        self.build_transition_with_notices(effects, notices)
    }

    /// Sets playback speed on the Mushaf player.
    pub fn mushaf_set_rate(&mut self, rate: f32) -> UnifiedAudioTransition {
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .set_rate(rate)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        self.push_mushaf_lock_screen_if_active(&mut effects);
        self.build_transition(effects)
    }

    /// Pauses the active Mushaf session.
    pub fn mushaf_pause(&mut self) -> UnifiedAudioTransition {
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .pause()
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        self.push_mushaf_lock_screen_if_active(&mut effects);
        self.build_transition(effects)
    }

    /// Resumes a paused Mushaf session, atomically pausing any competing playback or open mic.
    pub fn mushaf_resume(&mut self) -> UnifiedAudioTransition {
        if !self.mushaf_player.is_active() || !self.mushaf_player.is_paused() {
            return self.build_transition(Vec::new());
        }
        let mut effects = Vec::new();
        self.stop_mic_for_playback(&mut effects);
        self.stop_word_if_playing(&mut effects);
        self.pause_coordinator_silently_for_handover(&mut effects);
        self.coordinator
            .relinquish_active_source_for_external_owner();
        self.set_session_mode(AudioSessionMode::Playback, &mut effects);

        effects.extend(
            self.mushaf_player
                .resume()
                .into_iter()
                .map(UnifiedAudioEffect::MushafPlayer),
        );
        self.active_channel = AudioChannel::Mushaf;
        self.push_mushaf_lock_screen_if_active(&mut effects);
        self.build_transition(effects)
    }

    /// Stops and clears the Mushaf playback session.
    ///
    /// Enforces `LockScreenService.ts:617-629`: when Mushaf stops cleanly and Adhkar does NOT hold
    /// the lock screen, restores Main's paused lock-screen entry if Main has a loaded track;
    /// otherwise clears lock-screen controls cleanly.
    pub fn mushaf_stop(&mut self) -> UnifiedAudioTransition {
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .stop()
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        self.pending_mushaf_restore = None;
        if self.active_channel == AudioChannel::Mushaf {
            if self.coordinator.has_main_track()
                && self.coordinator.active_source() != Some(AudioSourceKind::Adhkar)
            {
                let restore_fx = self.coordinator.restore_main_paused_lock_screen();
                effects.extend(restore_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
                self.active_channel = AudioChannel::Main;
            } else {
                self.active_channel = AudioChannel::Idle;
                effects.push(UnifiedAudioEffect::Coordinator(
                    AudioEffect::ClearLockScreen,
                ));
            }
        }
        self.build_transition(effects)
    }

    // ── Word Study Ephemeral Channel ─────────────────────────────────────────

    /// Plays a single Word Study pronunciation clip.
    ///
    /// Atomically stops any active Tilawa mic session and pauses `Main`, `Mushaf`, and `Adhkar`
    /// (matching `origin/develop` `AudioCoordinator.wordWillPlay`). Ephemeral word clips never
    /// hijack lock-screen ownership and never auto-resume prior audio when they end.
    pub fn play_word(
        &mut self,
        verse_key: VerseKey,
        position: u16,
        url_override: Option<String>,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let url = match url_override {
            Some(u) if !u.trim().is_empty() => {
                verse_key.validate()?;
                if position == 0 {
                    return Err(BayaanError::InvalidArgument {
                        message: "word position must be >= 1".to_owned(),
                    });
                }
                u
            }
            _ => build_hafs_word_audio_url(verse_key, position)?,
        };

        let mut effects = Vec::new();
        self.stop_mic_for_playback(&mut effects);
        self.pause_coordinator_if_running(&mut effects);
        self.pause_mushaf_player_if_running(&mut effects);
        if self.mushaf_owns_channel() {
            self.push_lock_screen_update(&mut effects);
        }
        self.set_session_mode(AudioSessionMode::Playback, &mut effects);

        self.word = Some(WordPlaybackState {
            verse_key,
            position,
            url: url.clone(),
            is_playing: true,
        });
        self.active_channel = AudioChannel::Word;
        effects.push(UnifiedAudioEffect::PlayWord {
            verse_key,
            position,
            url,
        });
        Ok(self.build_transition(effects))
    }

    /// Marks the active Word Study clip as finished (does not resume previously paused audio).
    pub fn on_word_ended(&mut self) -> UnifiedAudioTransition {
        self.word = None;
        let mut effects = Vec::new();
        if self.active_channel == AudioChannel::Word {
            self.return_to_paused_owner(&mut effects);
        }
        self.build_transition(effects)
    }

    /// Explicitly stops any active Word Study clip.
    pub fn stop_word(&mut self) -> UnifiedAudioTransition {
        let mut effects = Vec::new();
        self.stop_word_if_playing(&mut effects);
        if self.active_channel == AudioChannel::Word {
            self.return_to_paused_owner(&mut effects);
        }
        self.build_transition(effects)
    }

    // ── 7-Track Concurrent Ambient Overlay ───────────────────────────────────

    /// Enables, disables, or adjusts the volume of one of the 7 ambient overlay tracks.
    ///
    /// Invariants:
    /// - NEVER modifies `active_channel`
    /// - NEVER pauses `Main`, `Mushaf`, or `Adhkar`
    /// - NEVER emits `UpdateLockScreen` or `ClearLockScreen`
    /// - While `MicActive` is true, persists preference cleanly without starting audio into the mic
    pub fn set_ambient(
        &mut self,
        sound_id: AmbientSoundId,
        volume: f32,
        enabled: bool,
    ) -> UnifiedAudioTransition {
        let clamped = clamp_unit_volume(volume);
        let idx = sound_id.index();
        self.ambient.tracks[idx].volume = clamped;
        self.ambient.tracks[idx].enabled = enabled;

        let mut effects = Vec::new();
        if self.mic_active {
            // Never start ambient audio into an open Tilawa microphone.
            self.ambient.tracks[idx].playing = false;
            if enabled {
                self.ambient.paused_for_mic = true;
            }
        } else {
            self.ambient.tracks[idx].playing = enabled;
            // A preview may be the first sound of the launch.
            if enabled {
                self.set_session_mode(AudioSessionMode::Playback, &mut effects);
            }
            effects.push(UnifiedAudioEffect::SetAmbientTrack {
                sound_id,
                enabled,
                volume: clamped,
            });
        }
        self.build_transition(effects)
    }

    /// Stops and disables all 7 ambient overlay tracks without touching primary playback.
    pub fn stop_all_ambient(&mut self) -> UnifiedAudioTransition {
        let had_active = self.ambient.any_enabled() || self.ambient.any_playing();
        for track in &mut self.ambient.tracks {
            track.enabled = false;
            track.playing = false;
        }
        self.ambient.paused_for_mic = false;
        let effects = if had_active {
            vec![UnifiedAudioEffect::StopAllAmbient]
        } else {
            Vec::new()
        };
        self.build_transition(effects)
    }

    // ── Sleep Timer ──────────────────────────────────────────────────────────

    /// Configures or cancels the sleep timer (`EndOfSurah` or `Minutes(u32)`).
    pub fn set_sleep_timer(
        &mut self,
        timer: Option<SleepTimer>,
    ) -> BayaanResult<UnifiedAudioTransition> {
        self.coordinator.set_sleep_timer(timer)?;
        Ok(self.build_transition(Vec::new()))
    }

    /// Advances a `Minutes` sleep timer by `elapsed_ms`.
    ///
    /// On expiry, pauses BOTH the coordinator (`Main`/`Adhkar`) and `MushafPlaybackController`.
    pub fn on_sleep_timer_tick(&mut self, elapsed_ms: u64) -> UnifiedAudioTransition {
        let had_timer = self.coordinator.sleep_timer().is_some();
        let coord_effects = self.coordinator.on_sleep_timer_tick(elapsed_ms);
        let expired = had_timer && self.coordinator.sleep_timer().is_none();

        let mut effects: Vec<UnifiedAudioEffect> = coord_effects
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        if expired {
            self.pause_mushaf_player_if_running(&mut effects);
            if self.mushaf_owns_channel() {
                self.push_lock_screen_update(&mut effects);
            }
            self.pause_all_ambient_tracks(&mut effects);
        }
        if effects.is_empty() {
            self.build_snapshot(Vec::new(), Vec::new())
        } else {
            self.build_transition(effects)
        }
    }

    // ── Internal Helpers ─────────────────────────────────────────────────────

    fn pause_all_ambient_tracks(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        if self.ambient.any_playing() {
            for track in &mut self.ambient.tracks {
                track.playing = false;
            }
            effects.push(UnifiedAudioEffect::PauseAllAmbient);
        }
    }

    fn pause_coordinator_silently_for_handover(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        if let Some((source, coord_fx)) = self.coordinator.pause_running_for_handover() {
            let channel = match source {
                AudioSourceKind::Main => AudioChannel::Main,
                AudioSourceKind::Mushaf => AudioChannel::Mushaf,
                AudioSourceKind::Adhkar => AudioChannel::Adhkar,
                AudioSourceKind::Ambient => return,
            };
            effects.push(UnifiedAudioEffect::PauseChannel { channel });
            effects.extend(coord_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
        }
    }

    /// Hands the channel and lock screen back to whichever source was paused for a word clip or
    /// the microphone. Never resumes it.
    fn return_to_paused_owner(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        self.sync_active_channel_from_coordinator(true);
        self.push_lock_screen_update(effects);
        // The paused owner may have been verse audio that was stopped in the meantime.
        self.restore_main_if_idle(effects);
    }

    fn pause_mushaf_player_for_handover(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        self.pause_mushaf_player_if_running(effects);
    }

    fn restore_after_mushaf_ended(
        &mut self,
        preferred_restore: Option<AudioSourceKind>,
        effects: &mut Vec<UnifiedAudioEffect>,
    ) {
        if let Some(prior) = preferred_restore
            && prior != AudioSourceKind::Mushaf
            && prior != AudioSourceKind::Ambient
        {
            let restore_fx = self.coordinator.restore_source_paused_lock_screen(prior);
            if !restore_fx.is_empty() {
                effects.extend(restore_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
                self.active_channel = match prior {
                    AudioSourceKind::Main => AudioChannel::Main,
                    AudioSourceKind::Adhkar => AudioChannel::Adhkar,
                    _ => AudioChannel::Idle,
                };
                return;
            }
        }
        if self.coordinator.has_main_track()
            && self.coordinator.active_source() != Some(AudioSourceKind::Adhkar)
        {
            let restore_fx = self.coordinator.restore_main_paused_lock_screen();
            if !restore_fx.is_empty() {
                effects.extend(restore_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
                self.active_channel = AudioChannel::Main;
                return;
            }
        }
        self.active_channel = AudioChannel::Idle;
        effects.push(UnifiedAudioEffect::Coordinator(
            AudioEffect::ClearLockScreen,
        ));
    }

    /// `LockScreenService.ts:616-629` / `clearAdhkar`: once Adhkar or queue-mode Mushaf is gone,
    /// Main gets its paused lock-screen entry back if it still holds a track.
    fn restore_main_if_idle(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        // A Mushaf session that lost ownership to Adhkar does not hold Main back.
        if self.active_channel != AudioChannel::Idle || !self.coordinator.has_main_track() {
            return;
        }
        effects.retain(|e| {
            !matches!(
                e,
                UnifiedAudioEffect::Coordinator(AudioEffect::ClearLockScreen)
            )
        });
        let restore_fx = self.coordinator.restore_main_paused_lock_screen();
        effects.extend(restore_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
        self.active_channel = AudioChannel::Main;
    }

    fn observe_main_track_rewayah(&mut self, notices: &mut Vec<AudioNotice>) {
        let Some(track) = self.coordinator.main_queue().current_track() else {
            self.last_announced_rewayah_key = None;
            return;
        };
        let rewayat_name = track
            .rewayah_id
            .as_deref()
            .and_then(|id| self.rewayat_names.get(id).map(String::as_str));
        let resolved = resolve_track_rewayah(
            rewayat_name,
            track.rewayah_id.as_deref(),
            track.rewayah_id.is_some() && track.reciter_id.is_some(),
        );
        let key = resolved.dedupe_key();
        match &self.last_announced_rewayah_key {
            None => {
                // Suppress first observation (cold-start session restore noise guard).
                self.last_announced_rewayah_key = Some(key);
            }
            Some(prev) if prev == &key => {}
            Some(_) => {
                self.last_announced_rewayah_key = Some(key.clone());
                if resolved.is_fallback {
                    notices.push(AudioNotice {
                        kind: AudioNoticeKind::PlayingRewayahFallbackToHafs,
                        preset: AudioNoticePreset::Done,
                        title: "Showing in Hafs".to_owned(),
                        message: None,
                        rewayah: Some(RewayahId::Hafs),
                        surah: track.surah,
                        dedupe_key: key,
                    });
                } else {
                    notices.push(AudioNotice {
                        kind: AudioNoticeKind::PlayingRewayahSwitch,
                        preset: AudioNoticePreset::Done,
                        title: "Now reading".to_owned(),
                        message: Some(resolved.short_label),
                        rewayah: Some(resolved.rewayah),
                        surah: track.surah,
                        dedupe_key: key,
                    });
                }
            }
        }
    }

    fn maybe_push_untracked_mushaf_notice(&self, notices: &mut Vec<AudioNotice>) {
        let snap = self.mushaf_player.snapshot();
        if snap.active
            && snap.has_timestamps
            && snap.numbering_mode == TimingNumberingMode::Disabled
        {
            let surah_name = bayaan_quran::surah(snap.current_surah)
                .map(|s| s.name.as_str())
                .unwrap_or("This surah");
            let message = if snap.ignored_start_verse_key.is_some() {
                format!(
                    "{surah_name} plays from the beginning without verse tracking for this reciter."
                )
            } else {
                format!("{surah_name} plays without verse highlighting for this reciter.")
            };
            notices.push(AudioNotice {
                kind: AudioNoticeKind::MushafUntrackedSurah,
                preset: AudioNoticePreset::None,
                title: "Verse tracking unavailable".to_owned(),
                message: Some(message),
                rewayah: None,
                surah: Some(snap.current_surah),
                dedupe_key: format!("untracked|{}|{}", snap.rewayat_id, snap.current_surah),
            });
        }
    }

    /// The notice for a surah entered with its timings already at hand. Timings that arrive
    /// later raise it themselves.
    fn untracked_notices_on_entry(&self, prev_surah: u16) -> Vec<AudioNotice> {
        let mut notices = Vec::new();
        if self.mushaf_owns_channel() && self.mushaf_player.current_surah() != prev_surah {
            self.maybe_push_untracked_mushaf_notice(&mut notices);
        }
        notices
    }

    fn set_session_mode(&mut self, mode: AudioSessionMode, effects: &mut Vec<UnifiedAudioEffect>) {
        if self.session_mode != mode {
            self.session_mode = mode;
            effects.push(UnifiedAudioEffect::ConfigureAudioSession { mode });
        }
    }

    fn stop_mic_for_playback(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        if self.mic_active {
            self.mic_active = false;
            self.ambient.paused_for_mic = false;
            effects.push(UnifiedAudioEffect::StopRecitation {
                reason: "playback_started".to_owned(),
            });
            self.set_session_mode(AudioSessionMode::Playback, effects);
        }
    }

    fn pause_coordinator_if_running(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        let state = self.coordinator.playback_state();
        let running = matches!(
            state.status,
            PlaybackStatus::Loading | PlaybackStatus::Buffering | PlaybackStatus::Playing
        );
        if !running {
            return;
        }
        if let Some(source) = state.active_source {
            let channel = match source {
                AudioSourceKind::Main => AudioChannel::Main,
                AudioSourceKind::Mushaf => AudioChannel::Mushaf,
                AudioSourceKind::Adhkar => AudioChannel::Adhkar,
                AudioSourceKind::Ambient => return,
            };
            effects.push(UnifiedAudioEffect::PauseChannel { channel });
            let coord_fx = self.coordinator.handle_remote_command(PlayerCommand::Pause);
            effects.extend(coord_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
        }
    }

    fn pause_mushaf_player_if_running(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        if self.mushaf_player.is_running() {
            effects.push(UnifiedAudioEffect::PauseChannel {
                channel: AudioChannel::Mushaf,
            });
            effects.extend(
                self.mushaf_player
                    .pause()
                    .into_iter()
                    .map(UnifiedAudioEffect::MushafPlayer),
            );
        }
    }

    fn stop_word_if_playing(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        if self.word.take().is_some() {
            effects.push(UnifiedAudioEffect::PauseChannel {
                channel: AudioChannel::Word,
            });
            effects.push(UnifiedAudioEffect::StopWord);
        }
    }

    fn command_starts_playback(&self, command: &PlayerCommand) -> bool {
        match command {
            PlayerCommand::Play => true,
            PlayerCommand::TogglePlayPause => {
                let st = self.coordinator.playback_state().status;
                !matches!(
                    st,
                    PlaybackStatus::Playing | PlaybackStatus::Loading | PlaybackStatus::Buffering
                )
            }
            PlayerCommand::LoadQueue {
                source, auto_play, ..
            } => *auto_play && *source != AudioSourceKind::Ambient,
            PlayerCommand::ActivateSource { source } => *source != AudioSourceKind::Ambient,
            PlayerCommand::SkipNext => self.coordinator.skip_starts_main(true),
            PlayerCommand::SkipPrevious => self.coordinator.skip_starts_main(false),
            _ => false,
        }
    }

    fn sync_active_channel_from_coordinator(&mut self, claimed_playback: bool) {
        if self.mic_active {
            self.active_channel = AudioChannel::MicActive;
            return;
        }
        if !claimed_playback
            && (self.active_channel == AudioChannel::Mushaf && self.mushaf_player.is_active()
                || self.active_channel == AudioChannel::Word)
        {
            return;
        }
        self.active_channel = match self.coordinator.active_source() {
            Some(AudioSourceKind::Main) => AudioChannel::Main,
            Some(AudioSourceKind::Mushaf) => AudioChannel::Mushaf,
            Some(AudioSourceKind::Adhkar) => AudioChannel::Adhkar,
            None if self.coordinator.has_external_owner() => AudioChannel::Mushaf,
            Some(AudioSourceKind::Ambient) | None => AudioChannel::Idle,
        };
    }

    fn push_mushaf_lock_screen_if_active(&self, effects: &mut Vec<UnifiedAudioEffect>) {
        if self.active_channel == AudioChannel::Mushaf {
            self.push_lock_screen_update(effects);
        }
    }

    fn push_lock_screen_update(&self, effects: &mut Vec<UnifiedAudioEffect>) {
        if let Some(metadata) = self.lock_screen_metadata() {
            effects.push(UnifiedAudioEffect::Coordinator(
                AudioEffect::UpdateLockScreen {
                    metadata,
                    capabilities: self.remote_capabilities(),
                },
            ));
        }
    }

    fn build_snapshot(
        &self,
        effects: Vec<UnifiedAudioEffect>,
        notices: Vec<AudioNotice>,
    ) -> UnifiedAudioTransition {
        UnifiedAudioTransition {
            transition_seq: self.transition_seq,
            active_channel: self.active_channel,
            playback_state: self.playback_state(),
            mushaf_state: self.mushaf_player.snapshot(),
            adhkar_session: self.coordinator.adhkar_session().cloned(),
            word_state: self.word.clone(),
            ambient_mixer: self.ambient.clone(),
            mic_active: self.mic_active,
            session_mode: self.session_mode,
            lock_screen: self.lock_screen_metadata(),
            capabilities: self.remote_capabilities(),
            sleep_timer: self.coordinator.sleep_timer(),
            car_mode: self.coordinator.is_car_mode(),
            adhkar_track_controls: self.coordinator.adhkar_track_controls(),
            notices,
            effects,
        }
    }

    fn build_transition(&mut self, effects: Vec<UnifiedAudioEffect>) -> UnifiedAudioTransition {
        self.build_transition_with_notices(effects, Vec::new())
    }

    fn build_transition_with_notices(
        &mut self,
        mut effects: Vec<UnifiedAudioEffect>,
        notices: Vec<AudioNotice>,
    ) -> UnifiedAudioTransition {
        if self.active_channel == AudioChannel::MicActive {
            effects.retain(|e| {
                !matches!(
                    e,
                    UnifiedAudioEffect::Coordinator(AudioEffect::UpdateLockScreen { .. })
                )
            });
        }
        if !self.mushaf_player.is_active() {
            self.coordinator.release_external_owner();
        }
        self.transition_seq = self.transition_seq.saturating_add(1);
        self.build_snapshot(effects, notices)
    }
}

fn playback_failure_notice(detail: &str) -> AudioNotice {
    AudioNotice {
        kind: AudioNoticeKind::PlaybackFailure,
        preset: AudioNoticePreset::Error,
        title: "Couldn't play this recitation".to_owned(),
        message: Some("Check your internet connection and try again.".to_owned()),
        rewayah: None,
        surah: None,
        dedupe_key: format!("playback-failure|{detail}"),
    }
}

fn clamp_unit_volume(v: f32) -> f32 {
    if !v.is_finite() {
        return DEFAULT_AMBIENT_TRACK_VOLUME;
    }
    v.clamp(0.0, 1.0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mushaf_player::{MushafAyahTiming, MushafVerseEndpoint};

    fn make_track(id: &str, source: AudioSourceKind, surah: u16) -> AudioTrack {
        AudioTrack {
            id: id.to_owned(),
            source,
            title: format!("Surah {surah}"),
            subtitle: "Hafs".to_owned(),
            artist: "Alafasy".to_owned(),
            url: format!("https://cdn.example/{surah:03}.mp3"),
            local_path: None,
            artwork_url: None,
            duration_ms: Some(120_000),
            surah: Some(surah),
            ayah: None,
            reciter_id: Some("alafasy".to_owned()),
            rewayah_id: Some("hafs-1".to_owned()),
        }
    }

    fn sample_surah_timings(count: u16) -> SurahTimings {
        (1..=count)
            .map(|a| MushafAyahTiming {
                ayah: a,
                start_ms: u64::from(a - 1) * 5_000,
                end_ms: u64::from(a) * 5_000,
            })
            .collect()
    }

    fn sample_mushaf_config(surah: u16, start_ayah: u16) -> MushafPlaybackConfig {
        MushafPlaybackConfig {
            rewayat_id: "hafs-1".to_owned(),
            reciter_id: Some("alafasy".to_owned()),
            reciter_name: "Alafasy".to_owned(),
            server_url: "https://server8.mp3quran.net/afs".to_owned(),
            surah,
            start_ayah,
            range_start: None,
            range_end: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: RewayahId::Hafs,
        }
    }

    #[test]
    fn atomic_cross_channel_arbitration_main_mushaf_adhkar_word() {
        let mut state = UnifiedAudioState::new();
        assert_eq!(state.active_channel(), AudioChannel::Idle);

        // 1. Start Main surah playback
        let t_main = state.load_queue(
            AudioSourceKind::Main,
            vec![make_track("s1", AudioSourceKind::Main, 1)],
            0,
            true,
        );
        assert_eq!(t_main.active_channel, AudioChannel::Main);
        assert_eq!(t_main.session_mode, AudioSessionMode::Playback);
        assert!(t_main.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::ConfigureAudioSession {
                mode: AudioSessionMode::Playback
            }
        )));

        // 2. Starting Mushaf atomically pauses Main and claims Mushaf channel + lock screen.
        let t_mushaf =
            state.mushaf_start(sample_mushaf_config(1, 1), Some(sample_surah_timings(7)));
        assert_eq!(t_mushaf.active_channel, AudioChannel::Mushaf);
        assert!(t_mushaf.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::PauseChannel {
                channel: AudioChannel::Main
            }
        )));
        assert!(t_mushaf.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::Coordinator(AudioEffect::Pause {
                source: AudioSourceKind::Main
            })
        )));
        assert!(t_mushaf.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::LoadSurahAudio { surah: 1, .. })
        )));
        assert_eq!(
            t_mushaf.lock_screen.as_ref().map(|m| m.source),
            Some(AudioSourceKind::Mushaf)
        );

        // 3. Starting Adhkar atomically pauses Mushaf and claims Adhkar channel.
        let adhkar_item = AdhkarItemSpec::new(make_track("d1", AudioSourceKind::Adhkar, 112), 3);
        let t_adhkar = state
            .start_adhkar_session("morning", "Morning Adhkar", vec![adhkar_item], 0, true)
            .expect("start adhkar");
        assert_eq!(t_adhkar.active_channel, AudioChannel::Adhkar);
        assert!(state.mushaf_player().is_paused());
        assert!(t_adhkar.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::PauseChannel {
                channel: AudioChannel::Mushaf
            }
        )));
        assert!(t_adhkar.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::PausePlayer)
        )));

        // 4. Playing a Word Study clip pauses Adhkar, emits PlayWord, and clears lock screen.
        let t_word = state
            .play_word(
                VerseKey {
                    surah: 2,
                    ayah: 255,
                },
                3,
                None,
            )
            .expect("play word");
        assert_eq!(t_word.active_channel, AudioChannel::Word);
        assert!(t_word.lock_screen.is_none());
        assert!(t_word.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::PauseChannel {
                channel: AudioChannel::Adhkar
            }
        )));
        assert!(t_word.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::PlayWord { url, .. }
                if url == "https://audio.qurancdn.com/wbw/002_255_003.mp3"
        )));

        // @ai-start
        // Word ending hands the channel back to the paused Adhkar without resuming it.
        let t_end = state.on_word_ended();
        assert_eq!(t_end.active_channel, AudioChannel::Adhkar);
        assert_eq!(t_end.playback_state.status, PlaybackStatus::Paused);
        assert!(matches!(
            t_end.effects.as_slice(),
            [UnifiedAudioEffect::Coordinator(
                AudioEffect::UpdateLockScreen { metadata, .. }
            )] if metadata.source == AudioSourceKind::Adhkar && !metadata.is_playing
        ));
        // @ai-end
    }

    #[test]
    fn mic_active_enforces_strict_mutual_exclusion_and_pauses_ambient() {
        let mut state = UnifiedAudioState::new();

        // Start Mushaf + 2 ambient tracks (Rain + Fireplace) concurrently.
        let _ = state.mushaf_start(sample_mushaf_config(2, 1), Some(sample_surah_timings(5)));
        let t_rain = state.set_ambient(AmbientSoundId::Rain, 0.4, true);
        let t_fire = state.set_ambient(AmbientSoundId::Fireplace, 0.25, true);
        // Ambient must NEVER steal active_channel or emit lock screen updates.
        assert_eq!(t_rain.active_channel, AudioChannel::Mushaf);
        assert_eq!(t_fire.active_channel, AudioChannel::Mushaf);
        assert!(t_fire.ambient_mixer.track(AmbientSoundId::Rain).playing);
        assert!(
            t_fire
                .ambient_mixer
                .track(AmbientSoundId::Fireplace)
                .playing
        );

        // Activating Mic pauses Mushaf AND pauses Ambient AND switches AVAudioSession to MicCapture.
        let t_mic_on = state.set_mic_active(true);
        assert_eq!(t_mic_on.active_channel, AudioChannel::MicActive);
        assert!(t_mic_on.mic_active);
        assert_eq!(t_mic_on.session_mode, AudioSessionMode::MicCapture);
        assert!(t_mic_on.lock_screen.is_none());
        assert!(state.mushaf_player().is_paused());
        assert!(!t_mic_on.ambient_mixer.any_playing());
        assert!(t_mic_on.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::PauseChannel {
                channel: AudioChannel::Mushaf
            }
        )));
        assert!(
            t_mic_on
                .effects
                .iter()
                .any(|e| matches!(e, UnifiedAudioEffect::PauseAllAmbient))
        );
        assert!(t_mic_on.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::ConfigureAudioSession {
                mode: AudioSessionMode::MicCapture
            }
        )));

        // Enabling another ambient track while mic is active MUST NOT start audio into the mic.
        let t_wind_during_mic = state.set_ambient(AmbientSoundId::Wind, 0.5, true);
        assert!(t_wind_during_mic.effects.is_empty());
        assert!(
            !t_wind_during_mic
                .ambient_mixer
                .track(AmbientSoundId::Wind)
                .playing
        );
        assert!(
            t_wind_during_mic
                .ambient_mixer
                .track(AmbientSoundId::Wind)
                .enabled
        );

        // Starting Main playback while MicActive atomically stops recitation & restores Playback session!
        let t_main_preempts_mic = state.load_queue(
            AudioSourceKind::Main,
            vec![make_track("s36", AudioSourceKind::Main, 36)],
            0,
            true,
        );
        assert_eq!(t_main_preempts_mic.active_channel, AudioChannel::Main);
        assert!(!t_main_preempts_mic.mic_active);
        assert_eq!(t_main_preempts_mic.session_mode, AudioSessionMode::Playback);
        assert!(t_main_preempts_mic.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::StopRecitation { reason } if reason == "playback_started"
        )));
        assert!(t_main_preempts_mic.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::ConfigureAudioSession {
                mode: AudioSessionMode::Playback
            }
        )));

        // Re-enter MicActive then cleanly deactivate -> restores Playback session & paused Main.
        let _ = state.set_mic_active(true);
        let t_mic_off = state.set_mic_active(false);
        assert!(!t_mic_off.mic_active);
        // @ai-start
        assert_eq!(t_mic_off.active_channel, AudioChannel::Main);
        assert_eq!(t_mic_off.playback_state.status, PlaybackStatus::Paused);
        // @ai-end
        assert_eq!(t_mic_off.session_mode, AudioSessionMode::Playback);
        assert!(t_mic_off.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::ConfigureAudioSession {
                mode: AudioSessionMode::Playback
            }
        )));
    }

    #[test]
    fn unified_offline_cross_surah_mushaf_playback_never_fetches_cdn() {
        let lookup = |rewayat_id: &str, surah: u16| -> Option<SurahTimings> {
            if rewayat_id != "hafs-1" {
                return None;
            }
            match surah {
                1 => Some(sample_surah_timings(7)),
                2 => Some(sample_surah_timings(5)),
                _ => None,
            }
        };

        let mut state = UnifiedAudioState::new();
        let mut cfg = sample_mushaf_config(1, 7);
        cfg.range_start = Some(MushafVerseEndpoint { surah: 1, ayah: 6 });
        cfg.range_end = Some(MushafVerseEndpoint { surah: 2, ayah: 2 });
        cfg.range_repeat = 2;

        let t_start = state.mushaf_start_with_lookup(cfg, lookup);
        assert_eq!(t_start.active_channel, AudioChannel::Mushaf);
        assert!(!t_start.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::FetchTimestamps { .. })
        )));

        // Advance from 1:7 -> 2:1 offline via unified state machine!
        let t_next = state.mushaf_on_surah_ended_with_lookup(lookup);
        assert_eq!(t_next.active_channel, AudioChannel::Mushaf);
        assert_eq!(t_next.mushaf_state.current_surah, 2);
        assert_eq!(t_next.mushaf_state.current_ayah, 1);
        assert!(!t_next.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::FetchTimestamps { .. })
        )));
        assert!(t_next.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::LoadSurahAudio {
                surah: 2,
                ayah: 1,
                ..
            })
        )));

        // Step backward from 2:1 -> 1:7 offline via remote SkipPrevious command!
        let t_prev = state.dispatch_command_with_lookup(PlayerCommand::SkipPrevious, lookup);
        assert_eq!(t_prev.mushaf_state.current_surah, 1);
        assert_eq!(t_prev.mushaf_state.current_ayah, 7);
        assert!(!t_prev.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::FetchTimestamps { .. })
        )));
    }

    #[test]
    fn all_seven_ambient_tracks_round_trip() {
        assert_eq!(AmbientSoundId::ALL.len(), 7);
        for id in AmbientSoundId::ALL {
            assert_eq!(AmbientSoundId::parse(id.as_str()), Some(id));
            assert!(id.asset_filename().ends_with(".mp3"));
        }
    }

    #[test]
    fn main_repeat_studio_eof_loop_sleep_timer_and_auto_clear_invariants() {
        use crate::timing_numbering::{
            RawAyahTimestamp, RewayahVerseMapService, SurahNumberingInput, decide_surah_numbering,
        };

        let raw: Vec<RawAyahTimestamp> = (1..=4u16)
            .map(|a| RawAyahTimestamp {
                surah_number: 112,
                ayah_number: a,
                timestamp_from_ms: u64::from(a - 1) * 3_000,
                timestamp_to_ms: u64::from(a) * 3_000,
                duration_ms: 3_000,
            })
            .collect();
        let vm = RewayahVerseMapService::new();
        let dec = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah: Some(CanonicalRewayah::Hafs),
                surah: 112,
                entries: &raw,
                set_class: None,
            },
            &vm,
        );
        let numbering = Arc::new(TimingNumbering::create(
            112,
            dec.mode,
            Some(CanonicalRewayah::Hafs),
            dec.reason,
            &raw,
            &vm,
        ));

        let mut state = UnifiedAudioState::new();
        let _ = state.load_queue(
            AudioSourceKind::Main,
            vec![
                make_track("s112", AudioSourceKind::Main, 112),
                make_track("s113", AudioSourceKind::Main, 113),
            ],
            0,
            true,
        );
        let _ = state.on_track_ready(AudioSourceKind::Main, 12_000);
        let _ = state.set_ambient(AmbientSoundId::Rain, 0.3, true);

        // Start infinite range loop 112:3..=112:4 (ends on surah EOF!)
        let t_start = state
            .start_repeat_studio(
                RepeatStudioConfig {
                    source: AudioSourceKind::Main,
                    surah: 112,
                    from_ayah: 3,
                    to_ayah: 4,
                    verse_repeat_count: 1,
                    range_repeat_count: 0, // infinite
                    mushaf_rewayah: RewayahId::Hafs,
                },
                Some(Arc::clone(&numbering)),
                true,
                Some(1_000),
            )
            .expect("start repeat studio");
        assert_eq!(t_start.playback_state.repeat_mode, RepeatMode::AyahRange);
        assert!(state.repeat_studio_snapshot().active);

        // Audio reaches EOF on 112:4 -> seeks back to 112:3 (6000ms) and resumes instead of advancing to 113!
        let _ = state.sync_position_ms_at(AudioSourceKind::Main, 6_100, Some(1_100), true);
        let _ = state.sync_position_ms_at(AudioSourceKind::Main, 9_200, Some(4_200), true);
        let t_eof = state.on_track_ended_at(AudioSourceKind::Main, Some(7_000));
        assert_eq!(
            t_eof
                .playback_state
                .current_track
                .as_ref()
                .and_then(|t| t.surah),
            Some(112)
        );
        assert!(t_eof.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::Coordinator(AudioEffect::SeekToMs {
                source: AudioSourceKind::Main,
                position_ms: 6_000
            })
        )));
        assert!(t_eof.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::Coordinator(AudioEffect::Resume {
                source: AudioSourceKind::Main
            })
        )));

        // SleepTimer::EndOfSurah takes priority over infinite Repeat Studio on EOF and pauses ambient!
        let _ = state
            .set_sleep_timer(Some(SleepTimer::EndOfSurah))
            .expect("end of surah sleep timer");
        let t_sleep_eof = state.on_track_ended_at(AudioSourceKind::Main, Some(13_000));
        assert!(!state.repeat_studio_snapshot().active);
        assert_eq!(t_sleep_eof.playback_state.status, PlaybackStatus::Ended);
        assert_eq!(t_sleep_eof.playback_state.repeat_mode, RepeatMode::Off);
        assert!(!t_sleep_eof.ambient_mixer.any_playing());

        // Switching repeat mode or loading a new queue auto-clears active Repeat Studio cleanly.
        let _ = state
            .start_repeat_studio(
                RepeatStudioConfig {
                    source: AudioSourceKind::Main,
                    surah: 112,
                    from_ayah: 1,
                    to_ayah: 2,
                    verse_repeat_count: 1,
                    range_repeat_count: 0,
                    mushaf_rewayah: RewayahId::Hafs,
                },
                Some(numbering),
                false,
                Some(20_000),
            )
            .expect("restart studio");
        assert!(state.repeat_studio_snapshot().active);
        let _ = state.cycle_repeat_mode();
        assert!(!state.repeat_studio_snapshot().active);
    }

    #[test]
    fn major3_major4_minor2_unified_eof_resume_deferred_seek_and_ambient_pause_with_main() {
        use crate::timing_numbering::{
            RawAyahTimestamp, RewayahVerseMapService, SurahNumberingInput, decide_surah_numbering,
        };

        // 1. MAJOR-3: Unified Mushaf EOF repeat after external pause restores Playing & live Lock Screen!
        let mut state = UnifiedAudioState::new();
        let s1_timings: SurahTimings = (1..=7u16)
            .map(|a| crate::MushafAyahTiming {
                ayah: a,
                start_ms: u64::from(a - 1) * 3_000,
                end_ms: u64::from(a) * 3_000,
            })
            .collect();
        let _ = state.mushaf_start(
            MushafPlaybackConfig {
                rewayat_id: "hafs-1".to_owned(),
                reciter_id: Some("alafasy".to_owned()),
                reciter_name: "Alafasy".to_owned(),
                server_url: "https://cdn.example/afs".to_owned(),
                surah: 1,
                start_ayah: 7,
                range_start: Some(MushafVerseEndpoint { surah: 1, ayah: 5 }),
                range_end: Some(MushafVerseEndpoint { surah: 1, ayah: 7 }),
                verse_repeat: 1,
                range_repeat: 2,
                rate: 1.0,
                reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
                mushaf_rewayah: RewayahId::Hafs,
            },
            Some(s1_timings),
        );
        let t_ext_pause = state.on_external_pause(AudioSourceKind::Mushaf);
        assert!(t_ext_pause.mushaf_state.paused);
        assert_eq!(t_ext_pause.playback_state.status, PlaybackStatus::Paused);

        let t_eof_repeat = state.mushaf_on_surah_ended_with_lookup(|_, _| None);
        assert!(!t_eof_repeat.mushaf_state.paused);
        assert_eq!(t_eof_repeat.playback_state.status, PlaybackStatus::Playing);
        assert_eq!(
            t_eof_repeat.lock_screen.as_ref().map(|l| l.is_playing),
            Some(true),
            "Lock Screen must stay live (`is_playing == true`) after EOF range repeat resume"
        );
        assert!(t_eof_repeat.capabilities.can_pause);

        // 2. MAJOR-4 + MINOR-2: Uncached surah `from_ayah > 1` deferred seek via
        //    `set_repeat_studio_timings_with_seek` AND `CompleteAndPause` honoring `pauseWithMain`
        //    (no unconditional `PauseAllAmbient` on primary pause transition!).
        let _ = state.mushaf_stop();
        let _ = state.load_queue(
            AudioSourceKind::Main,
            vec![make_track("s2", AudioSourceKind::Main, 2)],
            0,
            true,
        );
        let _ = state.on_track_ready(AudioSourceKind::Main, 600_000);
        let _ = state.set_ambient(AmbientSoundId::Rain, 0.35, true);

        let t_start = state
            .start_repeat_studio(
                RepeatStudioConfig {
                    source: AudioSourceKind::Main,
                    surah: 2,
                    from_ayah: 3,
                    to_ayah: 4,
                    verse_repeat_count: 1,
                    range_repeat_count: 1,
                    mushaf_rewayah: RewayahId::Hafs,
                },
                None, // uncached!
                true,
                Some(1_000),
            )
            .expect("start uncached studio");
        assert!(state.repeat_studio_snapshot().pending_initial_seek);
        assert!(!t_start.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::Coordinator(AudioEffect::SeekToMs { .. })
        )));

        let raw_s2: Vec<RawAyahTimestamp> = (1..=6u16)
            .map(|a| RawAyahTimestamp {
                surah_number: 2,
                ayah_number: a,
                timestamp_from_ms: u64::from(a - 1) * 3_000 + 1_000,
                timestamp_to_ms: u64::from(a) * 3_000 + 1_000,
                duration_ms: 3_000,
            })
            .collect();
        let vm = RewayahVerseMapService::new();
        let dec = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah: Some(CanonicalRewayah::Hafs),
                surah: 2,
                entries: &raw_s2,
                set_class: None,
            },
            &vm,
        );
        let numbering_s2 = Arc::new(TimingNumbering::create(
            2,
            dec.mode,
            Some(CanonicalRewayah::Hafs),
            dec.reason,
            &raw_s2,
            &vm,
        ));
        // Ayah 3 starts at 7,000 ms
        let t_attach = state.set_repeat_studio_timings_with_seek(numbering_s2, Some(1_300));
        assert!(!state.repeat_studio_snapshot().pending_initial_seek);
        assert!(t_attach.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::Coordinator(AudioEffect::SeekToMs {
                source: AudioSourceKind::Main,
                position_ms: 7_000,
            })
        )));

        // Land at 7,050 ms, advance to ayah 4 end (12,920 ms) -> `CompleteAndPause` pauses Main
        // WITHOUT emitting unconditional `PauseAllAmbient` so `ambientMixer.pauseWithMain` is honored!
        let _ = state.sync_position_ms_at(AudioSourceKind::Main, 7_050, Some(1_400), true);
        let _ = state.sync_position_ms_at(AudioSourceKind::Main, 10_200, Some(4_500), true);
        let t_complete =
            state.sync_position_ms_at(AudioSourceKind::Main, 12_920, Some(7_200), true);
        assert_eq!(t_complete.playback_state.status, PlaybackStatus::Paused);
        assert_eq!(t_complete.playback_state.repeat_mode, RepeatMode::Off);
        assert!(t_complete.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::Coordinator(AudioEffect::Pause {
                source: AudioSourceKind::Main
            })
        )));
        assert!(
            !t_complete
                .effects
                .iter()
                .any(|e| matches!(e, UnifiedAudioEffect::PauseAllAmbient)),
            "RepeatStudio CompleteAndPause must not unconditionally emit PauseAllAmbient (MINOR-2)"
        );
    }
}
