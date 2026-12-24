//! Position ticks: seek settling, Basmala intro, verse and range repeat.

use super::{MushafPlaybackController, MushafPlayerEffect, SurahTimings};
use crate::timing_numbering::{RawAyahTimestamp, TimingNumberingMode, is_in_basmala_intro};

impl MushafPlaybackController {
    /// Periodic position tick (e.g. every 150–200 ms) from the platform audio player.
    ///
    /// Falls back to CDN [`MushafPlayerEffect::FetchTimestamps`] on cross-surah range loops.
    /// Prefer [`Self::tick_with_lookup`] so offline cross-surah transitions consult local
    /// `TimestampsDb` before falling back to CDN.
    pub fn tick(&mut self, position_ms: u64) -> Vec<MushafPlayerEffect> {
        self.tick_with_lookup(position_ms, |_, _| None)
    }

    /// Periodic position tick consulting `local_lookup(rewayat_id, surah)` before emitting
    /// CDN [`MushafPlayerEffect::FetchTimestamps`] on cross-surah range loops.
    pub fn tick_with_lookup<F>(
        &mut self,
        position_ms: u64,
        mut local_lookup: F,
    ) -> Vec<MushafPlayerEffect>
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if !self.active
            || self.paused
            || self.timestamps.is_empty()
            || self.numbering_mode == TimingNumberingMode::Disabled
        {
            return Vec::new();
        }
        self.position_ms = position_ms;
        if self.seek_settle_ticks > 0 {
            let landed_near_target = match self.pending_seek_target_ms {
                Some(target_ms) => self.is_seek_landed(position_ms, target_ms),
                None => true,
            };
            if landed_near_target {
                self.seek_settle_ticks -= 1;
                if self.seek_settle_ticks == 0 {
                    self.clear_seek_settle();
                }
            } else {
                // Stale pre-seek timestamp from slow HTTP seek: wait up to 40 ticks (2,000 ms @ 20 Hz).
                self.stale_seek_ticks_remaining = self.stale_seek_ticks_remaining.saturating_sub(1);
                if self.stale_seek_ticks_remaining == 0 {
                    self.clear_seek_settle();
                }
            }
            return Vec::new();
        }

        // 1. Check Basmala intro before first non-zero ayah (surahs 2..=114 except 9)
        let raw_for_intro: Vec<RawAyahTimestamp> = self
            .timestamps
            .iter()
            .take(2)
            .map(|t| RawAyahTimestamp {
                surah_number: self.current_surah,
                ayah_number: t.ayah,
                timestamp_from_ms: t.start_ms,
                timestamp_to_ms: t.end_ms,
                duration_ms: t.end_ms.saturating_sub(t.start_ms),
            })
            .collect();
        let intro_now = is_in_basmala_intro(&raw_for_intro, position_ms, self.current_surah);
        if intro_now != self.in_basmala_intro {
            self.in_basmala_intro = intro_now;
            return vec![MushafPlayerEffect::EmitBasmalaIntro {
                surah: if intro_now { self.current_surah } else { 0 },
            }];
        }
        if intro_now {
            return Vec::new();
        }

        // 2. Check end of current verse loop unit for verse repeat OR range end
        let (loop_start_ayah, loop_end_ayah) = self.verse_loop_unit(self.current_ayah);
        if let Some(cur) = self.last_timing_for_ayah(self.current_ayah)
            && cur.end_ms > cur.start_ms
            && position_ms
                >= cur
                    .end_ms
                    .saturating_sub(Self::effective_end_margin_ms(cur))
        {
            // Verse repeat (0 = infinite) fires ONLY at the end of the full verse loop unit
            // (so split Hafs verses like Bazzi 112:3 [entries 3..=4] or Warsh 2:255 [253..=254]
            // play every constituent entry before looping back to `loop_start_ayah`).
            if self.current_ayah >= loop_end_ayah
                && (self.verse_repeat_count == 0 || self.verse_play_count < self.verse_repeat_count)
            {
                if self.verse_repeat_count != 0 {
                    self.verse_play_count += 1;
                }
                let loop_start_ms = self
                    .timing_for_ayah(loop_start_ayah)
                    .map(|t| t.start_ms)
                    .unwrap_or(cur.start_ms);
                self.current_ayah = loop_start_ayah;
                self.position_ms = loop_start_ms;
                self.arm_seek_settle(loop_start_ms, Some(position_ms));
                return vec![MushafPlayerEffect::SeekToMs {
                    position_ms: loop_start_ms,
                    surah: self.current_surah,
                    ayah: loop_start_ayah,
                }];
            }

            // Reached inclusive range end?
            if let Some(end) = self.range_end
                && self.current_surah == end.surah
                && self.current_ayah >= self.resolved_range_end_entry(end.ayah)
            {
                return self.loop_or_finish_range(Some(position_ms), &mut local_lookup);
            }
        }

        // 3. O(log n) binary search for active ayah at `position_ms`
        let Some(found) = self.find_ayah_at_ms(position_ms) else {
            return Vec::new();
        };
        if found.ayah != self.current_ayah {
            // An entry of no length has no end to stop at, so playback can step past the range.
            if let Some(end) = self.range_end
                && self.current_surah == end.surah
                && found.ayah > self.resolved_range_end_entry(end.ayah)
            {
                return self.loop_or_finish_range(Some(position_ms), &mut local_lookup);
            }
            let left_verse_unit = found.ayah < loop_start_ayah || found.ayah > loop_end_ayah;
            self.current_ayah = found.ayah;
            if left_verse_unit {
                self.verse_play_count = 1;
            }
            let primary_key = self
                .current_verse_keys()
                .into_iter()
                .next()
                .unwrap_or_else(|| format!("{}:{}", self.current_surah, found.ayah));
            return vec![MushafPlayerEffect::EmitAyah {
                surah: self.current_surah,
                ayah: found.ayah,
                verse_key: primary_key,
            }];
        }

        Vec::new()
    }
}
