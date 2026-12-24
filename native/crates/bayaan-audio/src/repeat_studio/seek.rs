//! Repeat seeks and deciding when a pending seek has landed.

use super::{
    MAIN_REPEAT_END_MARGIN_MS, PendingSeekOrigin, REPEAT_SEEK_SETTLE_MAX_TICKS,
    REPEAT_SEEK_SETTLE_WINDOW_MS, RepeatStudioAction, RepeatStudioController,
    SEEK_LANDED_BACK_TOLERANCE_MS, SEEK_LANDED_TOLERANCE_MS,
};
use crate::timing_numbering::TimingNumbering;

impl RepeatStudioController {
    pub(super) fn trigger_verse_repeat(
        &mut self,
        numbering: &TimingNumbering,
        loop_start_entry: u16,
        trigger_ms: Option<u64>,
        now_ms: Option<u64>,
        origin: PendingSeekOrigin,
    ) -> RepeatStudioAction {
        if self.verse_repeat_count != 0 {
            self.verse_play_count = self.verse_play_count.saturating_add(1);
        }
        let target_ms = numbering
            .entry_by_ayah(loop_start_entry)
            .map(|e| e.timestamp_from_ms)
            .unwrap_or(0);
        self.current_entry_ayah = loop_start_entry;
        self.arm_pending_seek(target_ms, trigger_ms, now_ms, origin);
        RepeatStudioAction::SeekToMs {
            position_ms: target_ms,
            entry_ayah: loop_start_entry,
        }
    }

    pub(super) fn trigger_range_boundary(
        &mut self,
        numbering: &TimingNumbering,
        range_start_entry: u16,
        trigger_ms: Option<u64>,
        now_ms: Option<u64>,
        origin: PendingSeekOrigin,
    ) -> RepeatStudioAction {
        if self.range_repeat_count == 0 || self.range_play_count < self.range_repeat_count {
            if self.range_repeat_count != 0 {
                self.range_play_count = self.range_play_count.saturating_add(1);
            }
            self.verse_play_count = 1;
            let target_ms = numbering
                .entry_by_ayah(range_start_entry)
                .map(|e| e.timestamp_from_ms)
                .unwrap_or(0);
            self.current_entry_ayah = range_start_entry;
            self.arm_pending_seek(target_ms, trigger_ms, now_ms, origin);
            RepeatStudioAction::SeekToMs {
                position_ms: target_ms,
                entry_ayah: range_start_entry,
            }
        } else {
            self.stop();
            RepeatStudioAction::CompleteAndPause
        }
    }

    pub(super) fn arm_pending_seek(
        &mut self,
        target_ms: u64,
        trigger_ms: Option<u64>,
        now_ms: Option<u64>,
        origin: PendingSeekOrigin,
    ) {
        self.pending_seek_origin = origin;
        self.landed_short_of_ms = None;
        self.pending_seek_target_ms = Some(target_ms);
        self.pending_seek_trigger_ms = trigger_ms;
        self.pending_seek_started_at_ms = now_ms;
        self.pending_seek_ticks_remaining = REPEAT_SEEK_SETTLE_MAX_TICKS;
    }

    pub(super) fn clear_pending_seek(&mut self) {
        self.pending_seek_target_ms = None;
        self.pending_seek_trigger_ms = None;
        self.pending_seek_started_at_ms = None;
        self.pending_seek_ticks_remaining = 0;
    }

    /// Whether the settle window of the pending seek has passed; `None` without a clock.
    pub(super) fn is_seek_window_over(&self, now_ms: Option<u64>) -> Option<bool> {
        let elapsed = now_ms?.saturating_sub(self.pending_seek_started_at_ms?);
        Some(elapsed >= REPEAT_SEEK_SETTLE_WINDOW_MS)
    }

    pub(super) fn is_just_before_target(position_ms: u64, target_ms: u64) -> bool {
        let back_tol = SEEK_LANDED_BACK_TOLERANCE_MS.min(target_ms / 2);
        (target_ms.saturating_sub(back_tol)..target_ms).contains(&position_ms)
    }

    /// Unlike a repeat's target, the user's may be anywhere in an entry, its end margin included.
    pub(super) fn is_user_seek_landed(position_ms: u64, target_ms: u64) -> bool {
        Self::is_just_before_target(position_ms, target_ms)
            || (target_ms..=target_ms.saturating_add(SEEK_LANDED_TOLERANCE_MS))
                .contains(&position_ms)
    }

    /// Preserves `MAIN_REPEAT_END_MARGIN_MS` (120 ms) on all entries >= 480 ms while scaling
    /// down to `duration / 4` on ultra-short ayahs (e.g. `113:4` = 105 ms, `74:3` = 112 ms) so
    /// an entry never triggers on its opening millisecond.
    pub(super) fn effective_end_margin_ms(entry: crate::timing_numbering::RawAyahTimestamp) -> u64 {
        let duration = entry
            .timestamp_to_ms
            .saturating_sub(entry.timestamp_from_ms);
        MAIN_REPEAT_END_MARGIN_MS.min(duration / 4)
    }

    pub(super) fn is_seek_landed(
        numbering: &TimingNumbering,
        position_ms: u64,
        target_ms: u64,
        trigger_ms: Option<u64>,
    ) -> bool {
        // 1. On backward repeat seeks (`trigger_ms > target_ms`), a stale forward-drifting
        //    pre-seek position (`position_ms >= trigger_ms`) can NEVER satisfy `landed`.
        if let Some(trig) = trigger_ms
            && trig > target_ms
            && position_ms >= trig
        {
            return false;
        }

        // 2. Reject positions strictly before `target_ms` beyond small CMTime rounding jitter.
        if position_ms < target_ms && !Self::is_just_before_target(position_ms, target_ms) {
            return false;
        }

        // 3. Bound upper landing window strictly below the target entry's end-trigger margin
        //    so short ayahs (<= 620 ms like `20:1` = 541 ms or `140..590` = 450 ms) never falsely
        //    accept stale pre-seek positions near the end of the ayah (`MAJOR-2`).
        if let Some(target_entry) = numbering.entry_at_position_ms(target_ms)
            && target_entry.timestamp_to_ms > target_entry.timestamp_from_ms
        {
            let margin = Self::effective_end_margin_ms(target_entry);
            let end_trigger = target_entry.timestamp_to_ms.saturating_sub(margin);
            if position_ms >= end_trigger {
                return false;
            }
            let safe_span = end_trigger.saturating_sub(target_ms);
            let forward_tol = SEEK_LANDED_TOLERANCE_MS
                .min(safe_span.saturating_mul(3) / 4)
                .max(1);
            let max_landed = if safe_span > SEEK_LANDED_TOLERANCE_MS.saturating_mul(2) {
                end_trigger.saturating_sub(1)
            } else {
                target_ms.saturating_add(forward_tol)
            };
            return position_ms <= max_landed;
        }

        position_ms.abs_diff(target_ms) <= SEEK_LANDED_TOLERANCE_MS
    }
}
