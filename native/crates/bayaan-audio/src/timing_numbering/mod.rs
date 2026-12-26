//! Pure-Rust `TimingNumberingService`, contract-C3 `RewayahVerseMapService`,
//! `RewayahMemory` (`timing-set-rewayah`), O(log n) verse & word lookup, and
//! Basmala intro detection — 1:1 parity with `origin/develop`:
//! - `services/timestamps/TimingNumberingService.ts`
//! - `utils/timestampNumbering.ts`
//! - `utils/timestampUtils.ts`
//! - `services/mushaf/RewayahVerseMapService.ts`
//! - `services/rewayah/RewayahIdentity.ts`
//! - `hooks/useCurrentTrackRewayah.ts`

use std::collections::HashMap;
use std::sync::Arc;

mod classification;
mod labels;
mod memory;
mod numbering;
mod raw_entries;
mod rewayah_names;
mod service;
mod verse_maps;
mod voting;
mod word_search;

pub use classification::{
    SurahNumberingDecision, SurahNumberingInput, TimingEntryStats, TimingNumberingMode,
    TimingSetClass, TimingSetVotes, classify_timing_set, decide_surah_numbering,
    get_timing_entry_stats, numbers_every_surah_like_hafs, runs_through_every_verse,
};
pub use labels::{
    format_playback_verse_label, format_verse_key_range, parse_verse_key_list_id, verse_key_list_id,
};
pub use memory::RewayahMemory;
pub use numbering::{
    AudioUnitRange, AudioUnitTarget, EntryAyahRange, TimingNumbering, TrackedAyahMatch,
    hafs_keys_to_unit_keys,
};
pub use raw_entries::{
    RawAyahTimestamp, binary_search_ayah, is_in_basmala_intro, parse_raw_timestamps_json,
    surah_has_basmala_intro,
};
pub use rewayah_names::{CanonicalRewayah, ResolvedTrackRewayah, resolve_track_rewayah};
pub use verse_maps::{
    ParsedVerseMap, RewayahVerseMapService, VerseMapFileId, hafs_verse_count,
    parse_unbounded_verse_key,
};
pub use word_search::{WordTimingSegment, binary_search_word};

// ── Constants (`TimingNumberingService.ts` & `utils/timestampNumbering.ts`) ──

/// Storage identifier used for persisted per-timing-set rewayah memory.
pub const REWAYAH_MEMORY_STORAGE_ID: &str = "timing-set-rewayah";

/// Discriminating surahs fetched for the set-level numbering vote.
pub const SET_CLASS_SAMPLE_SIZE: usize = 5;

/// Fewer successful observations than this leave a timing set unclassified.
pub const SET_CLASS_MIN_OBSERVATIONS: usize = 3;

/// Share of discriminating surahs that must agree for a conclusive verdict (`95%`).
pub const SET_CLASS_THRESHOLD: f64 = 0.95;

/// Longest wait before a set-level vote times out as `'unknown'` (`5_000 ms`).
pub const SET_CLASS_VOTE_TIMEOUT_MS: u64 = 5_000;

/// Retry cooldown after a failed or timed-out set-level vote (`5 min` = `300_000 ms`).
pub const SET_CLASS_RETRY_AFTER_MS: u64 = 5 * 60 * 1_000;

/// Contract-C3 verse map JSON schema version.
pub const VERSE_MAP_FORMAT: u32 = 1;

/// Label shown when verse tracking is unavailable for a surah.
pub const VERSE_TRACKING_UNAVAILABLE_LABEL: &str = "Verse tracking unavailable";

/// Separator used by `verse_key_list_id` / `parse_verse_key_list_id`.
pub(super) const VERSE_KEY_LIST_SEPARATOR: char = '|';

/// Composite cache key uniquely identifying a resolved per-surah [`TimingNumbering`].
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct SurahNumberingCacheKey {
    pub rewayat_id: String,
    pub surah: u16,
    pub reciter_rewayah: Option<CanonicalRewayah>,
    pub set_class: Option<TimingSetClass>,
    pub data_version: u64,
}

/// Complete pure-Rust `TimingNumberingService` (`services/timestamps/TimingNumberingService.ts`).
#[derive(Debug, Clone)]
pub struct TimingNumberingService {
    verse_map: RewayahVerseMapService,
    set_class_cache: HashMap<(String, CanonicalRewayah), TimingSetClass>,
    retry_vote_at_ms: HashMap<(String, CanonicalRewayah), u64>,
    rewayah_memory: RewayahMemory,
    resolved_rewayah_cache: HashMap<String, (u64, Option<CanonicalRewayah>)>,
    numbering_cache: Vec<(SurahNumberingCacheKey, Arc<TimingNumbering>)>,
    generation: u64,
}
