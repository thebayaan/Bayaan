//! Pure-Rust Mushaf Ayah-by-Ayah playback state machine (`MushafPlaybackController`).
//!
//! Owns 100% of Mushaf follow-along playback logic across iOS and Android:
//! - CDN timestamp JSON parsing (`{"ayahs": [...]}` / `{"verses": [...]}` / raw arrays)
//! - O(log n) binary search over sorted ayah timings
//! - Basmala intro detection (surahs 2..=114 except At-Tawbah 9)
//! - Per-verse repeat (`0` = infinite, `1..N`), full-range repeat (`0` = infinite, `1..N`)
//! - Cross-surah advance, next/previous verse stepping, live playback rate
//!
//! Platform audio adapters (`AVPlayer` on iOS, `Media3` on Android) stay pure thin sinks
//! executing the imperative [`MushafPlayerEffect`] list returned by each step.

use crate::timing_numbering::{
    AudioUnitRange, AudioUnitTarget, CanonicalRewayah, TimingNumbering, TimingNumberingMode,
    TimingSetClass,
};
use bayaan_models::RewayahId;
use serde::{Deserialize, Serialize};

mod accessors;
mod activation;
mod navigation;
mod repeat_entries;
mod seek;
mod settings;
mod surah_load;
#[cfg(test)]
mod tests;
mod tick;
mod timestamps;
mod transport;

pub use timestamps::parse_cdn_timestamps_json;

/// Exact `origin/develop` error copy when verse/range repeat is requested on an untracked surah.
pub const VERSE_TIMING_UNAVAILABLE_ERROR: &str = "Verse-by-verse playback isn't available for this reciter on this surah. Try a different reciter.";

/// Canonical ayah counts for all 114 Surahs (1-indexed via `surah - 1`).
pub const SURAH_AYAH_COUNTS: [u16; 114] = [
    7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
    112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73, 54, 45, 83, 182, 88, 75, 85, 54, 53, 89,
    59, 37, 35, 38, 29, 18, 45, 60, 49, 62, 55, 78, 96, 29, 22, 24, 13, 14, 11, 11, 18, 12, 12, 30,
    52, 52, 44, 28, 28, 20, 56, 40, 31, 50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19, 26, 30, 20, 15,
    21, 11, 8, 8, 19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4, 5, 6,
];

pub fn ayah_count_for_surah(surah: u16) -> u16 {
    if (1..=114).contains(&surah) {
        SURAH_AYAH_COUNTS[(surah - 1) as usize]
    } else {
        7
    }
}

/// One ayah timing row in milliseconds (sorted ascending by `start_ms`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct MushafAyahTiming {
    pub ayah: u16,
    pub start_ms: u64,
    pub end_ms: u64,
}

/// Complete sorted ayah timings for a single surah.
pub type SurahTimings = Vec<MushafAyahTiming>;

/// Point-in-time snapshot of [`MushafPlaybackController`] state.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MushafPlaybackSnapshot {
    pub active: bool,
    pub paused: bool,
    pub rewayat_id: String,
    pub reciter_id: Option<String>,
    pub reciter_name: String,
    pub current_surah: u16,
    pub current_ayah: u16,
    pub rate: f32,
    pub in_basmala_intro: bool,
    pub has_timestamps: bool,
    pub numbering_mode: TimingNumberingMode,
    pub current_verse_keys: Vec<String>,
    pub current_verse_label: Option<String>,
    pub range_start: Option<MushafVerseEndpoint>,
    pub range_end: Option<MushafVerseEndpoint>,
    pub verse_repeat_count: u32,
    pub range_repeat_count: u32,
    pub verse_play_count: u32,
    pub range_play_count: u32,
    pub duration_ms: u64,
    pub position_ms: u64,
    pub ignored_start_verse_key: Option<String>,
}

/// Inclusive range endpoint `(surah, ayah)`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct MushafVerseEndpoint {
    pub surah: u16,
    pub ayah: u16,
}

/// Parameters to start a Mushaf ayah-by-ayah playback session.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MushafPlaybackConfig {
    pub rewayat_id: String,
    /// Optional catalog reciter ID (used to resolve offline downloaded surah MP3s before streaming).
    #[serde(default)]
    pub reciter_id: Option<String>,
    pub reciter_name: String,
    pub server_url: String,
    pub surah: u16,
    pub start_ayah: u16,
    pub range_start: Option<MushafVerseEndpoint>,
    pub range_end: Option<MushafVerseEndpoint>,
    /// `0` = infinite loop, `1` = play once, `N` = repeat N times.
    pub verse_repeat: u32,
    /// `0` = infinite loop, `1` = play once, `N` = repeat N times.
    pub range_repeat: u32,
    pub rate: f32,
    /// Optional catalog rewayat name (e.g. `"Warsh A'n Nafi'"`) for `TimingNumberingService`.
    #[serde(default)]
    pub reciter_rewayah_name: Option<String>,
    /// Displayed Mushaf rewayah for formatting verse labels (`Hafs` by default).
    #[serde(default = "default_mushaf_rewayah")]
    pub mushaf_rewayah: RewayahId,
    /// The start as a verse unit of the shown mushaf. Applies while `surah` / `start_ayah` are
    /// its first Hafs verse.
    #[serde(default)]
    pub start_unit: Option<AudioUnitTarget>,
    /// The range as verse units; replaces `range_start` / `range_end` with its Hafs envelope.
    #[serde(default)]
    pub range_units: Option<AudioUnitRange>,
}

