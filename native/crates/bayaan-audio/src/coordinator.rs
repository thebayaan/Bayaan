//! Deterministic, single-owner multi-source audio state machine (`AudioCoordinator`).
//!
//! Structurally eliminates React Native regressions #503 (lock-screen ownership &
//! handover races) and #468 (missing Android media notification / broken Adhkar
//! Next/Previous controls) by centralizing all audio arbitration in pure Rust with
//! zero platform side effects: every state transition returns a `Vec<AudioEffect>`
//! that Kotlin Media3 and Swift AVFoundation execute directly.

use bayaan_models::{
    AudioSourceKind, AudioTrack, BayaanError, BayaanResult, LockScreenMetadata, PlaybackState,
    PlaybackStatus, PlayerCommand, RepeatMode, VerseKey,
};
use serde::{Deserialize, Serialize};

use crate::queue::{
    AudioQueue, DEFAULT_PLAYBACK_SPEED, QueueRemovalOutcome, RepeatController, RepeatDecision,
    RepeatPolicy, SleepTimer, SleepTimerController, SleepTimerState, clamp_playback_speed,
    next_repeat_mode,
};

/// Default ambient soundscape overlay volume (`0.0..=1.0`, `audio_contract_reference.json:273`).
pub const DEFAULT_AMBIENT_VOLUME: f32 = 0.3;

/// Threshold above which `SkipPrevious` on `Main` rewinds to `0ms` instead of jumping back (`3s`).
pub const SKIP_PREVIOUS_REWIND_THRESHOLD_MS: u64 = 3_000;

/// Filters an artwork URL to only native-loadable schemes (`http://`, `https://`, `file://`),
/// matching `origin/develop` `LockScreenService.ts::LOADABLE_ARTWORK`.
///
/// Bare drawable names, `data:` URLs, and empty strings return `None` so native lock-screen
/// activation never fails on invalid artwork.
pub fn sanitize_loadable_artwork_url(url: Option<&str>) -> Option<String> {
    let raw = url?.trim();
    if raw.len() < 7 {
        return None;
    }
    let lower = raw.to_ascii_lowercase();
    if lower.starts_with("https://") || lower.starts_with("http://") || lower.starts_with("file://")
    {
        Some(raw.to_owned())
    } else {
        None
    }
}

/// Explicit Next/Previous lock-screen track controls for Adhkar Play-All sessions
/// (`LockScreenService.ts::AdhkarTrackControls`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarTrackControls {
    pub previous: bool,
    pub next: bool,
}

/// Remote transport capabilities exposed to Android Media3 and iOS `MPRemoteCommandCenter`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct RemoteCapabilities {
    pub can_play: bool,
    pub can_pause: bool,
    pub can_next: bool,
    pub can_previous: bool,
    pub can_seek: bool,
    pub can_stop: bool,
}

/// Pure side-effect description returned by [`AudioCoordinator`] for native layers to execute.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum AudioEffect {
    /// Load `track` into `source`'s native player and immediately begin playback.
    LoadAndPlay {
        source: AudioSourceKind,
        track: AudioTrack,
        start_position_ms: u64,
        playback_rate: f32,
    },
    /// Cue `track` into `source`'s native player without starting playback.
    LoadPaused {
        source: AudioSourceKind,
        track: AudioTrack,
        start_position_ms: u64,
        playback_rate: f32,
    },
    /// Pause `source`'s native player.
    Pause { source: AudioSourceKind },
    /// Resume `source`'s native player from its current position.
    Resume { source: AudioSourceKind },
    /// Seek `source`'s native player to `position_ms`.
    SeekToMs {
        source: AudioSourceKind,
        position_ms: u64,
    },
    /// Stop and unload `source`'s native player.
    Stop { source: AudioSourceKind },
    /// Adjust playback speed multiplier (`0.5..=2.0`) on `source`.
    SetPlaybackRate { source: AudioSourceKind, rate: f32 },
    /// Adjust overlay volume (`0.0..=1.0`) for the `Ambient` channel.
    SetAmbientVolume { volume: f32 },
    /// Publish authoritative lock-screen & notification metadata + transport buttons.
    UpdateLockScreen {
        metadata: LockScreenMetadata,
        capabilities: RemoteCapabilities,
    },
    /// Clear OS lock-screen / media notification completely.
    ClearLockScreen,
}

/// Specification for one dhikr entry inside an [`AdhkarSession`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarItemSpec {
    pub track: AudioTrack,
    /// Required repetition count for this dhikr (clamped to `>= 1`).
    pub repeat_count: u16,
}

impl AdhkarItemSpec {
    /// Creates an Adhkar item spec ensuring `source == AudioSourceKind::Adhkar` and `repeat_count >= 1`.
    pub fn new(mut track: AudioTrack, repeat_count: u16) -> Self {
        track.source = AudioSourceKind::Adhkar;
        Self {
            track,
            repeat_count: repeat_count.max(1),
        }
    }
}

/// Explicit session state for Hisnul Muslim Adhkar playback (eliminates RN #468).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarSession {
    pub category_id: String,
    pub category_title: String,
    pub items: Vec<AdhkarItemSpec>,
    pub current_index: usize,
    pub total_items: usize,
    pub repeat_count: u16,
    pub current_repeat: u16,
}

impl AdhkarSession {
    /// Currently active dhikr item.
    pub fn current_item(&self) -> Option<&AdhkarItemSpec> {
        self.items.get(self.current_index)
    }

    /// Currently active dhikr audio track.
    pub fn current_track(&self) -> Option<&AudioTrack> {
        self.current_item().map(|item| &item.track)
    }
}

/// State of the independent `Ambient` overlay channel (never owns the lock screen).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AmbientState {
    pub track: Option<AudioTrack>,
    pub is_playing: bool,
    pub volume: f32,
}

impl Default for AmbientState {
    fn default() -> Self {
        Self {
            track: None,
            is_playing: false,
            volume: DEFAULT_AMBIENT_VOLUME,
        }
    }
}

/// Internal per-channel playback state for `Main` and `Mushaf`.
#[derive(Debug, Clone, PartialEq)]
struct PrimaryChannelState {
    queue: AudioQueue,
    repeat: RepeatController,
    status: PlaybackStatus,
    /// Tracks whether an in-flight `Loading` transition expects to auto-play once ready.
    loading_auto_play: bool,
    /// The shared native player holds another source's audio, so Play must load the current
    /// track again and native position/ready reports do not describe it.
    needs_reload: bool,
    position_ms: u64,
    duration_ms: u64,
    playback_rate: f32,
    error_message: Option<String>,
}

impl Default for PrimaryChannelState {
    fn default() -> Self {
        Self {
            queue: AudioQueue::new(),
            repeat: RepeatController::default(),
            status: PlaybackStatus::Idle,
            loading_auto_play: false,
            needs_reload: false,
            position_ms: 0,
            duration_ms: 0,
            playback_rate: DEFAULT_PLAYBACK_SPEED,
            error_message: None,
        }
    }
}

impl PrimaryChannelState {
    fn is_actively_running(&self) -> bool {
        matches!(
            self.status,
            PlaybackStatus::Loading | PlaybackStatus::Buffering | PlaybackStatus::Playing
        )
    }

    /// The native player does not hold the current track at a place Resume can continue from:
    /// it was unloaded, was never loaded, or sits at the end of the file.
    fn must_load_to_play(&self) -> bool {
        self.needs_reload
            || matches!(
                self.status,
                PlaybackStatus::Ended | PlaybackStatus::Error | PlaybackStatus::Idle
            )
    }

    /// The current track was heard to its end and nothing follows it by itself.
    fn finish(&mut self) {
        self.status = PlaybackStatus::Ended;
        self.position_ms = 0;
    }

    /// Empties the channel (`playerStore.ts::cleanup`), keeping the rate and repeat settings.
    fn close(&mut self) {
        self.queue.clear();
        self.status = PlaybackStatus::Idle;
        self.loading_auto_play = false;
        self.needs_reload = false;
        self.position_ms = 0;
        self.duration_ms = 0;
        self.error_message = None;
    }

    /// Call when a new current track is handed to the native player.
    fn sync_duration_from_current_track(&mut self) {
        self.needs_reload = false;
        self.duration_ms = self
            .queue
            .current_track()
            .and_then(|t| t.duration_ms)
            .unwrap_or(0);
    }
}

/// Internal playback state for the `Adhkar` channel.
#[derive(Debug, Clone, PartialEq)]
struct AdhkarChannelState {
    session: Option<AdhkarSession>,
    status: PlaybackStatus,
    loading_auto_play: bool,
    /// The shared native player holds another source's audio, so Play must load the current
    /// track again and native position/ready reports do not describe it.
    needs_reload: bool,
    position_ms: u64,
    duration_ms: u64,
    playback_rate: f32,
    repeat_mode: RepeatMode,
    error_message: Option<String>,
}

impl Default for AdhkarChannelState {
    fn default() -> Self {
        Self {
            session: None,
            status: PlaybackStatus::Idle,
            loading_auto_play: false,
            needs_reload: false,
            position_ms: 0,
            duration_ms: 0,
            playback_rate: DEFAULT_PLAYBACK_SPEED,
            repeat_mode: RepeatMode::Off,
            error_message: None,
        }
    }
}

impl AdhkarChannelState {
    fn is_actively_running(&self) -> bool {
        matches!(
            self.status,
            PlaybackStatus::Loading | PlaybackStatus::Buffering | PlaybackStatus::Playing
        )
    }

    /// The native player does not hold the current track at a place Resume can continue from:
    /// it was unloaded, was never loaded, or sits at the end of the file.
    fn must_load_to_play(&self) -> bool {
        self.needs_reload
            || matches!(
                self.status,
                PlaybackStatus::Ended | PlaybackStatus::Error | PlaybackStatus::Idle
            )
    }

    /// Call when a new current item is handed to the native player.
    fn sync_duration_from_current_item(&mut self) {
        self.needs_reload = false;
        self.duration_ms = self
            .session
            .as_ref()
            .and_then(AdhkarSession::current_track)
            .and_then(|t| t.duration_ms)
            .unwrap_or(0);
    }
}

/// Tracks a pending `Mushaf` load handoff so a load failure cleanly restores the prior owner.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct PendingMushafHandoff {
    restore_source: AudioSourceKind,
}

/// Pure, single-owner multi-source audio arbiter across `Main`, `Mushaf`, `Adhkar`, and `Ambient`.
#[derive(Debug, Clone, Default)]
pub struct AudioCoordinator {
    /// Authoritative lock-screen owner (`Main`, `Mushaf`, or `Adhkar`; NEVER `Ambient`).
    active_source: Option<AudioSourceKind>,
    /// `MushafPlaybackController` holds the lock screen; implies `active_source` is `None`.
    external_owner: bool,
    main: PrimaryChannelState,
    mushaf: PrimaryChannelState,
    adhkar: AdhkarChannelState,
    ambient: AmbientState,
    pending_mushaf_handoff: Option<PendingMushafHandoff>,
    sleep_timer: SleepTimerController,
    car_mode: bool,
    car_ayah_label: Option<String>,
    last_error: Option<String>,
}

impl AudioCoordinator {
    /// Creates an idle coordinator with no active audio owner.
    pub fn new() -> Self {
        Self::default()
    }

    /// Returns the authoritative primary lock-screen owner (`None`, `Main`, `Mushaf`, or `Adhkar`).
    ///
    /// Invariant: NEVER returns `Some(AudioSourceKind::Ambient)`.
    pub const fn active_source(&self) -> Option<AudioSourceKind> {
        self.active_source
    }

    /// Returns the active [`AdhkarSession`], if one has been started.
    pub const fn adhkar_session(&self) -> Option<&AdhkarSession> {
        self.adhkar.session.as_ref()
    }

    /// Returns the independent [`AmbientState`] overlay snapshot.
    pub const fn ambient_state(&self) -> &AmbientState {
        &self.ambient
    }

    /// Returns the active sleep timer snapshot, if any.
    pub const fn sleep_timer(&self) -> Option<SleepTimerState> {
        self.sleep_timer.state()
    }

    /// Consumes and returns `true` when `SleepTimer::EndOfSurah` is active.
    pub fn consume_end_of_surah_sleep_timer(&mut self) -> bool {
        self.sleep_timer.on_surah_ended()
    }

    /// Returns whether CarPlay / car mode is currently active.
    pub const fn is_car_mode(&self) -> bool {
        self.car_mode
    }

