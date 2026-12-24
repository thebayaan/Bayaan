//! Pure-Rust Main/Queue Verse A-B Repeat Studio state machine (`RepeatStudioController`).
//!
//! Single source of truth across iOS and Android for Verse Repeat Studio when playback runs on
//! `AudioCoordinator`'s primary queue (`Main` or queue-mode `Mushaf`), sharing identical
//! `TimingNumbering` rules with [`crate::MushafPlaybackController`]:
//! - Non-Hafs split verses (e.g. Bazzi `112:3` -> entries `3..=4`, Warsh `2:255` -> `253..=254`)
//!   always complete every constituent entry before looping back to the start of the verse unit.
//! - Merged verses (e.g. Warsh `2:1-2` -> entry `1`) resolve cleanly via `entry_range_for_hafs_ayah`.
//! - `0` = infinite passes, `1` = play once (1 pass total), `N` = play `N` passes total.
//! - Full 2,000 ms (`REPEAT_SEEK_SETTLE_WINDOW_MS`, matching `origin/develop` `SEEK_SETTLE_TICKS = 10`
//!   at 200 ms) seek-settle window so slow HTTP `AVPlayer.seek(to:)` latency never burns finite counts.
//! - Basmala intro (`ayah == 0` / silence before verse 1) and `TimingNumberingMode::Disabled` never
//!   trigger false verse loops.

use std::sync::Arc;

use bayaan_models::{AudioSourceKind, RewayahId};
use serde::{Deserialize, Serialize};

use crate::mushaf_player::ayah_count_for_surah;
use crate::timing_numbering::{
    AudioUnitRange, CanonicalRewayah, RawAyahTimestamp, TimingNumbering, TimingNumberingMode,
};

/// Seek-settle window in milliseconds matching `origin/develop` `MushafAudioService.ts`
/// (`SEEK_SETTLE_TICKS = 10` at 200 ms = 2,000 ms).
pub const REPEAT_SEEK_SETTLE_WINDOW_MS: u64 = 2_000;

/// Fallback seek-settle tick cap (`40` ticks @ 20 Hz / 50 ms = 2,000 ms) when wall-clock `now_ms`
/// is omitted by a caller.
pub const REPEAT_SEEK_SETTLE_MAX_TICKS: u16 = 40;

/// Anticipation margin (ms) before a timing entry's `timestamp_to_ms` so loops fire cleanly
/// before audio bleeds into the following verse.
const MAIN_REPEAT_END_MARGIN_MS: u64 = 120;

/// Proximity tolerance (ms) around a pending seek target confirming native seek arrival.
const SEEK_LANDED_TOLERANCE_MS: u64 = 500;

/// Small backward jitter tolerance (ms) before a seek target (capped to `target_ms / 2` so
/// pre-seek Basmala `0 ms` never falsely matches an early ayah 1 target like `140 ms`).
const SEEK_LANDED_BACK_TOLERANCE_MS: u64 = 50;

/// Configuration starting a Main/Queue Verse A-B Repeat Studio session.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RepeatStudioConfig {
    /// Target coordinator channel (`AudioSourceKind::Main` or queue-mode `AudioSourceKind::Mushaf`).
    pub source: AudioSourceKind,
    /// Target surah (`1..=114`).
    pub surah: u16,
    /// Inclusive starting Hafs ayah (`1..=max_ayah`).
    pub from_ayah: u16,
    /// Inclusive ending Hafs ayah (`from_ayah..=max_ayah`).
    pub to_ayah: u16,
    /// Per-verse pass count: `0` = infinite, `1` = play once, `N` = play `N` times total.
    pub verse_repeat_count: u32,
    /// Full-range pass count: `0` = infinite, `1` = play once, `N` = play `N` times total.
    pub range_repeat_count: u32,
    /// Displayed Mushaf rewayah (governs whether split Hafs verses loop as a full Hafs span).
    #[serde(default = "default_hafs_rewayah")]
    pub mushaf_rewayah: RewayahId,
    /// The range as verse units of `surah`; replaces `from_ayah` / `to_ayah` with its Hafs
    /// envelope.
    #[serde(default)]
    pub units: Option<AudioUnitRange>,
}

const fn default_hafs_rewayah() -> RewayahId {
    RewayahId::Hafs
}

/// Immutable point-in-time snapshot of [`RepeatStudioController`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct RepeatStudioSnapshot {
    pub active: bool,
    pub source: AudioSourceKind,
    pub surah: u16,
    pub from_ayah: u16,
    pub to_ayah: u16,
    /// `0` = infinite, `1` = once, `N` = N total passes.
    pub verse_repeat_count: u32,
    /// `0` = infinite, `1` = once, `N` = N total passes.
    pub range_repeat_count: u32,
    /// 1-based current pass within the active verse unit.
    pub verse_play_count: u32,
    /// 1-based current pass within the active A-B range.
    pub range_play_count: u32,
    /// Current upstream timing-entry ayah number (`0` before first tracked verse).
    pub current_entry_ayah: u16,
    pub numbering_mode: TimingNumberingMode,
    pub pending_seek_target_ms: Option<u64>,
    #[serde(default)]
    pub pending_initial_seek: bool,
}

/// Action emitted by [`RepeatStudioController::tick`] or [`RepeatStudioController::on_track_ended`].
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RepeatStudioAction {
    /// No repeat boundary triggered on this tick.
    None,
    /// Seek the active channel back to `position_ms` (verse repeat or range repeat).
    SeekToMs { position_ms: u64, entry_ayah: u16 },
    /// Finite range passes exhausted; deactivate studio, reset `RepeatMode::Off`, and pause.
    CompleteAndPause,
}

