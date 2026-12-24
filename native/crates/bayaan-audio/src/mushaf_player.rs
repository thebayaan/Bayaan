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

use serde::{Deserialize, Serialize};

use bayaan_content::build_surah_audio_url;
use bayaan_models::{BayaanError, BayaanResult, RewayahId, VerseKey};
use bayaan_quran::surah as surah_catalog_meta;

use crate::queue::clamp_playback_speed;
use crate::timing_numbering::{
    AudioUnitRange, AudioUnitTarget, CanonicalRewayah, RawAyahTimestamp, RewayahVerseMapService,
    SurahNumberingInput, TimingNumbering, TimingNumberingMode, TimingNumberingService,
    TimingSetClass, decide_surah_numbering, format_playback_verse_label, is_in_basmala_intro,
};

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

/// Parses Bayaan CDN timestamp JSON (supports `{"ayahs":[...]}`, `{"verses":[...]}`,
/// `{"timestamps":[...]}`, or a bare JSON array) into sorted [`MushafAyahTiming`]s.
pub fn parse_cdn_timestamps_json(json: &str) -> BayaanResult<Vec<MushafAyahTiming>> {
    let val: serde_json::Value =
        serde_json::from_str(json).map_err(|e| BayaanError::DatabaseError {
            message: format!("invalid timestamps json: {e}"),
        })?;

    let items: &[serde_json::Value] = if let Some(arr) = val.as_array() {
        arr.as_slice()
    } else if let Some(arr) = val.get("ayahs").and_then(|v| v.as_array()) {
        arr.as_slice()
    } else if let Some(arr) = val.get("verses").and_then(|v| v.as_array()) {
        arr.as_slice()
    } else if let Some(arr) = val.get("timestamps").and_then(|v| v.as_array()) {
        arr.as_slice()
    } else {
        &[]
    };

    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let Some(ayah) = item
            .get("ayah_number")
            .or_else(|| item.get("ayahNumber"))
            .or_else(|| item.get("ayah"))
            .or_else(|| item.get("verse_number"))
            .and_then(|v| v.as_u64())
            .and_then(|n| u16::try_from(n).ok())
            .or_else(|| {
                item.get("verse_key")
                    .or_else(|| item.get("verseKey"))
                    .and_then(|v| v.as_str())
                    .and_then(|vk| vk.rsplit(':').next())
                    .and_then(|a| a.parse::<u16>().ok())
            })
        else {
            continue;
        };
        let start_ms = item
            .get("timestamp_from")
            .or_else(|| item.get("timestampFrom"))
            .or_else(|| item.get("start_ms"))
            .or_else(|| item.get("from"))
            .and_then(|v| v.as_u64())
            .unwrap_or(0);
        let end_ms = item
            .get("timestamp_to")
            .or_else(|| item.get("timestampTo"))
            .or_else(|| item.get("end_ms"))
            .or_else(|| item.get("to"))
            .and_then(|v| v.as_u64())
            .unwrap_or(start_ms);
        out.push(MushafAyahTiming {
            ayah,
            start_ms,
            end_ms: end_ms.max(start_ms),
        });
    }

    out.sort_by_key(|t| (t.start_ms, t.ayah));
    Ok(out)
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
    pending_target_last_entry: bool,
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
    pending_vote_timings: Option<(u16, u16, bool, Vec<MushafAyahTiming>)>,
    numbering: Option<TimingNumbering>,
    numbering_mode: TimingNumberingMode,
    timing_set_class: Option<(String, TimingSetClass)>,
    /// Sorted unique surahs offered by `rewayat_id` in `ReciterCatalog` (when known and partial),
    /// consulted during set-level timing votes so partial reciters never 404 on unrecorded surahs.
    available_surahs: Option<(String, Vec<u16>)>,
    ignored_start_verse_key: Option<String>,
    in_basmala_intro: bool,
    seek_settle_ticks: u8,
    pending_seek_target_ms: Option<u64>,
    pending_seek_trigger_ms: Option<u64>,
    stale_seek_ticks_remaining: u16,
}

impl Default for MushafPlaybackController {
    fn default() -> Self {
        Self::new()
    }
}

impl MushafPlaybackController {
    pub fn new() -> Self {
        Self {
            active: false,
            paused: false,
            buffering: false,
            audio_loaded: false,
            pending_target_last_entry: false,
            starting: false,
            rewayat_id: String::new(),
            reciter_id: None,
            reciter_name: String::new(),
            reciter_rewayah: None,
            mushaf_rewayah: RewayahId::Hafs,
            server_url: String::new(),
            current_surah: 0,
            current_ayah: 0,
            pending_target_ayah: 0,
            range_start: None,
            range_end: None,
            start_unit: None,
            range_units: None,
            verse_repeat_count: 1,
            range_repeat_count: 1,
            verse_play_count: 1,
            range_play_count: 1,
            rate: 1.0,
            idle_rate: None,
            duration_ms: 0,
            position_ms: 0,
            timestamps: Vec::new(),
            pending_vote_timings: None,
            numbering: None,
            numbering_mode: TimingNumberingMode::Hafs,
            timing_set_class: None,
            available_surahs: None,
            ignored_start_verse_key: None,
            in_basmala_intro: false,
            seek_settle_ticks: 0,
            pending_seek_target_ms: None,
            pending_seek_trigger_ms: None,
            stale_seek_ticks_remaining: 0,
        }
    }

    /// Returns `true` when a Mushaf playback session is active (playing, loading, or paused).
    pub const fn is_active(&self) -> bool {
        self.active
    }

    /// Returns `true` when the active session is paused.
    pub const fn is_paused(&self) -> bool {
        self.paused
    }

    /// Returns `true` when the active session is currently buffering audio.
    pub const fn is_buffering(&self) -> bool {
        self.buffering
    }

    /// Updates buffering status from the native audio player. Returns `true` if changed.
    pub fn set_buffering(&mut self, buffering: bool) -> bool {
        let next = self.active && !self.paused && buffering;
        if self.buffering == next {
            return false;
        }
        self.buffering = next;
        true
    }

    /// Returns the total duration (ms) of the currently loaded surah audio item.
    pub const fn duration_ms(&self) -> u64 {
        self.duration_ms
    }

    /// Updates the total duration (ms) of the currently loaded surah audio item.
    pub fn set_duration_ms(&mut self, duration_ms: u64) {
        if duration_ms > 0 {
            self.duration_ms = duration_ms;
        }
    }

    /// Returns the latest playback position (ms) of the active surah audio item.
    pub const fn position_ms(&self) -> u64 {
        self.position_ms
    }

    /// Updates the current playback position (ms) of the active surah audio item.
    pub fn set_position_ms(&mut self, position_ms: u64) {
        self.position_ms = position_ms;
    }

    /// Returns `true` when the session is currently awaiting timestamps or a set-level numbering vote.
    pub const fn is_loading(&self) -> bool {
        self.active && !self.audio_loaded
    }

    /// Returns `true` when the session is actively running (active and not paused).
    pub const fn is_running(&self) -> bool {
        self.active && !self.paused
    }

    /// Returns the active rewayat/timestamp identifier.
    pub fn rewayat_id(&self) -> &str {
        &self.rewayat_id
    }

    /// Returns the catalog reciter identifier used for offline MP3 resolution, if known.
    pub fn reciter_id(&self) -> Option<&str> {
        self.reciter_id.as_deref()
    }

    /// Returns the active reciter display name.
    pub fn reciter_name(&self) -> &str {
        &self.reciter_name
    }

    /// Returns the resolved canonical rewayah of the reciter, if known.
    pub const fn reciter_rewayah(&self) -> Option<CanonicalRewayah> {
        self.reciter_rewayah
    }

    /// Returns the displayed Mushaf rewayah used for formatting verse labels.
    pub const fn mushaf_rewayah(&self) -> RewayahId {
        self.mushaf_rewayah
    }

    /// Follows a switch of the shown mushaf: verse labels and repeat units use its numbering.
    pub fn set_mushaf_rewayah(&mut self, rewayah: RewayahId) {
        self.mushaf_rewayah = rewayah;
    }

    /// Returns the active [`TimingNumberingMode`] for the current surah.
    pub const fn numbering_mode(&self) -> TimingNumberingMode {
        self.numbering_mode
    }

    /// Returns the current surah number (`1..=114`, or `0` when idle).
    pub const fn current_surah(&self) -> u16 {
        self.current_surah
    }

    /// Returns the current ayah number (`1..=max_ayah`, or `0` when idle).
    pub const fn current_ayah(&self) -> u16 {
        self.current_ayah
    }

    /// Returns the active playback speed multiplier (`0.5..=2.0`).
    pub const fn rate(&self) -> f32 {
        self.rate
    }

    /// Returns the active inclusive range start endpoint, if configured.
    pub const fn range_start(&self) -> Option<MushafVerseEndpoint> {
        self.range_start
    }

    /// Returns the active inclusive range end endpoint, if configured.
    pub const fn range_end(&self) -> Option<MushafVerseEndpoint> {
        self.range_end
    }

    /// Returns the active verse repeat count (`0` = infinite, `1` = once, `N` = N times).
    pub const fn verse_repeat_count(&self) -> u32 {
        self.verse_repeat_count
    }

    /// Returns the active range repeat count (`0` = infinite, `1` = once, `N` = N times).
    pub const fn range_repeat_count(&self) -> u32 {
        self.range_repeat_count
    }

    /// Returns the 1-based current play count within the active verse repeat loop.
    pub const fn verse_play_count(&self) -> u32 {
        self.verse_play_count
    }

    /// Returns the 1-based current play count within the active range repeat loop.
    pub const fn range_play_count(&self) -> u32 {
        self.range_play_count
    }

    /// Computes Hafs verse keys currently highlighted by `current_ayah`.
    pub fn current_verse_keys(&self) -> Vec<String> {
        if !self.active
            || self.current_surah == 0
            || self.numbering_mode == TimingNumberingMode::Disabled
        {
            return Vec::new();
        }
        if let Some(ref n) = self.numbering {
            n.hafs_keys_for_entry(self.current_ayah)
        } else if self.current_ayah > 0 {
            vec![format!("{}:{}", self.current_surah, self.current_ayah)]
        } else {
            Vec::new()
        }
    }

    /// Formats the active verse label in the displayed Mushaf rewayah's numbering
    /// (`formatPlaybackVerseLabel`).
    pub fn current_verse_label(&self) -> Option<String> {
        if !self.active
            || self.current_surah == 0
            || self.numbering_mode == TimingNumberingMode::Disabled
        {
            return None;
        }
        let hafs_keys = self.current_verse_keys();
        if hafs_keys.is_empty() {
            return None;
        }
        let reciter_vk = format!("{}:{}", self.current_surah, self.current_ayah);
        let mushaf_rw = CanonicalRewayah::from_rewayah_id(self.mushaf_rewayah);
        let verse_map = RewayahVerseMapService::new();
        format_playback_verse_label(
            &hafs_keys,
            Some(&reciter_vk),
            Some(self.numbering_mode),
            self.reciter_rewayah,
            mushaf_rw,
            &verse_map,
        )
    }

    /// Formats the lock-screen title matching `LockScreenService.ts::mushafLockScreenTitle`
    /// and #503 Invariant 5 (fresh surah falls back to the NEW surah name, never a stale title).
    pub fn lock_screen_title(&self) -> String {
        if self.current_surah == 0 {
            return "Quran".to_owned();
        }
        let surah_name = surah_catalog_meta(self.current_surah)
            .map(|s| s.name.as_str())
            .unwrap_or("Quran");
        if self.numbering_mode == TimingNumberingMode::Disabled || self.timestamps.is_empty() {
            return surah_name.to_owned();
        }
        match self.current_verse_label() {
            Some(label) => format!("{surah_name} · {label}"),
            None => surah_name.to_owned(),
        }
    }

