//! Repeat modes, verse range repeat and Repeat Studio completion.

use super::{AudioCoordinator, AudioEffect};
use crate::queue::{RepeatPolicy, next_repeat_mode};
use bayaan_models::{
    AudioSourceKind, BayaanError, BayaanResult, PlaybackStatus, RepeatMode, VerseKey,
};

impl AudioCoordinator {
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

    pub(super) fn handle_set_repeat_mode(&mut self, mode: RepeatMode) -> Vec<AudioEffect> {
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
}