/// What a pending seek was armed for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum PendingSeekOrigin {
    /// Going to the start of the range.
    Start,
    /// The user's own seek, to any position.
    User,
    /// Repeat requested by [`RepeatStudioController::tick`] shortly before the entry's end: the
    /// audio can still end before the seek is applied.
    EntryEnd,
    /// Repeat requested once the audio had ended.
    TrackEnd,
}

/// Pure-Rust deterministic A-B Verse Repeat Studio controller for `Main` / queue playback.
#[derive(Debug, Clone)]
pub struct RepeatStudioController {
    active: bool,
    source: AudioSourceKind,
    surah: u16,
    from_ayah: u16,
    to_ayah: u16,
    verse_repeat_count: u32,
    range_repeat_count: u32,
    verse_play_count: u32,
    range_play_count: u32,
    mushaf_rewayah: RewayahId,
    units: Option<AudioUnitRange>,
    numbering: Option<Arc<TimingNumbering>>,
    current_entry_ayah: u16,
    pending_seek_target_ms: Option<u64>,
    pending_seek_trigger_ms: Option<u64>,
    pending_seek_started_at_ms: Option<u64>,
    pending_seek_ticks_remaining: u16,
    pending_seek_origin: PendingSeekOrigin,
    /// Target of a seek that landed slightly early, until a position at or past it is seen.
    landed_short_of_ms: Option<u64>,
    pending_initial_seek: bool,
}

