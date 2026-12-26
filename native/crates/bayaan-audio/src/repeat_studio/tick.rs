//! Position ticks and end of track.

use super::{PendingSeekOrigin, RepeatStudioAction, RepeatStudioController};
use crate::timing_numbering::TimingNumberingMode;
use bayaan_models::AudioSourceKind;

impl RepeatStudioController {
    /// Evaluates a playback position update for `source`.
    ///
    /// When `enforce_seek_settle` is `true`, stale pre-seek positions arriving while an
    /// asynchronous native `AVPlayer.seek(to:)` is in flight are ignored for up to
    /// [`REPEAT_SEEK_SETTLE_WINDOW_MS`] (2,000 ms) or [`REPEAT_SEEK_SETTLE_MAX_TICKS`] (40 ticks),
    /// clearing early as soon as `position_ms` lands near the seek target.
    pub fn tick(
        &mut self,
        source: AudioSourceKind,
        position_ms: u64,
        now_ms: Option<u64>,
        enforce_seek_settle: bool,
    ) -> RepeatStudioAction {
        if !self.active || source != self.source {
            return RepeatStudioAction::None;
        }
        let Some(numbering) = self.numbering.clone() else {
            return RepeatStudioAction::None;
        };
        if numbering.mode() == TimingNumberingMode::Disabled {
            return RepeatStudioAction::None;
        }

        // 0. Deferred initial seek started before timestamps arrived (`MAJOR-4`). Before ayah 1
        //    there is only the Basmala intro, which plays on into the range.
        if self.pending_initial_seek {
            self.pending_initial_seek = false;
            if let Some(start_entry) = self.first_range_entry(&numbering) {
                let target_ms = start_entry.timestamp_from_ms;
                self.current_entry_ayah = start_entry.ayah_number;
                if (position_ms < target_ms && (self.from_ayah > 1 || start_entry.ayah_number > 1))
                    || position_ms >= start_entry.timestamp_to_ms
                {
                    self.arm_pending_seek(target_ms, None, now_ms, PendingSeekOrigin::Start);
                    return RepeatStudioAction::SeekToMs {
                        position_ms: target_ms,
                        entry_ayah: start_entry.ayah_number,
                    };
                }
            }
        }

        // 1. Seek-settle guard (2,000 ms / 40 ticks @ 20 Hz).
        //    Never clears AND falls through on the same tick (prevents double-triggers on short
        //    ayahs <= 620 ms and on seek-settle timeout ticks, `MAJOR-2`).
        if enforce_seek_settle {
            if let Some(target_ms) = self.pending_seek_target_ms {
                let landed = if self.pending_seek_origin == PendingSeekOrigin::User {
                    Self::is_user_seek_landed(position_ms, target_ms)
                } else {
                    Self::is_seek_landed(
                        &numbering,
                        position_ms,
                        target_ms,
                        self.pending_seek_trigger_ms,
                    )
                };
                // A user seek carries no clock: its window starts with the first tick after it.
                if self.pending_seek_origin == PendingSeekOrigin::User
                    && self.pending_seek_started_at_ms.is_none()
                {
                    self.pending_seek_started_at_ms = now_ms;
                }
                let timed_out = self.is_seek_window_over(now_ms).unwrap_or_else(|| {
                    self.pending_seek_ticks_remaining =
                        self.pending_seek_ticks_remaining.saturating_sub(1);
                    self.pending_seek_ticks_remaining == 0
                });
                if landed && position_ms < target_ms {
                    self.landed_short_of_ms = Some(target_ms);
                }
                if landed || timed_out {
                    self.clear_pending_seek();
                }
                return RepeatStudioAction::None;
            }
        } else {
            self.clear_pending_seek();
        }

        // A seek may land a little before its target and report that position more than once:
        // it is already the target's verse, not a return to the previous one.
        let position_ms = match self.landed_short_of_ms {
            Some(target_ms) if Self::is_just_before_target(position_ms, target_ms) => target_ms,
            _ => {
                self.landed_short_of_ms = None;
                position_ms
            }
        };

        // 2. Basmala intro guard (`ayah == 0` pre-roll or silence before verse 1).
        if numbering.is_in_basmala_intro(position_ms) {
            return RepeatStudioAction::None;
        }

        // 3. O(log n) lookup of active timing entry.
        let Some(found) = numbering.entry_at_position_ms(position_ms) else {
            return RepeatStudioAction::None;
        };
        if found.ayah_number == 0 {
            return RepeatStudioAction::None;
        }

        let range_start_entry = self.resolved_range_start_entry(&numbering);
        let range_end_entry = self.resolved_range_end_entry(&numbering);

        if self.current_entry_ayah == 0 {
            self.current_entry_ayah = found.ayah_number;
        }

        // 4. Detect boundary transitions across timing entries (catching slow ticks that stepped
        //    directly across a verse or range end without landing inside the 120 ms margin).
        let (prev_loop_start, prev_loop_end) =
            self.verse_loop_unit(&numbering, self.current_entry_ayah);
        if found.ayah_number != self.current_entry_ayah {
            let left_prev_unit =
                found.ayah_number < prev_loop_start || found.ayah_number > prev_loop_end;
            if self.current_entry_ayah >= range_start_entry
                && self.current_entry_ayah <= range_end_entry
                && found.ayah_number > prev_loop_end
                && (self.verse_repeat_count == 0 || self.verse_play_count < self.verse_repeat_count)
            {
                return self.trigger_verse_repeat(
                    &numbering,
                    prev_loop_start,
                    Some(position_ms),
                    now_ms,
                    PendingSeekOrigin::EntryEnd,
                );
            }
            self.current_entry_ayah = found.ayah_number;
            if left_prev_unit {
                self.verse_play_count = 1;
            }
        }

        // 5. Before range start: wait until playback enters the range.
        if found.ayah_number < range_start_entry {
            return RepeatStudioAction::None;
        }

        // 6. Overshot past inclusive range end: trigger range repeat or complete.
        if found.ayah_number > range_end_entry {
            return self.trigger_range_boundary(
                &numbering,
                range_start_entry,
                Some(position_ms),
                now_ms,
                PendingSeekOrigin::EntryEnd,
            );
        }

        // 7. Inside range: evaluate end-of-verse margin on the current entry.
        let (loop_start, loop_end) = self.verse_loop_unit(&numbering, found.ayah_number);
        let ending = numbering
            .verse_end_entry_at_position_ms(position_ms)
            .unwrap_or(found);
        let end_margin = Self::effective_end_margin_ms(ending);
        if ending.timestamp_to_ms > ending.timestamp_from_ms
            && position_ms.saturating_add(end_margin) >= ending.timestamp_to_ms
        {
            // Verse repeat fires ONLY on the last constituent entry of the verse unit
            // (so split Hafs verses like Bazzi 112:3 [3..=4] or Warsh 2:255 [253..=254]
            // play every entry before repeating from `loop_start`).
            if found.ayah_number >= loop_end
                && (self.verse_repeat_count == 0 || self.verse_play_count < self.verse_repeat_count)
            {
                return self.trigger_verse_repeat(
                    &numbering,
                    loop_start,
                    Some(position_ms),
                    now_ms,
                    PendingSeekOrigin::EntryEnd,
                );
            }

            if found.ayah_number >= range_end_entry {
                return self.trigger_range_boundary(
                    &numbering,
                    range_start_entry,
                    Some(position_ms),
                    now_ms,
                    PendingSeekOrigin::EntryEnd,
                );
            }
        }

        RepeatStudioAction::None
    }

