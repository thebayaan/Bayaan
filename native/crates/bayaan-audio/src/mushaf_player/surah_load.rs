//! Moving to another surah and loading its timings.

use super::{MushafPlaybackController, MushafPlayerEffect, SurahTimings, ayah_count_for_surah};

impl MushafPlaybackController {
    /// Transitions the active Mushaf session to `(surah, target_ayah)`, activating immediately
    /// when `local_timings` is `Some` and non-empty (enabling 100% offline cross-surah playback)
    /// and falling back to CDN [`MushafPlayerEffect::FetchTimestamps`] ONLY when local timings
    /// are unavailable.
    pub fn transition_to_surah_with_timings(
        &mut self,
        surah: u16,
        target_ayah: u16,
        local_timings: Option<SurahTimings>,
    ) -> Vec<MushafPlayerEffect> {
        let surah = surah.clamp(1, 114);
        let target_ayah = target_ayah.clamp(1, ayah_count_for_surah(surah));
        let outgoing_audible = self.begin_surah_load();
        self.starting = false;
        self.start_unit = None;
        self.current_surah = surah;
        self.current_ayah = target_ayah;
        self.pending_target_ayah = target_ayah;
        self.duration_ms = 0;
        self.position_ms = 0;
        self.buffering = false;
        self.timestamps.clear();
        self.pending_vote_timings = None;
        self.in_basmala_intro = false;
        self.clear_seek_settle();

        let mut effects = vec![MushafPlayerEffect::EmitState {
            playback_state: "loading".to_owned(),
            surah,
            ayah: target_ayah,
        }];

        if let Some(timings) = local_timings
            && !timings.is_empty()
        {
            effects.extend(self.activate_surah_with_timings(surah, target_ayah, timings));
        } else {
            effects.push(self.fetch_current_surah_timestamps());
        }
        self.pause_outgoing_if_waiting(outgoing_audible, &mut effects);
        effects
    }

    pub(super) fn fetch_current_surah_timestamps(&self) -> MushafPlayerEffect {
        MushafPlayerEffect::FetchTimestamps {
            rewayat_id: self.rewayat_id.clone(),
            surah: self.current_surah,
            cdn_url: format!(
                "https://cdn.thebayaan.com/timestamps/{}/{:03}.json?v=2",
                self.rewayat_id, self.current_surah
            ),
        }
    }

    /// Marks the host's current item as outgoing. Returns `true` when it is still sounding.
    pub(super) fn begin_surah_load(&mut self) -> bool {
        let outgoing_audible = self.is_running() && self.audio_loaded;
        self.audio_loaded = false;
        self.listener_seek_ms = 0;
        outgoing_audible
    }

    /// Silences the outgoing item, ahead of the fetch effect, when the new surah cannot load yet.
    ///
    /// Must stay absent when `LoadSurahAudio` is in the same batch: hosts read a `PausePlayer`
    /// beside it as "load paused".
    pub(super) fn pause_outgoing_if_waiting(
        &self,
        outgoing_audible: bool,
        effects: &mut Vec<MushafPlayerEffect>,
    ) {
        if outgoing_audible && self.is_loading() {
            let before_fetch = effects.len().saturating_sub(1);
            effects.insert(before_fetch, MushafPlayerEffect::PausePlayer);
        }
    }
}