const fn default_mushaf_rewayah() -> RewayahId {
    RewayahId::Hafs
}

/// Imperative side effect returned by [`MushafPlaybackController`] for `AVPlayer`/`Media3`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum MushafPlayerEffect {
    /// Request platform to fetch timestamps from CDN and feed them via `load_timestamps_json`.
    FetchTimestamps {
        rewayat_id: String,
        surah: u16,
        cdn_url: String,
    },
    /// Request platform to fetch missing discriminating sample surahs for set-level numbering vote
    /// (5s timeout), cache them locally, and complete via `mushaf_player_complete_timing_vote`.
    FetchTimingVoteSamples {
        rewayat_id: String,
        surahs: Vec<u16>,
        cdn_urls: Vec<String>,
    },
    /// Load a surah audio URL (preferring offline downloaded MP3 via `reciter_id`), optionally
    /// seeking to `seek_ms` at `rate`. When `auto_play == false`, load paused without audio blip.
    LoadSurahAudio {
        url: String,
        surah: u16,
        ayah: u16,
        seek_ms: u64,
        rate: f32,
        reciter_name: String,
        reciter_id: Option<String>,
        auto_play: bool,
    },
    /// Seek the currently loaded surah audio item to `position_ms`.
    SeekToMs {
        position_ms: u64,
        surah: u16,
        ayah: u16,
    },
    /// Set playback rate on the active player.
    SetRate {
        rate: f32,
    },
    /// Pause / resume / stop the underlying player.
    PausePlayer,
    ResumePlayer,
    StopPlayer,
    /// Emit playback state change (`"idle" | "loading" | "playing" | "paused"`).
    EmitState {
        playback_state: String,
        surah: u16,
        ayah: u16,
    },
    /// Emit active verse highlight update.
    EmitAyah {
        surah: u16,
        ayah: u16,
        verse_key: String,
    },
    /// Emit Basmala intro highlight (`surah = 0` clears).
    EmitBasmalaIntro {
        surah: u16,
    },
    /// Emit fatal playback error.
    EmitError {
        message: String,
    },
}

/// Deterministic Rust state machine for Mushaf ayah-by-ayah playback.
#[derive(Debug, Clone)]
pub struct MushafPlaybackController {
    active: bool,
    paused: bool,
    buffering: bool,
    /// `true` once the host holds the current surah's audio; `false` while its timings or
    /// set-level vote are outstanding and the host still holds the previous item (if any).
    audio_loaded: bool,
    /// `true` until the surah the session starts with is activated: only there is a repeat
    /// refused for lack of verse tracking. Later surahs without it are recited untracked.
    starting: bool,
    rewayat_id: String,
    reciter_id: Option<String>,
    reciter_name: String,
    reciter_rewayah: Option<CanonicalRewayah>,
    mushaf_rewayah: RewayahId,
    server_url: String,
    current_surah: u16,
    /// Current upstream timing-entry ayah (equals Hafs ayah in Hafs mode).
    current_ayah: u16,
    pending_target_ayah: u16,
    range_start: Option<MushafVerseEndpoint>,
    range_end: Option<MushafVerseEndpoint>,
    /// The verse unit to start at, until the first surah is activated.
    start_unit: Option<AudioUnitTarget>,
    /// The range in verse units, while `range_start` / `range_end` are its Hafs envelope.
    range_units: Option<AudioUnitRange>,
    verse_repeat_count: u32,
    range_repeat_count: u32,
    verse_play_count: u32,
    range_play_count: u32,
    rate: f32,
    /// A speed set while idle, which the next start plays at instead of the one it asks for.
    idle_rate: Option<f32>,
    duration_ms: u64,
    position_ms: u64,
    timestamps: Vec<MushafAyahTiming>,
    pending_vote_timings: Option<(u16, u16, Vec<MushafAyahTiming>)>,
    numbering: Option<TimingNumbering>,
    numbering_mode: TimingNumberingMode,
    timing_set_class: Option<(String, TimingSetClass)>,
    /// Sorted unique surahs offered by `rewayat_id` in `ReciterCatalog` (when known and partial),
    /// consulted during set-level timing votes so partial reciters never 404 on unrecorded surahs.
    available_surahs: Option<(String, Vec<u16>)>,
    ignored_start_verse_key: Option<String>,
    in_basmala_intro: bool,
    /// The verse was stepped while another source had the channel, so the next resume sends the
    /// player to it.
    seek_on_resume: bool,
    seek_settle_ticks: u8,
    pending_seek_target_ms: Option<u64>,
    pending_seek_trigger_ms: Option<u64>,
    stale_seek_ticks_remaining: u16,
    /// Target of the listener's seek, until playback jumps again: a verse end at or before it was
    /// skipped over, not played.
    listener_seek_ms: u64,
}

impl Default for MushafPlaybackController {
    fn default() -> Self {
        Self::new()
    }
}
