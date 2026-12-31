//! The Zustand persist envelope and the typed data of each persisted store and legacy key.

use std::collections::BTreeMap;

use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use super::*;

// ── Zustand Persist Envelope & Structured Store Parsers ──────────────────────

/// Decoded Zustand `persist` envelope `{"state": {...}, "version": N}`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ZustandEnvelope {
    /// Unwrapped store state object.
    pub state: Value,
    /// Optional Zustand persist schema version (`version` field on the envelope).
    pub version: Option<u64>,
    /// `true` if input was wrapped in `{"state": ..., "version": ...}`, `false` if bare object.
    pub was_wrapped: bool,
}

/// Parses a Zustand `persist` JSON string into a [`ZustandEnvelope`].
///
/// Accepts both wrapped `{"state": {...}, "version": N}` payloads and bare JSON state objects.
/// Rejects invalid JSON or non-object state payloads cleanly with `BayaanError::SerializationError`.
pub fn parse_zustand_envelope(raw: &str) -> BayaanResult<ZustandEnvelope> {
    let parsed: Value = serde_json::from_str(raw).map_err(|e| BayaanError::SerializationError {
        message: format!("invalid Zustand JSON payload: {e}"),
    })?;

    let Some(obj) = parsed.as_object() else {
        return Err(BayaanError::SerializationError {
            message: "Zustand payload root must be a JSON object".to_owned(),
        });
    };

    if let Some(state_val) = obj.get("state") {
        if !state_val.is_object() {
            return Err(BayaanError::SerializationError {
                message: "Zustand envelope 'state' field must be a JSON object".to_owned(),
            });
        }
        let version = obj.get("version").and_then(Value::as_u64);
        return Ok(ZustandEnvelope {
            state: state_val.clone(),
            version,
            was_wrapped: true,
        });
    }

    Ok(ZustandEnvelope {
        state: parsed,
        version: None,
        was_wrapped: false,
    })
}

/// Extracts the basename filename from legacy `file:///.../Documents/001_x.mp3`, `/.../001_x.mp3`,
/// or already-relative `001_x.mp3` download paths (matching `downloadService.ts:extractFilename`).
pub fn extract_download_filename(file_path: &str) -> String {
    let trimmed = file_path.trim().trim_end_matches(['/', '\\']);
    let without_scheme = trimmed.strip_prefix("file://").unwrap_or(trimmed);
    without_scheme
        .rsplit(['/', '\\'])
        .next()
        .unwrap_or("")
        .to_owned()
}

/// 1. Parsed `"settings-storage"` (`hooks/useSettings.ts`, v0).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct SettingsStorageData {
    pub ask_every_time: Option<bool>,
    pub default_reciter_selection: Option<String>,
    pub reciter_preferences: BTreeMap<String, String>,
    pub browse_view_mode: Option<String>,
    pub browse_sort_option: Option<String>,
    pub reciter_profile_view_mode: Option<String>,
    pub reciter_profile_sort_option: Option<String>,
    pub reciters_view_open_count: Option<u64>,
    pub raw_state: Value,
}

/// Individual downloaded surah entry inside `"downloads-store"`.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct LegacyDownloadedSurah {
    pub reciter_id: String,
    pub surah_id: u16,
    pub rewayat_id: String,
    /// Original persisted path (may be legacy absolute `file://...` or relative basename).
    pub raw_file_path: String,
    /// Normalized basename filename (e.g., `001_reciter_rewayat.mp3`).
    pub file_name: String,
    pub file_size: u64,
    pub download_date_ms: i64,
    pub status: String,
}

/// Legacy playlist entry inside `"downloads-store"`.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct LegacyDownloadPlaylist {
    pub id: String,
    pub name: String,
    pub created_at_ms: i64,
    pub track_ids: Vec<String>,
}

/// 2. Parsed `"downloads-store"` (`services/player/store/downloadStore.ts`, v0).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct DownloadsStoreData {
    pub downloads: Vec<LegacyDownloadedSurah>,
    pub playlists: Vec<LegacyDownloadPlaylist>,
    pub skipped_invalid_entries: usize,
}

/// 3. Parsed `"player-favorite-reciters-storage"` (`services/player/store/favoriteRecitersStore.ts`, v0).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct FavoriteRecitersStoreData {
    pub favorite_reciter_ids: Vec<String>,
    /// Map of `reciter_id -> favorited_at_ms` extracted from `favoriteReciters[id].favoritedAt`.
    pub favorited_at_ms: BTreeMap<String, i64>,
    /// Raw `favoriteReciters` map entries for callers needing full metadata.
    pub favorite_reciters: BTreeMap<String, Value>,
}

