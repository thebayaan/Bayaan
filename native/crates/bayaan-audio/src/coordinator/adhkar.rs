//! Adhkar session types, track controls and session start.

use super::{AudioCoordinator, AudioEffect};
use bayaan_models::{
    AudioSourceKind, AudioTrack, BayaanError, BayaanResult, PlaybackStatus, RepeatMode,
};
use serde::{Deserialize, Serialize};

/// Explicit Next/Previous lock-screen track controls for Adhkar Play-All sessions
/// (`LockScreenService.ts::AdhkarTrackControls`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarTrackControls {
    pub previous: bool,
    pub next: bool,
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

impl AudioCoordinator {
    /// Returns the active [`AdhkarSession`], if one has been started.
    pub const fn adhkar_session(&self) -> Option<&AdhkarSession> {
        self.adhkar.session.as_ref()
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
}
