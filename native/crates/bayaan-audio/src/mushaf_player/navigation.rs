//! Next/previous verse, end of surah, range loops and jumps within a surah.

use super::{MushafPlaybackController, MushafPlayerEffect, SurahTimings, ayah_count_for_surah};
use crate::timing_numbering::TimingNumberingMode;

impl MushafPlaybackController {
    /// Advances to the next verse (or next surah), falling back to CDN timestamps on surah change.
    /// Prefer [`Self::next_verse_with_lookup`] for offline cross-surah playback.
    pub fn next_verse(&mut self) -> Vec<MushafPlayerEffect> {
        self.next_verse_with_lookup(|_, _| None)
    }

    /// Advances to the next verse, enforcing any active A-B `range_end` / `range_start` bounds
    /// (preserving `paused` across surah boundaries) and consulting `local_lookup(rewayat_id, next_surah)`
    /// before falling back to CDN [`MushafPlayerEffect::FetchTimestamps`].
    pub fn next_verse_with_lookup<F>(&mut self, mut local_lookup: F) -> Vec<MushafPlayerEffect>
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if !self.active || self.is_loading() || self.numbering_mode == TimingNumberingMode::Disabled
        {
            return Vec::new();
        }
        self.verse_play_count = 1;

        if self.in_basmala_intro
            && let Some(first) = self.timestamps.iter().find(|t| t.ayah != 0)
        {
            return self.jump_to_ayah_in_current_surah(first.ayah);
        }

        // Enforce active A-B range end before advancing past it (`mushafPlayerStore.ts:951-973`).
        if let Some(end) = self.range_end {
            let at_or_past_end = self.current_surah > end.surah
                || (self.current_surah == end.surah
                    && self.current_ayah >= self.resolved_range_end_entry(end.ayah));
            if at_or_past_end {
                return self.loop_or_finish_range(None, &mut local_lookup);
            }
        }

        let max_a = self.max_entry_ayah_for_current_surah();
        if self.current_ayah < max_a {
            self.jump_to_ayah_in_current_surah(self.current_ayah + 1)
        } else if self.current_surah < 114 {
            let next_surah = self.current_surah + 1;
            let local = local_lookup(&self.rewayat_id, next_surah);
            self.transition_to_surah_with_timings(next_surah, 1, local)
        } else {
            self.stop()
        }
    }

    /// Steps to the previous verse (or previous surah), falling back to CDN timestamps on surah change.
    /// Prefer [`Self::previous_verse_with_lookup`] for offline cross-surah playback.
    pub fn previous_verse(&mut self) -> Vec<MushafPlayerEffect> {
        self.previous_verse_with_lookup(|_, _| None)
    }

    /// Steps to the previous verse, consulting `local_lookup(rewayat_id, prev_surah)` before
    /// falling back to CDN [`MushafPlayerEffect::FetchTimestamps`] when crossing a surah boundary.
    pub fn previous_verse_with_lookup<F>(&mut self, mut local_lookup: F) -> Vec<MushafPlayerEffect>
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if !self.active || self.is_loading() || self.numbering_mode == TimingNumberingMode::Disabled
        {
            return Vec::new();
        }
        // No verse precedes the intro (`MushafAudioService.ts` seekToPreviousAyah).
        if self.in_basmala_intro {
            return Vec::new();
        }
        self.verse_play_count = 1;
        // Enforce active A-B range start so manual Previous never escapes earlier than
        // `range_start` or crosses into `current_surah - 1` (`MINOR-6`).
        if let Some(start) = self.range_start {
            if self.current_surah < start.surah {
                let local = local_lookup(&self.rewayat_id, start.surah);
                return self.transition_to_surah_with_timings(start.surah, start.ayah, local);
            }
            if self.current_surah == start.surah {
                let start_entry = self.resolved_range_start_entry(start.ayah);
                if self.current_ayah <= start_entry {
                    return self.jump_to_ayah_in_current_surah(start_entry);
                }
            }
        }
        if self.current_ayah > 1 {
            self.jump_to_ayah_in_current_surah(self.current_ayah - 1)
        } else if self.current_surah > 1 {
            let prev_surah = self.current_surah - 1;
            let last_ayah = ayah_count_for_surah(prev_surah);
            self.pending_target_last_entry = true;
            let local = local_lookup(&self.rewayat_id, prev_surah);
            self.transition_to_surah_with_timings(prev_surah, last_ayah, local)
        } else {
            self.jump_to_ayah_in_current_surah(1)
        }
    }

    /// Handles natural end-of-surah playback, falling back to CDN timestamps on surah advance.
    /// Prefer [`Self::on_surah_ended_with_lookup`] for offline cross-surah playback.
    pub fn on_surah_ended(&mut self) -> Vec<MushafPlayerEffect> {
        self.on_surah_ended_with_lookup(|_, _| None)
    }

    /// Handles natural end-of-surah playback, consulting `local_lookup(rewayat_id, next_surah)`
    /// BEFORE falling back to CDN [`MushafPlayerEffect::FetchTimestamps`].
    pub fn on_surah_ended_with_lookup<F>(&mut self, mut local_lookup: F) -> Vec<MushafPlayerEffect>
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        // While loading, the item that ended belongs to the previous surah.
        if !self.active || self.is_loading() {
            return Vec::new();
        }

        // 1. Check verse repeat on the surah's final verse (whose end is audio EOF).
        if self.numbering_mode != TimingNumberingMode::Disabled
            && self.verse_repeat_count != 1
            && self.current_ayah > 0
            && (self.verse_repeat_count == 0 || self.verse_play_count < self.verse_repeat_count)
        {
            if self.verse_repeat_count != 0 {
                self.verse_play_count += 1;
            }
            // Reset `paused` in case AVFoundation fired `timeControlStatus == .paused`
            // concurrently with EOF (`MAJOR-3`) so verse tracking & Lock Screen stay live.
            self.paused = false;
            self.buffering = false;
            let eof_trigger = self.eof_seek_trigger_ms();
            let loop_start = self.verse_loop_start_entry(self.current_ayah);
            let mut fx = self.jump_to_ayah_in_current_surah_with_trigger(loop_start, eof_trigger);
            fx.push(MushafPlayerEffect::ResumePlayer);
            fx.push(MushafPlayerEffect::SetRate { rate: self.rate });
            fx.push(MushafPlayerEffect::EmitState {
                playback_state: "playing".to_owned(),
                surah: self.current_surah,
                ayah: self.current_ayah,
            });
            return fx;
        }
        self.verse_play_count = 1;

        // 2. Check range repeat when surah ends naturally on the range's final surah.
        if let Some(end) = self.range_end
            && self.current_surah >= end.surah
        {
            if self.range_repeat_count == 0 || self.range_play_count < self.range_repeat_count {
                if self.range_repeat_count != 0 {
                    self.range_play_count += 1;
                }
                self.verse_play_count = 1;
                if let Some(start) = self.range_start {
                    if start.surah == self.current_surah {
                        // Reset `paused` on same-surah EOF range repeat (`MAJOR-3`).
                        self.paused = false;
                        self.buffering = false;
                        let eof_trigger = self.eof_seek_trigger_ms();
                        let start_entry = self.resolved_range_start_entry(start.ayah);
                        let mut fx = self
                            .jump_to_ayah_in_current_surah_with_trigger(start_entry, eof_trigger);
                        fx.push(MushafPlayerEffect::ResumePlayer);
                        fx.push(MushafPlayerEffect::SetRate { rate: self.rate });
                        fx.push(MushafPlayerEffect::EmitState {
                            playback_state: "playing".to_owned(),
                            surah: self.current_surah,
                            ayah: self.current_ayah,
                        });
                        return fx;
                    }
                    self.paused = false;
                    let local = local_lookup(&self.rewayat_id, start.surah);
                    return self.transition_to_surah_with_timings(start.surah, start.ayah, local);
                }
            }
            return self.stop();
        }

        // 3. Default: advance to next surah offline via local_lookup before CDN fallback.
        if self.current_surah < 114 {
            self.paused = false;
            self.verse_play_count = 1;
            let next_surah = self.current_surah + 1;
            let local = local_lookup(&self.rewayat_id, next_surah);
            self.transition_to_surah_with_timings(next_surah, 1, local)
        } else {
            self.stop()
        }
    }
}

