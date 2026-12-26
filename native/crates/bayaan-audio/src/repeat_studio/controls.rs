//! Accessors, start, numbering attachment, stop and manual seek.

use super::{
    PendingSeekOrigin, RepeatStudioAction, RepeatStudioConfig, RepeatStudioController,
    RepeatStudioSnapshot,
};
use crate::mushaf_player::ayah_count_for_surah;
use crate::timing_numbering::{TimingNumbering, TimingNumberingMode};
use bayaan_models::{AudioSourceKind, RewayahId};
use std::sync::Arc;

impl RepeatStudioController {
    /// Creates an inactive repeat studio controller.
    pub const fn new() -> Self {
        Self {
            active: false,
            source: AudioSourceKind::Main,
            surah: 0,
            from_ayah: 1,
            to_ayah: 1,
            verse_repeat_count: 1,
            range_repeat_count: 1,
            verse_play_count: 1,
            range_play_count: 1,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
            numbering: None,
            current_entry_ayah: 0,
            pending_seek_target_ms: None,
            pending_seek_trigger_ms: None,
            pending_seek_started_at_ms: None,
            pending_seek_ticks_remaining: 0,
            pending_seek_origin: PendingSeekOrigin::Start,
            landed_short_of_ms: None,
            pending_initial_seek: false,
        }
    }

    pub const fn is_active(&self) -> bool {
        self.active
    }

    pub const fn source(&self) -> AudioSourceKind {
        self.source
    }

    pub const fn surah(&self) -> u16 {
        self.surah
    }

    pub const fn from_ayah(&self) -> u16 {
        self.from_ayah
    }

    pub const fn to_ayah(&self) -> u16 {
        self.to_ayah
    }

    pub const fn verse_repeat_count(&self) -> u32 {
        self.verse_repeat_count
    }

    pub const fn range_repeat_count(&self) -> u32 {
        self.range_repeat_count
    }

    pub fn snapshot(&self) -> RepeatStudioSnapshot {
        RepeatStudioSnapshot {
            active: self.active,
            source: self.source,
            surah: self.surah,
            from_ayah: self.from_ayah,
            to_ayah: self.to_ayah,
            verse_repeat_count: self.verse_repeat_count,
            range_repeat_count: self.range_repeat_count,
            verse_play_count: self.verse_play_count,
            range_play_count: self.range_play_count,
            current_entry_ayah: self.current_entry_ayah,
            numbering_mode: self
                .numbering
                .as_ref()
                .map_or(TimingNumberingMode::Hafs, |n| n.mode()),
            pending_seek_target_ms: self.pending_seek_target_ms,
            pending_initial_seek: self.pending_initial_seek,
        }
    }

    /// Starts or reconfigures A-B repeat studio, resetting all loop counters atomically.
    ///
    /// When `arm_initial_seek` is `true` and a start entry timestamp exists for `from_ayah`
    /// (with non-`Disabled` numbering), returns `Some(start_ms)` and arms the 2,000 ms settle guard.
    pub fn start(
        &mut self,
        config: RepeatStudioConfig,
        numbering: Option<Arc<TimingNumbering>>,
        arm_initial_seek: bool,
        now_ms: Option<u64>,
    ) -> Option<u64> {
        let surah = config.surah.clamp(1, 114);
        let max_ayah = ayah_count_for_surah(surah);
        let units = config
            .units
            .filter(|u| u.first.surah == surah && u.last.surah == surah);
        let (from, to) = units
            .as_ref()
            .map_or((config.from_ayah, config.to_ayah), |u| {
                (u.first.hafs_first_ayah, u.last.hafs_last_ayah)
            });
        let from_ayah = from.clamp(1, max_ayah);
        let to_ayah = to.clamp(from_ayah, max_ayah);

        self.active = true;
        self.source = if matches!(
            config.source,
            AudioSourceKind::Main | AudioSourceKind::Mushaf
        ) {
            config.source
        } else {
            AudioSourceKind::Main
        };
        self.surah = surah;
        self.from_ayah = from_ayah;
        self.to_ayah = to_ayah;
        self.verse_repeat_count = config.verse_repeat_count;
        self.range_repeat_count = config.range_repeat_count;
        self.verse_play_count = 1;
        self.range_play_count = 1;
        self.mushaf_rewayah = config.mushaf_rewayah;
        self.units = units;
        self.numbering = numbering.filter(|n| n.surah() == surah);
        self.clear_pending_seek();
        self.landed_short_of_ms = None;
        self.pending_initial_seek = false;

        let start_entry = self.numbering.as_ref().and_then(|n| {
            if n.mode() == TimingNumberingMode::Disabled {
                None
            } else {
                self.first_range_entry(n)
            }
        });
        self.current_entry_ayah = start_entry.map_or(from_ayah, |e| e.ayah_number);

        if arm_initial_seek {
            if let Some(entry) = start_entry {
                self.arm_pending_seek(
                    entry.timestamp_from_ms,
                    None,
                    now_ms,
                    PendingSeekOrigin::Start,
                );
                return Some(entry.timestamp_from_ms);
            }
            // Uncached surah or pending timing vote (`MAJOR-4`): retain a deferred initial-seek
            // flag so the range starts at `from_ayah` once timestamps arrive.
            self.pending_initial_seek = true;
        }
        None
    }

