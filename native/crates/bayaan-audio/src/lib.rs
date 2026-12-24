//! Deterministic multi-source audio state machine, queue, and lock-screen arbiter for Bayaan v3.
//!
//! Structurally eliminates React Native production regressions:
//! - **#503**: Single-owner lock-screen arbitration across `Main`, `Mushaf`, `Adhkar`, and
//!   `Ambient` with zero handover races, paused cross-surah cue protection, no `Main` flash
//!   during `Adhkar -> Mushaf`, and clean `Main` restoration on `Mushaf` load failure.
//! - **#468**: Unified Android Media3 / iOS AVFoundation effect stream (`Vec<AudioEffect>`)
//!   with explicit `AdhkarSession` Next/Previous/Repeat tracking and `RemoteCapabilities`.

#![deny(clippy::unwrap_used)]

pub mod coordinator;
pub mod mushaf_player;
pub mod queue;
pub mod repeat_studio;
pub mod timing_numbering;
pub mod unified;

use bayaan_models::{AudioSourceKind, PlaybackState, PlaybackStatus};

pub use coordinator::{
    AdhkarItemSpec, AdhkarSession, AdhkarTrackControls, AmbientState, AudioCoordinator,
    AudioEffect, DEFAULT_AMBIENT_VOLUME, RemoteCapabilities, SKIP_PREVIOUS_REWIND_THRESHOLD_MS,
    sanitize_loadable_artwork_url,
};
pub use mushaf_player::{
    MushafAyahTiming, MushafPlaybackConfig, MushafPlaybackController, MushafPlaybackSnapshot,
    MushafPlayerEffect, MushafVerseEndpoint, SURAH_AYAH_COUNTS, SurahTimings,
    VERSE_TIMING_UNAVAILABLE_ERROR, ayah_count_for_surah, parse_cdn_timestamps_json,
};
pub use queue::{
    AudioQueue, CARPLAY_PLAYBACK_SPEED_PRESETS, DEFAULT_PLAYBACK_SPEED, MAX_PLAYBACK_SPEED,
    MIN_PLAYBACK_SPEED, PLAYBACK_SPEED_PRESETS, QueueRemovalOutcome, RepeatController,
    RepeatDecision, RepeatPolicy, SLEEP_TIMER_OPTION_TOLERANCE_MINUTES, SLEEP_TIMER_PRESET_MINUTES,
    SleepTimer, SleepTimerController, SleepTimerState, clamp_playback_speed, next_repeat_mode,
    selected_sleep_timer_option,
};
pub use repeat_studio::{
    REPEAT_SEEK_SETTLE_MAX_TICKS, REPEAT_SEEK_SETTLE_WINDOW_MS, RepeatStudioAction,
    RepeatStudioConfig, RepeatStudioController, RepeatStudioSnapshot,
};
pub use timing_numbering::{
    AudioUnitRange, AudioUnitTarget, CanonicalRewayah, EntryAyahRange, ParsedVerseMap,
    REWAYAH_MEMORY_STORAGE_ID, RawAyahTimestamp, ResolvedTrackRewayah, RewayahMemory,
    RewayahVerseMapService, SET_CLASS_MIN_OBSERVATIONS, SET_CLASS_RETRY_AFTER_MS,
    SET_CLASS_SAMPLE_SIZE, SET_CLASS_THRESHOLD, SET_CLASS_VOTE_TIMEOUT_MS, SurahNumberingCacheKey,
    SurahNumberingDecision, SurahNumberingInput, TimingEntryStats, TimingNumbering,
    TimingNumberingMode, TimingNumberingService, TimingSetClass, TimingSetVotes, TrackedAyahMatch,
    VERSE_MAP_FORMAT, VERSE_TRACKING_UNAVAILABLE_LABEL, VerseMapFileId, WordTimingSegment,
    binary_search_ayah, binary_search_word, classify_timing_set, decide_surah_numbering,
    format_playback_verse_label, format_verse_key_range, get_timing_entry_stats,
    hafs_keys_to_unit_keys, hafs_verse_count, is_in_basmala_intro, numbers_every_surah_like_hafs,
    parse_raw_timestamps_json, parse_unbounded_verse_key, parse_verse_key_list_id,
    resolve_track_rewayah, runs_through_every_verse, surah_has_basmala_intro, verse_key_list_id,
};
pub use unified::{
    AmbientMixerState, AmbientSoundId, AmbientTrackState, AudioChannel, AudioNotice,
    AudioNoticeKind, AudioNoticePreset, AudioSessionMode, DEFAULT_AMBIENT_TRACK_VOLUME,
    UnifiedAudioEffect, UnifiedAudioState, UnifiedAudioTransition, WordPlaybackState,
    build_hafs_word_audio_url,
};

/// Returns the initial idle playback state before any audio channel is activated.
pub fn initial_playback_state() -> PlaybackState {
    PlaybackState::default()
}

/// Returns whether a source channel may co-play as an ambient overlay.
pub const fn is_ambient_channel(source: AudioSourceKind) -> bool {
    matches!(source, AudioSourceKind::Ambient)
}

/// Returns whether the current state represents an active playing session.
pub const fn is_playing(state: &PlaybackState) -> bool {
    matches!(state.status, PlaybackStatus::Playing)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn audio_initial_state_smoke() {
        let state = initial_playback_state();
        assert!(!is_playing(&state));
        assert!(is_ambient_channel(AudioSourceKind::Ambient));
        assert!(!is_ambient_channel(AudioSourceKind::Mushaf));
    }
}
