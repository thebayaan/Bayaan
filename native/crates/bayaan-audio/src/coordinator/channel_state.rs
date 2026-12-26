//! Per-channel state of `Main`, `Mushaf` and `Adhkar`, and the coordinator helpers that read or mark it.

use super::{AdhkarSession, AudioCoordinator};
use crate::queue::{AudioQueue, DEFAULT_PLAYBACK_SPEED, RepeatController};
use bayaan_models::{AudioSourceKind, PlaybackStatus, RepeatMode};

/// Internal per-channel playback state for `Main` and `Mushaf`.
#[derive(Debug, Clone, PartialEq)]
pub(super) struct PrimaryChannelState {
    pub(super) queue: AudioQueue,
    pub(super) repeat: RepeatController,
    pub(super) status: PlaybackStatus,
    /// Tracks whether an in-flight `Loading` transition expects to auto-play once ready.
    pub(super) loading_auto_play: bool,
    /// The shared native player holds another source's audio, so Play must load the current
    /// track again and native position/ready reports do not describe it.
    pub(super) needs_reload: bool,
    pub(super) position_ms: u64,
    pub(super) duration_ms: u64,
    pub(super) playback_rate: f32,
    pub(super) error_message: Option<String>,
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
    pub(super) fn is_actively_running(&self) -> bool {
        matches!(
            self.status,
            PlaybackStatus::Loading | PlaybackStatus::Buffering | PlaybackStatus::Playing
        )
    }

    /// The native player does not hold the current track at a place Resume can continue from:
    /// it was unloaded, was never loaded, or sits at the end of the file.
    pub(super) fn must_load_to_play(&self) -> bool {
        self.needs_reload
            || matches!(
                self.status,
                PlaybackStatus::Ended | PlaybackStatus::Error | PlaybackStatus::Idle
            )
    }

    /// The current track was heard to its end and nothing follows it by itself.
    pub(super) fn finish(&mut self) {
        self.status = PlaybackStatus::Ended;
        self.position_ms = 0;
    }

    /// Empties the channel (`playerStore.ts::cleanup`), keeping the rate and repeat settings.
    pub(super) fn close(&mut self) {
        self.queue.clear();
        self.status = PlaybackStatus::Idle;
        self.loading_auto_play = false;
        self.needs_reload = false;
        self.position_ms = 0;
        self.duration_ms = 0;
        self.error_message = None;
    }

    /// Call when a new current track is handed to the native player.
    pub(super) fn sync_duration_from_current_track(&mut self) {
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
pub(super) struct AdhkarChannelState {
    pub(super) session: Option<AdhkarSession>,
    pub(super) status: PlaybackStatus,
    pub(super) loading_auto_play: bool,
    /// The shared native player holds another source's audio, so Play must load the current
    /// track again and native position/ready reports do not describe it.
    pub(super) needs_reload: bool,
    pub(super) position_ms: u64,
    pub(super) duration_ms: u64,
    pub(super) playback_rate: f32,
    pub(super) repeat_mode: RepeatMode,
    pub(super) error_message: Option<String>,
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
    pub(super) fn is_actively_running(&self) -> bool {
        matches!(
            self.status,
            PlaybackStatus::Loading | PlaybackStatus::Buffering | PlaybackStatus::Playing
        )
    }

    /// The native player does not hold the current track at a place Resume can continue from:
    /// it was unloaded, was never loaded, or sits at the end of the file.
    pub(super) fn must_load_to_play(&self) -> bool {
        self.needs_reload
            || matches!(
                self.status,
                PlaybackStatus::Ended | PlaybackStatus::Error | PlaybackStatus::Idle
            )
    }

    /// Call when a new current item is handed to the native player.
    pub(super) fn sync_duration_from_current_item(&mut self) {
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
pub(super) struct PendingMushafHandoff {
    pub(super) restore_source: AudioSourceKind,
}

impl AudioCoordinator {
    pub(super) fn channel_has_track(&self, source: AudioSourceKind) -> bool {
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

    pub(super) fn set_channel_paused(&mut self, source: AudioSourceKind) {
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

    pub(super) fn mark_needs_reload(&mut self, source: AudioSourceKind) {
        match source {
            AudioSourceKind::Main => self.main.needs_reload = true,
            AudioSourceKind::Mushaf => self.mushaf.needs_reload = true,
            AudioSourceKind::Adhkar => self.adhkar.needs_reload = true,
            AudioSourceKind::Ambient => {}
        }
    }

    pub(super) fn needs_reload(&self, source: AudioSourceKind) -> bool {
        match source {
            AudioSourceKind::Main => self.main.needs_reload,
            AudioSourceKind::Mushaf => self.mushaf.needs_reload,
            AudioSourceKind::Adhkar => self.adhkar.needs_reload,
            AudioSourceKind::Ambient => false,
        }
    }

    pub(super) fn primary_channel(&self, source: AudioSourceKind) -> &PrimaryChannelState {
        match source {
            AudioSourceKind::Mushaf => &self.mushaf,
            AudioSourceKind::Main | AudioSourceKind::Adhkar | AudioSourceKind::Ambient => {
                &self.main
            }
        }
    }

    pub(super) fn primary_channel_mut(
        &mut self,
        source: AudioSourceKind,
    ) -> &mut PrimaryChannelState {
        match source {
            AudioSourceKind::Mushaf => &mut self.mushaf,
            AudioSourceKind::Main | AudioSourceKind::Adhkar | AudioSourceKind::Ambient => {
                &mut self.main
            }
        }
    }
}
