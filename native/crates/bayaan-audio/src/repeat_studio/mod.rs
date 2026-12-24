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

use crate::timing_numbering::{AudioUnitRange, TimingNumbering, TimingNumberingMode};
use bayaan_models::{AudioSourceKind, RewayahId};
use serde::{Deserialize, Serialize};
use std::sync::Arc;

mod controls;
mod entries;
mod seek;
#[cfg(test)]
mod tests;
mod tick;

/// Seek-settle window in milliseconds matching `origin/develop` `MushafAudioService.ts`
/// (`SEEK_SETTLE_TICKS = 10` at 200 ms = 2,000 ms).
pub const REPEAT_SEEK_SETTLE_WINDOW_MS: u64 = 2_000;

/// Fallback seek-settle tick cap (`40` ticks @ 20 Hz / 50 ms = 2,000 ms) when wall-clock `now_ms`
/// is omitted by a caller.
pub const REPEAT_SEEK_SETTLE_MAX_TICKS: u16 = 40;

/// Anticipation margin (ms) before a timing entry's `timestamp_to_ms` so loops fire cleanly
/// before audio bleeds into the following verse.
pub(super) const MAIN_REPEAT_END_MARGIN_MS: u64 = 120;

/// Proximity tolerance (ms) around a pending seek target confirming native seek arrival.
pub(super) const SEEK_LANDED_TOLERANCE_MS: u64 = 500;

/// Small backward jitter tolerance (ms) before a seek target (capped to `target_ms / 2` so
/// pre-seek Basmala `0 ms` never falsely matches an early ayah 1 target like `140 ms`).
pub(super) const SEEK_LANDED_BACK_TOLERANCE_MS: u64 = 50;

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
pub(super) enum PendingSeekOrigin {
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