    /// Attaches or refreshes the resolved [`TimingNumbering`] table for the active surah.
    ///
    /// Leaves any pending deferred initial seek (started on an uncached surah) intact
    /// so the next [`Self::tick`] emits [`RepeatStudioAction::SeekToMs`] automatically, or use
    /// [`Self::attach_numbering_with_seek`] to emit that seek immediately on timestamp arrival.
    pub fn attach_numbering(&mut self, numbering: Arc<TimingNumbering>) {
        if !self.active || numbering.surah() != self.surah {
            return;
        }
        if numbering.mode() != TimingNumberingMode::Disabled
            && let Some(start) = self.first_range_entry(&numbering)
            && (self.current_entry_ayah == 0 || self.pending_initial_seek)
        {
            self.current_entry_ayah = start.ayah_number;
        }
        self.numbering = Some(numbering);
    }

    /// Attaches or refreshes the resolved [`TimingNumbering`] table for the active surah and,
    /// when a deferred initial seek (`MAJOR-4`) past the first verse is pending, consumes it
    /// immediately by arming the 2,000 ms seek-settle window and returning
    /// [`RepeatStudioAction::SeekToMs`]. A range from the first verse and entry depends on the
    /// position, so its seek is left to the next [`Self::tick`].
    pub fn attach_numbering_with_seek(
        &mut self,
        numbering: Arc<TimingNumbering>,
        now_ms: Option<u64>,
    ) -> RepeatStudioAction {
        if !self.active || numbering.surah() != self.surah {
            return RepeatStudioAction::None;
        }
        if numbering.mode() != TimingNumberingMode::Disabled {
            if let Some(start) = self.first_range_entry(&numbering) {
                if self.current_entry_ayah == 0 || self.pending_initial_seek {
                    self.current_entry_ayah = start.ayah_number;
                }
                if self.pending_initial_seek && (self.from_ayah > 1 || start.ayah_number > 1) {
                    self.pending_initial_seek = false;
                    let target_ms = start.timestamp_from_ms;
                    let entry_ayah = start.ayah_number;
                    self.numbering = Some(numbering);
                    self.arm_pending_seek(target_ms, None, now_ms, PendingSeekOrigin::Start);
                    return RepeatStudioAction::SeekToMs {
                        position_ms: target_ms,
                        entry_ayah,
                    };
                }
            } else {
                self.pending_initial_seek = false;
            }
        }
        self.numbering = Some(numbering);
        RepeatStudioAction::None
    }

    /// Stops and clears all active repeat studio state.
    pub fn stop(&mut self) {
        self.active = false;
        self.verse_play_count = 1;
        self.range_play_count = 1;
        self.current_entry_ayah = 0;
        self.units = None;
        self.numbering = None;
        self.pending_initial_seek = false;
        self.landed_short_of_ms = None;
        self.clear_pending_seek();
    }

    /// Updates the tracked verse on an explicit user seek and guards it like the controller's own
    /// seeks: a position from before it must not count as leaving the verse sought.
    pub fn on_manual_seek(&mut self, position_ms: u64) {
        if !self.active {
            return;
        }
        self.pending_initial_seek = false;
        self.landed_short_of_ms = None;
        self.clear_pending_seek();
        let Some(numbering) = self
            .numbering
            .clone()
            .filter(|n| n.mode() != TimingNumberingMode::Disabled)
        else {
            return;
        };
        self.arm_pending_seek(position_ms, None, None, PendingSeekOrigin::User);
        if let Some(entry) = numbering.entry_at_position_ms(position_ms)
            && entry.ayah_number > 0
        {
            let (prev_start, prev_end) = self.verse_loop_unit(&numbering, self.current_entry_ayah);
            if entry.ayah_number < prev_start || entry.ayah_number > prev_end {
                self.verse_play_count = 1;
            }
            self.current_entry_ayah = entry.ayah_number;
        }
    }
}