    /// Attaches an externally resolved [`TimingNumbering`] (e.g. after a set-level vote).
    pub fn set_resolved_numbering(&mut self, numbering: TimingNumbering) {
        if numbering.surah() == self.current_surah {
            self.numbering_mode = numbering.mode();
            self.numbering = Some(numbering);
        }
    }

    /// Caches the set-level [`TimingSetClass`] for `rewayat_id` so initial start and all
    /// subsequent cross-surah transitions resolve ambiguous surahs immediately.
    pub fn set_timing_set_class(
        &mut self,
        rewayat_id: impl Into<String>,
        set_class: Option<TimingSetClass>,
    ) {
        self.timing_set_class = set_class.map(|cls| (rewayat_id.into(), cls));
    }

    /// Caches the catalog surah allow-list for `rewayat_id` so set-level timing votes skip
    /// discriminating surahs that a partial reciter does not record (`MAJOR-4`).
    pub fn set_available_surahs(
        &mut self,
        rewayat_id: impl Into<String>,
        surahs: Option<Vec<u16>>,
    ) {
        self.available_surahs = surahs.and_then(|mut list| {
            if list.is_empty() {
                None
            } else {
                list.sort_unstable();
                list.dedup();
                Some((rewayat_id.into(), list))
            }
        });
    }

    fn has_catalog_surah(&self, surah: u16) -> bool {
        match self.available_surahs.as_ref() {
            Some((id, list)) if id == &self.rewayat_id && !list.is_empty() => {
                list.binary_search(&surah).is_ok()
            }
            _ => true,
        }
    }

    /// Returns the currently loaded raw timings for the active surah.
    pub fn raw_timings_snapshot(&self) -> Vec<RawAyahTimestamp> {
        self.timestamps
            .iter()
            .map(|t| RawAyahTimestamp {
                surah_number: self.current_surah,
                ayah_number: t.ayah,
                timestamp_from_ms: t.start_ms,
                timestamp_to_ms: t.end_ms,
                duration_ms: t.end_ms.saturating_sub(t.start_ms),
            })
            .collect()
    }

    /// Updates verse and range repeat counts mid-session, cleanly resetting loop counters.
    pub fn set_repeat_counts(
        &mut self,
        verse_repeat: u32,
        range_repeat: u32,
    ) -> Vec<MushafPlayerEffect> {
        self.verse_repeat_count = verse_repeat;
        self.range_repeat_count = range_repeat;
        self.verse_play_count = 1;
        self.range_play_count = 1;
        if self.active
            && self.numbering_mode == TimingNumberingMode::Disabled
            && (verse_repeat != 1 || range_repeat != 1)
        {
            let mut fx = self.stop();
            fx.push(MushafPlayerEffect::EmitError {
                message: VERSE_TIMING_UNAVAILABLE_ERROR.to_owned(),
            });
            return fx;
        }
        Vec::new()
    }

    /// Updates or clears the active A-B verse range, cleanly resetting loop counters.
    pub fn set_range(
        &mut self,
        range_start: Option<MushafVerseEndpoint>,
        range_end: Option<MushafVerseEndpoint>,
    ) {
        self.range_start = range_start;
        self.range_end = range_end;
        self.range_units = None;
        self.verse_play_count = 1;
        self.range_play_count = 1;
    }

    /// Completes a pending set-level timing vote for `rewayat_id` and activates any surah
    /// whose timings were waiting on the vote.
    pub fn complete_timing_vote(
        &mut self,
        rewayat_id: &str,
        set_class: TimingSetClass,
    ) -> Vec<MushafPlayerEffect> {
        self.timing_set_class = Some((rewayat_id.to_owned(), set_class));
        if !self.active || self.rewayat_id != rewayat_id {
            return Vec::new();
        }
        if let Some((surah, target_ayah, target_last_entry, timings)) =
            self.pending_vote_timings.take()
            && surah == self.current_surah
        {
            self.pending_target_last_entry = target_last_entry;
            return self.activate_surah_with_timings(surah, target_ayah, timings);
        }
        Vec::new()
    }

    /// Returns an immutable snapshot of the Mushaf controller state.
    pub fn snapshot(&self) -> MushafPlaybackSnapshot {
        MushafPlaybackSnapshot {
            active: self.active,
            paused: self.paused,
            rewayat_id: self.rewayat_id.clone(),
            reciter_id: self.reciter_id.clone(),
            reciter_name: self.reciter_name.clone(),
            current_surah: self.current_surah,
            current_ayah: self.current_ayah,
            rate: self.rate,
            in_basmala_intro: self.in_basmala_intro,
            has_timestamps: !self.timestamps.is_empty(),
            numbering_mode: self.numbering_mode,
            current_verse_keys: self.current_verse_keys(),
            current_verse_label: self.current_verse_label(),
            range_start: self.range_start,
            range_end: self.range_end,
            verse_repeat_count: self.verse_repeat_count,
            range_repeat_count: self.range_repeat_count,
            verse_play_count: self.verse_play_count,
            range_play_count: self.range_play_count,
            duration_ms: self.duration_ms,
            position_ms: self.position_ms,
            ignored_start_verse_key: self.ignored_start_verse_key.clone(),
        }
    }

