//! Read-only views, lock-screen updates and the transition returned by every mutation.

use super::{
    AudioChannel, AudioNotice, UnifiedAudioEffect, UnifiedAudioState, UnifiedAudioTransition,
};
use crate::coordinator::{AudioEffect, RemoteCapabilities};
use crate::timing_numbering::TimingNumberingMode;
use bayaan_models::{AudioSourceKind, LockScreenMetadata, PlaybackState, PlaybackStatus};

impl UnifiedAudioState {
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
                    can_seek: self.mushaf_player.duration_ms() > 0
                        && !self.mushaf_player.is_loading(),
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

    pub(super) fn push_mushaf_lock_screen_if_active(&self, effects: &mut Vec<UnifiedAudioEffect>) {
        if self.active_channel == AudioChannel::Mushaf {
            self.push_lock_screen_update(effects);
        }
    }

    pub(super) fn push_lock_screen_update(&self, effects: &mut Vec<UnifiedAudioEffect>) {
        if let Some(metadata) = self.lock_screen_metadata() {
            effects.push(UnifiedAudioEffect::Coordinator(
                AudioEffect::UpdateLockScreen {
                    metadata,
                    capabilities: self.remote_capabilities(),
                },
            ));
        }
    }

    pub(super) fn build_snapshot(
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

    pub(super) fn build_transition(
        &mut self,
        effects: Vec<UnifiedAudioEffect>,
    ) -> UnifiedAudioTransition {
        self.build_transition_with_notices(effects, Vec::new())
    }

    pub(super) fn build_transition_with_notices(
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
