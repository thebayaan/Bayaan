//! The whole-map parse: [`ParsedAsyncStorage`] and the routing of every key to its parser.

use std::collections::BTreeMap;
use std::path::Path;

use bayaan_models::BayaanResult;
use serde::{Deserialize, Serialize};
use serde_json::Value;

use super::*;

/// Complete structured parse of all 18 persisted Zustand stores + all 14 raw AsyncStorage keys.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct ParsedAsyncStorage {
    // ── Raw categorized maps ──
    pub zustand_envelopes: BTreeMap<String, ZustandEnvelope>,
    pub raw_keys: BTreeMap<String, String>,
    pub unknown_keys: BTreeMap<String, String>,
    pub malformed_keys: BTreeMap<String, String>,
    pub skipped_cache_keys_present: Vec<String>,

    // ── All 18 persisted Zustand stores ──
    pub settings_storage: Option<SettingsStorageData>,
    pub downloads_store: Option<DownloadsStoreData>,
    pub favorite_reciters_store: Option<FavoriteRecitersStoreData>,
    pub loved_tracks_store: Option<LovedTracksStoreData>,
    pub recently_played_store: Option<RecentlyPlayedStoreData>,
    pub player_store: Option<PlayerStoreData>,
    pub adhkar_settings: Option<AdhkarSettingsData>,
    pub ambient_store: Option<AmbientStoreData>,
    pub analytics_consent_store: Option<AnalyticsConsentData>,
    pub dev_settings_store: Option<DevSettingsData>,
    pub mushaf_player_store: Option<MushafPlayerStoreData>,
    pub mushaf_settings: Option<MushafSettingsData>,
    pub play_count_store: Option<PlayCountStoreData>,
    pub reciter_storage: Option<ReciterStorageData>,
    pub tafseer_store: Option<TafseerStoreData>,
    pub theme_storage: Option<ThemeStorageData>,
    pub follow_along_store: Option<FollowAlongStoreData>,
    pub reminders_store: Option<RemindersStoreData>,

    // ── All 14 raw / legacy AsyncStorage keys (12 migratable/fallback + 2 skipped caches) ──
    pub mushaf_search_history: Option<Vec<Value>>,
    pub recent_searches: Option<Vec<Value>>,
    pub adhkar_session_v1: Option<LegacyAdhkarSession>,
    pub last_seen_catalog_version: Option<i64>,
    pub reciter_merges_applied: Option<String>,
    pub uploads_last_orphan_check_ms: Option<i64>,
    pub has_rated: Option<bool>,
    pub last_seen_version: Option<String>,
    pub legacy_favorite_reciters: Option<Vec<String>>,
    pub legacy_favorite_reciters_timestamps: Option<BTreeMap<String, i64>>,
    pub legacy_last_track: Option<Value>,
    pub legacy_last_position_sec: Option<f64>,
}

impl ParsedAsyncStorage {
    /// Returns the effective list of favorite reciters, prioritizing the authoritative Zustand
    /// store (`player-favorite-reciters-storage`) and falling back to legacy `favoriteReciters` +
    /// `favoriteRecitersTimestamps` only when the authoritative store is absent.
    pub fn effective_favorite_reciters(&self) -> Vec<EffectiveFavoriteReciter> {
        if let Some(ref store) = self.favorite_reciters_store {
            let mut seen = BTreeMap::new();
            let mut out = Vec::new();
            for id in &store.favorite_reciter_ids {
                if !id.trim().is_empty() && seen.insert(id.clone(), ()).is_none() {
                    out.push(EffectiveFavoriteReciter {
                        reciter_id: id.clone(),
                        favorited_at_ms: store.favorited_at_ms.get(id).copied(),
                        from_legacy_fallback: false,
                    });
                }
            }
            for (id, ts) in &store.favorited_at_ms {
                if !id.trim().is_empty() && seen.insert(id.clone(), ()).is_none() {
                    out.push(EffectiveFavoriteReciter {
                        reciter_id: id.clone(),
                        favorited_at_ms: Some(*ts),
                        from_legacy_fallback: false,
                    });
                }
            }
            return out;
        }

        if let Some(ref legacy_ids) = self.legacy_favorite_reciters {
            let mut seen = BTreeMap::new();
            let mut out = Vec::new();
            for id in legacy_ids {
                if !id.trim().is_empty() && seen.insert(id.clone(), ()).is_none() {
                    let ts = self
                        .legacy_favorite_reciters_timestamps
                        .as_ref()
                        .and_then(|m| m.get(id).copied());
                    out.push(EffectiveFavoriteReciter {
                        reciter_id: id.clone(),
                        favorited_at_ms: ts,
                        from_legacy_fallback: true,
                    });
                }
            }
            return out;
        }

        Vec::new()
    }
}