    /// Enables or disables CarPlay mode (hides 10s skip controls & suppresses duplicate iOS
    /// Adhkar remote track controls when CarPlay owns `MPRemoteCommandCenter`).
    pub fn set_car_mode(&mut self, enabled: bool) -> Vec<AudioEffect> {
        if self.car_mode == enabled {
            return Vec::new();
        }
        self.car_mode = enabled;
        let mut effects = Vec::new();
        if self.active_source.is_some() {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Updates the CarPlay Now Playing ayah label appended to the Main player's artist field
    /// (`"{artist} · {label}"`, matching `LockScreenService.ts:279-293`).
    pub fn set_car_ayah_label(&mut self, label: Option<String>) -> Vec<AudioEffect> {
        let normalized = label.and_then(|l| {
            let t = l.trim();
            if t.is_empty() {
                None
            } else {
                Some(t.to_owned())
            }
        });
        if self.car_ayah_label == normalized {
            return Vec::new();
        }
        self.car_ayah_label = normalized;
        let mut effects = Vec::new();
        if self.car_mode && self.active_source == Some(AudioSourceKind::Main) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Computes Adhkar Next/Previous lock-screen track controls (`LockScreenService.ts:686-689`).
    ///
    /// Returns `None` when not on an active Adhkar Play-All session (> 1 item) or while `car_mode`
    /// is enabled (CarPlay registers its own next/prev commands to prevent double-skip).
    pub fn adhkar_track_controls(&self) -> Option<AdhkarTrackControls> {
        if self.car_mode || self.active_source != Some(AudioSourceKind::Adhkar) {
            return None;
        }
        let session = self.adhkar.session.as_ref()?;
        if session.total_items <= 1 {
            return None;
        }
        let wrap_all = self.adhkar.repeat_mode == RepeatMode::All;
        Some(AdhkarTrackControls {
            previous: session.current_index > 0 || wrap_all,
            next: (session.current_index + 1 < session.total_items) || wrap_all,
        })
    }

    /// Returns `true` when `Main` currently holds a loaded track (eligible for lock-screen restore).
    pub fn has_main_track(&self) -> bool {
        self.main.queue.current_track().is_some()
    }

    /// Returns an immutable view of a primary channel's queue and repeat mode (`Main` or `Mushaf`).
    pub fn queue_for(&self, source: AudioSourceKind) -> Option<(&AudioQueue, RepeatMode)> {
        match source {
            AudioSourceKind::Main => Some((&self.main.queue, self.main.repeat.as_repeat_mode())),
            AudioSourceKind::Mushaf => {
                Some((&self.mushaf.queue, self.mushaf.repeat.as_repeat_mode()))
            }
            _ => None,
        }
    }

    /// Returns `true` when an `Adhkar` session currently holds a track.
    pub fn has_adhkar_session(&self) -> bool {
        self.adhkar
            .session
            .as_ref()
            .and_then(AdhkarSession::current_track)
            .is_some()
    }

    /// Status of the `Adhkar` channel. An ended session stays loaded, so that Play can replay it.
    pub fn adhkar_status(&self) -> PlaybackStatus {
        self.adhkar.status
    }

    /// Pauses any actively running coordinator source WITHOUT emitting an outgoing
    /// `UpdateLockScreen` (used during atomic cross-channel handover to `Mushaf` / `Word` /
    /// `MicActive` so zero stale lock-screen frame flashes before the new owner publishes).
    pub fn pause_running_for_handover(&mut self) -> Option<(AudioSourceKind, Vec<AudioEffect>)> {
        let source = self.active_source?;
        let was_running = match source {
            AudioSourceKind::Main => self.main.is_actively_running(),
            AudioSourceKind::Mushaf => self.mushaf.is_actively_running(),
            AudioSourceKind::Adhkar => self.adhkar.is_actively_running(),
            AudioSourceKind::Ambient => return None,
        };
        if !was_running {
            return None;
        }
        self.set_channel_paused(source);
        Some((source, vec![AudioEffect::Pause { source }]))
    }

    /// Clears `active_source` when `MushafPlaybackController` takes over lock-screen ownership.
    pub fn relinquish_active_source_for_external_owner(&mut self) {
        self.active_source = None;
        self.external_owner = true;
        self.pending_mushaf_handoff = None;
    }

    /// Returns `true` while `MushafPlaybackController` holds lock-screen ownership.
    pub const fn has_external_owner(&self) -> bool {
        self.external_owner
    }

    /// Ends external ownership once the `MushafPlaybackController` session is over.
    pub fn release_external_owner(&mut self) {
        self.external_owner = false;
    }

    fn claim_ownership(&mut self, source: AudioSourceKind) {
        self.active_source = Some(source);
        self.external_owner = false;
    }

    /// Whether a paused cue on `source` may own the lock screen: only when nothing else does.
    fn paused_cue_may_claim(&self, source: AudioSourceKind) -> bool {
        self.active_source == Some(source) || (self.active_source.is_none() && !self.external_owner)
    }

    /// Restores a paused `Main` track to lock-screen ownership when another channel (`Mushaf` or
    /// `Adhkar`) stops cleanly (`LockScreenService.ts::syncCurrentState`).
    pub fn restore_main_paused_lock_screen(&mut self) -> Vec<AudioEffect> {
        if !self.has_main_track() {
            return Vec::new();
        }
        if self.main.is_actively_running() {
            self.main.status = PlaybackStatus::Paused;
            self.main.loading_auto_play = false;
        } else if self.main.status == PlaybackStatus::Idle {
            self.main.status = PlaybackStatus::Paused;
        }
        self.main.needs_reload = true;
        self.claim_ownership(AudioSourceKind::Main);
        self.pending_mushaf_handoff = None;
        let mut effects = Vec::new();
        self.push_lock_screen_update(&mut effects);
        effects
    }

    /// Restores a previously paused source (e.g. `Main` or `Adhkar`) after a failed Mushaf load.
    pub fn restore_source_paused_lock_screen(
        &mut self,
        source: AudioSourceKind,
    ) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient || !self.channel_has_track(source) {
            return Vec::new();
        }
        self.set_channel_paused(source);
        self.mark_needs_reload(source);
        self.claim_ownership(source);
        self.pending_mushaf_handoff = None;
        let mut effects = Vec::new();
        self.push_lock_screen_update(&mut effects);
        effects
    }

    /// Returns immutable access to `Main`'s queue.
    pub const fn main_queue(&self) -> &AudioQueue {
        &self.main.queue
    }

    /// Returns mutable access to `Main`'s queue (for enqueue, play_next, remove, reorder, shuffle).
    pub fn main_queue_mut(&mut self) -> &mut AudioQueue {
        &mut self.main.queue
    }

    /// Returns immutable access to `Mushaf`'s queue.
    pub const fn mushaf_queue(&self) -> &AudioQueue {
        &self.mushaf.queue
    }

    /// Returns mutable access to `Mushaf`'s queue.
    pub fn mushaf_queue_mut(&mut self) -> &mut AudioQueue {
        &mut self.mushaf.queue
    }

    /// Returns the current [`RepeatPolicy`] of the active channel (or `Off` if idle).
    pub const fn active_repeat_policy(&self) -> RepeatPolicy {
        match self.active_source {
            Some(AudioSourceKind::Main) => self.main.repeat.policy(),
            Some(AudioSourceKind::Mushaf) => self.mushaf.repeat.policy(),
            Some(AudioSourceKind::Adhkar) => match self.adhkar.repeat_mode {
                RepeatMode::Off => RepeatPolicy::Off,
                RepeatMode::One => RepeatPolicy::SingleTrack,
                RepeatMode::All => RepeatPolicy::All,
                RepeatMode::AyahRange => RepeatPolicy::Off,
            },
            Some(AudioSourceKind::Ambient) | None => RepeatPolicy::Off,
        }
    }

    /// The `Main` player's own track, place and status, whichever source is active (home-screen
    /// widgets keep describing it during verse audio and adhkar).
    pub fn main_playback_state(&self) -> PlaybackState {
        PlaybackState {
            active_source: Some(AudioSourceKind::Main),
            status: self.main.status,
            current_track: self.main.queue.current_track().cloned(),
            position_ms: self.main.position_ms,
            duration_ms: self.main.duration_ms,
            playback_rate: self.main.playback_rate,
            repeat_mode: self.main.repeat.as_repeat_mode(),
            queue_index: self.main.queue.current_index() as u32,
            queue_len: self.main.queue.len() as u32,
            error_message: self.main.error_message.clone(),
        }
    }

    /// Projects the coordinator into a UniFFI [`PlaybackState`] snapshot for Kotlin/Swift UI.
    pub fn playback_state(&self) -> PlaybackState {
        match self.active_source {
            Some(AudioSourceKind::Main) => self.main_playback_state(),
            Some(AudioSourceKind::Mushaf) => PlaybackState {
                active_source: Some(AudioSourceKind::Mushaf),
                status: self.mushaf.status,
                current_track: self.mushaf.queue.current_track().cloned(),
                position_ms: self.mushaf.position_ms,
                duration_ms: self.mushaf.duration_ms,
                playback_rate: self.mushaf.playback_rate,
                repeat_mode: self.mushaf.repeat.as_repeat_mode(),
                queue_index: self.mushaf.queue.current_index() as u32,
                queue_len: self.mushaf.queue.len() as u32,
                error_message: self.mushaf.error_message.clone(),
            },
            Some(AudioSourceKind::Adhkar) => {
                let (current_track, queue_index, queue_len) = match &self.adhkar.session {
                    Some(session) => (
                        session.current_track().cloned(),
                        session.current_index as u32,
                        session.total_items as u32,
                    ),
                    None => (None, 0, 0),
                };
                PlaybackState {
                    active_source: Some(AudioSourceKind::Adhkar),
                    status: self.adhkar.status,
                    current_track,
                    position_ms: self.adhkar.position_ms,
                    duration_ms: self.adhkar.duration_ms,
                    playback_rate: self.adhkar.playback_rate,
                    repeat_mode: self.adhkar.repeat_mode,
                    queue_index,
                    queue_len,
                    error_message: self.adhkar.error_message.clone(),
                }
            }
            Some(AudioSourceKind::Ambient) | None => PlaybackState {
                error_message: self.last_error.clone(),
                ..PlaybackState::default()
            },
        }
    }

    /// Computes the authoritative [`LockScreenMetadata`] for the active primary channel.
    ///
    /// Returns `None` when no primary channel owns the lock screen (even if `Ambient` is playing).
    pub fn lock_screen_metadata(&self) -> Option<LockScreenMetadata> {
        let source = self.active_source?;
        match source {
            AudioSourceKind::Main => {
                let track = self.main.queue.current_track()?;
                let caps = self.remote_capabilities();
                let artist = match (self.car_mode, self.car_ayah_label.as_deref()) {
                    (true, Some(label)) => format!("{} · {label}", track.artist),
                    _ => track.artist.clone(),
                };
                Some(LockScreenMetadata {
                    source: AudioSourceKind::Main,
                    title: track.title.clone(),
                    artist,
                    album: track.subtitle.clone(),
                    artwork_url: sanitize_loadable_artwork_url(track.artwork_url.as_deref()),
                    duration_ms: self.main.duration_ms,
                    position_ms: self.main.position_ms,
                    is_playing: self.main.is_actively_running(),
                    playback_rate: self.main.playback_rate,
                    can_skip_next: caps.can_next,
                    can_skip_previous: caps.can_previous,
                })
            }
            AudioSourceKind::Mushaf => {
                let track = self.mushaf.queue.current_track()?;
                let caps = self.remote_capabilities();
                Some(LockScreenMetadata {
                    source: AudioSourceKind::Mushaf,
                    title: track.title.clone(),
                    artist: track.artist.clone(),
                    album: track.subtitle.clone(),
                    artwork_url: sanitize_loadable_artwork_url(track.artwork_url.as_deref()),
                    duration_ms: self.mushaf.duration_ms,
                    position_ms: self.mushaf.position_ms,
                    is_playing: self.mushaf.is_actively_running(),
                    playback_rate: self.mushaf.playback_rate,
                    can_skip_next: caps.can_next,
                    can_skip_previous: caps.can_previous,
                })
            }
            AudioSourceKind::Adhkar => {
                let session = self.adhkar.session.as_ref()?;
                let track = session.current_track()?;
                let caps = self.remote_capabilities();
                // Exact `audio_contract_reference.json:666-668` (`LockScreenService.ts:120-154`) parity:
                // title = "${listTitle} · ${position}", album = session.listTitle.
                // The app may send the finished, localized title: a single dhikr is the only item
                // in this queue, so its place in the list ('4 of 23') is not known here.
                let app_title_prefix = format!("{} · ", session.category_title);
                let title = if session.category_title.trim().is_empty()
                    || track.title.starts_with(&app_title_prefix)
                {
                    track.title.clone()
                } else {
                    format!(
                        "{} · {} of {}",
                        session.category_title,
                        session.current_index + 1,
                        session.total_items
                    )
                };
                let artist = if !track.artist.trim().is_empty() {
                    track.artist.clone()
                } else if matches!(
                    session.category_id.as_str(),
                    "morning-adhkar" | "evening-adhkar" | "quranic-duas"
                ) {
                    "Mishary Rashid Alafasy".to_owned()
                } else {
                    "Bayaan".to_owned()
                };
                let album = session.category_title.clone();
                Some(LockScreenMetadata {
                    source: AudioSourceKind::Adhkar,
                    title,
                    artist,
                    album,
                    artwork_url: sanitize_loadable_artwork_url(track.artwork_url.as_deref()),
                    duration_ms: self.adhkar.duration_ms,
                    position_ms: self.adhkar.position_ms,
                    is_playing: self.adhkar.is_actively_running(),
                    playback_rate: self.adhkar.playback_rate,
                    can_skip_next: caps.can_next,
                    can_skip_previous: caps.can_previous,
                })
            }
            AudioSourceKind::Ambient => None,
        }
    }

    /// Computes deterministic OS remote transport capabilities for the active lock-screen owner.
    pub fn remote_capabilities(&self) -> RemoteCapabilities {
        match self.active_source {
            Some(AudioSourceKind::Main) => {
                let has_track = self.main.queue.current_track().is_some();
                let policy = self.main.repeat.policy();
                RemoteCapabilities {
                    can_play: has_track && !self.main.is_actively_running(),
                    can_pause: has_track && self.main.is_actively_running(),
                    can_next: self.main.queue.can_next(policy),
                    // Previous restarts the track when nothing comes before it.
                    can_previous: has_track,
                    can_seek: has_track && self.main.duration_ms > 0,
                    can_stop: has_track,
                }
            }
            Some(AudioSourceKind::Mushaf) => {
                let has_track = self.mushaf.queue.current_track().is_some();
                let policy = self.mushaf.repeat.policy();
                RemoteCapabilities {
                    can_play: has_track && !self.mushaf.is_actively_running(),
                    can_pause: has_track && self.mushaf.is_actively_running(),
                    can_next: self.mushaf.queue.can_next(policy),
                    can_previous: self.mushaf.queue.can_previous(policy)
                        || self.mushaf.position_ms > 0,
                    can_seek: has_track && self.mushaf.duration_ms > 0,
                    can_stop: has_track,
                }
            }
            Some(AudioSourceKind::Adhkar) => match &self.adhkar.session {
                Some(session) if session.total_items > 0 => {
                    let wrap_all =
                        self.adhkar.repeat_mode == RepeatMode::All && session.total_items > 1;
                    RemoteCapabilities {
                        can_play: !self.adhkar.is_actively_running(),
                        can_pause: self.adhkar.is_actively_running(),
                        can_next: (session.current_index + 1 < session.total_items) || wrap_all,
                        can_previous: (session.current_index > 0) || wrap_all,
                        can_seek: self.adhkar.duration_ms > 0,
                        can_stop: true,
                    }
                }
                _ => RemoteCapabilities::default(),
            },
            Some(AudioSourceKind::Ambient) | None => RemoteCapabilities::default(),
        }
    }

    /// Processes a UI or OS media-button [`PlayerCommand`] deterministically.
    pub fn handle_remote_command(&mut self, command: PlayerCommand) -> Vec<AudioEffect> {
        match command {
            PlayerCommand::Play => self.handle_play(),
            PlayerCommand::Pause => self.handle_pause(),
            PlayerCommand::TogglePlayPause => self.handle_toggle_play_pause(),
            PlayerCommand::Stop => self.handle_stop(),
            PlayerCommand::SeekTo { position_ms } => self.handle_seek(position_ms),
            PlayerCommand::SkipNext => self.handle_skip_next(),
            PlayerCommand::SkipPrevious => self.handle_skip_previous(),
            PlayerCommand::SetRate { rate } => self.handle_set_rate(rate),
            PlayerCommand::SetRepeatMode { mode } => self.handle_set_repeat_mode(mode),
            PlayerCommand::LoadQueue {
                source,
                tracks,
                start_index,
                auto_play,
            } => self.handle_load_queue(source, tracks, start_index as usize, auto_play),
            PlayerCommand::ActivateSource { source } => self.handle_activate_source(source),
            PlayerCommand::ReleaseSource { source } => self.handle_release_source(source),
        }
    }

    /// Starts a structured Hisnul Muslim Adhkar session with explicit repeat counts per item.
    pub fn start_adhkar_session(
        &mut self,
        category_id: impl Into<String>,
        category_title: impl Into<String>,
        items: Vec<AdhkarItemSpec>,
        start_index: usize,
        auto_play: bool,
    ) -> BayaanResult<Vec<AudioEffect>> {
        if items.is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "adhkar session requires at least one item".to_owned(),
            });
        }
        if start_index >= items.len() {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "adhkar start_index {start_index} out of bounds for {} items",
                    items.len()
                ),
            });
        }

        let total_items = items.len();
        let repeat_count = items[start_index].repeat_count.max(1);
        let session = AdhkarSession {
            category_id: category_id.into(),
            category_title: category_title.into(),
            items,
            current_index: start_index,
            total_items,
            repeat_count,
            current_repeat: 1,
        };

        let mut effects = Vec::new();
        let should_claim = auto_play || self.paused_cue_may_claim(AudioSourceKind::Adhkar);

        if should_claim {
            self.pause_other_primary_if_running(AudioSourceKind::Adhkar, &mut effects);
            self.pending_mushaf_handoff = None;
            self.claim_ownership(AudioSourceKind::Adhkar);
        }

        self.adhkar.session = Some(session);
        // Every session starts without repeat; the app asks for it again (`startSession`).
        self.adhkar.repeat_mode = RepeatMode::Off;
        self.adhkar.position_ms = 0;
        self.adhkar.error_message = None;
        self.adhkar.sync_duration_from_current_item();

        if let Some(track) = self
            .adhkar
            .session
            .as_ref()
            .and_then(AdhkarSession::current_track)
            .cloned()
        {
            if auto_play {
                self.adhkar.status = PlaybackStatus::Loading;
                self.adhkar.loading_auto_play = true;
                effects.push(AudioEffect::LoadAndPlay {
                    source: AudioSourceKind::Adhkar,
                    track,
                    start_position_ms: 0,
                    playback_rate: self.adhkar.playback_rate,
                });
            } else {
                self.adhkar.status = PlaybackStatus::Paused;
                self.adhkar.loading_auto_play = false;
                if should_claim {
                    effects.push(AudioEffect::LoadPaused {
                        source: AudioSourceKind::Adhkar,
                        track,
                        start_position_ms: 0,
                        playback_rate: self.adhkar.playback_rate,
                    });
                } else {
                    // Loading now would replace the owner's audio in the shared player.
                    self.adhkar.needs_reload = true;
                }
            }
        }

        if self.active_source == Some(AudioSourceKind::Adhkar) {
            self.push_lock_screen_update(&mut effects);
        }
        Ok(effects)
    }

    /// Cues a paused track/queue on `source` WITHOUT stealing lock-screen ownership
    /// if another primary source already owns the lock screen (RN #503 guard).
    pub fn cue_paused_track(
        &mut self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
        start_index: usize,
    ) -> Vec<AudioEffect> {
        self.handle_load_queue(source, tracks, start_index, false)
    }

    /// Advances Mushaf playback to the next surah's tracks, guaranteeing Mushaf
    /// takes/retains authoritative lock-screen ownership without flashing `Main`.
    pub fn advance_mushaf_surah(&mut self, next_surah_tracks: Vec<AudioTrack>) -> Vec<AudioEffect> {
        self.handle_load_queue(AudioSourceKind::Mushaf, next_surah_tracks, 0, true)
    }

    /// Resumes a specific primary source (`Main`, `Mushaf`, or `Adhkar`), taking over
    /// lock-screen ownership cleanly with a single authoritative lock-screen update.
    ///
    /// No-ops cleanly without disturbing the current owner if `source` has no loaded track.
    /// Calling with `Ambient` only resumes the ambient overlay.
    pub fn play_source(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient {
            return self.set_ambient_playing(true);
        }
        if !self.channel_has_track(source) {
            return Vec::new();
        }

        let mut effects = Vec::new();
        if self.active_source != Some(source) {
            let prev_owner = self.active_source;
            self.pause_other_primary_if_running(source, &mut effects);
            self.claim_ownership(source);

            let will_enter_loading =
                source == AudioSourceKind::Mushaf && self.mushaf.must_load_to_play();
            self.pending_mushaf_handoff = if will_enter_loading {
                prev_owner.map(|restore_source| PendingMushafHandoff { restore_source })
            } else {
                None
            };
        }

        effects.extend(self.handle_play());
        effects
    }

    /// Configures a Hifz verse A-B repeat range on `source` (`Main` or `Mushaf`).
    pub fn set_verse_repeat_range(
        &mut self,
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remaining_repeats: u32,
    ) -> BayaanResult<Vec<AudioEffect>> {
        let channel = match source {
            AudioSourceKind::Main => &mut self.main,
            AudioSourceKind::Mushaf => &mut self.mushaf,
            AudioSourceKind::Adhkar | AudioSourceKind::Ambient => {
                return Err(BayaanError::InvalidArgument {
                    message: format!("verse repeat range is unsupported for {source:?}"),
                });
            }
        };
        channel
            .repeat
            .set_verse_range(start, end, remaining_repeats)?;

        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        Ok(effects)
    }

    /// Seeks `source` (`Main` or queue-mode `Mushaf`) directly to `position_ms` (used by
    /// Rust-owned [`crate::RepeatStudioController`] loop jumps).
    pub fn seek_source(&mut self, source: AudioSourceKind, position_ms: u64) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let channel = self.primary_channel_mut(source);
        let clamped = if channel.duration_ms > 0 {
            position_ms.min(channel.duration_ms)
        } else {
            position_ms
        };
        channel.position_ms = clamped;
        // Otherwise the next Play would start over instead of going on from here.
        if channel.status == PlaybackStatus::Ended {
            channel.status = PlaybackStatus::Paused;
        }
        let mut effects = vec![AudioEffect::SeekToMs {
            source,
            position_ms: clamped,
        }];
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Seeks `source` to `position_ms` and resumes playback (used when Repeat Studio loops at
    /// natural audio EOF of the surah's final verse).
    pub fn seek_and_resume_source(
        &mut self,
        source: AudioSourceKind,
        position_ms: u64,
    ) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let channel = self.primary_channel_mut(source);
        let clamped = if channel.duration_ms > 0 {
            position_ms.min(channel.duration_ms)
        } else {
            position_ms
        };
        channel.position_ms = clamped;
        channel.status = PlaybackStatus::Playing;
        channel.error_message = None;
        let mut effects = vec![
            AudioEffect::SeekToMs {
                source,
                position_ms: clamped,
            },
            AudioEffect::Resume { source },
        ];
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Clears `RepeatMode::AyahRange` back to `RepeatMode::Off` on `source`, pauses `source`,
    /// and refreshes lock-screen metadata when a finite Repeat Studio session completes.
    pub fn complete_repeat_studio_and_pause(
        &mut self,
        source: AudioSourceKind,
    ) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let channel = self.primary_channel_mut(source);
        if channel.repeat.as_repeat_mode() == RepeatMode::AyahRange {
            channel.repeat.set_from_mode(RepeatMode::Off);
        }
        channel.status = PlaybackStatus::Paused;
        channel.loading_auto_play = false;
        let mut effects = vec![AudioEffect::Pause { source }];
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// [`Self::complete_repeat_studio_and_pause`] at the natural end of the audio: the track is
    /// finished, so the next Play loads instead of resuming a player that is at its end.
    pub fn complete_repeat_studio_at_track_end(
        &mut self,
        source: AudioSourceKind,
    ) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let channel = self.primary_channel_mut(source);
        if channel.repeat.as_repeat_mode() == RepeatMode::AyahRange {
            channel.repeat.set_from_mode(RepeatMode::Off);
        }
        channel.loading_auto_play = false;
        channel.finish();
        let mut effects = vec![AudioEffect::Pause { source }];
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Clears `RepeatMode::AyahRange` back to `RepeatMode::Off` on `source` without pausing.
    pub fn clear_repeat_mode_if_ayah_range(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let channel = self.primary_channel_mut(source);
        if channel.repeat.as_repeat_mode() != RepeatMode::AyahRange {
            return Vec::new();
        }
        channel.repeat.set_from_mode(RepeatMode::Off);
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Cycles the active channel's repeat mode in exact `origin/develop` order:
    /// `Off -> All -> One -> Off`.
    pub fn cycle_repeat_mode(&mut self) -> Vec<AudioEffect> {
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        let current = match source {
            AudioSourceKind::Main => self.main.repeat.as_repeat_mode(),
            AudioSourceKind::Mushaf => self.mushaf.repeat.as_repeat_mode(),
            AudioSourceKind::Adhkar => self.adhkar.repeat_mode,
            AudioSourceKind::Ambient => return Vec::new(),
        };
        self.handle_set_repeat_mode(next_repeat_mode(current))
    }

    // ── Complete Queue Management (Play Next, Add, Remove, Reorder, Jump, Clear, Shuffle) ──

    /// Inserts `track` immediately after the active track on `source` (`Main` or `Mushaf`).
    ///
    /// If the queue was empty, cues `track` paused at index `0` without stealing lock-screen
    /// ownership from another active channel.
    pub fn queue_play_next(
        &mut self,
        source: AudioSourceKind,
        mut track: AudioTrack,
    ) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        track.source = source;
        let was_empty = self.primary_channel(source).queue.is_empty();
        if was_empty {
            return self.handle_load_queue(source, vec![track], 0, false);
        }
        self.primary_channel_mut(source).queue.play_next(track);
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Appends `tracks` to `source`'s queue (`playerStore.ts::addToQueue`).
    ///
    /// When the queue had no current track, cues index `0` paused without stealing ownership
    /// from another active channel.
    pub fn queue_add(
        &mut self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
    ) -> Vec<AudioEffect> {
        if tracks.is_empty() || !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let normalized: Vec<AudioTrack> = tracks
            .into_iter()
            .map(|mut t| {
                t.source = source;
                t
            })
            .collect();
        if self.primary_channel(source).queue.is_empty() {
            return self.handle_load_queue(source, normalized, 0, false);
        }
        self.primary_channel_mut(source)
            .queue
            .enqueue_many(normalized);
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Removes the item at `index` from `source`'s queue (`services/player/store/queueRemoval.ts`).
    pub fn queue_remove(&mut self, source: AudioSourceKind, index: usize) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let was_running = self.primary_channel(source).is_actively_running();
        let Some((_removed, outcome)) = self
            .primary_channel_mut(source)
            .queue
            .remove_with_outcome(index)
        else {
            return Vec::new();
        };

        let mut effects = Vec::new();
        match outcome {
            QueueRemovalOutcome::NoChange => {}
            QueueRemovalOutcome::Emptied => {
                let channel = self.primary_channel_mut(source);
                channel.status = PlaybackStatus::Idle;
                channel.loading_auto_play = false;
                channel.position_ms = 0;
                channel.duration_ms = 0;
                channel.error_message = None;
                effects.push(AudioEffect::Stop { source });
                if self.active_source == Some(source) {
                    self.active_source = None;
                    effects.push(AudioEffect::ClearLockScreen);
                }
            }
            QueueRemovalOutcome::CurrentUnchanged => {
                if self.active_source == Some(source) {
                    self.push_lock_screen_update(&mut effects);
                }
            }
            QueueRemovalOutcome::NewCurrent { track, .. } => {
                let track = *track;
                let is_active = self.active_source == Some(source);
                let may_load = self.paused_cue_may_claim(source);
                let channel = self.primary_channel_mut(source);
                channel.position_ms = 0;
                channel.error_message = None;
                channel.sync_duration_from_current_track();
                if was_running && is_active {
                    channel.status = PlaybackStatus::Loading;
                    channel.loading_auto_play = true;
                    effects.push(AudioEffect::LoadAndPlay {
                        source,
                        track,
                        start_position_ms: 0,
                        playback_rate: channel.playback_rate,
                    });
                } else {
                    channel.status = PlaybackStatus::Paused;
                    channel.loading_auto_play = false;
                    if may_load {
                        effects.push(AudioEffect::LoadPaused {
                            source,
                            track,
                            start_position_ms: 0,
                            playback_rate: channel.playback_rate,
                        });
                    } else {
                        // Loading now would replace the owner's audio in the shared player.
                        channel.needs_reload = true;
                    }
                }
                if is_active {
                    self.push_lock_screen_update(&mut effects);
                }
            }
        }
        effects
    }

    /// Reorders item `from` to `to` in `source`'s queue while keeping the active track pinned.
    pub fn queue_reorder(
        &mut self,
        source: AudioSourceKind,
        from: usize,
        to: usize,
    ) -> BayaanResult<Vec<AudioEffect>> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Err(BayaanError::InvalidArgument {
                message: format!("queue_reorder unsupported for {source:?}"),
            });
        }
        self.primary_channel_mut(source).queue.reorder(from, to)?;
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        Ok(effects)
    }

    /// Jumps directly to `index` in `source`'s queue.
    pub fn queue_jump_to(
        &mut self,
        source: AudioSourceKind,
        index: usize,
        auto_play: bool,
    ) -> BayaanResult<Vec<AudioEffect>> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Err(BayaanError::InvalidArgument {
                message: format!("queue_jump_to unsupported for {source:?}"),
            });
        }
        let track = self
            .primary_channel_mut(source)
            .queue
            .jump_to(index)?
            .clone();

        let mut effects = Vec::new();
        let should_claim = auto_play || self.paused_cue_may_claim(source);
        if should_claim {
            self.pause_other_primary_if_running(source, &mut effects);
            if source != AudioSourceKind::Mushaf {
                self.pending_mushaf_handoff = None;
            }
            self.claim_ownership(source);
        }

        let channel = self.primary_channel_mut(source);
        channel.position_ms = 0;
        channel.error_message = None;
        channel.sync_duration_from_current_track();
        if auto_play {
            channel.status = PlaybackStatus::Loading;
            channel.loading_auto_play = true;
            effects.push(AudioEffect::LoadAndPlay {
                source,
                track,
                start_position_ms: 0,
                playback_rate: channel.playback_rate,
            });
        } else {
            channel.status = PlaybackStatus::Paused;
            channel.loading_auto_play = false;
            if should_claim {
                effects.push(AudioEffect::LoadPaused {
                    source,
                    track,
                    start_position_ms: 0,
                    playback_rate: channel.playback_rate,
                });
            } else {
                // Loading now would replace the owner's audio in the shared player.
                channel.needs_reload = true;
            }
        }

        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        Ok(effects)
    }

    /// Clears `source`'s queue completely.
    ///
    /// Enforces `LockScreenService.ts:503-507`: clearing `Main` pauses/stops `Main` and clears
    /// the lock screen ONLY if `Main` owned it (never disturbs active `Mushaf` or `Adhkar`).
    pub fn queue_clear(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        self.primary_channel_mut(source).close();

        let mut effects = vec![AudioEffect::Stop { source }];
        if self.active_source == Some(source) {
            self.active_source = None;
            self.pending_mushaf_handoff = None;
            effects.push(AudioEffect::ClearLockScreen);
        }
        effects
    }

    /// Removes all upcoming tracks strictly after the currently playing track ("Clear Up Next").
    pub fn queue_clear_up_next(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let removed = self.primary_channel_mut(source).queue.clear_up_next();
        let mut effects = Vec::new();
        if removed > 0 && self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Deterministically shuffles `source`'s queue using Fisher-Yates keeping current track at index 0.
    pub fn queue_shuffle(&mut self, source: AudioSourceKind, seed: u64) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        self.primary_channel_mut(source).queue.shuffle(seed);
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Restores pre-shuffle order on `source` while keeping the current track selected.
    pub fn queue_unshuffle(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        self.primary_channel_mut(source).queue.unshuffle();
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// One-shot Fisher-Yates shuffle of upcoming tracks (`current_index + 1..`), keeping
    /// `0..=current_index` untouched (`playerStore.ts::shuffleUpNext`).
    pub fn queue_shuffle_up_next(
        &mut self,
        source: AudioSourceKind,
        seed: u64,
    ) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        self.primary_channel_mut(source).queue.shuffle_up_next(seed);
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Starts or swaps the independent `Ambient` overlay soundscape.
    ///
    /// Invariant: NEVER alters `active_source`, NEVER pauses `Main`/`Mushaf`/`Adhkar`,
    /// and NEVER emits `UpdateLockScreen` or `ClearLockScreen`.
    pub fn set_ambient_track(
        &mut self,
        mut track: AudioTrack,
        auto_play: bool,
        volume: f32,
    ) -> Vec<AudioEffect> {
        track.source = AudioSourceKind::Ambient;
        let clamped_vol = clamp_volume(volume);
        self.ambient.track = Some(track.clone());
        self.ambient.is_playing = auto_play;
        self.ambient.volume = clamped_vol;

        let mut effects = vec![AudioEffect::SetAmbientVolume {
            volume: clamped_vol,
        }];
        if auto_play {
            effects.push(AudioEffect::LoadAndPlay {
                source: AudioSourceKind::Ambient,
                track,
                start_position_ms: 0,
                playback_rate: DEFAULT_PLAYBACK_SPEED,
            });
        } else {
            effects.push(AudioEffect::LoadPaused {
                source: AudioSourceKind::Ambient,
                track,
                start_position_ms: 0,
                playback_rate: DEFAULT_PLAYBACK_SPEED,
            });
        }
        effects
    }

    /// Plays or pauses the `Ambient` overlay without touching lock-screen ownership.
    pub fn set_ambient_playing(&mut self, playing: bool) -> Vec<AudioEffect> {
        if self.ambient.track.is_none() {
            return Vec::new();
        }
        self.ambient.is_playing = playing;
        if playing {
            vec![AudioEffect::Resume {
                source: AudioSourceKind::Ambient,
            }]
        } else {
            vec![AudioEffect::Pause {
                source: AudioSourceKind::Ambient,
            }]
        }
    }

    /// Sets the `Ambient` overlay volume (`0.0..=1.0`) without touching lock-screen ownership.
    pub fn set_ambient_volume(&mut self, volume: f32) -> Vec<AudioEffect> {
        let clamped = clamp_volume(volume);
        self.ambient.volume = clamped;
        vec![AudioEffect::SetAmbientVolume { volume: clamped }]
    }

    /// Stops and clears the `Ambient` overlay without touching lock-screen ownership.
    pub fn stop_ambient(&mut self) -> Vec<AudioEffect> {
        self.ambient.track = None;
        self.ambient.is_playing = false;
        vec![AudioEffect::Stop {
            source: AudioSourceKind::Ambient,
        }]
    }

    /// Activates or cancels the sleep timer (`EndOfSurah` or `Minutes(u32)`).
    pub fn set_sleep_timer(&mut self, timer: Option<SleepTimer>) -> BayaanResult<()> {
        match timer {
            Some(t) => self.sleep_timer.set(t),
            None => {
                self.sleep_timer.cancel();
                Ok(())
            }
        }
    }

    /// Puts the `Main` player's speed and repeat mode back to their defaults and cancels the
    /// sleep timer, whether or not a source is active (`playerStore.ts::cleanup`).
    pub(crate) fn reset_playback_settings(&mut self) -> Vec<AudioEffect> {
        self.sleep_timer.cancel();
        self.main.repeat.set_from_mode(RepeatMode::Off);
        self.main.playback_rate = DEFAULT_PLAYBACK_SPEED;
        let mut effects = Vec::new();
        if self.active_source == Some(AudioSourceKind::Main) {
            effects.push(AudioEffect::SetPlaybackRate {
                source: AudioSourceKind::Main,
                rate: DEFAULT_PLAYBACK_SPEED,
            });
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Advances a `Minutes` sleep timer by `elapsed_ms`.
    ///
    /// When the timer expires, pauses the active primary source and updates the lock screen.
    pub fn on_sleep_timer_tick(&mut self, elapsed_ms: u64) -> Vec<AudioEffect> {
        if !self.sleep_timer.tick(elapsed_ms) {
            return Vec::new();
        }
        self.handle_pause()
    }

    /// Notifies the coordinator that `source` finished loading and is ready/playing.
    pub fn on_track_ready(
        &mut self,
        source: AudioSourceKind,
        duration_ms: u64,
    ) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient || self.needs_reload(source) {
            return Vec::new();
        }
        let mut effects = Vec::new();
        match source {
            AudioSourceKind::Main => {
                self.main.duration_ms = duration_ms;
                self.main.error_message = None;
                if self.main.status == PlaybackStatus::Loading {
                    self.main.status = if self.main.loading_auto_play {
                        PlaybackStatus::Playing
                    } else {
                        PlaybackStatus::Paused
                    };
                }
                self.main.loading_auto_play = false;
            }
            AudioSourceKind::Mushaf => {
                self.mushaf.duration_ms = duration_ms;
                self.mushaf.error_message = None;
                self.pending_mushaf_handoff = None;
                if self.mushaf.status == PlaybackStatus::Loading {
                    self.mushaf.status = if self.mushaf.loading_auto_play {
                        PlaybackStatus::Playing
                    } else {
                        PlaybackStatus::Paused
                    };
                }
                self.mushaf.loading_auto_play = false;
            }
            AudioSourceKind::Adhkar => {
                self.adhkar.duration_ms = duration_ms;
                self.adhkar.error_message = None;
                if self.adhkar.status == PlaybackStatus::Loading {
                    self.adhkar.status = if self.adhkar.loading_auto_play {
                        PlaybackStatus::Playing
                    } else {
                        PlaybackStatus::Paused
                    };
                }
                self.adhkar.loading_auto_play = false;
            }
            AudioSourceKind::Ambient => {}
        }

        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Notifies the coordinator of buffering transitions on `source`.
    pub fn on_buffering(&mut self, source: AudioSourceKind, buffering: bool) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient {
            return Vec::new();
        }
        let status_slot = match source {
            AudioSourceKind::Main => &mut self.main.status,
            AudioSourceKind::Mushaf => &mut self.mushaf.status,
            AudioSourceKind::Adhkar => &mut self.adhkar.status,
            AudioSourceKind::Ambient => return Vec::new(),
        };
        let prev = *status_slot;
        if buffering
            && matches!(
                *status_slot,
                PlaybackStatus::Playing | PlaybackStatus::Loading
            )
        {
            *status_slot = PlaybackStatus::Buffering;
        } else if !buffering && *status_slot == PlaybackStatus::Buffering {
            *status_slot = PlaybackStatus::Playing;
        }
        if *status_slot == prev {
            return Vec::new();
        }
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Records an external OS pause (headphones unplugged, interruption, another app) on `source`
    /// without emitting a redundant imperative `Pause` effect.
    pub fn on_external_pause(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient {
            return Vec::new();
        }
        let was_running = match source {
            AudioSourceKind::Main => self.main.is_actively_running(),
            AudioSourceKind::Mushaf => self.mushaf.is_actively_running(),
            AudioSourceKind::Adhkar => self.adhkar.is_actively_running(),
            AudioSourceKind::Ambient => false,
        };
        if !was_running {
            return Vec::new();
        }
        self.set_channel_paused(source);
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Updates the current playback position of `source` (milliseconds).
    pub fn on_position_update(
        &mut self,
        source: AudioSourceKind,
        position_ms: u64,
    ) -> Vec<AudioEffect> {
        if self.ignores_position(source) {
            return Vec::new();
        }
        match source {
            AudioSourceKind::Main => self.main.position_ms = position_ms,
            AudioSourceKind::Mushaf => self.mushaf.position_ms = position_ms,
            AudioSourceKind::Adhkar => self.adhkar.position_ms = position_ms,
            AudioSourceKind::Ambient => {}
        }
        Vec::new()
    }

    /// Handles a native player load failure on `source`.
    ///
    /// Enforces RN #503 invariant: if `Mushaf` fails before it is ready, restores `Main`
    /// (or the prior primary owner) cleanly into `Paused` — or falls back to `Idle` +
    /// `ClearLockScreen` when no prior owner exists.
    pub fn on_load_failed(
        &mut self,
        source: AudioSourceKind,
        error: impl Into<String>,
    ) -> Vec<AudioEffect> {
        let error_msg = error.into();
        if source == AudioSourceKind::Ambient {
            self.ambient.is_playing = false;
            return vec![AudioEffect::Stop {
                source: AudioSourceKind::Ambient,
            }];
        }

        let mut effects = vec![AudioEffect::Stop { source }];
        // A player that was not asked to play has nothing to report (`handleSourceError`). The
        // `Stop` empties it, so the next Play loads again and reports its own failure.
        if self.failure_is_silent(source) {
            self.mark_needs_reload(source);
            return effects;
        }
        self.last_error = Some(error_msg.clone());

        match source {
            AudioSourceKind::Mushaf => {
                let handoff = self.pending_mushaf_handoff.take();
                // Native buffering reports move the status on before the track is ever ready.
                let never_ready = self.mushaf.status == PlaybackStatus::Loading
                    || self.mushaf.loading_auto_play
                    || handoff.is_some();
                self.mushaf.loading_auto_play = false;
                self.mushaf.error_message = Some(error_msg);

                if never_ready && self.active_source == Some(AudioSourceKind::Mushaf) {
                    self.mushaf.status = PlaybackStatus::Idle;
                    if let Some(h) = handoff
                        && self.channel_has_track(h.restore_source)
                    {
                        self.set_channel_paused(h.restore_source);
                        self.mark_needs_reload(h.restore_source);
                        self.claim_ownership(h.restore_source);
                        self.push_lock_screen_update(&mut effects);
                        return effects;
                    }
                    // No prior owner to restore -> cleanly transition Loading -> Idle.
                    self.active_source = None;
                    effects.push(AudioEffect::ClearLockScreen);
                    return effects;
                }

                self.mushaf.status = PlaybackStatus::Error;
                if self.active_source == Some(AudioSourceKind::Mushaf) {
                    self.push_lock_screen_update(&mut effects);
                }
            }
            AudioSourceKind::Main => {
                self.main.loading_auto_play = false;
                self.main.status = PlaybackStatus::Error;
                self.main.error_message = Some(error_msg);
                if self.active_source == Some(AudioSourceKind::Main) {
                    self.push_lock_screen_update(&mut effects);
                }
            }
            AudioSourceKind::Adhkar => {
                self.adhkar.loading_auto_play = false;
                self.adhkar.status = PlaybackStatus::Error;
                self.adhkar.error_message = Some(error_msg);
                if self.active_source == Some(AudioSourceKind::Adhkar) {
                    self.push_lock_screen_update(&mut effects);
                }
            }
            AudioSourceKind::Ambient => {}
        }

        effects
    }

    /// Whether a load failure on `source` goes unreported: `Main` or `Adhkar` was not playing
    /// or about to. A failed Mushaf load always hands the lock screen back and says so.
    pub(crate) fn failure_is_silent(&self, source: AudioSourceKind) -> bool {
        match source {
            AudioSourceKind::Main => !self.main.is_actively_running(),
            AudioSourceKind::Adhkar => !self.adhkar.is_actively_running(),
            AudioSourceKind::Mushaf | AudioSourceKind::Ambient => false,
        }
    }

    /// Handles end-of-track completion on `source`.
    ///
    /// Executes sleep timer (`EndOfSurah`), Adhkar repetition/advancement, Hifz verse
    /// A-B repeat, single/all repeat, and continuous surah/verse queue progression.
    pub fn on_track_ended(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient {
            // Ambient loops cleanly if still playing.
            if self.ambient.is_playing
                && let Some(track) = self.ambient.track.clone()
            {
                return vec![AudioEffect::LoadAndPlay {
                    source: AudioSourceKind::Ambient,
                    track,
                    start_position_ms: 0,
                    playback_rate: DEFAULT_PLAYBACK_SPEED,
                }];
            }
            return Vec::new();
        }

        // Ignore stale end callbacks from non-active channels.
        if self.active_source != Some(source) {
            return Vec::new();
        }

        match source {
            AudioSourceKind::Adhkar => self.on_adhkar_track_ended(),
            AudioSourceKind::Main | AudioSourceKind::Mushaf => self.on_primary_track_ended(source),
            AudioSourceKind::Ambient => Vec::new(),
        }
    }

    fn on_primary_track_ended(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        let mut effects = Vec::new();

        // Determine if completing this track completes a surah (for SleepTimer::EndOfSurah).
        let is_surah_boundary = {
            let channel = self.primary_channel(source);
            let cur_surah = channel.queue.current_track().and_then(|t| t.surah);
            let cur_ayah = channel.queue.current_track().and_then(|t| t.ayah);
            let next_surah = channel
                .queue
                .tracks()
                .get(channel.queue.current_index() + 1)
                .and_then(|t| t.surah);
            // Whole-surah track (ayah is None), or transition to a different surah, or end of queue.
            cur_ayah.is_none() || cur_surah != next_surah
        };

        if is_surah_boundary && self.sleep_timer.on_surah_ended() {
            let channel = self.primary_channel_mut(source);
            channel.finish();
            effects.push(AudioEffect::Pause { source });
            self.push_lock_screen_update(&mut effects);
            return effects;
        }

        let decision = {
            let channel = self.primary_channel_mut(source);
            let current_verse = channel.queue.current_verse_key();
            channel.repeat.on_track_finished(
                channel.queue.current_index(),
                channel.queue.len(),
                current_verse,
            )
        };

        match decision {
            RepeatDecision::RepeatCurrent => {
                // The native player still holds the finished track, so it is rewound rather than
                // loaded (and streamed) again (`handleTrackEnd`).
                if !self.primary_channel(source).must_load_to_play() {
                    return self.seek_and_resume_source(source, 0);
                }
                let channel = self.primary_channel_mut(source);
                channel.position_ms = 0;
                channel.status = PlaybackStatus::Loading;
                channel.loading_auto_play = true;
                if let Some(track) = channel.queue.current_track().cloned() {
                    effects.push(AudioEffect::LoadAndPlay {
                        source,
                        track,
                        start_position_ms: 0,
                        playback_rate: channel.playback_rate,
                    });
                }
            }
            RepeatDecision::AdvanceTo(next_idx) => {
                let channel = self.primary_channel_mut(source);
                if let Ok(next_track) = channel.queue.jump_to(next_idx).cloned() {
                    channel.position_ms = 0;
                    channel.sync_duration_from_current_track();
                    channel.status = PlaybackStatus::Loading;
                    channel.loading_auto_play = true;
                    effects.push(AudioEffect::LoadAndPlay {
                        source,
                        track: next_track,
                        start_position_ms: 0,
                        playback_rate: channel.playback_rate,
                    });
                }
            }
            RepeatDecision::RestartVerseRange { start } => {
                let channel = self.primary_channel_mut(source);
                if let Some(start_idx) = channel.queue.find_verse_index(start)
                    && let Ok(start_track) = channel.queue.jump_to(start_idx).cloned()
                {
                    channel.position_ms = 0;
                    channel.sync_duration_from_current_track();
                    channel.status = PlaybackStatus::Loading;
                    channel.loading_auto_play = true;
                    effects.push(AudioEffect::LoadAndPlay {
                        source,
                        track: start_track,
                        start_position_ms: 0,
                        playback_rate: channel.playback_rate,
                    });
                } else {
                    channel.finish();
                }
            }
            RepeatDecision::RangeComplete | RepeatDecision::Stop => {
                let channel = self.primary_channel_mut(source);
                channel.finish();
            }
        }

        self.push_lock_screen_update(&mut effects);
        effects
    }

    fn on_adhkar_track_ended(&mut self) -> Vec<AudioEffect> {
        let mut effects = Vec::new();
        let Some(session) = self.adhkar.session.as_mut() else {
            return effects;
        };

        if session.current_repeat < session.repeat_count {
            session.current_repeat += 1;
            self.adhkar.position_ms = 0;
            self.adhkar.status = PlaybackStatus::Loading;
            self.adhkar.loading_auto_play = true;
            if let Some(track) = session.current_track().cloned() {
                effects.push(AudioEffect::LoadAndPlay {
                    source: AudioSourceKind::Adhkar,
                    track,
                    start_position_ms: 0,
                    playback_rate: self.adhkar.playback_rate,
                });
            }
        } else if self.adhkar.repeat_mode == RepeatMode::One {
            self.adhkar.position_ms = 0;
            self.adhkar.status = PlaybackStatus::Loading;
            self.adhkar.loading_auto_play = true;
            if let Some(track) = session.current_track().cloned() {
                effects.push(AudioEffect::LoadAndPlay {
                    source: AudioSourceKind::Adhkar,
                    track,
                    start_position_ms: 0,
                    playback_rate: self.adhkar.playback_rate,
                });
            }
        } else if session.current_index + 1 < session.total_items {
            session.current_index += 1;
            session.repeat_count = session
                .items
                .get(session.current_index)
                .map_or(1, |i| i.repeat_count.max(1));
            session.current_repeat = 1;
            self.adhkar.position_ms = 0;
            self.adhkar.sync_duration_from_current_item();
            self.adhkar.status = PlaybackStatus::Loading;
            self.adhkar.loading_auto_play = true;
            if let Some(track) = self
                .adhkar
                .session
                .as_ref()
                .and_then(AdhkarSession::current_track)
                .cloned()
            {
                effects.push(AudioEffect::LoadAndPlay {
                    source: AudioSourceKind::Adhkar,
                    track,
                    start_position_ms: 0,
                    playback_rate: self.adhkar.playback_rate,
                });
            }
        } else if self.adhkar.repeat_mode == RepeatMode::All && session.total_items > 1 {
            session.current_index = 0;
            session.repeat_count = session.items.first().map_or(1, |i| i.repeat_count.max(1));
            session.current_repeat = 1;
            self.adhkar.position_ms = 0;
            self.adhkar.sync_duration_from_current_item();
            self.adhkar.status = PlaybackStatus::Loading;
            self.adhkar.loading_auto_play = true;
            if let Some(track) = self
                .adhkar
                .session
                .as_ref()
                .and_then(AdhkarSession::current_track)
                .cloned()
            {
                effects.push(AudioEffect::LoadAndPlay {
                    source: AudioSourceKind::Adhkar,
                    track,
                    start_position_ms: 0,
                    playback_rate: self.adhkar.playback_rate,
                });
            }
        } else {
            self.adhkar.status = PlaybackStatus::Ended;
            self.adhkar.position_ms = 0;
        }

        self.push_lock_screen_update(&mut effects);
        effects
    }

    fn handle_play(&mut self) -> Vec<AudioEffect> {
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        let mut effects = Vec::new();
        match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                let channel = self.primary_channel_mut(source);
                if channel.status == PlaybackStatus::Ended {
                    channel.position_ms = 0;
                    // A finished surah goes on to what follows it; after the last one the queue
                    // starts again (`playerStore.ts::play`). A repeated surah or range stays on it.
                    if source == AudioSourceKind::Main
                        && matches!(
                            channel.repeat.policy(),
                            RepeatPolicy::Off | RepeatPolicy::All
                        )
                    {
                        let next = channel.queue.current_index() + 1;
                        let index = if next < channel.queue.len() { next } else { 0 };
                        if channel.queue.jump_to(index).is_ok() {
                            channel.sync_duration_from_current_track();
                        }
                    }
                }
                let Some(track) = channel.queue.current_track().cloned() else {
                    return effects;
                };
                if channel.must_load_to_play() {
                    channel.needs_reload = false;
                    channel.status = PlaybackStatus::Loading;
                    channel.loading_auto_play = true;
                    channel.error_message = None;
                    effects.push(AudioEffect::LoadAndPlay {
                        source,
                        track,
                        start_position_ms: channel.position_ms,
                        playback_rate: channel.playback_rate,
                    });
                } else {
                    channel.status = PlaybackStatus::Playing;
                    channel.error_message = None;
                    effects.push(AudioEffect::Resume { source });
                }
            }
            AudioSourceKind::Adhkar => {
                let Some(track) = self
                    .adhkar
                    .session
                    .as_ref()
                    .and_then(AdhkarSession::current_track)
                    .cloned()
                else {
                    return effects;
                };
                if self.adhkar.must_load_to_play() {
                    if self.adhkar.status == PlaybackStatus::Ended {
                        if let Some(session) = self.adhkar.session.as_mut() {
                            session.current_repeat = 1;
                        }
                        self.adhkar.position_ms = 0;
                    }
                    self.adhkar.needs_reload = false;
                    self.adhkar.status = PlaybackStatus::Loading;
                    self.adhkar.loading_auto_play = true;
                    self.adhkar.error_message = None;
                    effects.push(AudioEffect::LoadAndPlay {
                        source: AudioSourceKind::Adhkar,
                        track,
                        start_position_ms: self.adhkar.position_ms,
                        playback_rate: self.adhkar.playback_rate,
                    });
                } else {
                    self.adhkar.status = PlaybackStatus::Playing;
                    self.adhkar.error_message = None;
                    effects.push(AudioEffect::Resume {
                        source: AudioSourceKind::Adhkar,
                    });
                }
            }
            AudioSourceKind::Ambient => return effects,
        }

        self.push_lock_screen_update(&mut effects);
        effects
    }

    fn handle_pause(&mut self) -> Vec<AudioEffect> {
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        let mut effects = Vec::new();
        match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                let channel = self.primary_channel_mut(source);
                // `Paused` after an end or a failure would make the next Play resume a player
                // that has nothing left to play.
                if channel.is_actively_running() {
                    channel.status = PlaybackStatus::Paused;
                }
                channel.loading_auto_play = false;
                effects.push(AudioEffect::Pause { source });
            }
            AudioSourceKind::Adhkar => {
                if self.adhkar.is_actively_running() {
                    self.adhkar.status = PlaybackStatus::Paused;
                }
                self.adhkar.loading_auto_play = false;
                effects.push(AudioEffect::Pause {
                    source: AudioSourceKind::Adhkar,
                });
            }
            AudioSourceKind::Ambient => return effects,
        }

        self.push_lock_screen_update(&mut effects);
        effects
    }

    fn handle_toggle_play_pause(&mut self) -> Vec<AudioEffect> {
        let is_running = match self.active_source {
            Some(AudioSourceKind::Main) => self.main.is_actively_running(),
            Some(AudioSourceKind::Mushaf) => self.mushaf.is_actively_running(),
            Some(AudioSourceKind::Adhkar) => self.adhkar.is_actively_running(),
            Some(AudioSourceKind::Ambient) | None => return Vec::new(),
        };
        if is_running {
            self.handle_pause()
        } else {
            self.handle_play()
        }
    }

    fn handle_stop(&mut self) -> Vec<AudioEffect> {
        let Some(source) = self.active_source.take() else {
            return Vec::new();
        };
        self.pending_mushaf_handoff = None;
        match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                self.primary_channel_mut(source).close()
            }
            AudioSourceKind::Adhkar => {
                // Stop ends the session (`sessionReducer.ts`), so nothing describes it any more.
                self.adhkar.session = None;
                self.adhkar.status = PlaybackStatus::Idle;
                self.adhkar.loading_auto_play = false;
                self.adhkar.position_ms = 0;
            }
            AudioSourceKind::Ambient => return Vec::new(),
        }
        vec![AudioEffect::Stop { source }, AudioEffect::ClearLockScreen]
    }

    fn handle_seek(&mut self, position_ms: u64) -> Vec<AudioEffect> {
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        let clamped_pos = match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                let channel = self.primary_channel_mut(source);
                let pos = if channel.duration_ms > 0 {
                    position_ms.min(channel.duration_ms)
                } else {
                    position_ms
                };
                channel.position_ms = pos;
                if channel.status == PlaybackStatus::Ended {
                    channel.status = PlaybackStatus::Paused;
                }
                pos
            }
            AudioSourceKind::Adhkar => {
                let pos = if self.adhkar.duration_ms > 0 {
                    position_ms.min(self.adhkar.duration_ms)
                } else {
                    position_ms
                };
                self.adhkar.position_ms = pos;
                if self.adhkar.status == PlaybackStatus::Ended {
                    self.adhkar.status = PlaybackStatus::Paused;
                }
                pos
            }
            AudioSourceKind::Ambient => return Vec::new(),
        };

        let mut effects = vec![AudioEffect::SeekToMs {
            source,
            position_ms: clamped_pos,
        }];
        self.push_lock_screen_update(&mut effects);
        effects
    }

    fn handle_skip_next(&mut self) -> Vec<AudioEffect> {
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        let mut effects = Vec::new();

        match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                let channel = self.primary_channel_mut(source);
                let policy = channel.repeat.policy();
                // Next and Previous start the main player even from a pause (`playerStore.ts`).
                let auto_play = source == AudioSourceKind::Main || channel.is_actively_running();
                if let Some(next_track) = channel.queue.skip_next(policy).cloned() {
                    channel.position_ms = 0;
                    channel.sync_duration_from_current_track();
                    channel.error_message = None;
                    if auto_play {
                        channel.status = PlaybackStatus::Loading;
                        channel.loading_auto_play = true;
                        effects.push(AudioEffect::LoadAndPlay {
                            source,
                            track: next_track,
                            start_position_ms: 0,
                            playback_rate: channel.playback_rate,
                        });
                    } else {
                        channel.status = PlaybackStatus::Paused;
                        channel.loading_auto_play = false;
                        effects.push(AudioEffect::LoadPaused {
                            source,
                            track: next_track,
                            start_position_ms: 0,
                            playback_rate: channel.playback_rate,
                        });
                    }
                    self.push_lock_screen_update(&mut effects);
                }
            }
            AudioSourceKind::Adhkar => {
                let was_running = self.adhkar.is_actively_running();
                let repeat_all = self.adhkar.repeat_mode == RepeatMode::All;
                let moved = if let Some(session) = self.adhkar.session.as_mut() {
                    if session.current_index + 1 < session.total_items {
                        session.current_index += 1;
                        session.repeat_count = session
                            .items
                            .get(session.current_index)
                            .map_or(1, |i| i.repeat_count.max(1));
                        session.current_repeat = 1;
                        true
                    } else if repeat_all && session.total_items > 1 {
                        session.current_index = 0;
                        session.repeat_count =
                            session.items.first().map_or(1, |i| i.repeat_count.max(1));
                        session.current_repeat = 1;
                        true
                    } else {
                        false
                    }
                } else {
                    false
                };

                if moved {
                    self.adhkar.position_ms = 0;
                    self.adhkar.error_message = None;
                    self.adhkar.sync_duration_from_current_item();
                    if let Some(track) = self
                        .adhkar
                        .session
                        .as_ref()
                        .and_then(AdhkarSession::current_track)
                        .cloned()
                    {
                        if was_running {
                            self.adhkar.status = PlaybackStatus::Loading;
                            self.adhkar.loading_auto_play = true;
                            effects.push(AudioEffect::LoadAndPlay {
                                source: AudioSourceKind::Adhkar,
                                track,
                                start_position_ms: 0,
                                playback_rate: self.adhkar.playback_rate,
                            });
                        } else {
                            self.adhkar.status = PlaybackStatus::Paused;
                            self.adhkar.loading_auto_play = false;
                            effects.push(AudioEffect::LoadPaused {
                                source: AudioSourceKind::Adhkar,
                                track,
                                start_position_ms: 0,
                                playback_rate: self.adhkar.playback_rate,
                            });
                        }
                    }
                }
                // Always emit lock-screen refresh so capabilities (`can_next`) reflect bounds accurately.
                self.push_lock_screen_update(&mut effects);
            }
            AudioSourceKind::Ambient => {}
        }

        effects
    }

    fn handle_skip_previous(&mut self) -> Vec<AudioEffect> {
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        let mut effects = Vec::new();

        match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                let channel = self.primary_channel_mut(source);
                if source == AudioSourceKind::Main
                    && channel.position_ms > SKIP_PREVIOUS_REWIND_THRESHOLD_MS
                {
                    channel.position_ms = 0;
                    effects.push(AudioEffect::SeekToMs {
                        source,
                        position_ms: 0,
                    });
                    self.push_lock_screen_update(&mut effects);
                    return effects;
                }
                let policy = channel.repeat.policy();
                // Next and Previous start the main player even from a pause (`playerStore.ts`).
                let auto_play = source == AudioSourceKind::Main || channel.is_actively_running();
                if let Some(prev_track) = channel.queue.skip_previous(policy).cloned() {
                    channel.position_ms = 0;
                    channel.sync_duration_from_current_track();
                    channel.error_message = None;
                    if auto_play {
                        channel.status = PlaybackStatus::Loading;
                        channel.loading_auto_play = true;
                        effects.push(AudioEffect::LoadAndPlay {
                            source,
                            track: prev_track,
                            start_position_ms: 0,
                            playback_rate: channel.playback_rate,
                        });
                    } else {
                        channel.status = PlaybackStatus::Paused;
                        channel.loading_auto_play = false;
                        effects.push(AudioEffect::LoadPaused {
                            source,
                            track: prev_track,
                            start_position_ms: 0,
                            playback_rate: channel.playback_rate,
                        });
                    }
                    self.push_lock_screen_update(&mut effects);
                } else if channel.position_ms > 0
                    || (source == AudioSourceKind::Main && channel.queue.current_track().is_some())
                {
                    channel.position_ms = 0;
                    // As after a seek, a finished track is a paused one again.
                    if channel.status == PlaybackStatus::Ended {
                        channel.status = PlaybackStatus::Paused;
                    }
                    effects.push(AudioEffect::SeekToMs {
                        source,
                        position_ms: 0,
                    });
                    self.push_lock_screen_update(&mut effects);
                }
            }
            AudioSourceKind::Adhkar => {
                let was_running = self.adhkar.is_actively_running();
                let repeat_all = self.adhkar.repeat_mode == RepeatMode::All;
                let moved = if let Some(session) = self.adhkar.session.as_mut() {
                    if session.current_index > 0 {
                        session.current_index -= 1;
                        session.repeat_count = session
                            .items
                            .get(session.current_index)
                            .map_or(1, |i| i.repeat_count.max(1));
                        session.current_repeat = 1;
                        true
                    } else if repeat_all && session.total_items > 1 {
                        session.current_index = session.total_items - 1;
                        session.repeat_count = session
                            .items
                            .get(session.current_index)
                            .map_or(1, |i| i.repeat_count.max(1));
                        session.current_repeat = 1;
                        true
                    } else {
                        false
                    }
                } else {
                    false
                };

                if moved {
                    self.adhkar.position_ms = 0;
                    self.adhkar.error_message = None;
                    self.adhkar.sync_duration_from_current_item();
                    if let Some(track) = self
                        .adhkar
                        .session
                        .as_ref()
                        .and_then(AdhkarSession::current_track)
                        .cloned()
                    {
                        if was_running {
                            self.adhkar.status = PlaybackStatus::Loading;
                            self.adhkar.loading_auto_play = true;
                            effects.push(AudioEffect::LoadAndPlay {
                                source: AudioSourceKind::Adhkar,
                                track,
                                start_position_ms: 0,
                                playback_rate: self.adhkar.playback_rate,
                            });
                        } else {
                            self.adhkar.status = PlaybackStatus::Paused;
                            self.adhkar.loading_auto_play = false;
                            effects.push(AudioEffect::LoadPaused {
                                source: AudioSourceKind::Adhkar,
                                track,
                                start_position_ms: 0,
                                playback_rate: self.adhkar.playback_rate,
                            });
                        }
                    }
                } else if self.adhkar.position_ms > 0 {
                    self.adhkar.position_ms = 0;
                    effects.push(AudioEffect::SeekToMs {
                        source: AudioSourceKind::Adhkar,
                        position_ms: 0,
                    });
                }
                self.push_lock_screen_update(&mut effects);
            }
            AudioSourceKind::Ambient => {}
        }

        effects
    }

    fn handle_set_rate(&mut self, rate: f32) -> Vec<AudioEffect> {
        let clamped = clamp_playback_speed(rate);
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        match source {
            AudioSourceKind::Main => self.main.playback_rate = clamped,
            AudioSourceKind::Mushaf => self.mushaf.playback_rate = clamped,
            AudioSourceKind::Adhkar => self.adhkar.playback_rate = clamped,
            AudioSourceKind::Ambient => return Vec::new(),
        }
        let mut effects = vec![AudioEffect::SetPlaybackRate {
            source,
            rate: clamped,
        }];
        self.push_lock_screen_update(&mut effects);
        effects
    }

    fn handle_set_repeat_mode(&mut self, mode: RepeatMode) -> Vec<AudioEffect> {
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        match source {
            AudioSourceKind::Main => self.main.repeat.set_from_mode(mode),
            AudioSourceKind::Mushaf => self.mushaf.repeat.set_from_mode(mode),
            AudioSourceKind::Adhkar => self.adhkar.repeat_mode = mode,
            AudioSourceKind::Ambient => return Vec::new(),
        }
        let mut effects = Vec::new();
        self.push_lock_screen_update(&mut effects);
        effects
    }

    fn handle_load_queue(
        &mut self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
        start_index: usize,
        auto_play: bool,
    ) -> Vec<AudioEffect> {
        // Ambient overlay NEVER claims lock-screen ownership or interrupts primary channels.
        if source == AudioSourceKind::Ambient {
            let Some(track) = tracks.get(start_index).or_else(|| tracks.first()).cloned() else {
                return self.stop_ambient();
            };
            let vol = self.ambient.volume;
            return self.set_ambient_track(track, auto_play, vol);
        }

        if tracks.is_empty() {
            return Vec::new();
        }

        if source == AudioSourceKind::Adhkar {
            let clamped_start = start_index.min(tracks.len() - 1);
            let category_title = tracks[clamped_start].subtitle.clone();
            let items: Vec<AdhkarItemSpec> = tracks
                .into_iter()
                .map(|t| AdhkarItemSpec::new(t, 1))
                .collect();
            return self
                .start_adhkar_session("adhkar", category_title, items, clamped_start, auto_play)
                .unwrap_or_default();
        }

        let normalized_tracks: Vec<AudioTrack> = tracks
            .into_iter()
            .map(|mut t| {
                t.source = source;
                t
            })
            .collect();

        let mut effects = Vec::new();
        let previous_owner = self.active_source;

        // RN #503 guard: a paused cue (`auto_play == false`) for a non-active source
        // NEVER steals lock-screen ownership from the active owner (especially Mushaf!).
        let should_claim_ownership = auto_play || self.paused_cue_may_claim(source);

        if should_claim_ownership {
            if source == AudioSourceKind::Mushaf
                && let Some(prev) = previous_owner
                && prev != AudioSourceKind::Mushaf
            {
                self.pending_mushaf_handoff = Some(PendingMushafHandoff {
                    restore_source: prev,
                });
            } else if source != AudioSourceKind::Mushaf {
                self.pending_mushaf_handoff = None;
            }

            // Pause whichever primary source was running without flashing any third channel
            // (e.g. Adhkar -> Mushaf pauses Adhkar directly and NEVER flashes Main).
            self.pause_other_primary_if_running(source, &mut effects);
            self.claim_ownership(source);
        }

        let channel = self.primary_channel_mut(source);
        channel.queue = AudioQueue::from_tracks(normalized_tracks, start_index);
        channel.position_ms = 0;
        channel.error_message = None;
        channel.sync_duration_from_current_track();

        if let Some(track) = channel.queue.current_track().cloned() {
            if auto_play {
                channel.status = PlaybackStatus::Loading;
                channel.loading_auto_play = true;
                effects.push(AudioEffect::LoadAndPlay {
                    source,
                    track,
                    start_position_ms: 0,
                    playback_rate: channel.playback_rate,
                });
            } else {
                channel.status = PlaybackStatus::Paused;
                channel.loading_auto_play = false;
                if should_claim_ownership {
                    effects.push(AudioEffect::LoadPaused {
                        source,
                        track,
                        start_position_ms: 0,
                        playback_rate: channel.playback_rate,
                    });
                } else {
                    // Loading now would replace the owner's audio in the shared player.
                    channel.needs_reload = true;
                }
            }
        }

        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }

        effects
    }

    fn handle_activate_source(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        // Ambient NEVER owns the lock screen, and an empty channel cannot steal ownership.
        if source == AudioSourceKind::Ambient || !self.channel_has_track(source) {
            return Vec::new();
        }
        if self.active_source == Some(source) {
            let mut effects = Vec::new();
            self.push_lock_screen_update(&mut effects);
            return effects;
        }
        let mut effects = Vec::new();
        self.pause_other_primary_if_running(source, &mut effects);
        if source != AudioSourceKind::Mushaf {
            self.pending_mushaf_handoff = None;
        }
        self.claim_ownership(source);
        self.push_lock_screen_update(&mut effects);
        effects
    }

    fn handle_release_source(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient {
            return self.stop_ambient();
        }
        let mut effects = Vec::new();
        match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                let channel = self.primary_channel_mut(source);
                if channel.is_actively_running() {
                    effects.push(AudioEffect::Pause { source });
                }
                channel.status = PlaybackStatus::Idle;
                channel.loading_auto_play = false;
            }
            AudioSourceKind::Adhkar => {
                if self.adhkar.is_actively_running() {
                    effects.push(AudioEffect::Pause {
                        source: AudioSourceKind::Adhkar,
                    });
                }
                self.adhkar.session = None;
                self.adhkar.status = PlaybackStatus::Idle;
                self.adhkar.loading_auto_play = false;
            }
            AudioSourceKind::Ambient => {}
        }

        // Releasing a source clears lock-screen ownership cleanly without silently
        // resurrecting/flashing a previously paused channel (e.g. Main during Adhkar -> Mushaf).
        if self.active_source == Some(source) {
            self.active_source = None;
            self.pending_mushaf_handoff = None;
            effects.push(AudioEffect::ClearLockScreen);
        }
        effects
    }

    fn pause_other_primary_if_running(
        &mut self,
        incoming: AudioSourceKind,
        effects: &mut Vec<AudioEffect>,
    ) {
        if incoming != AudioSourceKind::Main && self.main.is_actively_running() {
            self.main.status = PlaybackStatus::Paused;
            self.main.loading_auto_play = false;
            effects.push(AudioEffect::Pause {
                source: AudioSourceKind::Main,
            });
        }
        if incoming != AudioSourceKind::Mushaf && self.mushaf.is_actively_running() {
            self.mushaf.status = PlaybackStatus::Paused;
            self.mushaf.loading_auto_play = false;
            effects.push(AudioEffect::Pause {
                source: AudioSourceKind::Mushaf,
            });
        }
        if incoming != AudioSourceKind::Adhkar && self.adhkar.is_actively_running() {
            self.adhkar.status = PlaybackStatus::Paused;
            self.adhkar.loading_auto_play = false;
            effects.push(AudioEffect::Pause {
                source: AudioSourceKind::Adhkar,
            });
        }
    }

    fn channel_has_track(&self, source: AudioSourceKind) -> bool {
        match source {
            AudioSourceKind::Main => self.main.queue.current_track().is_some(),
            AudioSourceKind::Mushaf => self.mushaf.queue.current_track().is_some(),
            AudioSourceKind::Adhkar => self
                .adhkar
                .session
                .as_ref()
                .and_then(AdhkarSession::current_track)
                .is_some(),
            AudioSourceKind::Ambient => false,
        }
    }

    fn set_channel_paused(&mut self, source: AudioSourceKind) {
        match source {
            AudioSourceKind::Main => {
                // A finished queue stays finished, so Play still goes on from its end.
                if self.main.status != PlaybackStatus::Ended {
                    self.main.status = PlaybackStatus::Paused;
                }
                self.main.loading_auto_play = false;
            }
            AudioSourceKind::Mushaf => {
                self.mushaf.status = PlaybackStatus::Paused;
                self.mushaf.loading_auto_play = false;
            }
            AudioSourceKind::Adhkar => {
                self.adhkar.status = PlaybackStatus::Paused;
                self.adhkar.loading_auto_play = false;
            }
            AudioSourceKind::Ambient => {}
        }
    }

    fn mark_needs_reload(&mut self, source: AudioSourceKind) {
        match source {
            AudioSourceKind::Main => self.main.needs_reload = true,
            AudioSourceKind::Mushaf => self.mushaf.needs_reload = true,
            AudioSourceKind::Adhkar => self.adhkar.needs_reload = true,
            AudioSourceKind::Ambient => {}
        }
    }

    fn needs_reload(&self, source: AudioSourceKind) -> bool {
        match source {
            AudioSourceKind::Main => self.main.needs_reload,
            AudioSourceKind::Mushaf => self.mushaf.needs_reload,
            AudioSourceKind::Adhkar => self.adhkar.needs_reload,
            AudioSourceKind::Ambient => false,
        }
    }

    /// Whether native position reports for `source` do not describe where its track stands: the
    /// player holds other audio, was emptied after a failure, or finished the track.
    pub(crate) fn ignores_position(&self, source: AudioSourceKind) -> bool {
        let status = match source {
            AudioSourceKind::Main => self.main.status,
            AudioSourceKind::Mushaf => self.mushaf.status,
            AudioSourceKind::Adhkar => self.adhkar.status,
            AudioSourceKind::Ambient => return false,
        };
        self.needs_reload(source) || matches!(status, PlaybackStatus::Ended | PlaybackStatus::Error)
    }

    /// Whether Next (`forward`) or Previous would load, and so start, another `Main` track.
    pub(crate) fn skip_starts_main(&self, forward: bool) -> bool {
        if self.active_source != Some(AudioSourceKind::Main) {
            return false;
        }
        let policy = self.main.repeat.policy();
        if forward {
            self.main.queue.can_next(policy)
        } else {
            self.main.position_ms <= SKIP_PREVIOUS_REWIND_THRESHOLD_MS
                && self.main.queue.can_previous(policy)
        }
    }

    fn push_lock_screen_update(&self, effects: &mut Vec<AudioEffect>) {
        if let Some(metadata) = self.lock_screen_metadata() {
            effects.push(AudioEffect::UpdateLockScreen {
                metadata,
                capabilities: self.remote_capabilities(),
            });
        }
    }

    fn primary_channel(&self, source: AudioSourceKind) -> &PrimaryChannelState {
        match source {
            AudioSourceKind::Mushaf => &self.mushaf,
            AudioSourceKind::Main | AudioSourceKind::Adhkar | AudioSourceKind::Ambient => {
                &self.main
            }
        }
    }

    fn primary_channel_mut(&mut self, source: AudioSourceKind) -> &mut PrimaryChannelState {
        match source {
            AudioSourceKind::Mushaf => &mut self.mushaf,
            AudioSourceKind::Main | AudioSourceKind::Adhkar | AudioSourceKind::Ambient => {
                &mut self.main
            }
        }
    }
}