impl MushafPlaybackController {
    /// Returns to the start of the range for its next pass, or ends playback after the last one.
    pub(super) fn loop_or_finish_range<F>(
        &mut self,
        trigger_ms: Option<u64>,
        local_lookup: &mut F,
    ) -> Vec<MushafPlayerEffect>
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if self.range_repeat_count == 0 || self.range_play_count < self.range_repeat_count {
            if self.range_repeat_count != 0 {
                self.range_play_count += 1;
            }
            self.verse_play_count = 1;
            if let Some(start) = self.range_start {
                if start.surah == self.current_surah {
                    let start_entry = self.resolved_range_start_entry(start.ayah);
                    return self
                        .jump_to_ayah_in_current_surah_with_trigger(start_entry, trigger_ms);
                }
                let local = local_lookup(&self.rewayat_id, start.surah);
                return self.transition_to_surah_with_timings(start.surah, start.ayah, local);
            }
        }
        self.stop()
    }

    fn jump_to_ayah_in_current_surah(&mut self, ayah: u16) -> Vec<MushafPlayerEffect> {
        self.jump_to_ayah_in_current_surah_with_trigger(ayah, None)
    }

    fn jump_to_ayah_in_current_surah_with_trigger(
        &mut self,
        ayah: u16,
        trigger_ms: Option<u64>,
    ) -> Vec<MushafPlayerEffect> {
        let clamped = ayah.clamp(1, self.max_entry_ayah_for_current_surah());
        let seek_ms = self
            .timing_for_ayah(clamped)
            .map(|t| t.start_ms)
            .unwrap_or(0);
        self.current_ayah = clamped;
        self.position_ms = seek_ms;
        self.arm_seek_settle(seek_ms, trigger_ms);
        let primary_key = self
            .current_verse_keys()
            .into_iter()
            .next()
            .unwrap_or_else(|| format!("{}:{clamped}", self.current_surah));
        let mut effects = vec![
            MushafPlayerEffect::SeekToMs {
                position_ms: seek_ms,
                surah: self.current_surah,
                ayah: clamped,
            },
            MushafPlayerEffect::EmitAyah {
                surah: self.current_surah,
                ayah: clamped,
                verse_key: primary_key,
            },
        ];
        if std::mem::take(&mut self.in_basmala_intro) {
            effects.push(MushafPlayerEffect::EmitBasmalaIntro { surah: 0 });
        }
        effects
    }
}
