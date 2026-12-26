//! Playback rate, pause, resume and stop.

use super::{MushafPlaybackController, MushafPlayerEffect};
use crate::queue::clamp_playback_speed;
use crate::timing_numbering::TimingNumberingMode;

impl MushafPlaybackController {
    /// Sets the playback speed. With no session active, the next start plays at this speed
    /// whatever its config asks for.
    pub fn set_rate(&mut self, rate: f32) -> Vec<MushafPlayerEffect> {
        self.rate = clamp_playback_speed(rate);
        if !self.active {
            self.idle_rate = Some(self.rate);
        }
        // While loading, the new rate goes out with `LoadSurahAudio`.
        if self.is_running() && self.audio_loaded {
            vec![MushafPlayerEffect::SetRate { rate: self.rate }]
        } else {
            Vec::new()
        }
    }

    pub fn pause(&mut self) -> Vec<MushafPlayerEffect> {
        if !self.active || self.paused {
            return Vec::new();
        }
        self.paused = true;
        self.buffering = false;
        vec![
            MushafPlayerEffect::PausePlayer,
            MushafPlayerEffect::EmitState {
                playback_state: "paused".to_owned(),
                surah: self.current_surah,
                ayah: self.current_ayah,
            },
        ]
    }

    /// Records an external OS pause (headphones unplugged, call, another app) without re-sending
    /// a redundant `PausePlayer` command.
    ///
    /// Ignored while loading: it concerns the previous surah's item, not the one being loaded.
    pub fn on_external_pause(&mut self) -> Vec<MushafPlayerEffect> {
        if !self.active || self.paused || self.is_loading() {
            return Vec::new();
        }
        self.paused = true;
        self.buffering = false;
        vec![MushafPlayerEffect::EmitState {
            playback_state: "paused".to_owned(),
            surah: self.current_surah,
            ayah: self.current_ayah,
        }]
    }

    pub fn resume(&mut self) -> Vec<MushafPlayerEffect> {
        if !self.active || !self.paused {
            return Vec::new();
        }
        self.paused = false;
        let stepped_away = std::mem::take(&mut self.seek_on_resume);
        if self.is_loading() {
            // The host still holds the previous surah's item, which must not sound again. It may
            // also have dropped the timings while another channel played, so ask for them again
            // (hosts replace a fetch still in flight).
            self.pending_vote_timings = None;
            return vec![
                MushafPlayerEffect::EmitState {
                    playback_state: "loading".to_owned(),
                    surah: self.current_surah,
                    ayah: self.current_ayah,
                },
                self.fetch_current_surah_timestamps(),
            ];
        }
        let mut effects = vec![
            MushafPlayerEffect::ResumePlayer,
            MushafPlayerEffect::SetRate { rate: self.rate },
            MushafPlayerEffect::EmitState {
                playback_state: "playing".to_owned(),
                surah: self.current_surah,
                ayah: self.current_ayah,
            },
        ];
        // A host that still holds the item resumes where it stopped, not at the verse stepped to.
        if stepped_away {
            effects.insert(
                1,
                MushafPlayerEffect::SeekToMs {
                    position_ms: self.position_ms,
                    surah: self.current_surah,
                    ayah: self.current_ayah,
                },
            );
        }
        effects
    }

    /// Marks a verse stepped while the player was not following this session.
    pub(crate) fn seek_on_next_resume(&mut self) {
        self.seek_on_resume = true;
    }

    /// The timings of the surah are at hand, but it waits for the vote on their numbering.
    pub(crate) const fn awaits_timing_vote(&self) -> bool {
        self.pending_vote_timings.is_some()
    }

    /// The surah that waits for the vote is one that such a step moved into.
    pub(crate) const fn step_awaits_timing_vote(&self) -> bool {
        self.seek_on_resume && self.awaits_timing_vote()
    }

    pub fn stop(&mut self) -> Vec<MushafPlayerEffect> {
        let was_active = self.active;
        self.active = false;
        self.paused = false;
        self.buffering = false;
        self.audio_loaded = false;
        self.starting = false;
        self.range_start = None;
        self.range_end = None;
        self.start_unit = None;
        self.range_units = None;
        self.verse_play_count = 1;
        self.range_play_count = 1;
        self.duration_ms = 0;
        self.position_ms = 0;
        self.timestamps.clear();
        self.pending_vote_timings = None;
        self.numbering = None;
        self.numbering_mode = TimingNumberingMode::Hafs;
        self.ignored_start_verse_key = None;
        self.in_basmala_intro = false;
        self.seek_on_resume = false;
        self.clear_seek_settle();
        if was_active {
            vec![
                MushafPlayerEffect::StopPlayer,
                MushafPlayerEffect::EmitState {
                    playback_state: "idle".to_owned(),
                    surah: 0,
                    ayah: 0,
                },
            ]
        } else {
            vec![MushafPlayerEffect::StopPlayer]
        }
    }
}
