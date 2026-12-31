//! Construction, state getters, verse labels and the lock-screen title.

use super::{MushafPlaybackController, MushafVerseEndpoint};
use crate::timing_numbering::{
    CanonicalRewayah, RewayahVerseMapService, TimingNumberingMode, format_playback_verse_label,
};
use bayaan_models::RewayahId;
use bayaan_quran::surah as surah_catalog_meta;

impl MushafPlaybackController {
    pub fn new() -> Self {
        Self {
            active: false,
            paused: false,
            buffering: false,
            audio_loaded: false,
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
            seek_on_resume: false,
            seek_settle_ticks: 0,
            pending_seek_target_ms: None,
            pending_seek_trigger_ms: None,
            stale_seek_ticks_remaining: 0,
            listener_seek_ms: 0,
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

    /// Returns the active playback speed multiplier (`0.25..=2.0`).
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
}