impl Default for RepeatStudioController {
    fn default() -> Self {
        Self::new()
    }
}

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

    fn trigger_verse_repeat(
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

    fn trigger_range_boundary(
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

    fn arm_pending_seek(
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

    fn clear_pending_seek(&mut self) {
        self.pending_seek_target_ms = None;
        self.pending_seek_trigger_ms = None;
        self.pending_seek_started_at_ms = None;
        self.pending_seek_ticks_remaining = 0;
    }

    /// Whether the settle window of the pending seek has passed; `None` without a clock.
    fn is_seek_window_over(&self, now_ms: Option<u64>) -> Option<bool> {
        let elapsed = now_ms?.saturating_sub(self.pending_seek_started_at_ms?);
        Some(elapsed >= REPEAT_SEEK_SETTLE_WINDOW_MS)
    }

    fn is_just_before_target(position_ms: u64, target_ms: u64) -> bool {
        let back_tol = SEEK_LANDED_BACK_TOLERANCE_MS.min(target_ms / 2);
        (target_ms.saturating_sub(back_tol)..target_ms).contains(&position_ms)
    }

    /// Unlike a repeat's target, the user's may be anywhere in an entry, its end margin included.
    fn is_user_seek_landed(position_ms: u64, target_ms: u64) -> bool {
        Self::is_just_before_target(position_ms, target_ms)
            || (target_ms..=target_ms.saturating_add(SEEK_LANDED_TOLERANCE_MS))
                .contains(&position_ms)
    }

    /// Preserves `MAIN_REPEAT_END_MARGIN_MS` (120 ms) on all entries >= 480 ms while scaling
    /// down to `duration / 4` on ultra-short ayahs (e.g. `113:4` = 105 ms, `74:3` = 112 ms) so
    /// an entry never triggers on its opening millisecond.
    fn effective_end_margin_ms(entry: crate::timing_numbering::RawAyahTimestamp) -> u64 {
        let duration = entry
            .timestamp_to_ms
            .saturating_sub(entry.timestamp_from_ms);
        MAIN_REPEAT_END_MARGIN_MS.min(duration / 4)
    }

    fn is_seek_landed(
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

    /// Inclusive `(start_entry, end_entry)` timing-entry span repeated by single-verse repeat
    /// (see [`TimingNumbering::verse_repeat_span`]).
    fn verse_loop_unit(&self, numbering: &TimingNumbering, entry_ayah: u16) -> (u16, u16) {
        if let Some(ref units) = self.units {
            return numbering.unit_repeat_span(units, entry_ayah);
        }
        numbering.verse_repeat_span(
            CanonicalRewayah::from_rewayah_id(self.mushaf_rewayah),
            entry_ayah,
            Some(self.from_ayah),
            Some(self.to_ayah),
        )
    }

    /// Timing entry where the selected range starts.
    fn first_range_entry(&self, numbering: &TimingNumbering) -> Option<RawAyahTimestamp> {
        self.units
            .as_ref()
            .and_then(|u| numbering.start_entry_for_unit(&u.first))
            .or_else(|| numbering.start_entry_for_hafs_ayah(self.from_ayah))
    }

    fn resolved_range_start_entry(&self, numbering: &TimingNumbering) -> u16 {
        if numbering.mode() == TimingNumberingMode::Riwayah
            && let Some(entry) = self.first_range_entry(numbering)
        {
            return entry.ayah_number;
        }
        self.from_ayah
    }

    fn resolved_range_end_entry(&self, numbering: &TimingNumbering) -> u16 {
        if numbering.mode() == TimingNumberingMode::Riwayah
            && let Some(end) = self
                .units
                .as_ref()
                .and_then(|u| numbering.end_entry_ayah_for_unit(&u.last))
                .or_else(|| numbering.end_entry_ayah_for_hafs_ayah(self.to_ayah))
        {
            return end;
        }
        self.to_ayah
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::timing_numbering::{
        AudioUnitTarget, RewayahVerseMapService, SurahNumberingInput, TimingSetClass,
        decide_surah_numbering,
    };

    fn make_raw_surah(
        surah: u16,
        count: u16,
        step_ms: u64,
        offset_ms: u64,
    ) -> Vec<RawAyahTimestamp> {
        (1..=count)
            .map(|a| {
                let from = offset_ms + u64::from(a - 1) * step_ms;
                let to = offset_ms + u64::from(a) * step_ms;
                RawAyahTimestamp {
                    surah_number: surah,
                    ayah_number: a,
                    timestamp_from_ms: from,
                    timestamp_to_ms: to,
                    duration_ms: step_ms,
                }
            })
            .collect()
    }

    fn build_numbering(
        surah: u16,
        reciter_rw: Option<CanonicalRewayah>,
        set_class: Option<TimingSetClass>,
        raw: &[RawAyahTimestamp],
    ) -> Arc<TimingNumbering> {
        let vm = RewayahVerseMapService::new();
        let dec = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah: reciter_rw,
                surah,
                entries: raw,
                set_class,
            },
            &vm,
        );
        Arc::new(TimingNumbering::create(
            surah, dec.mode, reciter_rw, dec.reason, raw, &vm,
        ))
    }

    #[test]
    fn bazzi_split_verse_112_3_plays_both_entries_before_looping_and_honors_2000ms_settle() {
        // Bazzi Surah 112 has 5 entries where Hafs 112:3 spans entries 3..=4!
        let raw = make_raw_surah(112, 5, 3_000, 1_000);
        let numbering = build_numbering(112, Some(CanonicalRewayah::AlBazzi), None, &raw);
        assert_eq!(numbering.mode(), TimingNumberingMode::Riwayah);

        let mut studio = RepeatStudioController::new();
        let start_ms = studio.start(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 112,
                from_ayah: 3,
                to_ayah: 3,
                verse_repeat_count: 2,
                range_repeat_count: 2,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            Some(numbering),
            true,
            Some(10_000),
        );
        // Entry 3 starts at 7,000 ms
        assert_eq!(start_ms, Some(7_000));

        // Seek lands at 7,050 ms -> settle clears immediately.
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 7_050, Some(10_100), true),
            RepeatStudioAction::None
        );

        // End of entry 3 (9,920 ms): MUST NOT loop yet (Hafs 112:3 spans entries 3..=4)!
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 9_920, Some(12_900), true),
            RepeatStudioAction::None
        );

        // Enter entry 4 (10,200 ms): verse_play_count MUST stay 1!
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 10_200, Some(13_200), true),
            RepeatStudioAction::None
        );
        assert_eq!(studio.snapshot().verse_play_count, 1);

        // End of entry 4 (12,920 ms): NOW loops back to entry 3 (7,000 ms), play_count 1 -> 2!
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 12_920, Some(15_900), true),
            RepeatStudioAction::SeekToMs {
                position_ms: 7_000,
                entry_ayah: 3
            }
        );
        assert_eq!(studio.snapshot().verse_play_count, 2);

        // Slow HTTP AVPlayer seek latency: 15 stale pre-seek ticks over 1,500 ms (< 2,000 ms)
        // MUST ALL be ignored without burning pass 2 or range_play_count!
        for i in 1..=15u64 {
            assert_eq!(
                studio.tick(
                    AudioSourceKind::Main,
                    12_950 + i * 20,
                    Some(15_900 + i * 100),
                    true
                ),
                RepeatStudioAction::None,
                "stale pre-seek frame {i} within 2000ms settle window must not fire repeat"
            );
        }
        assert_eq!(studio.snapshot().verse_play_count, 2);
        assert_eq!(studio.snapshot().range_play_count, 1);

        // Seek finally lands at 7,100 ms (1,600 ms after seek issued) -> clears settle cleanly.
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 7_100, Some(17_500), true),
            RepeatStudioAction::None
        );
        // Advance through entry 3 -> entry 4 on pass 2 (verse_play_count remains 2).
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 10_500, Some(20_500), true),
            RepeatStudioAction::None
        );
        assert_eq!(studio.snapshot().verse_play_count, 2);

        // End of entry 4 pass 2 -> triggers range repeat pass 1 -> 2, looping back to entry 3!
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 12_920, Some(22_900), true),
            RepeatStudioAction::SeekToMs {
                position_ms: 7_000,
                entry_ayah: 3
            }
        );
        assert_eq!(studio.snapshot().range_play_count, 2);
        assert_eq!(studio.snapshot().verse_play_count, 1);

        // Range pass 2: verse pass 1 -> 2 -> final completion!
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 7_050, Some(23_100), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 10_500, Some(26_000), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 12_920, Some(28_500), true),
            RepeatStudioAction::SeekToMs {
                position_ms: 7_000,
                entry_ayah: 3
            }
        );
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 7_050, Some(28_700), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 10_500, Some(31_500), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 12_920, Some(34_000), true),
            RepeatStudioAction::CompleteAndPause
        );
        assert!(!studio.is_active());
    }

    #[test]
    fn warsh_2_255_split_and_2_1_2_merged_and_infinite_vs_finite_semantics() {
        // Warsh Surah 2 has 285 entries: Hafs 2:1-2 merged in entry 1, Hafs 2:255 split across 253..=254!
        let raw = make_raw_surah(2, 285, 2_000, 500);
        let numbering = build_numbering(2, Some(CanonicalRewayah::Warsh), None, &raw);
        assert_eq!(numbering.mode(), TimingNumberingMode::Riwayah);

        // 1. Infinite single-verse loop on split Ayat al-Kursi (Hafs 2:255 -> entries 253..=254)
        let mut studio = RepeatStudioController::new();
        let start_ms = studio.start(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 2,
                from_ayah: 255,
                to_ayah: 255,
                verse_repeat_count: 0, // infinite
                range_repeat_count: 1,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            Some(Arc::clone(&numbering)),
            true,
            Some(1_000),
        );
        let e253_start = numbering
            .entry_by_ayah(253)
            .expect("e253")
            .timestamp_from_ms;
        let e253_end = numbering.entry_by_ayah(253).expect("e253").timestamp_to_ms;
        let e254_end = numbering.entry_by_ayah(254).expect("e254").timestamp_to_ms;
        assert_eq!(start_ms, Some(e253_start));

        // Land on 253, reach end of 253 -> MUST advance to 254 (no early loop!)
        assert_eq!(
            studio.tick(AudioSourceKind::Main, e253_start + 100, Some(1_100), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio.tick(AudioSourceKind::Main, e253_end - 80, Some(2_900), true),
            RepeatStudioAction::None
        );
        // Enter 254, reach end of 254 -> infinite loop back to 253!
        assert_eq!(
            studio.tick(AudioSourceKind::Main, e253_end + 100, Some(3_100), true),
            RepeatStudioAction::None
        );
        for pass in 0..3u64 {
            let t = 5_000 + pass * 4_000;
            assert_eq!(
                studio.tick(AudioSourceKind::Main, e254_end - 80, Some(t), true),
                RepeatStudioAction::SeekToMs {
                    position_ms: e253_start,
                    entry_ayah: 253
                }
            );
            assert_eq!(
                studio.tick(AudioSourceKind::Main, e253_start + 50, Some(t + 100), true),
                RepeatStudioAction::None
            );
            assert_eq!(
                studio.tick(AudioSourceKind::Main, e253_end + 100, Some(t + 2_100), true),
                RepeatStudioAction::None
            );
        }
        assert!(studio.is_active());

        // 2. Merged Hafs 2:1..=2:2 (both map to entry 1) with range_repeat_count = 1 -> stops after 1 pass!
        let e1_start = numbering.entry_by_ayah(1).expect("e1").timestamp_from_ms;
        let e1_end = numbering.entry_by_ayah(1).expect("e1").timestamp_to_ms;
        let _ = studio.start(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 2,
                from_ayah: 1,
                to_ayah: 2,
                verse_repeat_count: 1,
                range_repeat_count: 1,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            Some(numbering),
            false,
            Some(20_000),
        );
        // Basmala intro (before e1_start = 500ms) -> ignored
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 200, Some(20_200), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio.tick(AudioSourceKind::Main, e1_start + 100, Some(20_600), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio.tick(AudioSourceKind::Main, e1_end - 80, Some(22_400), true),
            RepeatStudioAction::CompleteAndPause
        );
        assert!(!studio.is_active());
    }

    #[test]
    fn major2_short_ayahs_20_1_541ms_450ms_and_105ms_execute_all_3_repeats_without_double_trigger()
    {
        // 1. Real production `20:1` ("طه"): 140..681 ms (541 ms) with 3x verse repeat!
        let surah_20_raw = vec![
            RawAyahTimestamp {
                surah_number: 20,
                ayah_number: 1,
                timestamp_from_ms: 140,
                timestamp_to_ms: 681,
                duration_ms: 541,
            },
            RawAyahTimestamp {
                surah_number: 20,
                ayah_number: 2,
                timestamp_from_ms: 681,
                timestamp_to_ms: 4_200,
                duration_ms: 3_519,
            },
        ];
        let numbering_20 = build_numbering(20, Some(CanonicalRewayah::Hafs), None, &surah_20_raw);
        let mut studio = RepeatStudioController::new();
        let initial = studio.start(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 20,
                from_ayah: 1,
                to_ayah: 1,
                verse_repeat_count: 3,
                range_repeat_count: 1,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            Some(numbering_20),
            true,
            Some(1_000),
        );
        assert_eq!(initial, Some(140));
        // Pre-seek Basmala 0 ms must NOT clear pending seek to 140 ms!
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 0, Some(1_050), true),
            RepeatStudioAction::None
        );
        assert_eq!(studio.snapshot().pending_seek_target_ms, Some(140));
        // Land at 150 ms -> clears settle and returns None.
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 150, Some(1_100), true),
            RepeatStudioAction::None
        );
        assert_eq!(studio.snapshot().pending_seek_target_ms, None);

        // Pass 1 end (561 ms): triggers pass 1 -> 2 (`SeekToMs { 140 }`).
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 561, Some(1_510), true),
            RepeatStudioAction::SeekToMs {
                position_ms: 140,
                entry_ayah: 1,
            }
        );
        assert_eq!(studio.snapshot().verse_play_count, 2);

        // Stale pre-seek ticks while AVPlayer.seek(0.14) is in flight (590, 620, 650, 680, 720 ms):
        // Previously `590.abs_diff(140) = 450 <= 500` falsely cleared settle and fell through!
        for (i, stale_pos) in [561u64, 590, 620, 650, 680, 720].into_iter().enumerate() {
            assert_eq!(
                studio.tick(
                    AudioSourceKind::Main,
                    stale_pos,
                    Some(1_560 + (i as u64) * 50),
                    true
                ),
                RepeatStudioAction::None,
                "stale pre-seek position {stale_pos}ms on 20:1 must NOT double-trigger repeat"
            );
            assert_eq!(studio.snapshot().verse_play_count, 2);
            assert!(studio.is_active());
        }

        // Seek lands on pass 2 (145 ms) -> clears settle and returns None.
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 145, Some(1_900), true),
            RepeatStudioAction::None
        );
        assert_eq!(studio.snapshot().pending_seek_target_ms, None);
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 320, Some(2_075), true),
            RepeatStudioAction::None
        );

        // Pass 2 end (565 ms) -> triggers pass 2 -> 3 (`SeekToMs { 140 }`).
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 565, Some(2_320), true),
            RepeatStudioAction::SeekToMs {
                position_ms: 140,
                entry_ayah: 1,
            }
        );
        assert_eq!(studio.snapshot().verse_play_count, 3);
        // Stale pre-seek ticks on pass 2 -> 3 must also be ignored cleanly!
        for (i, stale_pos) in [590u64, 620, 660].into_iter().enumerate() {
            assert_eq!(
                studio.tick(
                    AudioSourceKind::Main,
                    stale_pos,
                    Some(2_370 + (i as u64) * 50),
                    true
                ),
                RepeatStudioAction::None
            );
            assert_eq!(studio.snapshot().verse_play_count, 3);
            assert!(studio.is_active());
        }

        // Seek lands on pass 3 (150 ms), plays to end (565 ms) -> NOW completes and pauses!
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 150, Some(2_550), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 565, Some(2_965), true),
            RepeatStudioAction::CompleteAndPause
        );
        assert!(!studio.is_active());

        // 2. Explicit 450 ms ayah (`140..590`) with 3x repeat and stale pre-seek ticks!
        let short_450_raw = vec![
            RawAyahTimestamp {
                surah_number: 20,
                ayah_number: 1,
                timestamp_from_ms: 140,
                timestamp_to_ms: 590,
                duration_ms: 450,
            },
            RawAyahTimestamp {
                surah_number: 20,
                ayah_number: 2,
                timestamp_from_ms: 590,
                timestamp_to_ms: 3_000,
                duration_ms: 2_410,
            },
        ];
        let numbering_450 = build_numbering(20, Some(CanonicalRewayah::Hafs), None, &short_450_raw);
        let mut studio450 = RepeatStudioController::new();
        let _ = studio450.start(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 20,
                from_ayah: 1,
                to_ayah: 1,
                verse_repeat_count: 3,
                range_repeat_count: 1,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            Some(numbering_450),
            false,
            Some(10_000),
        );
        // Pass 1 -> 2 at 480 ms (margin = min(120, 450/4) = 112 ms -> end_trigger = 478 ms)
        assert_eq!(
            studio450.tick(AudioSourceKind::Main, 480, Some(10_340), true),
            RepeatStudioAction::SeekToMs {
                position_ms: 140,
                entry_ayah: 1,
            }
        );
        assert_eq!(studio450.snapshot().verse_play_count, 2);
        // Stale ticks at 490, 520, 560, 585 ms MUST ALL return None without double-triggering!
        for (i, stale) in [490u64, 520, 560, 585].into_iter().enumerate() {
            assert_eq!(
                studio450.tick(
                    AudioSourceKind::Main,
                    stale,
                    Some(10_390 + (i as u64) * 50),
                    true
                ),
                RepeatStudioAction::None
            );
            assert_eq!(studio450.snapshot().verse_play_count, 2);
        }
        // Land -> pass 2 -> 3 -> land -> pass 3 completes!
        assert_eq!(
            studio450.tick(AudioSourceKind::Main, 160, Some(10_650), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio450.tick(AudioSourceKind::Main, 480, Some(10_970), true),
            RepeatStudioAction::SeekToMs {
                position_ms: 140,
                entry_ayah: 1,
            }
        );
        assert_eq!(studio450.snapshot().verse_play_count, 3);
        assert_eq!(
            studio450.tick(AudioSourceKind::Main, 160, Some(11_050), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio450.tick(AudioSourceKind::Main, 480, Some(11_370), true),
            RepeatStudioAction::CompleteAndPause
        );
        assert!(!studio450.is_active());

        // 3. Ultra-short 105 ms ayah (`113:4`, `23595..23700`) executes all 3 passes cleanly!
        let ultra_short_raw = vec![
            RawAyahTimestamp {
                surah_number: 113,
                ayah_number: 4,
                timestamp_from_ms: 23_595,
                timestamp_to_ms: 23_700,
                duration_ms: 105,
            },
            RawAyahTimestamp {
                surah_number: 113,
                ayah_number: 5,
                timestamp_from_ms: 23_700,
                timestamp_to_ms: 27_000,
                duration_ms: 3_300,
            },
        ];
        let numbering_113 =
            build_numbering(113, Some(CanonicalRewayah::Hafs), None, &ultra_short_raw);
        let mut studio113 = RepeatStudioController::new();
        let _ = studio113.start(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 113,
                from_ayah: 4,
                to_ayah: 4,
                verse_repeat_count: 3,
                range_repeat_count: 1,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            Some(numbering_113),
            true,
            Some(20_000),
        );
        // Land at 23,600 (clears settle without triggering at opening ms!)
        assert_eq!(
            studio113.tick(AudioSourceKind::Main, 23_600, Some(20_050), true),
            RepeatStudioAction::None
        );
        // Opening ms 23,620 must NOT trigger (margin scaled to 105/4 = 26 ms -> trigger >= 23,674)
        assert_eq!(
            studio113.tick(AudioSourceKind::Main, 23_620, Some(20_070), true),
            RepeatStudioAction::None
        );
        // End of pass 1 (23,680) -> pass 2; stale 23,695 ignored -> land 23,605 -> pass 3 -> complete!
        assert_eq!(
            studio113.tick(AudioSourceKind::Main, 23_680, Some(20_130), true),
            RepeatStudioAction::SeekToMs {
                position_ms: 23_595,
                entry_ayah: 4,
            }
        );
        assert_eq!(
            studio113.tick(AudioSourceKind::Main, 23_695, Some(20_180), true),
            RepeatStudioAction::None
        );
        assert_eq!(studio113.snapshot().verse_play_count, 2);
        assert_eq!(
            studio113.tick(AudioSourceKind::Main, 23_605, Some(20_230), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio113.tick(AudioSourceKind::Main, 23_680, Some(20_305), true),
            RepeatStudioAction::SeekToMs {
                position_ms: 23_595,
                entry_ayah: 4,
            }
        );
        assert_eq!(studio113.snapshot().verse_play_count, 3);
        assert_eq!(
            studio113.tick(AudioSourceKind::Main, 23_605, Some(20_360), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio113.tick(AudioSourceKind::Main, 23_680, Some(20_435), true),
            RepeatStudioAction::CompleteAndPause
        );
        assert!(!studio113.is_active());
    }

    #[test]
    fn major2_seek_settle_timeout_tick_never_falls_through_and_burns_repeat_count() {
        let raw = make_raw_surah(1, 7, 3_000, 0);
        let numbering = build_numbering(1, Some(CanonicalRewayah::Hafs), None, &raw);
        let mut studio = RepeatStudioController::new();
        let _ = studio.start(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 1,
                from_ayah: 2,
                to_ayah: 2,
                verse_repeat_count: 2,
                range_repeat_count: 1,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            Some(numbering),
            false,
            Some(1_000),
        );
        // Trigger pass 1 -> 2 at 5,920 ms (ayah 2 = 3,000..6,000)
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 5_920, Some(4_000), true),
            RepeatStudioAction::SeekToMs {
                position_ms: 3_000,
                entry_ayah: 2,
            }
        );
        assert_eq!(studio.snapshot().verse_play_count, 2);

        // Stale pre-seek tick at exact 2,000 ms timeout (`6,000 - 4,000 = 2,000 ms`) with stale
        // position 5,950 ms MUST clear `pending_seek_target_ms` AND return `None` without burning
        // pass 2 or completing!
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 5_950, Some(6_000), true),
            RepeatStudioAction::None
        );
        assert_eq!(studio.snapshot().pending_seek_target_ms, None);
        assert_eq!(studio.snapshot().verse_play_count, 2);
        assert!(studio.is_active());

        // Next tick lands at 3,050 ms -> plays pass 2 normally and completes at 5,920 ms!
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 3_050, Some(6_050), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio.tick(AudioSourceKind::Main, 5_920, Some(8_920), true),
            RepeatStudioAction::CompleteAndPause
        );
        assert!(!studio.is_active());
    }

    #[test]
    fn major4_pending_initial_seek_on_uncached_surah_with_from_ayah_gt_1_seeks_on_timing_arrival() {
        let raw_s2 = make_raw_surah(2, 286, 2_000, 1_000);
        let numbering_s2 = build_numbering(2, Some(CanonicalRewayah::Hafs), None, &raw_s2);
        let expected_255_ms = numbering_s2
            .entry_by_ayah(255)
            .expect("2:255")
            .timestamp_from_ms;

        // Path A: Explicit `attach_numbering_with_seek` immediately emits `SeekToMs` for 2:255!
        let mut studio_a = RepeatStudioController::new();
        let start_a = studio_a.start(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 2,
                from_ayah: 255,
                to_ayah: 257,
                verse_repeat_count: 1,
                range_repeat_count: 2,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            None, // uncached surah — CDN timings not yet downloaded!
            true,
            Some(1_000),
        );
        assert_eq!(start_a, None);
        assert!(studio_a.snapshot().pending_initial_seek);

        let attach_action =
            studio_a.attach_numbering_with_seek(Arc::clone(&numbering_s2), Some(1_300));
        assert_eq!(
            attach_action,
            RepeatStudioAction::SeekToMs {
                position_ms: expected_255_ms,
                entry_ayah: 255,
            }
        );
        assert!(!studio_a.snapshot().pending_initial_seek);
        assert_eq!(
            studio_a.snapshot().pending_seek_target_ms,
            Some(expected_255_ms)
        );

        // Path B: Legacy `attach_numbering` followed by first `tick` at position 300 ms (ayah 1 /
        // basmala!) ALSO immediately emits `SeekToMs` to 2:255 instead of waiting 2 hours!
        let mut studio_b = RepeatStudioController::new();
        let _ = studio_b.start(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 2,
                from_ayah: 255,
                to_ayah: 257,
                verse_repeat_count: 1,
                range_repeat_count: 2,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            None,
            true,
            Some(2_000),
        );
        assert!(studio_b.snapshot().pending_initial_seek);
        studio_b.attach_numbering(Arc::clone(&numbering_s2));
        assert!(studio_b.snapshot().pending_initial_seek);
        let first_tick = studio_b.tick(AudioSourceKind::Main, 300, Some(2_350), true);
        assert_eq!(
            first_tick,
            RepeatStudioAction::SeekToMs {
                position_ms: expected_255_ms,
                entry_ayah: 255,
            }
        );
        assert!(!studio_b.snapshot().pending_initial_seek);

        // Control: `from_ayah == 1` on an uncached surah does not seek on arrival
        // (avoids jumping past Basmala intro when surah playback naturally starts at 0 ms).
        let mut studio_c = RepeatStudioController::new();
        let _ = studio_c.start(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 2,
                from_ayah: 1,
                to_ayah: 3,
                verse_repeat_count: 1,
                range_repeat_count: 1,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            None,
            true,
            Some(3_000),
        );
        // @ai-start
        assert!(studio_c.snapshot().pending_initial_seek);
        assert_eq!(
            studio_c.attach_numbering_with_seek(numbering_s2, Some(3_300)),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio_c.tick(AudioSourceKind::Main, 200, Some(3_350), true),
            RepeatStudioAction::None
        );
        assert!(!studio_c.snapshot().pending_initial_seek);
        // @ai-end
    }

    // @ai-start
    #[test]
    fn a_verse_recited_twice_in_a_row_ends_with_its_second_recitation() {
        let raw: Vec<RawAyahTimestamp> = [1, 2, 3, 3, 4]
            .into_iter()
            .zip(0u64..)
            .map(|(ayah_number, i)| RawAyahTimestamp {
                surah_number: 112,
                ayah_number,
                timestamp_from_ms: i * 2_000,
                timestamp_to_ms: (i + 1) * 2_000,
                duration_ms: 2_000,
            })
            .collect();
        let numbering = build_numbering(112, Some(CanonicalRewayah::Hafs), None, &raw);
        assert_eq!(numbering.mode(), TimingNumberingMode::Hafs);
        let mut studio = RepeatStudioController::new();
        studio.start(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 112,
                from_ayah: 3,
                to_ayah: 3,
                verse_repeat_count: 2,
                range_repeat_count: 1,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            Some(numbering),
            false,
            None,
        );
        let mut tick = |position| studio.tick(AudioSourceKind::Main, position, None, false);
        assert_eq!(tick(5_950), RepeatStudioAction::None);
        assert_eq!(tick(6_500), RepeatStudioAction::None);
        assert_eq!(
            tick(7_950),
            RepeatStudioAction::SeekToMs {
                position_ms: 4_000,
                entry_ayah: 3
            }
        );
        assert_eq!(tick(5_950), RepeatStudioAction::None);
        assert_eq!(tick(7_950), RepeatStudioAction::CompleteAndPause);
    }

    fn config(
        surah: u16,
        (from_ayah, to_ayah): (u16, u16),
        verse_repeat_count: u32,
    ) -> RepeatStudioConfig {
        RepeatStudioConfig {
            source: AudioSourceKind::Main,
            surah,
            from_ayah,
            to_ayah,
            verse_repeat_count,
            range_repeat_count: 1,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
        }
    }

    /// Entries played, in order, by a Warsh reciter (3 s per entry, from 0 ms) until completion.
    fn warsh_entries_played(surah: u16, count: u16, config: RepeatStudioConfig) -> Vec<u16> {
        let raw = make_raw_surah(surah, count, 3_000, 0);
        let numbering = build_numbering(
            surah,
            Some(CanonicalRewayah::Warsh),
            Some(TimingSetClass::Riwayah),
            &raw,
        );
        assert_eq!(numbering.mode(), TimingNumberingMode::Riwayah);
        let mut studio = RepeatStudioController::new();
        let mut position = studio
            .start(config, Some(numbering), true, Some(0))
            .expect("start entry");
        let entry_at = |position: u64| u16::try_from(position / 3_000 + 1).expect("entry");
        let mut played = vec![entry_at(position)];
        for now in (0..200_000u64).step_by(100) {
            match studio.tick(AudioSourceKind::Main, position, Some(now), true) {
                RepeatStudioAction::None => {
                    position += 100;
                    if position.is_multiple_of(3_000) {
                        played.push(entry_at(position));
                    }
                }
                RepeatStudioAction::SeekToMs { position_ms, .. } => {
                    position = position_ms;
                    played.push(entry_at(position));
                }
                RepeatStudioAction::CompleteAndPause => return played,
            }
        }
        panic!("the repeat never completes: {played:?}");
    }

    #[test]
    fn a_unit_never_starts_before_the_selected_range() {
        // Warsh 11:82 holds Hafs 11:83 and the end of Hafs 11:82.
        assert_eq!(
            warsh_entries_played(11, 121, config(11, (83, 83), 2)),
            [82, 82]
        );
        assert_eq!(
            warsh_entries_played(11, 121, config(11, (83, 84), 2)),
            [82, 82, 83, 83]
        );
    }

    #[test]
    fn unevenly_divided_verses_repeat_the_chosen_number_of_times() {
        // Warsh 56:52 holds Hafs 56:49 and the start of 56:50, Warsh 56:53 the rest of 56:50.
        assert_eq!(
            warsh_entries_played(56, 99, config(56, (49, 51), 2)),
            [52, 52, 53, 53, 54, 54]
        );
        // Selected alone, Hafs 56:50 repeats whole.
        assert_eq!(
            warsh_entries_played(56, 99, config(56, (50, 50), 2)),
            [52, 53, 52, 53]
        );
    }

    #[test]
    fn every_entry_is_in_exactly_one_repeat_unit() {
        let vm = RewayahVerseMapService::new();
        for rewayah in [
            CanonicalRewayah::Warsh,
            CanonicalRewayah::AlBazzi,
            CanonicalRewayah::AlDuriAbiAmr,
        ] {
            for surah in 1..=114u16 {
                let count = vm.verse_count(rewayah, surah).expect("verse count");
                let raw = make_raw_surah(surah, count, 3_000, 0);
                let numbering =
                    build_numbering(surah, Some(rewayah), Some(TimingSetClass::Riwayah), &raw);
                for entry in 1..=count {
                    let unit = |entry| {
                        numbering.verse_repeat_span(CanonicalRewayah::Hafs, entry, None, None)
                    };
                    let (start, end) = unit(entry);
                    assert!((start..=end).contains(&entry));
                    assert!(
                        (start..=end).all(|member| unit(member) == (start, end)),
                        "{rewayah:?} {surah}:{entry}"
                    );
                }
            }
        }
    }

    const MAIN: AudioSourceKind = AudioSourceKind::Main;

    fn seek(position_ms: u64, entry_ayah: u16) -> RepeatStudioAction {
        RepeatStudioAction::SeekToMs {
            position_ms,
            entry_ayah,
        }
    }

    /// Verse `n` of a Hafs surah starts at `n * 3_000 - 2_000` ms.
    fn hafs_numbering(surah: u16) -> Arc<TimingNumbering> {
        let raw = make_raw_surah(surah, ayah_count_for_surah(surah), 3_000, 1_000);
        build_numbering(surah, Some(CanonicalRewayah::Hafs), None, &raw)
    }

    #[test]
    fn a_position_from_before_a_user_seek_does_not_undo_it() {
        let started = || {
            let mut studio = RepeatStudioController::new();
            studio.start(
                config(2, (1, 10), 2),
                Some(hafs_numbering(2)),
                false,
                Some(0),
            );
            studio.on_manual_seek(7_500);
            assert_eq!(
                studio.tick(MAIN, 7_500, Some(100), true),
                RepeatStudioAction::None
            );
            studio
        };
        let mut studio = started();
        studio.on_manual_seek(16_500);
        for (position, now) in [(7_600, 200), (16_550, 250), (16_600, 300)] {
            assert_eq!(
                studio.tick(MAIN, position, Some(now), true),
                RepeatStudioAction::None
            );
        }
        assert_eq!(studio.snapshot().current_entry_ayah, 6);

        // A seek into the last moments of a verse lands too, and the verse then repeats.
        let mut studio = started();
        studio.on_manual_seek(18_950);
        assert_eq!(
            studio.tick(MAIN, 18_950, Some(200), true),
            RepeatStudioAction::None
        );
        assert_eq!(studio.snapshot().pending_seek_target_ms, None);
        assert_eq!(studio.tick(MAIN, 18_980, Some(230), true), seek(16_000, 6));

        // A seek that never lands stops being waited for.
        let mut studio = started();
        studio.on_manual_seek(16_500);
        studio.tick(MAIN, 7_600, Some(200), true);
        studio.tick(MAIN, 7_700, Some(2_200), true);
        assert_eq!(studio.snapshot().pending_seek_target_ms, None);
    }

    #[test]
    fn audio_ending_before_the_repeat_seek_is_applied_does_not_use_up_a_pass() {
        let mut studio = RepeatStudioController::new();
        studio.start(
            config(112, (4, 4), 2),
            Some(hafs_numbering(112)),
            true,
            Some(0),
        );
        studio.tick(MAIN, 10_050, Some(50), true);
        assert_eq!(
            studio.tick(MAIN, 12_950, Some(2_950), true),
            seek(10_000, 4)
        );
        assert_eq!(studio.on_track_ended(MAIN, Some(2_960)), seek(10_000, 4));
        assert_eq!(studio.snapshot().verse_play_count, 2);

        // The next end is the second pass's own, even without a tick in between.
        assert_eq!(
            studio.on_track_ended(MAIN, Some(4_000)),
            RepeatStudioAction::CompleteAndPause
        );
    }

    #[test]
    fn a_range_from_verse_1_starts_there_when_timings_arrive_late() {
        let mut studio = RepeatStudioController::new();
        assert_eq!(
            studio.start(config(2, (1, 3), 1), None, true, Some(0)),
            None
        );
        assert_eq!(
            studio.attach_numbering_with_seek(hafs_numbering(2), Some(300)),
            RepeatStudioAction::None
        );
        assert_eq!(studio.tick(MAIN, 58_500, Some(350), true), seek(1_000, 1));
        assert!(studio.is_active());
        assert_eq!(studio.snapshot().range_play_count, 1);
    }

    #[test]
    fn a_seek_reported_slightly_early_twice_keeps_the_pass_count() {
        let mut studio = RepeatStudioController::new();
        studio.start(config(2, (5, 5), 3), Some(hafs_numbering(2)), true, Some(0));
        studio.tick(MAIN, 13_050, Some(50), true);
        assert_eq!(
            studio.tick(MAIN, 15_950, Some(2_950), true),
            seek(13_000, 5)
        );
        for (position, now) in [(12_999, 3_000), (12_999, 3_010), (13_040, 3_050)] {
            assert_eq!(
                studio.tick(MAIN, position, Some(now), true),
                RepeatStudioAction::None
            );
        }
        assert_eq!(studio.snapshot().verse_play_count, 2);
        assert_eq!(studio.snapshot().current_entry_ayah, 5);
    }
    // @ai-end

    // @ai-start
    #[test]
    fn a_unit_range_repeats_one_half_of_a_divided_verse() {
        for ayah in [6, 7] {
            let unit = AudioUnitTarget::new(CanonicalRewayah::Warsh, 1, ayah, 7, 7);
            let mut selection = config(1, (1, 1), 2);
            selection.mushaf_rewayah = RewayahId::Warsh;
            selection.units = Some(AudioUnitRange {
                first: unit.clone(),
                last: unit,
            });
            assert_eq!(warsh_entries_played(1, 7, selection), [ayah, ayah]);
        }
    }
    // @ai-end
}