/// Parses an entire AsyncStorage key-value map (from either iOS `RCTAsyncLocalStorage_V1`
/// or Android `RKStorage`) into a strongly-typed [`ParsedAsyncStorage`].
///
/// Fault-isolated: any single corrupt JSON value is recorded in `malformed_keys` without
/// interrupting parsing of the remaining stores/keys.
pub fn parse_async_storage_map(raw: &BTreeMap<String, String>) -> ParsedAsyncStorage {
    let mut out = ParsedAsyncStorage::default();

    for (key, val) in raw {
        if is_skipped_cache_async_storage_key(key) {
            out.raw_keys.insert(key.clone(), val.clone());
            out.skipped_cache_keys_present.push(key.clone());
            continue;
        }

        if is_persisted_zustand_key(key) {
            match parse_zustand_envelope(val) {
                Ok(env) => {
                    match key.as_str() {
                        KEY_SETTINGS_STORAGE => {
                            out.settings_storage = Some(parse_settings_storage(&env.state));
                        }
                        KEY_DOWNLOADS_STORE => {
                            out.downloads_store = Some(parse_downloads_store(&env.state));
                        }
                        KEY_PLAYER_FAVORITE_RECITERS => {
                            out.favorite_reciters_store =
                                Some(parse_favorite_reciters_store(&env.state));
                        }
                        KEY_LOVED_TRACKS_STORE => {
                            out.loved_tracks_store = Some(parse_loved_tracks_store(&env.state));
                        }
                        KEY_PLAYER_RECENTLY_PLAYED => {
                            out.recently_played_store =
                                Some(parse_recently_played_store(&env.state));
                        }
                        KEY_PLAYER_STORE => {
                            out.player_store = Some(parse_player_store(&env.state));
                        }
                        KEY_ADHKAR_SETTINGS => {
                            out.adhkar_settings = Some(parse_adhkar_settings(&env));
                        }
                        KEY_AMBIENT_STORE => {
                            out.ambient_store = Some(parse_ambient_store(&env.state));
                        }
                        KEY_ANALYTICS_CONSENT_STORE => {
                            out.analytics_consent_store =
                                Some(parse_analytics_consent_store(&env.state));
                        }
                        KEY_DEV_SETTINGS_STORE => {
                            out.dev_settings_store = Some(parse_dev_settings_store(&env.state));
                        }
                        KEY_MUSHAF_PLAYER_STORE => {
                            out.mushaf_player_store = Some(parse_mushaf_player_store(&env));
                        }
                        KEY_MUSHAF_SETTINGS => {
                            out.mushaf_settings = Some(parse_mushaf_settings(&env));
                        }
                        KEY_PLAY_COUNT_STORAGE => {
                            out.play_count_store = Some(parse_play_count_store(&env.state));
                        }
                        KEY_RECITER_STORAGE => {
                            out.reciter_storage = Some(parse_reciter_storage(&env));
                        }
                        KEY_TAFSEER_STORE => {
                            out.tafseer_store = Some(parse_tafseer_store(&env));
                        }
                        KEY_THEME_STORAGE => {
                            out.theme_storage = Some(parse_theme_storage(&env.state));
                        }
                        KEY_FOLLOW_ALONG_STORE => {
                            out.follow_along_store = Some(parse_follow_along_store(&env.state));
                        }
                        KEY_REMINDERS_STORE => {
                            out.reminders_store = Some(parse_reminders_store(&env.state));
                        }
                        _ => {}
                    }
                    out.zustand_envelopes.insert(key.clone(), env);
                }
                Err(err) => {
                    out.malformed_keys.insert(key.clone(), err.to_string());
                }
            }
            continue;
        }

        if is_raw_async_storage_key(key) {
            out.raw_keys.insert(key.clone(), val.clone());
            parse_raw_key(key, val, &mut out);
            continue;
        }

        out.unknown_keys.insert(key.clone(), val.clone());
    }

    out
}

/// Convenience helper: reads an iOS `RCTAsyncLocalStorage_V1` directory and parses all 32 keys.
pub fn read_and_parse_ios_async_storage(dir: &Path) -> BayaanResult<ParsedAsyncStorage> {
    let raw = read_ios_async_storage(dir)?;
    Ok(parse_async_storage_map(&raw))
}

/// Convenience helper: reads an Android `RKStorage` SQLite DB read-only and parses all 32 keys.
pub fn read_and_parse_android_rk_storage(db_path: &Path) -> BayaanResult<ParsedAsyncStorage> {
    let raw = read_android_rk_storage(db_path)?;
    Ok(parse_async_storage_map(&raw))
}