/// Resolved favorite reciter combining authoritative Zustand store with legacy pre-Zustand fallback.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct EffectiveFavoriteReciter {
    pub reciter_id: String,
    pub favorited_at_ms: Option<i64>,
    pub from_legacy_fallback: bool,
}

/// Individual loved track entry inside `"loved-tracks-store"`.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct LegacyLovedTrack {
    pub reciter_id: String,
    pub surah_id: u16,
    pub rewayat_id: String,
    pub timestamp_ms: i64,
    pub user_recitation_id: Option<String>,
}

/// 4. Parsed `"loved-tracks-store"` (`services/player/store/lovedStore.ts`, v0).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct LovedTracksStoreData {
    pub tracks: Vec<LegacyLovedTrack>,
    pub last_synced_ms: Option<i64>,
    pub skipped_invalid_entries: usize,
}

/// Individual recently played track inside `"player-recently-played-storage"`.
///
/// NOTE: `progress` in RN `recentlyPlayedStore.ts` is a **fraction in `[0.0, 1.0]`**
/// (`elapsedSeconds = progress * duration`) and `duration_sec` is in **seconds**.
/// Use [`LegacyRecentlyPlayedTrack::elapsed_ms`] and [`LegacyRecentlyPlayedTrack::duration_ms`].
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct LegacyRecentlyPlayedTrack {
    pub reciter_id: String,
    pub surah_id: Option<u16>,
    pub rewayat_id: String,
    /// Fraction in `[0.0, 1.0]` in modern RN v2.1.2-v2.3.x stores.
    pub progress: f64,
    /// Duration in seconds in RN TrackPlayer stores.
    pub duration_sec: f64,
    pub timestamp_ms: i64,
    pub is_user_upload: bool,
    pub user_recitation_id: Option<String>,
    pub upload_title: Option<String>,
    pub upload_artist: Option<String>,
}

impl LegacyRecentlyPlayedTrack {
    /// Converts `duration_sec` into milliseconds (safely handling both seconds and pre-ms values).
    pub fn duration_ms(&self) -> i64 {
        seconds_or_ms_to_ms(self.duration_sec)
    }

    /// Computes elapsed playback position in milliseconds.
    ///
    /// Correctly interprets `progress` in `[0.0, 1.0]` as a fraction of `duration_ms()`
    /// (fixing the legacy `user_migrate.rs:792` unit bug where fractional progress was treated
    /// as raw seconds). If a legacy payload stored raw seconds `> 1.0`, falls back safely.
    pub fn elapsed_ms(&self) -> i64 {
        if !self.progress.is_finite() || self.progress <= 0.0 {
            return 0;
        }
        let dur_ms = self.duration_ms();
        if self.progress <= 1.0 {
            if dur_ms > 0 {
                (self.progress.clamp(0.0, 1.0) * (dur_ms as f64)).round() as i64
            } else {
                0
            }
        } else {
            let raw_ms = seconds_or_ms_to_ms(self.progress);
            if dur_ms > 0 {
                raw_ms.min(dur_ms)
            } else {
                raw_ms
            }
        }
    }
}

/// 5. Parsed `"player-recently-played-storage"` (`services/player/store/recentlyPlayedStore.ts`, v0).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct RecentlyPlayedStoreData {
    pub recent_tracks: Vec<LegacyRecentlyPlayedTrack>,
    pub dismissed_key: Option<String>,
    pub skipped_invalid_entries: usize,
}

/// 6. Parsed `"player-store"` (`services/player/store/playerStore.ts`, v0).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct PlayerStoreData {
    pub settings: Option<Value>,
    pub queue: Option<Value>,
    pub playback: Option<Value>,
    pub raw_state: Value,
}

/// 7. Parsed `"adhkar-settings"` (`store/adhkarSettingsStore.ts`, v0 & v1).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct AdhkarSettingsData {
    pub version: Option<u64>,
    /// Per-language reading aids (`{"en": {"showTranslation": ..., "showTransliteration": ...}, "ar": ...}`).
    /// Legacy v0 top-level booleans are normalized into `"en"`.
    pub reading_aids_by_language: BTreeMap<String, BTreeMap<String, bool>>,
    pub arabic_font_size: Option<f64>,
    pub translation_font_size: Option<f64>,
    pub transliteration_font_size: Option<f64>,
    pub raw_state: Value,
}

/// 8. Parsed `"ambient-store"` (`store/ambientStore.ts`, v0).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct AmbientStoreData {
    pub current_sound: Option<String>,
    pub volume: Option<f64>,
}

/// 9. Parsed `"analytics-consent-store"` (`store/analyticsConsentStore.ts`, v0).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnalyticsConsentData {
    pub analytics_enabled: Option<bool>,
}

/// 10. Parsed `"dev-settings-store"` (`store/devSettingsStore.ts`, v0).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DevSettingsData {
    pub show_floating_dev_menu: Option<bool>,
    pub force_network_banner: Option<bool>,
    pub random_card_variant_index: Option<i64>,
}

