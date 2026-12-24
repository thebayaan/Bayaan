//! Playback state snapshots of the `Main` channel and the active owner.

use super::AudioCoordinator;
use bayaan_models::{AudioSourceKind, PlaybackState};

impl AudioCoordinator {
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
}