fn clamp_volume(volume: f32) -> f32 {
    if !volume.is_finite() {
        return DEFAULT_AMBIENT_VOLUME;
    }
    volume.clamp(0.0, 1.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn surah_track(source: AudioSourceKind, surah: u16, title: &str) -> AudioTrack {
        AudioTrack {
            id: format!("{source:?}-s{surah}"),
            source,
            title: title.to_owned(),
            subtitle: "Al-Quran".to_owned(),
            artist: "Mahmoud Khalil Al-Husary".to_owned(),
            url: format!("https://cdn.example/{surah:03}.mp3"),
            local_path: None,
            artwork_url: Some("https://cdn.example/husary.jpg".to_owned()),
            duration_ms: Some(120_000),
            surah: Some(surah),
            ayah: None,
            reciter_id: Some("husary".to_owned()),
            rewayah_id: Some("hafs".to_owned()),
        }
    }

    fn ayah_track(surah: u16, ayah: u16) -> AudioTrack {
        AudioTrack {
            id: format!("mushaf-{surah}:{ayah}"),
            source: AudioSourceKind::Mushaf,
            title: format!("Surah {surah} • Ayah {ayah}"),
            subtitle: "Mushaf Recitation".to_owned(),
            artist: "Al-Minshawi".to_owned(),
            url: format!("https://cdn.example/{surah:03}{ayah:03}.mp3"),
            local_path: None,
            artwork_url: None,
            duration_ms: Some(8_000),
            surah: Some(surah),
            ayah: Some(ayah),
            reciter_id: Some("minshawi".to_owned()),
            rewayah_id: Some("hafs".to_owned()),
        }
    }

    fn dhikr_item(idx: usize, title: &str, repeat_count: u16) -> AdhkarItemSpec {
        AdhkarItemSpec::new(
            AudioTrack {
                id: format!("dhikr-{idx}"),
                source: AudioSourceKind::Adhkar,
                title: title.to_owned(),
                subtitle: "Morning Adhkar".to_owned(),
                artist: "Hisnul Muslim".to_owned(),
                url: format!("https://cdn.example/dhikr/{idx}.mp3"),
                local_path: None,
                artwork_url: None,
                duration_ms: Some(15_000),
                surah: None,
                ayah: None,
                reciter_id: None,
                rewayah_id: None,
            },
            repeat_count,
        )
    }

    fn ambient_rain() -> AudioTrack {
        AudioTrack {
            id: "ambient-rain".to_owned(),
            source: AudioSourceKind::Ambient,
            title: "Soft Rain".to_owned(),
            subtitle: "Ambient".to_owned(),
            artist: "Bayaan".to_owned(),
            url: "asset://ambient/rain.mp3".to_owned(),
            local_path: Some("/ambient/rain.mp3".to_owned()),
            artwork_url: None,
            duration_ms: Some(60_000),
            surah: None,
            ayah: None,
            reciter_id: None,
            rewayah_id: None,
        }
    }

    fn last_lock_screen(
        effects: &[AudioEffect],
    ) -> Option<(&LockScreenMetadata, RemoteCapabilities)> {
        effects.iter().rev().find_map(|e| match e {
            AudioEffect::UpdateLockScreen {
                metadata,
                capabilities,
            } => Some((metadata, *capabilities)),
            _ => None,
        })
    }

    #[test]
    fn ambient_overlay_never_steals_lock_screen_from_main_mushaf_or_adhkar() {
        let mut coord = AudioCoordinator::new();

        // Ambient started when completely idle -> STILL never claims lock screen!
        let amb_idle = coord.set_ambient_track(ambient_rain(), true, 0.4);
        assert_eq!(coord.active_source(), None);
        assert!(coord.lock_screen_metadata().is_none());
        assert!(coord.ambient_state().is_playing);
        assert!(amb_idle.iter().all(|e| !matches!(
            e,
            AudioEffect::UpdateLockScreen { .. } | AudioEffect::ClearLockScreen
        )));

        // Start Main player while Ambient plays -> Main owns lock screen, Ambient keeps playing.
        let main_effects = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Main,
            tracks: vec![surah_track(AudioSourceKind::Main, 1, "Al-Fatihah")],
            start_index: 0,
            auto_play: true,
        });
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));
        assert!(coord.ambient_state().is_playing);
        let (meta, _) = last_lock_screen(&main_effects).expect("Main lock screen");
        assert_eq!(meta.source, AudioSourceKind::Main);

        // Adjusting, pausing, resuming, activating, or stopping Ambient NEVER touches Main lock screen.
        let vol_fx = coord.set_ambient_volume(0.25);
        assert_eq!(vol_fx, vec![AudioEffect::SetAmbientVolume { volume: 0.25 }]);
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));

        let act_fx = coord.handle_remote_command(PlayerCommand::ActivateSource {
            source: AudioSourceKind::Ambient,
        });
        assert!(act_fx.is_empty());
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));

        let stop_amb = coord.stop_ambient();
        assert_eq!(
            stop_amb,
            vec![AudioEffect::Stop {
                source: AudioSourceKind::Ambient
            }]
        );
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));
        assert_eq!(
            coord.lock_screen_metadata().expect("still Main").source,
            AudioSourceKind::Main
        );
    }

    #[test]
    fn mushaf_takes_over_from_main_and_paused_cross_surah_cue_never_steals_ownership() {
        let mut coord = AudioCoordinator::new();

        // 1. Main is playing Surah 1.
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Main,
            tracks: vec![surah_track(AudioSourceKind::Main, 1, "Al-Fatihah")],
            start_index: 0,
            auto_play: true,
        });
        let _ = coord.on_track_ready(AudioSourceKind::Main, 45_000);
        assert_eq!(coord.playback_state().status, PlaybackStatus::Playing);

        // 2. Mushaf starts playing Surah 2 -> pauses Main and takes over lock screen.
        let mushaf_fx = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Mushaf,
            tracks: vec![ayah_track(2, 1), ayah_track(2, 2)],
            start_index: 0,
            auto_play: true,
        });
        assert!(mushaf_fx.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Main
        }));
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
        let (meta, _) = last_lock_screen(&mushaf_fx).expect("Mushaf lock screen");
        assert_eq!(meta.source, AudioSourceKind::Mushaf);
        let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);

        // 3. RN #503 regression guard: paused cross-surah cue arrives for Main while Mushaf plays!
        let cue_fx = coord.cue_paused_track(
            AudioSourceKind::Main,
            vec![surah_track(AudioSourceKind::Main, 36, "Ya-Sin")],
            0,
        );
        // Main's queue updated silently, ZERO Pause(Mushaf), ZERO UpdateLockScreen(Main)!
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
        assert_eq!(coord.playback_state().status, PlaybackStatus::Playing);
        assert!(cue_fx.iter().all(|e| !matches!(
            e,
            AudioEffect::Pause {
                source: AudioSourceKind::Mushaf
            } | AudioEffect::UpdateLockScreen { .. }
        )));
        assert_eq!(
            coord.lock_screen_metadata().expect("still Mushaf").source,
            AudioSourceKind::Mushaf
        );

        // Even if Mushaf is paused, a paused cross-surah cue on Main STILL does not steal ownership.
        let _ = coord.handle_remote_command(PlayerCommand::Pause);
        assert_eq!(coord.playback_state().status, PlaybackStatus::Paused);
        let cue_fx_2 = coord.cue_paused_track(
            AudioSourceKind::Main,
            vec![surah_track(AudioSourceKind::Main, 67, "Al-Mulk")],
            0,
        );
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
        assert!(
            cue_fx_2
                .iter()
                .all(|e| !matches!(e, AudioEffect::UpdateLockScreen { .. }))
        );

        // 4. Mushaf surah-advance ALWAYS keeps/takes lock screen.
        let adv_fx = coord.advance_mushaf_surah(vec![ayah_track(3, 1), ayah_track(3, 2)]);
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
        let (adv_meta, _) = last_lock_screen(&adv_fx).expect("Mushaf surah advance lock screen");
        assert_eq!(adv_meta.source, AudioSourceKind::Mushaf);
        assert!(adv_meta.title.contains("Surah 3"));
    }

    #[test]
    fn adhkar_to_mushaf_handoff_never_flashes_main() {
        let mut coord = AudioCoordinator::new();

        // 1. Main plays Surah 18.
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Main,
            tracks: vec![surah_track(AudioSourceKind::Main, 18, "Al-Kahf")],
            start_index: 0,
            auto_play: true,
        });
        let _ = coord.on_track_ready(AudioSourceKind::Main, 300_000);

        // 2. Main -> Adhkar.
        let adhkar_fx = coord
            .start_adhkar_session(
                "morning",
                "Morning Adhkar",
                vec![
                    dhikr_item(1, "Ayat al-Kursi", 1),
                    dhikr_item(2, "Al-Ikhlas", 3),
                ],
                0,
                true,
            )
            .expect("start adhkar");
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Adhkar));
        assert!(adhkar_fx.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Main
        }));
        let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 15_000);

        // 3. Adhkar -> Mushaf direct handoff: MUST pause Adhkar, activate Mushaf, and NEVER emit Main!
        let handoff_fx = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Mushaf,
            tracks: vec![ayah_track(2, 255)],
            start_index: 0,
            auto_play: true,
        });
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
        assert!(handoff_fx.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Adhkar
        }));
        assert!(
            handoff_fx.iter().all(|e| !matches!(
                e,
                AudioEffect::UpdateLockScreen { metadata, .. } if metadata.source == AudioSourceKind::Main
            )),
            "Main must NEVER flash on lock screen during Adhkar -> Mushaf handoff"
        );
        let (meta, _) = last_lock_screen(&handoff_fx).expect("Mushaf lock screen");
        assert_eq!(meta.source, AudioSourceKind::Mushaf);
    }

    #[test]
    fn failed_mushaf_load_restores_main_cleanly_and_falls_back_to_idle_when_no_prior_owner() {
        // Case A: Main was active -> Mushaf enters Loading -> Mushaf fails -> Main restored Paused!
        let mut coord = AudioCoordinator::new();
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Main,
            tracks: vec![surah_track(AudioSourceKind::Main, 2, "Al-Baqarah")],
            start_index: 0,
            auto_play: true,
        });
        let _ = coord.on_track_ready(AudioSourceKind::Main, 600_000);

        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Mushaf,
            tracks: vec![ayah_track(2, 1)],
            start_index: 0,
            auto_play: true,
        });
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
        assert_eq!(coord.playback_state().status, PlaybackStatus::Loading);

        let fail_fx = coord.on_load_failed(AudioSourceKind::Mushaf, "offline 404");
        assert!(fail_fx.contains(&AudioEffect::Stop {
            source: AudioSourceKind::Mushaf
        }));
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));
        assert_eq!(coord.playback_state().status, PlaybackStatus::Paused);
        let (meta, _) = last_lock_screen(&fail_fx).expect("restored Main lock screen");
        assert_eq!(meta.source, AudioSourceKind::Main);
        assert!(!meta.is_playing);

        // Case B: No prior owner -> Mushaf fails while Loading -> transitions Loading -> Idle + ClearLockScreen.
        let mut fresh = AudioCoordinator::new();
        let _ = fresh.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Mushaf,
            tracks: vec![ayah_track(1, 1)],
            start_index: 0,
            auto_play: true,
        });
        assert_eq!(fresh.playback_state().status, PlaybackStatus::Loading);

        let fresh_fail = fresh.on_load_failed(AudioSourceKind::Mushaf, "dns error");
        assert_eq!(fresh.active_source(), None);
        assert_eq!(fresh.playback_state().status, PlaybackStatus::Idle);
        assert!(fresh_fail.contains(&AudioEffect::ClearLockScreen));
    }

    // @ai-start
    #[test]
    fn mushaf_load_failing_after_buffering_reports_restores_main() {
        // Both platforms report buffering before a network load is ever ready.
        for buffering_reports in [&[true][..], &[true, false][..]] {
            let mut coord = AudioCoordinator::new();
            let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
                source: AudioSourceKind::Main,
                tracks: vec![surah_track(AudioSourceKind::Main, 2, "Al-Baqarah")],
                start_index: 0,
                auto_play: true,
            });
            let _ = coord.on_track_ready(AudioSourceKind::Main, 600_000);
            let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
                source: AudioSourceKind::Mushaf,
                tracks: vec![ayah_track(2, 1)],
                start_index: 0,
                auto_play: true,
            });
            for &buffering in buffering_reports {
                let _ = coord.on_buffering(AudioSourceKind::Mushaf, buffering);
            }

            let fx = coord.on_load_failed(AudioSourceKind::Mushaf, "offline");
            assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));
            assert_eq!(coord.playback_state().status, PlaybackStatus::Paused);
            let (meta, _) = last_lock_screen(&fx).expect("restored Main lock screen");
            assert_eq!(meta.source, AudioSourceKind::Main);
        }
    }

    #[test]
    fn mushaf_failing_after_it_was_ready_stays_in_error() {
        let mut coord = AudioCoordinator::new();
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Mushaf,
            tracks: vec![ayah_track(2, 1)],
            start_index: 0,
            auto_play: true,
        });
        let _ = coord.on_buffering(AudioSourceKind::Mushaf, true);
        let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);
        let _ = coord.on_buffering(AudioSourceKind::Mushaf, false);
        let _ = coord.on_load_failed(AudioSourceKind::Mushaf, "decoder");
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
        assert_eq!(coord.playback_state().status, PlaybackStatus::Error);
    }
    // @ai-end

    #[test]
    fn adhkar_remote_commands_advance_rewind_respect_bounds_and_repeats() {
        let mut coord = AudioCoordinator::new();
        let items = vec![
            dhikr_item(1, "SubhanAllah", 2),
            dhikr_item(2, "Alhamdulillah", 3),
            dhikr_item(3, "Allahu Akbar", 1),
        ];
        let start_fx = coord
            .start_adhkar_session("morning", "Morning Adhkar", items, 0, true)
            .expect("start adhkar");
        let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 15_000);

        let (meta0, caps0) = last_lock_screen(&start_fx).expect("initial adhkar metadata");
        assert_eq!(meta0.source, AudioSourceKind::Adhkar);
        assert_eq!(meta0.title, "Morning Adhkar · 1 of 3");
        assert_eq!(meta0.album, "Morning Adhkar");
        assert!(caps0.can_next);
        assert!(!caps0.can_previous);
        assert!(caps0.can_seek);

        // Previous at lower bound (index 0, pos 0): stays safely at 0.
        let prev_bound = coord.handle_remote_command(PlayerCommand::SkipPrevious);
        let session = coord.adhkar_session().expect("session");
        assert_eq!(session.current_index, 0);
        assert_eq!(session.total_items, 3);
        let (_, caps_b) = last_lock_screen(&prev_bound).expect("caps at lower bound");
        assert!(!caps_b.can_previous);

        // Natural track end on item 0 (repeat_count = 2): increments current_repeat 1 -> 2, replays item 0!
        let rep_fx = coord.on_track_ended(AudioSourceKind::Adhkar);
        let session = coord.adhkar_session().expect("session");
        assert_eq!(session.current_index, 0);
        assert_eq!(session.current_repeat, 2);
        assert_eq!(session.repeat_count, 2);
        assert!(rep_fx.iter().any(|e| matches!(
            e,
            AudioEffect::LoadAndPlay {
                source: AudioSourceKind::Adhkar,
                track,
                ..
            } if track.id == "dhikr-1"
        )));
        let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 15_000);

        // Next natural track end on item 0 finishes repeats -> auto-advances to item 1 (repeat 1/3)!
        let auto_next = coord.on_track_ended(AudioSourceKind::Adhkar);
        let session = coord.adhkar_session().expect("session");
        assert_eq!(session.current_index, 1);
        assert_eq!(session.current_repeat, 1);
        assert_eq!(session.repeat_count, 3);
        let (meta1, caps1) = last_lock_screen(&auto_next).expect("item 1 lock screen");
        assert_eq!(meta1.title, "Morning Adhkar · 2 of 3");
        assert_eq!(meta1.album, "Morning Adhkar");
        assert!(caps1.can_next);
        assert!(caps1.can_previous);
        let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 15_000);

        // Remote SkipNext mid-session -> moves to last item (index 2), can_next becomes false!
        let next_fx = coord.handle_remote_command(PlayerCommand::SkipNext);
        let session = coord.adhkar_session().expect("session");
        assert_eq!(session.current_index, 2);
        assert_eq!(session.repeat_count, 1);
        let (meta2, caps2) = last_lock_screen(&next_fx).expect("item 2 lock screen");
        assert_eq!(meta2.title, "Morning Adhkar · 3 of 3");
        assert_eq!(meta2.album, "Morning Adhkar");
        assert!(!caps2.can_next);
        assert!(caps2.can_previous);
        let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 15_000);

        // Remote SkipNext at upper bound -> clamps at index 2 cleanly.
        let _ = coord.handle_remote_command(PlayerCommand::SkipNext);
        assert_eq!(coord.adhkar_session().expect("session").current_index, 2);

        // Remote SkipPrevious from index 2 -> rewinds to index 1 deterministically!
        let prev_fx = coord.handle_remote_command(PlayerCommand::SkipPrevious);
        let session = coord.adhkar_session().expect("session");
        assert_eq!(session.current_index, 1);
        let (meta_back, _) = last_lock_screen(&prev_fx).expect("back to item 1");
        assert_eq!(meta_back.title, "Morning Adhkar · 2 of 3");
        assert_eq!(meta_back.album, "Morning Adhkar");

        // TogglePlayPause, SeekTo, and Stop work cleanly.
        let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 15_000);
        let pause_fx = coord.handle_remote_command(PlayerCommand::TogglePlayPause);
        assert!(pause_fx.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Adhkar
        }));
        assert_eq!(coord.playback_state().status, PlaybackStatus::Paused);

        let seek_fx = coord.handle_remote_command(PlayerCommand::SeekTo { position_ms: 5_000 });
        assert!(seek_fx.contains(&AudioEffect::SeekToMs {
            source: AudioSourceKind::Adhkar,
            position_ms: 5_000
        }));

        let resume_fx = coord.handle_remote_command(PlayerCommand::TogglePlayPause);
        assert!(resume_fx.contains(&AudioEffect::Resume {
            source: AudioSourceKind::Adhkar
        }));

        let stop_fx = coord.handle_remote_command(PlayerCommand::Stop);
        assert_eq!(
            stop_fx,
            vec![
                AudioEffect::Stop {
                    source: AudioSourceKind::Adhkar
                },
                AudioEffect::ClearLockScreen
            ]
        );
        assert_eq!(coord.active_source(), None);
    }

    #[test]
    fn verse_ab_repeat_continuous_surah_advance_and_sleep_timers() {
        let mut coord = AudioCoordinator::new();

        // 1. Mushaf verse A-B repeat on 2:1..=2:2 with 1 repeat remaining.
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Mushaf,
            tracks: vec![ayah_track(2, 1), ayah_track(2, 2), ayah_track(2, 3)],
            start_index: 0,
            auto_play: true,
        });
        let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);
        let _ = coord
            .set_verse_repeat_range(
                AudioSourceKind::Mushaf,
                VerseKey { surah: 2, ayah: 1 },
                VerseKey { surah: 2, ayah: 2 },
                1,
            )
            .expect("set verse A-B range");

        // 2:1 ends -> advances to 2:2.
        let fx1 = coord.on_track_ended(AudioSourceKind::Mushaf);
        assert!(fx1.iter().any(|e| matches!(
            e,
            AudioEffect::LoadAndPlay { track, .. } if track.ayah == Some(2)
        )));
        let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);

        // 2:2 ends -> loops back to 2:1 (remaining_repeats 1 -> 0).
        let fx2 = coord.on_track_ended(AudioSourceKind::Mushaf);
        assert!(fx2.iter().any(|e| matches!(
            e,
            AudioEffect::LoadAndPlay { track, .. } if track.ayah == Some(1)
        )));
        let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);

        // Second pass: 2:1 -> 2:2 -> completes range cleanly!
        let _ = coord.on_track_ended(AudioSourceKind::Mushaf);
        let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);
        let _ = coord.on_track_ended(AudioSourceKind::Mushaf);
        assert_eq!(coord.playback_state().status, PlaybackStatus::Ended);
        assert_eq!(coord.active_repeat_policy(), RepeatPolicy::Off);

        // 2. Main continuous surah advance + EndOfSurah sleep timer.
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Main,
            tracks: vec![
                surah_track(AudioSourceKind::Main, 112, "Al-Ikhlas"),
                surah_track(AudioSourceKind::Main, 113, "Al-Falaq"),
                surah_track(AudioSourceKind::Main, 114, "An-Nas"),
            ],
            start_index: 0,
            auto_play: true,
        });
        let _ = coord.on_track_ready(AudioSourceKind::Main, 20_000);

        // Surah 112 finishes -> auto-advances continuously to Surah 113!
        let adv = coord.on_track_ended(AudioSourceKind::Main);
        assert!(adv.iter().any(|e| matches!(
            e,
            AudioEffect::LoadAndPlay {
                source: AudioSourceKind::Main,
                track,
                ..
            } if track.surah == Some(113)
        )));
        let _ = coord.on_track_ready(AudioSourceKind::Main, 25_000);

        // Set EndOfSurah sleep timer -> when Surah 113 finishes, stops instead of advancing to 114!
        coord
            .set_sleep_timer(Some(SleepTimer::EndOfSurah))
            .expect("set end of surah timer");
        let sleep_fx = coord.on_track_ended(AudioSourceKind::Main);
        assert!(sleep_fx.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Main
        }));
        assert_eq!(coord.playback_state().status, PlaybackStatus::Ended);
        assert_eq!(coord.sleep_timer(), None);

        // 3. Minutes sleep timer countdown.
        let _ = coord.handle_remote_command(PlayerCommand::Play);
        coord
            .set_sleep_timer(Some(SleepTimer::Minutes(1)))
            .expect("1 min sleep timer");
        assert!(coord.on_sleep_timer_tick(30_000).is_empty());
        assert_eq!(
            coord.sleep_timer().expect("30s remaining").remaining_ms,
            Some(30_000)
        );
        let expired = coord.on_sleep_timer_tick(30_000);
        assert!(expired.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Main
        }));
        assert_eq!(coord.playback_state().status, PlaybackStatus::Paused);
        assert_eq!(coord.sleep_timer(), None);
    }

    #[test]
    fn playback_rate_command_clamps_and_updates_lock_screen() {
        let mut coord = AudioCoordinator::new();
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Main,
            tracks: vec![surah_track(AudioSourceKind::Main, 1, "Al-Fatihah")],
            start_index: 0,
            auto_play: true,
        });
        let fx = coord.handle_remote_command(PlayerCommand::SetRate { rate: 3.5 });
        assert!(fx.contains(&AudioEffect::SetPlaybackRate {
            source: AudioSourceKind::Main,
            rate: 2.0
        }));
        assert_eq!(coord.playback_state().playback_rate, 2.0);
        assert_eq!(
            coord.lock_screen_metadata().expect("meta").playback_rate,
            2.0
        );
    }

    #[test]
    fn full_bidirectional_source_transition_matrix_main_mushaf_adhkar() {
        let mut coord = AudioCoordinator::new();

        // Start Ambient overlay throughout the entire transition matrix.
        let _ = coord.set_ambient_track(ambient_rain(), true, 0.35);

        // 1. Main -> Mushaf
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Main,
            tracks: vec![
                surah_track(AudioSourceKind::Main, 1, "Al-Fatihah"),
                surah_track(AudioSourceKind::Main, 2, "Al-Baqarah"),
            ],
            start_index: 0,
            auto_play: true,
        });
        let _ = coord.on_track_ready(AudioSourceKind::Main, 60_000);
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));

        let fx = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Mushaf,
            tracks: vec![ayah_track(1, 1), ayah_track(1, 2)],
            start_index: 0,
            auto_play: true,
        });
        assert!(fx.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Main
        }));
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
        let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);

        // 2. Mushaf -> Main (resume Main explicitly)
        let to_main = coord.play_source(AudioSourceKind::Main);
        assert!(to_main.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Mushaf
        }));
        assert!(to_main.contains(&AudioEffect::Resume {
            source: AudioSourceKind::Main
        }));
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));

        // 3. Main -> Mushaf via play_source(Mushaf) resume ALWAYS retakes lock screen
        let resume_mushaf = coord.play_source(AudioSourceKind::Mushaf);
        assert!(resume_mushaf.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Main
        }));
        assert!(resume_mushaf.contains(&AudioEffect::Resume {
            source: AudioSourceKind::Mushaf
        }));
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
        let (meta, _) = last_lock_screen(&resume_mushaf).expect("Mushaf resumed lock screen");
        assert_eq!(meta.source, AudioSourceKind::Mushaf);

        // 4. Mushaf -> Adhkar
        let to_adhkar = coord
            .start_adhkar_session(
                "evening",
                "Evening Adhkar",
                vec![dhikr_item(1, "Evening Dhikr 1", 1)],
                0,
                true,
            )
            .expect("start evening adhkar");
        assert!(to_adhkar.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Mushaf
        }));
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Adhkar));
        let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 12_000);

        // 5. Adhkar -> Main
        let back_to_main = coord.play_source(AudioSourceKind::Main);
        assert!(back_to_main.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Adhkar
        }));
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));

        // Ambient remained uninterrupted through every single transition!
        assert!(coord.ambient_state().is_playing);
        assert!((coord.ambient_state().volume - 0.35).abs() < 0.001);
    }

    #[test]
    fn mushaf_mid_surah_verse_end_does_not_fire_end_of_surah_sleep_timer_until_surah_boundary() {
        let mut coord = AudioCoordinator::new();
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Mushaf,
            tracks: vec![ayah_track(112, 3), ayah_track(112, 4), ayah_track(113, 1)],
            start_index: 0,
            auto_play: true,
        });
        let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 5_000);
        coord
            .set_sleep_timer(Some(SleepTimer::EndOfSurah))
            .expect("end of surah");

        // 112:3 -> 112:4 is mid-surah: timer must NOT stop yet!
        let mid_fx = coord.on_track_ended(AudioSourceKind::Mushaf);
        assert!(mid_fx.iter().any(|e| matches!(
            e,
            AudioEffect::LoadAndPlay { track, .. } if track.surah == Some(112) && track.ayah == Some(4)
        )));
        assert!(coord.sleep_timer().is_some());
        let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 5_000);

        // 112:4 -> 113:1 crosses surah boundary: EndOfSurah sleep timer MUST pause cleanly!
        let boundary_fx = coord.on_track_ended(AudioSourceKind::Mushaf);
        assert!(boundary_fx.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Mushaf
        }));
        assert_eq!(coord.playback_state().status, PlaybackStatus::Ended);
        assert!(coord.sleep_timer().is_none());
    }

    #[test]
    fn main_skip_previous_rewinds_when_at_index_zero_with_progress_and_buffering_transitions() {
        let mut coord = AudioCoordinator::new();
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Main,
            tracks: vec![
                surah_track(AudioSourceKind::Main, 1, "Al-Fatihah"),
                surah_track(AudioSourceKind::Main, 2, "Al-Baqarah"),
            ],
            start_index: 0,
            auto_play: true,
        });
        let _ = coord.on_track_ready(AudioSourceKind::Main, 40_000);

        // Buffering -> Playing
        let _ = coord.on_buffering(AudioSourceKind::Main, true);
        assert_eq!(coord.playback_state().status, PlaybackStatus::Buffering);
        let _ = coord.on_buffering(AudioSourceKind::Main, false);
        assert_eq!(coord.playback_state().status, PlaybackStatus::Playing);

        // Position update + SkipPrevious at index 0 rewinds to 0ms.
        let _ = coord.on_position_update(AudioSourceKind::Main, 18_500);
        assert!(coord.remote_capabilities().can_previous);
        let rewind_fx = coord.handle_remote_command(PlayerCommand::SkipPrevious);
        assert!(rewind_fx.contains(&AudioEffect::SeekToMs {
            source: AudioSourceKind::Main,
            position_ms: 0
        }));

        // Seek beyond duration clamps cleanly to duration_ms.
        let seek_fx = coord.handle_remote_command(PlayerCommand::SeekTo {
            position_ms: 999_999,
        });
        assert!(seek_fx.contains(&AudioEffect::SeekToMs {
            source: AudioSourceKind::Main,
            position_ms: 40_000
        }));

        // SkipNext moves to Surah 2, SkipPrevious moves back to Surah 1.
        let next_fx = coord.handle_remote_command(PlayerCommand::SkipNext);
        assert!(next_fx.iter().any(|e| matches!(
            e,
            AudioEffect::LoadAndPlay { track, .. } if track.surah == Some(2)
        )));
        let _ = coord.on_track_ready(AudioSourceKind::Main, 300_000);
        let prev_fx = coord.handle_remote_command(PlayerCommand::SkipPrevious);
        assert!(prev_fx.iter().any(|e| matches!(
            e,
            AudioEffect::LoadAndPlay { track, .. } if track.surah == Some(1)
        )));

        // ReleaseSource clears lock screen cleanly.
        let rel_fx = coord.handle_remote_command(PlayerCommand::ReleaseSource {
            source: AudioSourceKind::Main,
        });
        assert!(rel_fx.contains(&AudioEffect::ClearLockScreen));
        assert_eq!(coord.active_source(), None);
    }

    #[test]
    fn ambient_loops_on_track_end_and_load_queue_ambient_never_steals_ownership() {
        let mut coord = AudioCoordinator::new();
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Mushaf,
            tracks: vec![ayah_track(1, 1)],
            start_index: 0,
            auto_play: true,
        });
        let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);

        let amb_q_fx = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Ambient,
            tracks: vec![ambient_rain()],
            start_index: 0,
            auto_play: true,
        });
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
        assert!(
            amb_q_fx
                .iter()
                .all(|e| !matches!(e, AudioEffect::UpdateLockScreen { .. }))
        );

        // Ambient track end loops ambient silently without touching Mushaf.
        let loop_fx = coord.on_track_ended(AudioSourceKind::Ambient);
        assert!(loop_fx.iter().any(|e| matches!(
            e,
            AudioEffect::LoadAndPlay {
                source: AudioSourceKind::Ambient,
                ..
            }
        )));
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
    }

    #[test]
    fn play_source_ignores_empty_channel_and_emits_single_lock_screen_update_on_resume() {
        let mut coord = AudioCoordinator::new();

        // Main is playing Surah 1; Mushaf & Adhkar have no loaded tracks yet.
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Main,
            tracks: vec![surah_track(AudioSourceKind::Main, 1, "Al-Fatihah")],
            start_index: 0,
            auto_play: true,
        });
        let _ = coord.on_track_ready(AudioSourceKind::Main, 45_000);
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));
        assert_eq!(coord.playback_state().status, PlaybackStatus::Playing);

        // Calling play_source or ActivateSource on an unloaded channel MUST no-op cleanly.
        assert!(coord.play_source(AudioSourceKind::Mushaf).is_empty());
        assert!(coord.play_source(AudioSourceKind::Adhkar).is_empty());
        assert!(
            coord
                .handle_remote_command(PlayerCommand::ActivateSource {
                    source: AudioSourceKind::Mushaf
                })
                .is_empty()
        );
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));
        assert_eq!(coord.playback_state().status, PlaybackStatus::Playing);

        // Cue a paused Mushaf track (Main stays active), then resume Mushaf via play_source:
        // MUST emit exactly ONE UpdateLockScreen with is_playing == true (zero false->true flicker).
        // @ai-start
        // The cue leaves the shared native player on Main, so play_source loads the track.
        let cue_fx = coord.cue_paused_track(AudioSourceKind::Mushaf, vec![ayah_track(2, 1)], 0);
        assert!(cue_fx.is_empty());
        // @ai-end
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));

        let resume_fx = coord.play_source(AudioSourceKind::Mushaf);
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
        assert!(resume_fx.contains(&AudioEffect::Pause {
            source: AudioSourceKind::Main
        }));
        // @ai-start
        assert_eq!(coord.playback_state().status, PlaybackStatus::Loading);
        assert!(resume_fx.iter().any(|e| matches!(
            e,
            AudioEffect::LoadAndPlay {
                source: AudioSourceKind::Mushaf,
                ..
            }
        )));
        // @ai-end

        let lock_screen_updates: Vec<_> = resume_fx
            .iter()
            .filter_map(|e| match e {
                AudioEffect::UpdateLockScreen { metadata, .. } => Some(metadata),
                _ => None,
            })
            .collect();
        assert_eq!(
            lock_screen_updates.len(),
            1,
            "play_source must emit exactly one UpdateLockScreen (no is_playing flicker)"
        );
        assert_eq!(lock_screen_updates[0].source, AudioSourceKind::Mushaf);
        assert!(lock_screen_updates[0].is_playing);
    }
}