    /// Evaluates natural audio EOF on `source` (e.g. when `to_ayah` is the final ayah of the surah).
    pub fn on_track_ended(
        &mut self,
        source: AudioSourceKind,
        now_ms: Option<u64>,
    ) -> RepeatStudioAction {
        if !self.active || source != self.source {
            return RepeatStudioAction::None;
        }
        let Some(numbering) = self.numbering.clone() else {
            return RepeatStudioAction::None;
        };
        if numbering.mode() == TimingNumberingMode::Disabled {
            return RepeatStudioAction::None;
        }

        // The audio ended before the repeat requested at the entry's end was applied: this pass is
        // already counted, so only ask for the same seek again.
        if self.pending_seek_origin == PendingSeekOrigin::EntryEnd
            && self.is_seek_window_over(now_ms) != Some(true)
            && let Some(target_ms) = self.pending_seek_target_ms
        {
            self.arm_pending_seek(
                target_ms,
                self.pending_seek_trigger_ms,
                now_ms,
                PendingSeekOrigin::TrackEnd,
            );
            return RepeatStudioAction::SeekToMs {
                position_ms: target_ms,
                entry_ayah: self.current_entry_ayah,
            };
        }

        let range_start_entry = self.resolved_range_start_entry(&numbering);
        let active_entry = if self.current_entry_ayah > 0 {
            self.current_entry_ayah
        } else {
            self.resolved_range_end_entry(&numbering)
        };
        let eof_trigger_ms = numbering.entry_by_ayah(active_entry).map(|e| {
            e.timestamp_to_ms
                .saturating_sub(Self::effective_end_margin_ms(e))
        });
        let (loop_start, _loop_end) = self.verse_loop_unit(&numbering, active_entry);

        if self.verse_repeat_count == 0 || self.verse_play_count < self.verse_repeat_count {
            return self.trigger_verse_repeat(
                &numbering,
                loop_start,
                eof_trigger_ms,
                now_ms,
                PendingSeekOrigin::TrackEnd,
            );
        }

        self.trigger_range_boundary(
            &numbering,
            range_start_entry,
            eof_trigger_ms,
            now_ms,
            PendingSeekOrigin::TrackEnd,
        )
    }
}