/// 11. Parsed `"mushaf-player-store"` (`store/mushafPlayerStore.ts`, v0 & v1).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct MushafPlayerStoreData {
    pub version: Option<u64>,
    pub rewayat_id: Option<String>,
    pub reciter_name: Option<String>,
    pub rate: Option<f64>,
    /// `savedVerseRepeatCount` (v1), or derived from the v0 counts as the RN store does.
    pub saved_verse_repeat_count: Option<u64>,
    /// `savedRangeRepeatCount` (v1), or derived from the v0 counts as the RN store does.
    pub saved_range_repeat_count: Option<u64>,
}

/// Entry inside `mushaf-settings.recentPages`.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct LegacyRecentPage {
    pub page: u16,
    pub timestamp_ms: Option<i64>,
}

/// 12. Parsed `"mushaf-settings"` (`store/mushafSettingsStore.ts`, v0..v22).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct MushafSettingsData {
    pub version: Option<u64>,
    /// Per-language reading aids (`showTranslation`, `showTransliteration`, `wbwShowTranslation`,
    /// `wbwShowTransliteration`). Legacy pre-v22 top-level booleans are normalized into `"en"`.
    pub reading_aids_by_language: BTreeMap<String, BTreeMap<String, bool>>,
    pub arabic_font_family: Option<String>,
    pub uthmani_font: Option<String>,
    pub mushaf_renderer: Option<String>,
    /// Normalized (`"reading"` from pre-v9 migrated to `"list"`).
    pub view_mode: Option<String>,
    pub scroll_direction: Option<String>,
    pub page_layout: Option<String>,
    pub arabic_font_size: Option<f64>,
    pub translation_font_size: Option<f64>,
    pub transliteration_font_size: Option<f64>,
    pub arabic_text_weight: Option<String>,
    pub show_tajweed: Option<bool>,
    pub show_themes: Option<bool>,
    pub show_wbw: Option<bool>,
    pub show_allah_name_highlight: Option<bool>,
    pub allah_name_highlight_color: Option<String>,
    pub show_community_reflections: Option<bool>,
    pub selected_translation_id: Option<String>,
    pub light_theme_id: Option<String>,
    pub dark_theme_id: Option<String>,
    pub rewayah: Option<String>,
    pub show_rewayah_diffs: Option<bool>,
    pub recitation_hide_text: Option<bool>,
    pub recent_pages: Vec<LegacyRecentPage>,
    pub raw_state: Value,
}

/// Entry inside `"play-count-storage"`.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct LegacyPlayCount {
    pub surah_id: u16,
    pub count: u64,
    pub last_played_ms: i64,
}

/// 13. Parsed `"play-count-storage"` (`store/playCountStore.ts`, v0).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlayCountStoreData {
    pub play_counts: Vec<LegacyPlayCount>,
    pub skipped_invalid_entries: usize,
}

/// 14. Parsed `"reciter-storage"` (`store/reciterStore.ts`, v0 & v1).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReciterStorageData {
    pub version: Option<u64>,
    /// Normalized from v1 `defaultReciterId` or v0 `defaultReciter.id`.
    pub default_reciter_id: Option<String>,
}

/// 15. Parsed `"tafseer-store"` (`store/tafseerStore.ts`, v0..v3).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct TafseerStoreData {
    pub version: Option<u64>,
    /// When `version < 3` and saved value is `null`/empty, backfills to `"169"` (Ibn Kathir).
    pub selected_tafseer_id: Option<String>,
}

/// 16. Parsed `"theme-storage"` (`store/themeStore.ts`, v0).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ThemeStorageData {
    pub theme_mode: Option<String>,
    pub primary_color: Option<String>,
}

/// 17. Parsed `"follow-along-store"` (`store/timestampStore.ts`, v0).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct FollowAlongStoreData {
    pub follow_along_enabled: Option<bool>,
}

/// 18. Parsed `"reminders-store"` (`store/remindersStore.ts`, v1).
///
/// A field that is missing or not valid is `None`. Times are minutes after local midnight.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct RemindersStoreData {
    pub daily_enabled: Option<bool>,
    pub daily_minutes: Option<u16>,
    pub kahf_enabled: Option<bool>,
    pub kahf_minutes: Option<u16>,
}

/// Raw key `"adhkar-session-v1"` (`services/adhkar/playback/sessionPersistence.ts`).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct LegacyAdhkarSession {
    pub list_id: String,
    pub list_title: String,
    pub mode: String,
    pub loop_enabled: bool,
    pub dhikr_id: String,
    pub position_sec: f64,
    pub duration_sec: Option<f64>,
    pub last_active_at_ms: i64,
}