    /// Starts a new playback session, consulting `local_lookup(rewayat_id, surah)` before
    /// falling back to CDN [`MushafPlayerEffect::FetchTimestamps`].
    pub fn start_with_lookup<F>(
        &mut self,
        config: MushafPlaybackConfig,
        mut local_lookup: F,
    ) -> Vec<MushafPlayerEffect>
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        let surah = config.surah.clamp(1, 114);
        let preloaded = local_lookup(&config.rewayat_id, surah);
        self.start(config, preloaded)
    }

    /// Starts a new playback session. If `preloaded_timestamps` is non-empty, emits
    /// `LoadSurahAudio` immediately; otherwise emits `FetchTimestamps` so the host
    /// downloads CDN timings and calls [`Self::provide_timestamps`].
    pub fn start(
        &mut self,
        config: MushafPlaybackConfig,
        preloaded_timestamps: Option<SurahTimings>,
    ) -> Vec<MushafPlayerEffect> {
        let surah = config.surah.clamp(1, 114);
        let max_ayah = ayah_count_for_surah(surah);
        let start_ayah = config.start_ayah.clamp(1, max_ayah);

        let outgoing_audible = self.begin_surah_load();
        self.active = true;
        self.paused = false;
        self.buffering = false;
        self.pending_target_last_entry = false;
        self.starting = true;
        self.rewayat_id = config.rewayat_id;
        self.reciter_id = config.reciter_id.and_then(|id| {
            let trimmed = id.trim();
            if trimmed.is_empty() {
                None
            } else {
                Some(trimmed.to_owned())
            }
        });
        self.reciter_name = config.reciter_name;
        self.reciter_rewayah = config
            .reciter_rewayah_name
            .as_deref()
            .and_then(CanonicalRewayah::resolve_from_name);
        self.mushaf_rewayah = config.mushaf_rewayah;
        self.server_url = config.server_url;
        self.current_surah = surah;
        self.current_ayah = start_ayah;
        self.pending_target_ayah = start_ayah;
        (self.range_start, self.range_end) = match &config.range_units {
            Some(units) => (
                Some(MushafVerseEndpoint {
                    surah: units.first.surah,
                    ayah: units.first.hafs_first_ayah,
                }),
                Some(MushafVerseEndpoint {
                    surah: units.last.surah,
                    ayah: units.last.hafs_last_ayah,
                }),
            ),
            None => (config.range_start, config.range_end),
        };
        self.start_unit = config.start_unit;
        self.range_units = config.range_units;
        self.verse_repeat_count = config.verse_repeat;
        self.range_repeat_count = config.range_repeat;
        self.verse_play_count = 1;
        self.range_play_count = 1;
        self.rate = self
            .idle_rate
            .take()
            .unwrap_or_else(|| clamp_playback_speed(config.rate));
        self.duration_ms = 0;
        self.position_ms = 0;
        self.timestamps.clear();
        self.pending_vote_timings = None;
        self.numbering = None;
        self.numbering_mode = TimingNumberingMode::Hafs;
        self.ignored_start_verse_key = None;
        self.in_basmala_intro = false;
        self.clear_seek_settle();

        let mut effects = vec![MushafPlayerEffect::EmitState {
            playback_state: "loading".to_owned(),
            surah,
            ayah: start_ayah,
        }];

        if let Some(ts) = preloaded_timestamps
            && !ts.is_empty()
        {
            effects.extend(self.activate_surah_with_timings(surah, start_ayah, ts));
        } else {
            effects.push(self.fetch_current_surah_timestamps());
        }
        self.pause_outgoing_if_waiting(outgoing_audible, &mut effects);
        effects
    }

    /// Feeds fetched/loaded timestamps for `(rewayat_id, surah)` into the active session.
    pub fn provide_timestamps(
        &mut self,
        rewayat_id: &str,
        surah: u16,
        timings: Vec<MushafAyahTiming>,
    ) -> Vec<MushafPlayerEffect> {
        if !self.active || self.rewayat_id != rewayat_id || self.current_surah != surah {
            return Vec::new();
        }
        self.activate_surah_with_timings(surah, self.pending_target_ayah, timings)
    }

    fn activate_surah_with_timings(
        &mut self,
        surah: u16,
        target_ayah: u16,
        mut timings: Vec<MushafAyahTiming>,
    ) -> Vec<MushafPlayerEffect> {
        timings.sort_by_key(|t| (t.start_ms, t.ayah));
        let target_last_entry = self.pending_target_last_entry;
        self.pending_target_last_entry = false;
        self.pending_vote_timings = None;

        // Build per-surah TimingNumbering passing `self.reciter_rewayah` directly (an unresolvable
        // rewayah is unknown `None`, NEVER coerced to Hafs, matching `timestampNumbering.ts:115`).
        let raw_entries: Vec<RawAyahTimestamp> = timings
            .iter()
            .map(|t| RawAyahTimestamp {
                surah_number: surah,
                ayah_number: t.ayah,
                timestamp_from_ms: t.start_ms,
                timestamp_to_ms: t.end_ms,
                duration_ms: t.end_ms.saturating_sub(t.start_ms),
            })
            .collect();
        let verse_map = RewayahVerseMapService::new();
        let set_class = self
            .timing_set_class
            .as_ref()
            .filter(|(id, _)| id == &self.rewayat_id)
            .map(|(_, cls)| *cls);
        let decision = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah: self.reciter_rewayah,
                surah,
                entries: &raw_entries,
                set_class,
            },
            &verse_map,
        );

        // If this surah has ambiguous equal counts and no set-level verdict yet, request
        // discriminating sample surahs (respecting catalog `has_surah` for partial reciters)
        // before committing numbering mode or refusing repeat.
        let decision = if decision.needs_set_class
            && let Some(rw) = self.reciter_rewayah
        {
            let svc = TimingNumberingService::with_verse_map(verse_map);
            let surahs = svc.discriminating_sample_surahs(rw, |s| self.has_catalog_surah(s));
            if !surahs.is_empty() {
                let cdn_urls: Vec<String> = surahs
                    .iter()
                    .map(|&s| {
                        format!(
                            "https://cdn.thebayaan.com/timestamps/{}/{s:03}.json?v=2",
                            self.rewayat_id
                        )
                    })
                    .collect();
                self.pending_vote_timings = Some((surah, target_ayah, target_last_entry, timings));
                return vec![MushafPlayerEffect::FetchTimingVoteSamples {
                    rewayat_id: self.rewayat_id.clone(),
                    surahs,
                    cdn_urls,
                }];
            }
            // Partial reciter has zero discriminating surahs in its catalog -> finalize cleanly as Unknown.
            let vm = RewayahVerseMapService::new();
            decide_surah_numbering(
                SurahNumberingInput {
                    reciter_rewayah: self.reciter_rewayah,
                    surah,
                    entries: &raw_entries,
                    set_class: Some(TimingSetClass::Unknown),
                },
                &vm,
            )
        } else {
            decision
        };
        let verse_map = RewayahVerseMapService::new();

        let numbering = TimingNumbering::create(
            surah,
            decision.mode,
            self.reciter_rewayah,
            decision.reason,
            &raw_entries,
            &verse_map,
        );

        // Enforce `mushafPlayerStore.ts`: refuse to start a verse/range repeat on an untracked surah.
        if std::mem::take(&mut self.starting)
            && numbering.mode() == TimingNumberingMode::Disabled
            && (self.verse_repeat_count != 1 || self.range_repeat_count != 1)
        {
            let mut fx = self.stop();
            fx.push(MushafPlayerEffect::EmitError {
                message: VERSE_TIMING_UNAVAILABLE_ERROR.to_owned(),
            });
            return fx;
        }

        self.numbering_mode = numbering.mode();
        self.timestamps = timings;
        self.current_surah = surah;
        self.in_basmala_intro = false;
        self.buffering = false;
        self.duration_ms = self.timestamps.last().map(|t| t.end_ms).unwrap_or(0);
        // The start, and a return to the start of the range, go to the verse unit itself.
        let start_unit = self.start_unit.take();
        let unit = start_unit
            .as_ref()
            .or(self.range_units.as_ref().map(|r| &r.first))
            .filter(|u| u.surah == surah && u.hafs_first_ayah == target_ayah);

        // A unit that is verse 1 of its own count skips no verse, though it can start at Hafs 2.
        self.ignored_start_verse_key = if numbering.mode() == TimingNumberingMode::Disabled
            && target_ayah > 1
            && unit.is_none_or(|u| u.ayah != 1)
        {
            Some(format!("{surah}:{target_ayah}"))
        } else {
            None
        };

        let displayed = CanonicalRewayah::from_rewayah_id(self.mushaf_rewayah);
        let resolved_entry_ayah = match numbering.mode() {
            TimingNumberingMode::Riwayah => {
                if target_last_entry && numbering.numbers_verses_of(displayed) {
                    numbering.max_entry_ayah().max(1)
                } else {
                    unit.and_then(|u| numbering.start_entry_for_unit(u))
                        .or_else(|| numbering.start_entry_for_hafs_ayah(target_ayah))
                        .map(|e| e.ayah_number)
                        .unwrap_or(1)
                }
            }
            TimingNumberingMode::Hafs => target_ayah,
            TimingNumberingMode::Disabled => 0,
        };
        self.current_ayah = resolved_entry_ayah;
        self.numbering = Some(numbering);

        if self.server_url.trim_end_matches('/').is_empty() {
            self.active = false;
            return vec![
                MushafPlayerEffect::EmitError {
                    message: "Invalid audio server URL".to_owned(),
                },
                MushafPlayerEffect::EmitState {
                    playback_state: "idle".to_owned(),
                    surah: 0,
                    ayah: 0,
                },
            ];
        }

        let url = build_surah_audio_url(&self.server_url, &self.rewayat_id, surah);
        // Verse 1 too starts at its own entry, after any isti'adha / basmala intro.
        let seek_ms = if self.numbering_mode == TimingNumberingMode::Disabled {
            0
        } else {
            self.timing_for_ayah(resolved_entry_ayah)
                .map(|t| t.start_ms)
                .unwrap_or(0)
        };
        self.position_ms = seek_ms;
        if seek_ms > 0 {
            self.arm_seek_settle(seek_ms, None);
        }

        self.audio_loaded = true;
        // The live flag decides: the user may have paused or resumed while the timings loaded.
        let state_label = if self.paused { "paused" } else { "playing" };

        let mut effects = vec![MushafPlayerEffect::LoadSurahAudio {
            url,
            surah,
            ayah: resolved_entry_ayah,
            seek_ms,
            rate: self.rate,
            reciter_name: self.reciter_name.clone(),
            reciter_id: self.reciter_id.clone(),
            auto_play: !self.paused,
        }];
        effects.push(MushafPlayerEffect::EmitState {
            playback_state: state_label.to_owned(),
            surah,
            ayah: resolved_entry_ayah,
        });
        if self.numbering_mode != TimingNumberingMode::Disabled && resolved_entry_ayah > 0 {
            let primary_key = self
                .current_verse_keys()
                .into_iter()
                .next()
                .unwrap_or_else(|| {
                    VerseKey {
                        surah,
                        ayah: resolved_entry_ayah,
                    }
                    .as_key_string()
                });
            effects.push(MushafPlayerEffect::EmitAyah {
                surah,
                ayah: resolved_entry_ayah,
                verse_key: primary_key,
            });
        }
        effects
    }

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

    /// Sets the playback speed. With no session active, the next start plays at this speed
    /// whatever its config asks for.
    pub fn set_rate(&mut self, rate: f32) -> Vec<MushafPlayerEffect> {
        self.rate = clamp_playback_speed(rate);
        if !self.active {
            self.idle_rate = Some(self.rate);
        }
        // While loading, the new rate goes out with `LoadSurahAudio`.
        if self.is_running() && self.audio_loaded {
            vec![MushafPlayerEffect::SetRate { rate: self.rate }]
        } else {
            Vec::new()
        }
    }

    pub fn pause(&mut self) -> Vec<MushafPlayerEffect> {
        if !self.active || self.paused {
            return Vec::new();
        }
        self.paused = true;
        self.buffering = false;
        vec![
            MushafPlayerEffect::PausePlayer,
            MushafPlayerEffect::EmitState {
                playback_state: "paused".to_owned(),
                surah: self.current_surah,
                ayah: self.current_ayah,
            },
        ]
    }

    /// Records an external OS pause (headphones unplugged, call, another app) without re-sending
    /// a redundant `PausePlayer` command.
    ///
    /// Ignored while loading: it concerns the previous surah's item, not the one being loaded.
    pub fn on_external_pause(&mut self) -> Vec<MushafPlayerEffect> {
        if !self.active || self.paused || self.is_loading() {
            return Vec::new();
        }
        self.paused = true;
        self.buffering = false;
        vec![MushafPlayerEffect::EmitState {
            playback_state: "paused".to_owned(),
            surah: self.current_surah,
            ayah: self.current_ayah,
        }]
    }

    pub fn resume(&mut self) -> Vec<MushafPlayerEffect> {
        if !self.active || !self.paused {
            return Vec::new();
        }
        self.paused = false;
        if self.is_loading() {
            // The host still holds the previous surah's item, which must not sound again. It may
            // also have dropped the timings while another channel played, so ask for them again
            // (hosts replace a fetch still in flight).
            if let Some((_, _, target_last_entry, _)) = self.pending_vote_timings.take() {
                self.pending_target_last_entry = target_last_entry;
            }
            return vec![
                MushafPlayerEffect::EmitState {
                    playback_state: "loading".to_owned(),
                    surah: self.current_surah,
                    ayah: self.current_ayah,
                },
                self.fetch_current_surah_timestamps(),
            ];
        }
        vec![
            MushafPlayerEffect::ResumePlayer,
            MushafPlayerEffect::SetRate { rate: self.rate },
            MushafPlayerEffect::EmitState {
                playback_state: "playing".to_owned(),
                surah: self.current_surah,
                ayah: self.current_ayah,
            },
        ]
    }

    pub fn stop(&mut self) -> Vec<MushafPlayerEffect> {
        let was_active = self.active;
        self.active = false;
        self.paused = false;
        self.buffering = false;
        self.audio_loaded = false;
        self.pending_target_last_entry = false;
        self.starting = false;
        self.range_start = None;
        self.range_end = None;
        self.start_unit = None;
        self.range_units = None;
        self.verse_play_count = 1;
        self.range_play_count = 1;
        self.duration_ms = 0;
        self.position_ms = 0;
        self.timestamps.clear();
        self.pending_vote_timings = None;
        self.numbering = None;
        self.numbering_mode = TimingNumberingMode::Hafs;
        self.ignored_start_verse_key = None;
        self.in_basmala_intro = false;
        self.clear_seek_settle();
        if was_active {
            vec![
                MushafPlayerEffect::StopPlayer,
                MushafPlayerEffect::EmitState {
                    playback_state: "idle".to_owned(),
                    surah: 0,
                    ayah: 0,
                },
            ]
        } else {
            vec![MushafPlayerEffect::StopPlayer]
        }
    }

    /// Returns to the start of the range for its next pass, or ends playback after the last one.
    fn loop_or_finish_range<F>(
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

    fn max_entry_ayah_for_current_surah(&self) -> u16 {
        if let Some(ref n) = self.numbering {
            let m = n.max_entry_ayah();
            if m > 0 {
                return m;
            }
        }
        ayah_count_for_surah(self.current_surah)
    }

    /// Inclusive `(start_entry, end_entry)` span repeated by single-verse repeat
    /// (see [`TimingNumbering::verse_repeat_span`]).
    fn verse_loop_unit(&self, entry_ayah: u16) -> (u16, u16) {
        let Some(ref n) = self.numbering else {
            return (entry_ayah, entry_ayah);
        };
        if let Some(ref units) = self.range_units {
            return n.unit_repeat_span(units, entry_ayah);
        }
        let ayah_here = |endpoint: Option<MushafVerseEndpoint>| {
            endpoint
                .filter(|e| e.surah == self.current_surah)
                .map(|e| e.ayah)
        };
        n.verse_repeat_span(
            CanonicalRewayah::from_rewayah_id(self.mushaf_rewayah),
            entry_ayah,
            ayah_here(self.range_start),
            ayah_here(self.range_end),
        )
    }

    fn verse_loop_start_entry(&self, entry_ayah: u16) -> u16 {
        self.verse_loop_unit(entry_ayah).0
    }

    fn resolved_range_start_entry(&self, hafs_start_ayah: u16) -> u16 {
        if let Some(ref n) = self.numbering
            && n.mode() == TimingNumberingMode::Riwayah
            && let Some(e) = self
                .range_units
                .as_ref()
                .and_then(|r| n.start_entry_for_unit(&r.first))
                .or_else(|| n.start_entry_for_hafs_ayah(hafs_start_ayah))
        {
            return e.ayah_number;
        }
        hafs_start_ayah
    }

    fn resolved_range_end_entry(&self, hafs_end_ayah: u16) -> u16 {
        if let Some(ref n) = self.numbering
            && n.mode() == TimingNumberingMode::Riwayah
            && let Some(end) = self
                .range_units
                .as_ref()
                .and_then(|r| n.end_entry_ayah_for_unit(&r.last))
                .or_else(|| n.end_entry_ayah_for_hafs_ayah(hafs_end_ayah))
        {
            return end;
        }
        hafs_end_ayah
    }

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

    fn fetch_current_surah_timestamps(&self) -> MushafPlayerEffect {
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
    fn begin_surah_load(&mut self) -> bool {
        let outgoing_audible = self.is_running() && self.audio_loaded;
        self.audio_loaded = false;
        outgoing_audible
    }

    /// Silences the outgoing item, ahead of the fetch effect, when the new surah cannot load yet.
    ///
    /// Must stay absent when `LoadSurahAudio` is in the same batch: hosts read a `PausePlayer`
    /// beside it as "load paused".
    fn pause_outgoing_if_waiting(
        &self,
        outgoing_audible: bool,
        effects: &mut Vec<MushafPlayerEffect>,
    ) {
        if outgoing_audible && self.is_loading() {
            let before_fetch = effects.len().saturating_sub(1);
            effects.insert(before_fetch, MushafPlayerEffect::PausePlayer);
        }
    }

    fn effective_end_margin_ms(t: MushafAyahTiming) -> u64 {
        let duration = t.end_ms.saturating_sub(t.start_ms);
        60u64.min(duration / 4)
    }

    fn eof_seek_trigger_ms(&self) -> Option<u64> {
        self.timing_for_ayah(self.current_ayah)
            .map(|t| t.end_ms.saturating_sub(Self::effective_end_margin_ms(t)))
            .or_else(|| (self.position_ms > 0).then_some(self.position_ms))
    }

    fn is_seek_landed(&self, position_ms: u64, target_ms: u64) -> bool {
        if let Some(trig) = self.pending_seek_trigger_ms
            && trig > target_ms
            && position_ms >= trig
        {
            return false;
        }
        let back_tol = 50u64.min(target_ms / 2);
        if position_ms < target_ms.saturating_sub(back_tol) {
            return false;
        }
        if let Some(cur) = self.timing_for_ayah(self.current_ayah)
            && cur.end_ms > cur.start_ms
        {
            let margin = Self::effective_end_margin_ms(cur);
            let end_trigger = cur.end_ms.saturating_sub(margin);
            if position_ms >= end_trigger {
                return false;
            }
            let safe_span = end_trigger.saturating_sub(target_ms);
            let forward_tol = 500u64.min(safe_span.saturating_mul(3) / 4).max(1);
            let max_landed = if safe_span > 1_000 {
                end_trigger.saturating_sub(1)
            } else {
                target_ms.saturating_add(forward_tol)
            };
            return position_ms <= max_landed;
        }
        position_ms.abs_diff(target_ms) <= 500
    }

    fn arm_seek_settle(&mut self, target_ms: u64, trigger_ms: Option<u64>) {
        let target_duration = self
            .timing_for_ayah(self.current_ayah)
            .map(|t| t.end_ms.saturating_sub(t.start_ms))
            .unwrap_or(u64::MAX);
        self.seek_settle_ticks = if target_duration <= 200 { 1 } else { 2 };
        self.pending_seek_target_ms = Some(target_ms);
        self.pending_seek_trigger_ms = trigger_ms;
        self.stale_seek_ticks_remaining = crate::repeat_studio::REPEAT_SEEK_SETTLE_MAX_TICKS;
    }

    fn clear_seek_settle(&mut self) {
        self.seek_settle_ticks = 0;
        self.pending_seek_target_ms = None;
        self.pending_seek_trigger_ms = None;
        self.stale_seek_ticks_remaining = 0;
    }

    fn timing_for_ayah(&self, ayah: u16) -> Option<MushafAyahTiming> {
        let fast = usize::from(ayah.saturating_sub(1));
        if let Some(t) = self.timestamps.get(fast)
            && t.ayah == ayah
        {
            return Some(*t);
        }
        self.timestamps.iter().find(|t| t.ayah == ayah).copied()
    }

    /// Last entry of `ayah`'s first run of consecutive entries: a verse recited twice in a row has
    /// two entries with its number, and it ends with the second.
    fn last_timing_for_ayah(&self, ayah: u16) -> Option<MushafAyahTiming> {
        self.timestamps
            .iter()
            .skip_while(|t| t.ayah != ayah)
            .take_while(|t| t.ayah == ayah)
            .last()
            .copied()
    }

    fn find_ayah_at_ms(&self, position_ms: u64) -> Option<MushafAyahTiming> {
        let first = self.timestamps.first()?;
        if position_ms < first.start_ms {
            return None;
        }
        let idx = self
            .timestamps
            .partition_point(|t| t.start_ms <= position_ms);
        let candidate = self.timestamps.get(idx.saturating_sub(1)).copied()?;
        if candidate.ayah == 0 {
            return None;
        }
        Some(candidate)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_timings() -> Vec<MushafAyahTiming> {
        vec![
            MushafAyahTiming {
                ayah: 1,
                start_ms: 4000,
                end_ms: 9000,
            },
            MushafAyahTiming {
                ayah: 2,
                start_ms: 9000,
                end_ms: 15000,
            },
            MushafAyahTiming {
                ayah: 3,
                start_ms: 15000,
                end_ms: 21000,
            },
        ]
    }

    #[test]
    fn basmala_verse_repeat_and_range_repeat_work_deterministically() {
        let mut ctrl = MushafPlaybackController::new();
        let start_fx = ctrl.start(
            MushafPlaybackConfig {
                rewayat_id: "hafs-1".to_owned(),
                reciter_id: Some("alafasy".to_owned()),
                reciter_name: "Alafasy".to_owned(),
                server_url: "https://server8.mp3quran.net/afs".to_owned(),
                surah: 2,
                start_ayah: 1,
                range_start: Some(MushafVerseEndpoint { surah: 2, ayah: 1 }),
                range_end: Some(MushafVerseEndpoint { surah: 2, ayah: 2 }),
                verse_repeat: 2,
                range_repeat: 2,
                rate: 1.25,
                reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
                mushaf_rewayah: RewayahId::Hafs,
                start_unit: None,
                range_units: None,
            },
            Some(sample_timings()),
        );
        assert!(
            start_fx
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::LoadSurahAudio { .. }))
        );

        // @ai-start
        // The seek to verse 1 lands first.
        assert!(ctrl.tick(4_000).is_empty());
        assert!(ctrl.tick(4_100).is_empty());
        // @ai-end
        // Back in the Basmala intro before 4000ms
        let intro = ctrl.tick(1000);
        assert!(matches!(
            intro.first(),
            Some(MushafPlayerEffect::EmitBasmalaIntro { surah: 2 })
        ));

        // Exit basmala at 4100ms
        let exit_intro = ctrl.tick(4100);
        assert!(matches!(
            exit_intro.first(),
            Some(MushafPlayerEffect::EmitBasmalaIntro { surah: 0 })
        ));

        // Reach end of ayah 1 -> verse repeat seeks back to 4000ms
        let rep = ctrl.tick(8960);
        assert!(matches!(
            rep.first(),
            Some(MushafPlayerEffect::SeekToMs {
                position_ms: 4000,
                ayah: 1,
                ..
            })
        ));
    }

    #[test]
    fn parses_cdn_json_formats() {
        let j = r#"{"ayahs":[{"ayah_number":2,"timestamp_from":5000,"timestamp_to":9000},{"ayah_number":1,"timestamp_from":1000,"timestamp_to":5000}]}"#;
        let parsed = parse_cdn_timestamps_json(j).expect("valid json");
        assert_eq!(parsed.len(), 2);
        assert_eq!(parsed[0].ayah, 1);
        assert_eq!(parsed[1].ayah, 2);

        let camel_vk = r#"{"timestamps":[{"verseKey":"1:2","timestampFrom":4200,"timestampTo":8100},{"ayahNumber":1,"from":0,"to":4200}]}"#;
        let parsed2 = parse_cdn_timestamps_json(camel_vk).expect("valid camelCase/verseKey json");
        assert_eq!(parsed2.len(), 2);
        assert_eq!(parsed2[0].ayah, 1);
        assert_eq!(parsed2[0].end_ms, 4200);
        assert_eq!(parsed2[1].ayah, 2);
        assert_eq!(parsed2[1].start_ms, 4200);
    }

    fn fatiha_timings() -> SurahTimings {
        (1..=7u16)
            .map(|a| MushafAyahTiming {
                ayah: a,
                start_ms: u64::from(a - 1) * 4000,
                end_ms: u64::from(a) * 4000,
            })
            .collect()
    }

    #[test]
    fn offline_cross_surah_transitions_consult_local_lookup_before_cdn() {
        let lookup = |rewayat_id: &str, surah: u16| -> Option<SurahTimings> {
            if rewayat_id != "hafs-1" {
                return None;
            }
            match surah {
                1 => Some(fatiha_timings()),
                2 => Some(sample_timings()),
                _ => None,
            }
        };

        let mut ctrl = MushafPlaybackController::new();
        let start_fx = ctrl.start_with_lookup(
            MushafPlaybackConfig {
                rewayat_id: "hafs-1".to_owned(),
                reciter_id: Some("alafasy".to_owned()),
                reciter_name: "Alafasy".to_owned(),
                server_url: "https://server8.mp3quran.net/afs".to_owned(),
                surah: 1,
                start_ayah: 7,
                range_start: None,
                range_end: None,
                verse_repeat: 1,
                range_repeat: 1,
                rate: 1.0,
                reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
                mushaf_rewayah: RewayahId::Hafs,
                start_unit: None,
                range_units: None,
            },
            lookup,
        );
        assert!(
            !start_fx
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { .. }))
        );
        assert!(start_fx.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::LoadSurahAudio {
                surah: 1,
                ayah: 7,
                seek_ms: 24_000,
                ..
            }
        )));

        // 1. next_verse from 1:7 -> 2:1 resolves offline with ZERO FetchTimestamps.
        let next_fx = ctrl.next_verse_with_lookup(lookup);
        assert!(
            !next_fx
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { .. })),
            "offline next_verse must not emit FetchTimestamps when local timings exist"
        );
        assert!(next_fx.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::LoadSurahAudio {
                surah: 2,
                ayah: 1,
                seek_ms: 4_000,
                ..
            }
        )));
        assert_eq!(ctrl.current_surah(), 2);
        assert_eq!(ctrl.current_ayah(), 1);

        // 2. previous_verse from 2:1 -> 1:7 resolves offline and seeks directly to ayah 7.
        let prev_fx = ctrl.previous_verse_with_lookup(lookup);
        assert!(
            !prev_fx
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { .. }))
        );
        assert!(prev_fx.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::LoadSurahAudio {
                surah: 1,
                ayah: 7,
                seek_ms: 24_000,
                ..
            }
        )));

        // 3. on_surah_ended on Surah 1 -> Surah 2 resolves offline without FetchTimestamps.
        let end_fx = ctrl.on_surah_ended_with_lookup(lookup);
        assert!(
            !end_fx
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { .. }))
        );
        assert!(end_fx.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::LoadSurahAudio {
                surah: 2,
                ayah: 1,
                ..
            }
        )));

        // 4. Surah 2 -> Surah 3 (missing locally) cleanly falls back to CDN FetchTimestamps.
        let cdn_fx = ctrl.on_surah_ended_with_lookup(lookup);
        assert!(
            cdn_fx
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { surah: 3, .. }))
        );
        assert!(
            !cdn_fx
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::LoadSurahAudio { .. }))
        );
    }

    #[test]
    fn offline_cross_surah_range_repeat_loops_via_local_lookup() {
        let lookup = |_: &str, surah: u16| -> Option<SurahTimings> {
            match surah {
                1 => Some(fatiha_timings()),
                2 => Some(sample_timings()),
                _ => None,
            }
        };

        let mut ctrl = MushafPlaybackController::new();
        let _ = ctrl.start_with_lookup(
            MushafPlaybackConfig {
                rewayat_id: "hafs-1".to_owned(),
                reciter_id: Some("alafasy".to_owned()),
                reciter_name: "Alafasy".to_owned(),
                server_url: "https://server8.mp3quran.net/afs".to_owned(),
                surah: 2,
                start_ayah: 2,
                range_start: Some(MushafVerseEndpoint { surah: 1, ayah: 6 }),
                range_end: Some(MushafVerseEndpoint { surah: 2, ayah: 2 }),
                verse_repeat: 1,
                range_repeat: 2,
                rate: 1.0,
                reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
                mushaf_rewayah: RewayahId::Hafs,
                start_unit: None,
                range_units: None,
            },
            lookup,
        );

        // Drain 2 settle ticks from initial seek to ayah 2 (start_ms = 9000)
        assert!(ctrl.tick_with_lookup(9000, lookup).is_empty());
        assert!(ctrl.tick_with_lookup(9200, lookup).is_empty());

        // Reaching end of 2:2 loops back across surah boundary to 1:6 OFFLINE (zero CDN fetch)!
        let loop_fx = ctrl.tick_with_lookup(14_960, lookup);
        assert!(
            !loop_fx
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { .. }))
        );
        assert!(loop_fx.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::LoadSurahAudio {
                surah: 1,
                ayah: 6,
                seek_ms: 20_000,
                ..
            }
        )));
        assert_eq!(ctrl.current_surah(), 1);
        assert_eq!(ctrl.current_ayah(), 6);
    }

    #[test]
    fn split_hafs_verse_repeat_loops_full_span_and_manual_next_enforces_range_end() {
        // Bazzi 112 has 5 entries where Hafs 112:3 splits across entries 3..=4!
        let bazzi_112: SurahTimings = (1..=5u16)
            .map(|a| MushafAyahTiming {
                ayah: a,
                start_ms: u64::from(a - 1) * 3_000 + 1_000,
                end_ms: u64::from(a) * 3_000 + 1_000,
            })
            .collect();

        let mut ctrl = MushafPlaybackController::new();
        let start_fx = ctrl.start(
            MushafPlaybackConfig {
                rewayat_id: "296".to_owned(),
                reciter_id: Some("reciter-296".to_owned()),
                reciter_name: "Bazzi Reciter".to_owned(),
                server_url: "https://cdn.example/296".to_owned(),
                surah: 112,
                start_ayah: 3,
                range_start: Some(MushafVerseEndpoint {
                    surah: 112,
                    ayah: 3,
                }),
                range_end: Some(MushafVerseEndpoint {
                    surah: 112,
                    ayah: 3,
                }),
                verse_repeat: 2,
                range_repeat: 2,
                rate: f32::NAN, // MINOR-2: NaN rate must fall back to 1.0
                reciter_rewayah_name: Some("Albizi A'n Ibn Katheer".to_owned()),
                mushaf_rewayah: RewayahId::Hafs,
                start_unit: None,
                range_units: None,
            },
            Some(bazzi_112),
        );
        assert_eq!(ctrl.rate(), 1.0);
        assert!(start_fx.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::LoadSurahAudio {
                surah: 112,
                ayah: 3,
                reciter_id: Some(id),
                auto_play: true,
                ..
            } if id == "reciter-296"
        )));
        // Drain 2 settle ticks on entry 3 (start_ms = 7000, end_ms = 10000)
        assert!(ctrl.tick(7_000).is_empty());
        assert!(ctrl.tick(7_200).is_empty());

        // End of entry 3 (9960ms) MUST NOT loop yet (Hafs 112:3 spans entries 3..=4)!
        assert!(
            ctrl.tick(9_960).is_empty(),
            "entry 3 of split Hafs 112:3 must not trigger verse repeat before entry 4 completes"
        );
        // Advance into entry 4 (start_ms = 10000, end_ms = 13000) — verse_play_count stays 1!
        let move4 = ctrl.tick(10_500);
        assert!(matches!(
            move4.first(),
            Some(MushafPlayerEffect::EmitAyah { ayah: 4, .. })
        ));
        assert_eq!(ctrl.verse_play_count(), 1);

        // End of entry 4 (12960ms) NOW loops back to entry 3 (play_count 1 -> 2)!
        let loop_fx = ctrl.tick(12_960);
        assert!(matches!(
            loop_fx.first(),
            Some(MushafPlayerEffect::SeekToMs {
                position_ms: 7_000,
                surah: 112,
                ayah: 3,
            })
        ));
        assert_eq!(ctrl.verse_play_count(), 2);

        // Pass 2: drain settle ticks, advance 3 -> 4, verify play_count stays 2 (not reset to 1!)
        assert!(ctrl.tick(7_000).is_empty());
        assert!(ctrl.tick(7_200).is_empty());
        let _ = ctrl.tick(10_500);
        assert_eq!(ctrl.current_ayah(), 4);
        assert_eq!(ctrl.verse_play_count(), 2);

        // Manual Next at range_end (entry 4) respects range_repeat (loops back to entry 3, pass 1->2)!
        let next_loop = ctrl.next_verse();
        assert!(matches!(
            next_loop.first(),
            Some(MushafPlayerEffect::SeekToMs { ayah: 3, .. })
        ));
        assert_eq!(ctrl.range_play_count(), 2);
        // Step 3 -> 4, then Next on final pass stops cleanly instead of escaping to entry 5!
        let _ = ctrl.next_verse();
        assert_eq!(ctrl.current_ayah(), 4);
        let next_stop = ctrl.next_verse();
        assert!(
            next_stop
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::StopPlayer))
        );
        assert!(!ctrl.is_active());
    }

    #[test]
    fn unknown_rewayah_is_never_coerced_to_hafs_and_step_back_warsh_fatiha_lands_on_entry_7() {
        // 1. Unknown/combined rewayah with non-Hafs entry count (5 != 4 for Surah 112) -> Disabled!
        let bazzi_5: SurahTimings = (1..=5u16)
            .map(|a| MushafAyahTiming {
                ayah: a,
                start_ms: u64::from(a - 1) * 2_000,
                end_ms: u64::from(a) * 2_000,
            })
            .collect();
        let mut ctrl = MushafPlaybackController::new();
        let _ = ctrl.start(
            MushafPlaybackConfig {
                rewayat_id: "unknown-rw".to_owned(),
                reciter_id: None,
                reciter_name: "Combined".to_owned(),
                server_url: "https://cdn.example/u".to_owned(),
                surah: 112,
                start_ayah: 1,
                range_start: None,
                range_end: None,
                verse_repeat: 1,
                range_repeat: 1,
                rate: 1.0,
                reciter_rewayah_name: Some("Rowis and Rawh A'n Yakoob Al Hadrami".to_owned()),
                mushaf_rewayah: RewayahId::Hafs,
                start_unit: None,
                range_units: None,
            },
            Some(bazzi_5),
        );
        assert_eq!(ctrl.numbering_mode(), TimingNumberingMode::Disabled);

        // 2. MINOR-6: Stepping backward from Warsh 2:1 into Warsh Surah 1 in Warsh display mode
        //    lands on entry 7 (last Warsh verse), NOT entry 6 (start of split Hafs 1:7)!
        //    And paused cross-surah cue emits LoadSurahAudio { auto_play: false } with ZERO PausePlayer!
        let warsh_s1: SurahTimings = (1..=7u16)
            .map(|a| MushafAyahTiming {
                ayah: a,
                start_ms: u64::from(a - 1) * 3_000,
                end_ms: u64::from(a) * 3_000,
            })
            .collect();
        let warsh_s2: SurahTimings = (1..=285u16)
            .map(|a| MushafAyahTiming {
                ayah: a,
                start_ms: u64::from(a - 1) * 1_000,
                end_ms: u64::from(a) * 1_000,
            })
            .collect();
        let lookup = |_: &str, s: u16| match s {
            1 => Some(warsh_s1.clone()),
            2 => Some(warsh_s2.clone()),
            _ => None,
        };
        let mut w = MushafPlaybackController::new();
        w.set_timing_set_class("14", Some(TimingSetClass::Riwayah));
        let _ = w.start_with_lookup(
            MushafPlaybackConfig {
                rewayat_id: "14".to_owned(),
                reciter_id: Some("warsh-reciter".to_owned()),
                reciter_name: "Warsh Qari".to_owned(),
                server_url: "https://cdn.example/14".to_owned(),
                surah: 2,
                start_ayah: 1,
                range_start: None,
                range_end: None,
                verse_repeat: 1,
                range_repeat: 1,
                rate: 1.0,
                reciter_rewayah_name: Some("Warsh A'n Nafi'".to_owned()),
                mushaf_rewayah: RewayahId::Warsh,
                start_unit: None,
                range_units: None,
            },
            lookup,
        );
        let _ = w.pause();
        let back_fx = w.previous_verse_with_lookup(lookup);
        assert_eq!(w.current_surah(), 1);
        assert_eq!(w.current_ayah(), 7);
        assert!(w.is_paused());
        assert!(back_fx.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::LoadSurahAudio {
                surah: 1,
                ayah: 7,
                auto_play: false,
                ..
            }
        )));
        assert!(
            !back_fx
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::PausePlayer))
        );

        // NaN rate guard in set_rate
        let _ = w.set_rate(f32::NAN);
        assert_eq!(w.rate(), 1.0);
    }

    #[test]
    fn previous_verse_enforces_range_start_partial_catalog_vote_and_stale_seek_settle() {
        // 1. MINOR-6: previous_verse_with_lookup clamps at range_start (single-surah & cross-surah)
        let lookup = |_: &str, surah: u16| match surah {
            1 => Some(fatiha_timings()),
            2 => Some(sample_timings()),
            _ => None,
        };
        let mut ctrl = MushafPlaybackController::new();
        let _ = ctrl.start_with_lookup(
            MushafPlaybackConfig {
                rewayat_id: "hafs-1".to_owned(),
                reciter_id: Some("alafasy".to_owned()),
                reciter_name: "Alafasy".to_owned(),
                server_url: "https://cdn.example/hafs".to_owned(),
                surah: 2,
                start_ayah: 2,
                range_start: Some(MushafVerseEndpoint { surah: 2, ayah: 1 }),
                range_end: Some(MushafVerseEndpoint { surah: 2, ayah: 3 }),
                verse_repeat: 2,
                range_repeat: 1,
                rate: 1.0,
                reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
                mushaf_rewayah: RewayahId::Hafs,
                start_unit: None,
                range_units: None,
            },
            lookup,
        );
        // Step back 2:2 -> 2:1 (allowed inside range 2:1..=2:3)
        let p1 = ctrl.previous_verse_with_lookup(lookup);
        assert_eq!(ctrl.current_surah(), 2);
        assert_eq!(ctrl.current_ayah(), 1);
        assert!(p1.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::SeekToMs {
                surah: 2,
                ayah: 1,
                ..
            }
        )));
        // Step back again at 2:1 -> MUST clamp to 2:1, NEVER escaping to Surah 1!
        let p2 = ctrl.previous_verse_with_lookup(lookup);
        assert_eq!(ctrl.current_surah(), 2);
        assert_eq!(ctrl.current_ayah(), 1);
        assert!(
            !p2.iter()
                .any(|e| matches!(e, MushafPlayerEffect::LoadSurahAudio { surah: 1, .. })),
            "previous_verse must never escape before range_start into Surah 1"
        );
        assert!(p2.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::SeekToMs {
                surah: 2,
                ayah: 1,
                ..
            }
        )));

        // 2. MAJOR-3: 2,000 ms (40-tick) stale pre-seek frame immunity in MushafPlaybackController
        // Drain target-landed settle ticks on 2:1 (4000..9000ms)
        assert!(ctrl.tick(4_000).is_empty());
        assert!(ctrl.tick(4_100).is_empty());
        // End of 2:1 pass 1 -> seeks back to 4000ms (verse_play_count 1 -> 2)
        let loop1 = ctrl.tick(8_960);
        assert!(matches!(
            loop1.first(),
            Some(MushafPlayerEffect::SeekToMs {
                position_ms: 4_000,
                ayah: 1,
                ..
            })
        ));
        assert_eq!(ctrl.verse_play_count(), 2);
        // 20 stale pre-seek ticks far from 4000ms (8980..9180ms = 1,000ms of HTTP seek latency)
        // MUST all be ignored without advancing ayah or corrupting play count!
        for i in 1..=20u64 {
            assert!(
                ctrl.tick(8_970 + i * 10).is_empty(),
                "stale pre-seek frame {i} must not advance or burn verse repeat"
            );
        }
        assert_eq!(ctrl.current_ayah(), 1);
        assert_eq!(ctrl.verse_play_count(), 2);

        // 3. MAJOR-4: Partial reciter `available_surahs` filters FetchTimingVoteSamples
        let mut partial = MushafPlaybackController::new();
        partial.set_available_surahs("warsh-partial", Some(vec![1, 2, 3, 4, 5, 6, 7, 8, 9, 10]));
        let fx = partial.start(
            MushafPlaybackConfig {
                rewayat_id: "warsh-partial".to_owned(),
                reciter_id: Some("p1".to_owned()),
                reciter_name: "Partial Warsh".to_owned(),
                server_url: "https://cdn.example/wp".to_owned(),
                surah: 1,
                start_ayah: 1,
                range_start: None,
                range_end: None,
                verse_repeat: 1,
                range_repeat: 1,
                rate: 1.0,
                reciter_rewayah_name: Some("Warsh A'n Nafi'".to_owned()),
                mushaf_rewayah: RewayahId::Warsh,
                start_unit: None,
                range_units: None,
            },
            Some(fatiha_timings()),
        );
        let vote_surahs = fx.iter().find_map(|e| match e {
            MushafPlayerEffect::FetchTimingVoteSamples { surahs, .. } => Some(surahs.clone()),
            _ => None,
        });
        let surahs = vote_surahs.expect("must emit filtered FetchTimingVoteSamples");
        assert!(!surahs.is_empty());
        assert!(
            surahs.iter().all(|s| (1..=10).contains(s)),
            "partial reciter vote samples {surahs:?} must only include catalog surahs 1..=10"
        );
        assert!(
            !surahs.contains(&106) && !surahs.contains(&107),
            "unavailable surahs 106/107 must be skipped"
        );

        // 4. Partial reciter with ZERO discriminating surahs finalizes immediately as Disabled (no empty vote!)
        let mut zero_disc = MushafPlaybackController::new();
        zero_disc.set_available_surahs("warsh-tiny", Some(vec![1, 112]));
        let fx_tiny = zero_disc.start(
            MushafPlaybackConfig {
                rewayat_id: "warsh-tiny".to_owned(),
                reciter_id: Some("p2".to_owned()),
                reciter_name: "Tiny Warsh".to_owned(),
                server_url: "https://cdn.example/wt".to_owned(),
                surah: 1,
                start_ayah: 1,
                range_start: None,
                range_end: None,
                verse_repeat: 1,
                range_repeat: 1,
                rate: 1.0,
                reciter_rewayah_name: Some("Warsh A'n Nafi'".to_owned()),
                mushaf_rewayah: RewayahId::Warsh,
                start_unit: None,
                range_units: None,
            },
            Some(fatiha_timings()),
        );
        assert!(
            !fx_tiny
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::FetchTimingVoteSamples { .. })),
            "zero discriminating surahs must never emit an empty FetchTimingVoteSamples"
        );
        assert_eq!(zero_disc.numbering_mode(), TimingNumberingMode::Disabled);
    }

    #[test]
    fn major2_short_ayah_450ms_and_541ms_do_not_burn_mushaf_repeat_on_stale_ticks() {
        let short_timings = vec![
            MushafAyahTiming {
                ayah: 1,
                start_ms: 140,
                end_ms: 590, // 450 ms
            },
            MushafAyahTiming {
                ayah: 2,
                start_ms: 590,
                end_ms: 3_500,
            },
        ];
        let mut ctrl = MushafPlaybackController::new();
        let _ = ctrl.start(
            MushafPlaybackConfig {
                rewayat_id: "hafs-short".to_owned(),
                reciter_id: Some("alafasy".to_owned()),
                reciter_name: "Alafasy".to_owned(),
                server_url: "https://cdn.example/afs".to_owned(),
                surah: 20,
                start_ayah: 1,
                range_start: Some(MushafVerseEndpoint { surah: 20, ayah: 1 }),
                range_end: Some(MushafVerseEndpoint { surah: 20, ayah: 1 }),
                verse_repeat: 3,
                range_repeat: 1,
                rate: 1.0,
                reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
                mushaf_rewayah: RewayahId::Hafs,
                start_unit: None,
                range_units: None,
            },
            Some(short_timings),
        );
        // @ai-start
        // The seek to verse 1 lands first.
        assert!(ctrl.tick(145).is_empty());
        assert!(ctrl.tick(195).is_empty());
        // @ai-end
        // Pass 1 end at 535 ms -> seeks back to 140 ms (verse_play_count 1 -> 2).
        let rep1 = ctrl.tick(535);
        assert!(matches!(
            rep1.first(),
            Some(MushafPlayerEffect::SeekToMs {
                position_ms: 140,
                ayah: 1,
                ..
            })
        ));
        assert_eq!(ctrl.verse_play_count(), 2);

        // Stale pre-seek ticks (`545, 560, 575, 585 ms`) MUST NOT drain settle or burn pass 2!
        for stale in [545u64, 560, 575, 585, 610] {
            assert!(
                ctrl.tick(stale).is_empty(),
                "stale pre-seek {stale}ms on 450ms ayah must not double-trigger"
            );
            assert_eq!(ctrl.verse_play_count(), 2);
            assert!(ctrl.is_active());
        }

        // Land on pass 2 (2 landed ticks near 140 ms) -> plays pass 2 -> triggers pass 3!
        assert!(ctrl.tick(145).is_empty());
        assert!(ctrl.tick(195).is_empty());
        let rep2 = ctrl.tick(535);
        assert!(matches!(
            rep2.first(),
            Some(MushafPlayerEffect::SeekToMs {
                position_ms: 140,
                ayah: 1,
                ..
            })
        ));
        assert_eq!(ctrl.verse_play_count(), 3);
        assert!(ctrl.tick(145).is_empty());
        assert!(ctrl.tick(195).is_empty());
        let done = ctrl.tick(535);
        assert!(
            done.iter()
                .any(|e| matches!(e, MushafPlayerEffect::StopPlayer))
        );
        assert!(!ctrl.is_active());
    }

    #[test]
    fn major3_on_surah_ended_after_external_pause_resets_paused_for_final_verse_and_range_repeat() {
        // Case A: Final-verse repeat on Surah 1:7 after external pause raced EOF!
        let mut ctrl_verse = MushafPlaybackController::new();
        let _ = ctrl_verse.start(
            MushafPlaybackConfig {
                rewayat_id: "hafs-eof".to_owned(),
                reciter_id: Some("alafasy".to_owned()),
                reciter_name: "Alafasy".to_owned(),
                server_url: "https://cdn.example/afs".to_owned(),
                surah: 1,
                start_ayah: 7,
                range_start: None,
                range_end: None,
                verse_repeat: 2,
                range_repeat: 1,
                rate: 1.25,
                reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
                mushaf_rewayah: RewayahId::Hafs,
                start_unit: None,
                range_units: None,
            },
            Some(fatiha_timings()),
        );
        // Simulate AVFoundation KVO `timeControlStatus == .paused` arriving before didPlayToEndTime.
        let _ = ctrl_verse.on_external_pause();
        assert!(ctrl_verse.is_paused());

        let fx_verse = ctrl_verse.on_surah_ended();
        assert!(
            !ctrl_verse.is_paused(),
            "final-verse EOF repeat must clear self.paused so verse tracking stays live"
        );
        assert!(fx_verse.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::SeekToMs {
                surah: 1,
                ayah: 7,
                ..
            }
        )));
        assert!(
            fx_verse
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::ResumePlayer))
        );
        assert!(fx_verse.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::EmitState {
                playback_state,
                surah: 1,
                ayah: 7,
            } if playback_state == "playing"
        )));
        // Confirm verse tracking ticks work normally after EOF resume (not frozen by `self.paused`)!
        assert!(ctrl_verse.tick(24_050).is_empty());
        assert!(ctrl_verse.tick(24_200).is_empty());
        assert_eq!(ctrl_verse.current_ayah(), 7);

        // Case B: Same-surah range repeat (1:5..=1:7) ending at EOF after external pause!
        let mut ctrl_range = MushafPlaybackController::new();
        let _ = ctrl_range.start(
            MushafPlaybackConfig {
                rewayat_id: "hafs-eof".to_owned(),
                reciter_id: Some("alafasy".to_owned()),
                reciter_name: "Alafasy".to_owned(),
                server_url: "https://cdn.example/afs".to_owned(),
                surah: 1,
                start_ayah: 7,
                range_start: Some(MushafVerseEndpoint { surah: 1, ayah: 5 }),
                range_end: Some(MushafVerseEndpoint { surah: 1, ayah: 7 }),
                verse_repeat: 1,
                range_repeat: 2,
                rate: 1.0,
                reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
                mushaf_rewayah: RewayahId::Hafs,
                start_unit: None,
                range_units: None,
            },
            Some(fatiha_timings()),
        );
        let _ = ctrl_range.on_external_pause();
        assert!(ctrl_range.is_paused());

        let fx_range = ctrl_range.on_surah_ended();
        assert!(
            !ctrl_range.is_paused(),
            "same-surah EOF range repeat must clear self.paused so verse tracking stays live"
        );
        assert_eq!(ctrl_range.current_ayah(), 5);
        assert!(fx_range.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::SeekToMs {
                surah: 1,
                ayah: 5,
                ..
            }
        )));
        assert!(
            fx_range
                .iter()
                .any(|e| matches!(e, MushafPlayerEffect::ResumePlayer))
        );
        assert!(fx_range.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::EmitState {
                playback_state,
                surah: 1,
                ayah: 5,
            } if playback_state == "playing"
        )));
        // Drain settle on 1:5 (16,000..20,000) and verify tick advances cleanly to 1:6!
        assert!(ctrl_range.tick(16_050).is_empty());
        assert!(ctrl_range.tick(16_200).is_empty());
        let advance = ctrl_range.tick(20_500);
        assert!(advance.iter().any(|e| matches!(
            e,
            MushafPlayerEffect::EmitAyah {
                surah: 1,
                ayah: 6,
                ..
            }
        )));
    }

    // @ai-start
    fn even_timings(ayahs: u16) -> Vec<MushafAyahTiming> {
        (1..=ayahs)
            .map(|ayah| MushafAyahTiming {
                ayah,
                start_ms: u64::from(ayah - 1) * 5_000,
                end_ms: u64::from(ayah) * 5_000,
            })
            .collect()
    }

    fn session_config(
        surah: u16,
        range: Option<((u16, u16), (u16, u16))>,
        rewayah: &str,
    ) -> MushafPlaybackConfig {
        let endpoint = |(surah, ayah)| MushafVerseEndpoint { surah, ayah };
        MushafPlaybackConfig {
            rewayat_id: "rw".to_owned(),
            reciter_id: None,
            reciter_name: "Reciter".to_owned(),
            server_url: "https://s.example/x/".to_owned(),
            surah,
            start_ayah: 1,
            range_start: range.map(|(a, _)| endpoint(a)),
            range_end: range.map(|(_, b)| endpoint(b)),
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some(rewayah.to_owned()),
            mushaf_rewayah: RewayahId::Hafs,
            start_unit: None,
            range_units: None,
        }
    }

    const HAFS: &str = "Hafs A'n Assem";
    const SHUBAH: &str = "Shu'bah A'n Assem";

    fn loaded_auto_play(effects: &[MushafPlayerEffect]) -> Option<bool> {
        effects.iter().find_map(|e| match e {
            MushafPlayerEffect::LoadSurahAudio { auto_play, .. } => Some(*auto_play),
            _ => None,
        })
    }

    /// Plays surah 113 and steps past its last verse, so surah 114 waits for a fetch.
    fn stepping_into_unfetched_114(
        paused: bool,
    ) -> (MushafPlaybackController, Vec<MushafPlayerEffect>) {
        let mut ctrl = MushafPlaybackController::new();
        ctrl.start(
            session_config(113, Some(((113, 1), (114, 6))), HAFS),
            Some(even_timings(5)),
        );
        if paused {
            ctrl.pause();
        }
        let mut fx = Vec::new();
        for _ in 0..5 {
            fx = ctrl.next_verse();
        }
        assert_eq!(ctrl.current_surah(), 114);
        assert!(ctrl.is_loading());
        (ctrl, fx)
    }

    #[test]
    fn pause_while_timings_load_is_kept_when_they_arrive() {
        let mut ctrl = MushafPlaybackController::new();
        ctrl.start(session_config(114, None, HAFS), None);
        ctrl.pause();
        let fx = ctrl.provide_timestamps("rw", 114, even_timings(6));
        assert_eq!(loaded_auto_play(&fx), Some(false));
        assert!(ctrl.is_paused());
    }

    #[test]
    fn pause_while_timing_vote_is_pending_is_kept_when_it_completes() {
        // Seven entries fit both the Warsh and the Hafs count of Al-Fatihah.
        let mut ctrl = MushafPlaybackController::new();
        let fx = ctrl.start(
            session_config(1, None, "Warsh A'n Nafi'"),
            Some(even_timings(7)),
        );
        assert!(
            fx.iter()
                .any(|e| matches!(e, MushafPlayerEffect::FetchTimingVoteSamples { .. })),
            "{fx:?}"
        );
        assert!(ctrl.is_loading());
        ctrl.pause();
        let fx = ctrl.complete_timing_vote("rw", TimingSetClass::Hafs);
        assert_eq!(loaded_auto_play(&fx), Some(false));
        assert!(ctrl.is_paused());
    }

    #[test]
    fn resume_while_timings_load_plays_the_new_surah_only() {
        let (mut ctrl, _) = stepping_into_unfetched_114(true);
        let fx = ctrl.resume();
        assert!(
            matches!(
                fx.as_slice(),
                [
                    MushafPlayerEffect::EmitState { playback_state, surah: 114, ayah: 1 },
                    MushafPlayerEffect::FetchTimestamps { surah: 114, .. },
                ] if playback_state == "loading"
            ),
            "{fx:?}"
        );
        assert!(ctrl.set_rate(1.5).is_empty());
        let fx = ctrl.provide_timestamps("rw", 114, even_timings(6));
        assert_eq!(loaded_auto_play(&fx), Some(true));
        assert!(!ctrl.is_paused());
        assert!(
            fx.iter().any(
                |e| matches!(e, MushafPlayerEffect::LoadSurahAudio { rate, .. } if *rate == 1.5)
            )
        );
    }

    #[test]
    fn resume_during_a_timing_vote_reloads_and_keeps_the_last_verse_target() {
        // Previous from 2:1 targets the last entry of Al-Fatihah, whose seven entries need a vote.
        let mut ctrl = MushafPlaybackController::new();
        let mut config = session_config(2, None, "Warsh A'n Nafi'");
        config.mushaf_rewayah = RewayahId::Warsh;
        ctrl.start(config, None);
        ctrl.provide_timestamps("rw", 2, even_timings(285));
        ctrl.previous_verse();
        ctrl.provide_timestamps("rw", 1, even_timings(7));
        assert_eq!(ctrl.current_surah(), 1);
        assert!(ctrl.is_loading());
        ctrl.pause();
        let fx = ctrl.resume();
        assert!(
            fx.iter()
                .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { surah: 1, .. }))
        );
        assert!(
            ctrl.complete_timing_vote("rw", TimingSetClass::Riwayah)
                .is_empty()
        );
        let fx = ctrl.provide_timestamps("rw", 1, even_timings(7));
        assert_eq!(loaded_auto_play(&fx), Some(true));
        assert_eq!(ctrl.current_ayah(), 7);
    }

    #[test]
    fn external_pause_of_the_previous_surah_does_not_pause_the_loading_one() {
        let (mut ctrl, _) = stepping_into_unfetched_114(false);
        assert!(ctrl.on_external_pause().is_empty());
        let fx = ctrl.provide_timestamps("rw", 114, even_timings(6));
        assert_eq!(loaded_auto_play(&fx), Some(true));
    }

    #[test]
    fn waiting_for_timings_pauses_the_previous_surah_and_ignores_its_end() {
        let (mut ctrl, fx) = stepping_into_unfetched_114(false);
        assert!(matches!(
            fx.as_slice(),
            [
                MushafPlayerEffect::EmitState { .. },
                MushafPlayerEffect::PausePlayer,
                MushafPlayerEffect::FetchTimestamps { surah: 114, .. },
            ]
        ));
        assert!(!ctrl.is_paused());
        assert!(ctrl.on_surah_ended().is_empty());
        assert!(ctrl.is_active());
        assert_eq!(ctrl.current_surah(), 114);

        // A paused player needs no second pause.
        let (_, fx) = stepping_into_unfetched_114(true);
        assert!(!fx.contains(&MushafPlayerEffect::PausePlayer));
    }

    #[test]
    fn starting_an_unfetched_surah_pauses_the_running_one() {
        let mut ctrl = MushafPlaybackController::new();
        let fx = ctrl.start(session_config(113, None, HAFS), Some(even_timings(5)));
        assert!(!fx.contains(&MushafPlayerEffect::PausePlayer));
        let fx = ctrl.start(session_config(114, None, HAFS), None);
        assert!(fx.contains(&MushafPlayerEffect::PausePlayer));
        assert!(!ctrl.is_paused());
        // Nothing of this session sounds yet, so a further start has nothing to pause.
        let fx = ctrl.start(session_config(112, None, HAFS), None);
        assert!(!fx.contains(&MushafPlayerEffect::PausePlayer));
    }

    #[test]
    fn audio_loaded_without_timings_still_resumes_and_advances() {
        let mut ctrl = MushafPlaybackController::new();
        ctrl.start(session_config(113, None, HAFS), None);
        let fx = ctrl.provide_timestamps("rw", 113, Vec::new());
        assert_eq!(loaded_auto_play(&fx), Some(true));
        ctrl.pause();
        assert!(ctrl.resume().contains(&MushafPlayerEffect::ResumePlayer));
        ctrl.on_surah_ended();
        assert_eq!(ctrl.current_surah(), 114);
    }

    #[test]
    fn replaced_recordings_load_with_their_version_query() {
        let url_for = |surah: u16| {
            let mut ctrl = MushafPlaybackController::new();
            let mut config = session_config(surah, None, HAFS);
            config.rewayat_id = "4b4c0de9-da86-4ba1-a674-c51e17db05ff".to_owned();
            ctrl.start(config, Some(even_timings(ayah_count_for_surah(surah))))
                .into_iter()
                .find_map(|e| match e {
                    MushafPlayerEffect::LoadSurahAudio { url, .. } => Some(url),
                    _ => None,
                })
        };
        assert_eq!(
            url_for(113).as_deref(),
            Some("https://s.example/x/113.mp3?v=2")
        );
        assert_eq!(url_for(1).as_deref(), Some("https://s.example/x/001.mp3"));
    }

    fn entries(list: &[(u16, u64, u64)]) -> Vec<MushafAyahTiming> {
        list.iter()
            .map(|&(ayah, start_ms, end_ms)| MushafAyahTiming {
                ayah,
                start_ms,
                end_ms,
            })
            .collect()
    }

    fn loaded(effects: &[MushafPlayerEffect]) -> Option<(u16, u16, u64)> {
        effects.iter().find_map(|e| match e {
            MushafPlayerEffect::LoadSurahAudio {
                surah,
                ayah,
                seek_ms,
                ..
            } => Some((*surah, *ayah, *seek_ms)),
            _ => None,
        })
    }

    #[test]
    fn a_repeated_range_recites_a_later_surah_without_verse_tracking() {
        // Surah 112 lacks verse 3, so its verses cannot be told apart.
        let lookup = |_: &str, surah: u16| match surah {
            111 | 113 => Some(even_timings(5)),
            _ => Some(entries(&[
                (1, 0, 2_000),
                (2, 2_000, 4_000),
                (4, 4_000, 6_000),
            ])),
        };
        let mut config = session_config(111, Some(((111, 5), (113, 2))), SHUBAH);
        config.start_ayah = 5;
        config.verse_repeat = 2;
        let mut ctrl = MushafPlaybackController::new();
        ctrl.start_with_lookup(config, lookup);
        ctrl.on_surah_ended_with_lookup(lookup);
        assert_eq!(ctrl.verse_play_count(), 2);

        let fx = ctrl.on_surah_ended_with_lookup(lookup);
        assert_eq!(loaded(&fx), Some((112, 0, 0)), "{fx:?}");
        assert_eq!(loaded_auto_play(&fx), Some(true));
        assert_eq!(ctrl.numbering_mode(), TimingNumberingMode::Disabled);

        // Recited once, then the range goes on with verse repeats.
        let fx = ctrl.on_surah_ended_with_lookup(lookup);
        assert_eq!(loaded(&fx), Some((113, 1, 0)), "{fx:?}");
        assert_eq!(ctrl.numbering_mode(), TimingNumberingMode::Hafs);
        assert_eq!(ctrl.verse_repeat_count(), 2);
    }

    #[test]
    fn starting_a_repeat_without_verse_tracking_is_refused_even_after_a_timing_vote() {
        let refused = |fx: &[MushafPlayerEffect]| {
            fx.iter().any(|e| {
                matches!(e, MushafPlayerEffect::EmitError { message }
                    if message == VERSE_TIMING_UNAVAILABLE_ERROR)
            })
        };
        let mut config = session_config(112, None, SHUBAH);
        config.verse_repeat = 2;
        let mut ctrl = MushafPlaybackController::new();
        assert!(refused(&ctrl.start(config, Some(even_timings(3)))));
        assert!(!ctrl.is_active());

        let mut config = session_config(1, None, "Warsh A'n Nafi'");
        config.verse_repeat = 2;
        ctrl.start(config, Some(even_timings(7)));
        assert!(ctrl.is_loading());
        assert!(refused(
            &ctrl.complete_timing_vote("rw", TimingSetClass::Unknown)
        ));
        assert!(!ctrl.is_active());
    }

    #[test]
    fn playback_from_verse_1_starts_at_the_verse_without_a_basmala_flash() {
        let mut ctrl = MushafPlaybackController::new();
        let fx = ctrl.start(session_config(2, None, HAFS), Some(sample_timings()));
        assert_eq!(loaded(&fx), Some((2, 1, 4_000)));
        assert_eq!(ctrl.position_ms(), 4_000);
        // The old position is still reported until the seek lands.
        assert!(ctrl.tick(0).is_empty());
        assert!(!ctrl.snapshot().in_basmala_intro);
    }

    #[test]
    fn next_in_the_basmala_intro_goes_to_verse_1_and_previous_does_nothing() {
        let mut ctrl = MushafPlaybackController::new();
        let mut config = session_config(2, Some(((2, 1), (2, 3))), HAFS);
        config.start_ayah = 3;
        ctrl.start(config, Some(sample_timings()));
        ctrl.tick(15_000);
        ctrl.tick(15_100);
        // Scrubbed back before verse 1.
        assert_eq!(
            ctrl.tick(500),
            vec![MushafPlayerEffect::EmitBasmalaIntro { surah: 2 }]
        );
        assert!(ctrl.previous_verse().is_empty());
        let fx = ctrl.next_verse();
        assert!(
            matches!(
                fx.as_slice(),
                [
                    MushafPlayerEffect::SeekToMs {
                        position_ms: 4_000,
                        surah: 2,
                        ayah: 1
                    },
                    MushafPlayerEffect::EmitAyah { ayah: 1, .. },
                    MushafPlayerEffect::EmitBasmalaIntro { surah: 0 },
                ]
            ),
            "{fx:?}"
        );
        assert!(!ctrl.snapshot().in_basmala_intro);
    }

    #[test]
    fn a_verse_recited_twice_in_a_row_ends_with_its_second_recitation() {
        let timings = entries(&[
            (1, 0, 2_000),
            (2, 2_000, 6_000),
            (3, 6_000, 8_000),
            (3, 8_000, 10_000),
            (4, 10_000, 12_000),
        ]);
        let mut config = session_config(112, Some(((112, 3), (112, 3))), HAFS);
        config.start_ayah = 3;
        config.verse_repeat = 2;
        let mut ctrl = MushafPlaybackController::new();
        ctrl.start(config, Some(timings));
        for pass in 1..=2 {
            for position in [6_050, 6_200, 7_980, 8_500] {
                assert!(ctrl.tick(position).is_empty(), "pass {pass}, {position} ms");
            }
            let fx = ctrl.tick(9_980);
            if pass == 1 {
                assert!(matches!(
                    fx.first(),
                    Some(MushafPlayerEffect::SeekToMs {
                        position_ms: 6_000,
                        ayah: 3,
                        ..
                    })
                ));
            } else {
                assert!(fx.contains(&MushafPlayerEffect::StopPlayer));
            }
        }
    }

    /// Entries played, in order, by a Warsh reciter (3 s per entry, from 0 ms) until the stop.
    fn warsh_entries_played(range: ((u16, u16), (u16, u16)), entries: u16) -> Vec<u16> {
        let ((surah, start_ayah), _) = range;
        let mut config = session_config(surah, Some(range), "Warsh A'n Nafi'");
        config.start_ayah = start_ayah;
        config.verse_repeat = 2;
        let timings = (1..=entries)
            .map(|ayah| MushafAyahTiming {
                ayah,
                start_ms: u64::from(ayah - 1) * 3_000,
                end_ms: u64::from(ayah) * 3_000,
            })
            .collect();
        let mut ctrl = MushafPlaybackController::new();
        ctrl.set_timing_set_class("rw", Some(TimingSetClass::Riwayah));
        let fx = ctrl.start(config, Some(timings));
        let (_, first, mut position) = loaded(&fx).expect("loaded");
        assert_eq!(ctrl.numbering_mode(), TimingNumberingMode::Riwayah);
        let mut played = vec![first];
        for _ in 0..2_000 {
            position += 100;
            for effect in ctrl.tick(position) {
                match effect {
                    MushafPlayerEffect::SeekToMs {
                        position_ms, ayah, ..
                    } => {
                        position = position_ms;
                        played.push(ayah);
                    }
                    MushafPlayerEffect::EmitAyah { ayah, .. } if played.last() != Some(&ayah) => {
                        played.push(ayah);
                    }
                    MushafPlayerEffect::StopPlayer => return played,
                    _ => {}
                }
            }
        }
        panic!("the repeat never ends: {played:?}");
    }

    #[test]
    fn verses_a_rewayah_divides_unevenly_repeat_within_the_range_and_move_on() {
        assert_eq!(
            warsh_entries_played(((11, 83), (11, 84)), 121),
            [82, 82, 83, 83]
        );
        assert_eq!(
            warsh_entries_played(((56, 49), (56, 51)), 99),
            [52, 52, 53, 53, 54, 54]
        );
        assert_eq!(
            warsh_entries_played(((56, 50), (56, 50)), 99),
            [52, 53, 52, 53]
        );
    }
    // @ai-end

    // @ai-start
    /// Warsh verse `ayah` of Al-Fatihah: 1:6 and 1:7 are the two halves of Hafs 1:7.
    fn fatihah_unit(ayah: u16) -> AudioUnitTarget {
        AudioUnitTarget::new(CanonicalRewayah::Warsh, 1, ayah, 7, 7)
    }

    /// Starts a Warsh reciter and mushaf on Al-Fatihah at Hafs 1:7.
    fn start_warsh_fatihah(
        start_unit: Option<AudioUnitTarget>,
        range_units: Option<(AudioUnitTarget, AudioUnitTarget)>,
        verse_repeat: u32,
    ) -> (MushafPlaybackController, Vec<MushafPlayerEffect>) {
        let timings =
            parse_cdn_timestamps_json(include_str!("../tests/fixtures/timings/warsh-14/001.json"))
                .expect("fixture");
        let mut config = session_config(1, None, "Warsh A'n Nafi'");
        config.mushaf_rewayah = RewayahId::Warsh;
        config.start_ayah = 7;
        config.verse_repeat = verse_repeat;
        config.start_unit = start_unit;
        config.range_units = range_units.map(|(first, last)| AudioUnitRange { first, last });
        let mut ctrl = MushafPlaybackController::new();
        ctrl.set_timing_set_class("rw", Some(TimingSetClass::Riwayah));
        let fx = ctrl.start(config, Some(timings));
        (ctrl, fx)
    }

    fn loaded_at(effects: &[MushafPlayerEffect]) -> Option<(u16, u64)> {
        effects.iter().find_map(|e| match e {
            MushafPlayerEffect::LoadSurahAudio { ayah, seek_ms, .. } => Some((*ayah, *seek_ms)),
            _ => None,
        })
    }

    #[test]
    fn a_start_unit_starts_at_its_own_entry() {
        let (_, fx) = start_warsh_fatihah(Some(fatihah_unit(7)), None, 1);
        assert_eq!(loaded_at(&fx), Some((7, 37_640)));
        // The Hafs verse alone starts where its first half does.
        let (_, fx) = start_warsh_fatihah(None, None, 1);
        assert_eq!(loaded_at(&fx), Some((6, 33_200)));
    }

    #[test]
    fn repeating_one_unit_loops_only_its_entry() {
        let unit = fatihah_unit(6);
        let (mut ctrl, fx) = start_warsh_fatihah(None, Some((unit.clone(), unit)), 0);
        assert_eq!(loaded_at(&fx), Some((6, 33_200)));
        for _ in 0..10 {
            ctrl.tick(33_300);
        }
        let fx = ctrl.tick(37_600);
        assert!(
            matches!(
                fx.as_slice(),
                [MushafPlayerEffect::SeekToMs {
                    position_ms: 33_200,
                    ayah: 6,
                    ..
                }]
            ),
            "{fx:?}"
        );
    }

    #[test]
    fn a_unit_range_starts_and_ends_at_its_units() {
        let unit = fatihah_unit(7);
        let (mut ctrl, fx) = start_warsh_fatihah(None, Some((unit.clone(), unit)), 1);
        assert_eq!(loaded_at(&fx), Some((7, 37_640)));
        // Previous stays on the range's first unit.
        let fx = ctrl.previous_verse();
        assert!(
            matches!(
                fx.first(),
                Some(MushafPlayerEffect::SeekToMs { ayah: 7, .. })
            ),
            "{fx:?}"
        );

        let unit = fatihah_unit(6);
        let (mut ctrl, _) = start_warsh_fatihah(None, Some((unit.clone(), unit)), 1);
        for _ in 0..10 {
            ctrl.tick(33_300);
        }
        let fx = ctrl.tick(37_600);
        assert!(fx.contains(&MushafPlayerEffect::StopPlayer), "{fx:?}");
    }

    #[test]
    fn an_untracked_start_at_a_units_verse_one_reports_no_skipped_verse() {
        // Al-Duri 1:1 is Hafs 1:2. Three entries of an unknown rewayah cannot be tracked.
        let unit = AudioUnitTarget::new(CanonicalRewayah::AlDuriAbiAmr, 1, 1, 2, 2);
        for (start_unit, skipped) in [(Some(unit), None), (None, Some("1:2"))] {
            let mut config = session_config(1, None, "unknown");
            config.start_ayah = 2;
            config.start_unit = start_unit;
            let mut ctrl = MushafPlaybackController::new();
            ctrl.start(config, Some(sample_timings()));
            let snapshot = ctrl.snapshot();
            assert_eq!(snapshot.numbering_mode, TimingNumberingMode::Disabled);
            assert_eq!(snapshot.ignored_start_verse_key.as_deref(), skipped);
        }
    }
    // @ai-end

    // @ai-start
    #[test]
    fn the_range_ends_when_playback_steps_past_it_over_entries_of_no_length() {
        // As some recordings have it: everything after 56:27 is timed at 27's end.
        let mut timings = even_timings(27);
        let end = u64::from(27u16) * 5_000;
        timings.extend((28..=96).map(|ayah| MushafAyahTiming {
            ayah,
            start_ms: end,
            end_ms: end,
        }));
        for (range_repeat, seeks_back) in [(1, false), (2, true)] {
            let mut config = session_config(56, Some(((56, 27), (56, 30))), HAFS);
            config.start_ayah = 27;
            config.range_repeat = range_repeat;
            let mut ctrl = MushafPlaybackController::new();
            ctrl.start(config, Some(timings.clone()));
            assert_eq!(ctrl.numbering_mode(), TimingNumberingMode::Hafs);
            for _ in 0..3 {
                ctrl.tick(end - 4_900);
            }
            // The tick lands past the end of 27 without having been inside its end margin.
            let fx = ctrl.tick(end + 40);
            if seeks_back {
                assert!(
                    matches!(
                        fx.first(),
                        Some(MushafPlayerEffect::SeekToMs { ayah: 27, .. })
                    ),
                    "{fx:?}"
                );
                assert_eq!(ctrl.range_play_count(), 2);
            } else {
                assert!(fx.contains(&MushafPlayerEffect::StopPlayer), "{fx:?}");
            }
        }
    }

    #[test]
    fn the_range_ends_on_entering_an_entry_past_it_after_its_last_entry_of_no_length() {
        // Verse 3 has no length and verse 4 starts where it does.
        let timings = entries(&[
            (1, 0, 5_000),
            (2, 5_000, 10_000),
            (3, 10_000, 10_000),
            (4, 10_000, 15_000),
            (5, 15_000, 20_000),
        ]);
        let mut ctrl = MushafPlaybackController::new();
        ctrl.start(
            session_config(113, Some(((113, 1), (113, 3))), HAFS),
            Some(timings),
        );
        ctrl.tick(1_000);
        let fx = ctrl.tick(5_100);
        assert!(
            matches!(
                fx.first(),
                Some(MushafPlayerEffect::EmitAyah { ayah: 2, .. })
            ),
            "{fx:?}"
        );
        let fx = ctrl.tick(10_100);
        assert!(fx.contains(&MushafPlayerEffect::StopPlayer), "{fx:?}");
    }

    #[test]
    fn switching_the_shown_mushaf_renumbers_the_recited_verse() {
        let (mut ctrl, _) = start_warsh_fatihah(None, None, 1);
        assert_eq!(ctrl.current_verse_label().as_deref(), Some("1:6"));
        ctrl.set_mushaf_rewayah(RewayahId::Hafs);
        assert_eq!(ctrl.mushaf_rewayah(), RewayahId::Hafs);
        assert_eq!(ctrl.current_verse_label().as_deref(), Some("1:7"));
    }
    // @ai-end
}
