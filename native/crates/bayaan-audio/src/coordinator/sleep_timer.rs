//! Sleep timer and playback settings reset.

use super::{AudioCoordinator, AudioEffect};
use crate::queue::{DEFAULT_PLAYBACK_SPEED, SleepTimer, SleepTimerState};
use bayaan_models::{AudioSourceKind, BayaanResult, RepeatMode};

impl AudioCoordinator {
    /// Returns the active sleep timer snapshot, if any.
    pub const fn sleep_timer(&self) -> Option<SleepTimerState> {
        self.sleep_timer.state()
    }

    /// Consumes and returns `true` when `SleepTimer::EndOfSurah` is active.
    pub fn consume_end_of_surah_sleep_timer(&mut self) -> bool {
        self.sleep_timer.on_surah_ended()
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
}
