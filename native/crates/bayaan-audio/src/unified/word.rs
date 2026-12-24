//! Word Study pronunciation clips.

use super::{
    AudioChannel, AudioSessionMode, UnifiedAudioEffect, UnifiedAudioState, UnifiedAudioTransition,
};
use bayaan_models::{BayaanError, BayaanResult, VerseKey};
use serde::{Deserialize, Serialize};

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

impl UnifiedAudioState {
    /// Immutable access to active Word Study playback state, if any.
    pub const fn word_state(&self) -> Option<&WordPlaybackState> {
        self.word.as_ref()
    }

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

    pub(super) fn stop_word_if_playing(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        if self.word.take().is_some() {
            effects.push(UnifiedAudioEffect::PauseChannel {
                channel: AudioChannel::Word,
            });
            effects.push(UnifiedAudioEffect::StopWord);
        }
    }
}
