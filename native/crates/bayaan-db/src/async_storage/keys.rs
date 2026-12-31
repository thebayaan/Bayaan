//! Wire-format constants, the persisted Zustand and raw AsyncStorage key names, and key classification.

// ── Wire Format Constants ────────────────────────────────────────────────────

/// iOS primary relative path beneath `<Library>/`.
pub const IOS_ASYNC_STORAGE_PRIMARY_SUBPATH: &str =
    "Application Support/com.bayaan.app/RCTAsyncLocalStorage_V1";

/// Legacy iOS fallback directory names beneath `<Documents>/`.
pub const IOS_ASYNC_STORAGE_LEGACY_FALLBACK_SUBPATHS: [&str; 3] = [
    "RCTAsyncLocalStorage_V1",
    "RNCAsyncLocalStorage_V1",
    "RCTAsyncLocalStorage",
];

/// Manifest JSON filename inside `RCTAsyncLocalStorage_V1/`.
pub const IOS_ASYNC_STORAGE_MANIFEST_FILENAME: &str = "manifest.json";

/// `RNCAsyncStorage.mm` inline threshold in UTF-16 code units (`NSString.length <= 1024`).
pub const IOS_ASYNC_STORAGE_INLINE_THRESHOLD: usize = 1024;

/// Android `RKStorage` SQLite table name.
pub const ANDROID_RK_STORAGE_TABLE: &str = "catalystLocalStorage";

// ── 17 Authoritative Persisted Zustand Store Keys ────────────────────────────

/// 1. `hooks/useSettings.ts` (v0)
pub const KEY_SETTINGS_STORAGE: &str = "settings-storage";
/// 2. `services/player/store/downloadStore.ts` (v0)
pub const KEY_DOWNLOADS_STORE: &str = "downloads-store";
/// 3. `services/player/store/favoriteRecitersStore.ts` (v0) — authoritative favorite reciters store
pub const KEY_PLAYER_FAVORITE_RECITERS: &str = "player-favorite-reciters-storage";
/// 4. `services/player/store/lovedStore.ts` (v0)
pub const KEY_LOVED_TRACKS_STORE: &str = "loved-tracks-store";
/// 5. `services/player/store/recentlyPlayedStore.ts` (v0)
pub const KEY_PLAYER_RECENTLY_PLAYED: &str = "player-recently-played-storage";
/// 6. `services/player/store/playerStore.ts` (v0)
pub const KEY_PLAYER_STORE: &str = "player-store";
/// 7. `store/adhkarSettingsStore.ts` (v1) — NOT `adhkar-settings-storage`
pub const KEY_ADHKAR_SETTINGS: &str = "adhkar-settings";
/// 8. `store/ambientStore.ts` (v0) — NOT `ambient-storage`
pub const KEY_AMBIENT_STORE: &str = "ambient-store";
/// 9. `store/analyticsConsentStore.ts` (v0)
pub const KEY_ANALYTICS_CONSENT_STORE: &str = "analytics-consent-store";
/// 10. `store/devSettingsStore.ts` (v0)
pub const KEY_DEV_SETTINGS_STORE: &str = "dev-settings-store";
/// 11. `store/mushafPlayerStore.ts` (v1)
pub const KEY_MUSHAF_PLAYER_STORE: &str = "mushaf-player-store";
/// 12. `store/mushafSettingsStore.ts` (v22) — NOT `mushaf-settings-storage`
pub const KEY_MUSHAF_SETTINGS: &str = "mushaf-settings";
/// 13. `store/playCountStore.ts` (v0)
pub const KEY_PLAY_COUNT_STORAGE: &str = "play-count-storage";
/// 14. `store/reciterStore.ts` (v1)
pub const KEY_RECITER_STORAGE: &str = "reciter-storage";
/// 15. `store/tafseerStore.ts` (v3)
pub const KEY_TAFSEER_STORE: &str = "tafseer-store";
/// 16. `store/themeStore.ts` (v0)
pub const KEY_THEME_STORAGE: &str = "theme-storage";
/// 17. `store/timestampStore.ts` (`useFollowAlongChoice`, v0)
pub const KEY_FOLLOW_ALONG_STORE: &str = "follow-along-store";
/// 18. `store/remindersStore.ts` (v1)
pub const KEY_REMINDERS_STORE: &str = "reminders-store";

/// Complete list of all 18 persisted Zustand store keys in Bayaan RN.
pub const ALL_PERSISTED_ZUSTAND_KEYS: [&str; 18] = [
    KEY_SETTINGS_STORAGE,
    KEY_DOWNLOADS_STORE,
    KEY_PLAYER_FAVORITE_RECITERS,
    KEY_LOVED_TRACKS_STORE,
    KEY_PLAYER_RECENTLY_PLAYED,
    KEY_PLAYER_STORE,
    KEY_ADHKAR_SETTINGS,
    KEY_AMBIENT_STORE,
    KEY_ANALYTICS_CONSENT_STORE,
    KEY_DEV_SETTINGS_STORE,
    KEY_MUSHAF_PLAYER_STORE,
    KEY_MUSHAF_SETTINGS,
    KEY_PLAY_COUNT_STORAGE,
    KEY_RECITER_STORAGE,
    KEY_TAFSEER_STORE,
    KEY_THEME_STORAGE,
    KEY_FOLLOW_ALONG_STORE,
    KEY_REMINDERS_STORE,
];

// ── 14 Authoritative Raw / Legacy AsyncStorage Keys ──────────────────────────

/// 1. `components/mushaf/MushafSearchView.tsx` — JSON array of
///    `SearchHistoryItem` objects (max 10)
pub const KEY_MUSHAF_SEARCH_HISTORY: &str = "mushaf-search-history";
/// 2. `components/search/SearchView.tsx` — JSON `RecentSearchItem[]` (max 10)
pub const KEY_RECENT_SEARCHES: &str = "recentSearches";
/// 3. `services/adhkar/playback/sessionPersistence.ts` — JSON `SavedSession`
pub const KEY_ADHKAR_SESSION_V1: &str = "adhkar-session-v1";
/// 4. `services/catalogVersionPoll.ts` — stringified integer catalog version
pub const KEY_LAST_SEEN_CATALOG_VERSION: &str = "bayaan:lastSeenCatalogVersion";
/// 5. `services/reciterMergeMigration.ts` — comma-joined merge signature
pub const KEY_RECITER_MERGES_APPLIED: &str = "bayaan_reciter_merges_applied";
/// 6. `services/uploads/UploadsService.ts` — stringified epoch ms timestamp
pub const KEY_UPLOADS_LAST_ORPHAN_CHECK: &str = "uploads_last_orphan_check";
/// 7. `utils/reviewUtils.ts` — `'true'`
pub const KEY_HAS_RATED: &str = "@Bayaan:hasRated";
/// 8. `utils/versionUtils.ts` — semantic version string (e.g. `'2.2.1'`)
pub const KEY_LAST_SEEN_VERSION: &str = "@bayaan_last_seen_version";
/// 9. `store/favoriteRecitersStore.ts` — LEGACY pre-Zustand JSON `string[]` fallback
pub const KEY_LEGACY_FAVORITE_RECITERS: &str = "favoriteReciters";
/// 10. `store/favoriteRecitersStore.ts` — LEGACY pre-Zustand JSON `Record<reciterId, epochMs>` fallback
pub const KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS: &str = "favoriteRecitersTimestamps";
/// 11. `utils/trackPersistence.ts` — LEGACY JSON Track snapshot fallback
pub const KEY_LEGACY_LAST_TRACK: &str = "@bayaan/last_track";
/// 12. `utils/trackPersistence.ts` — LEGACY stringified position seconds fallback
pub const KEY_LEGACY_LAST_POSITION: &str = "@bayaan/last_position";
/// 13. `services/dataService.ts` — disposable reciter catalog cache (`migrate: false`)
pub const KEY_CACHE_RECITERS: &str = "bayaan_reciters";
/// 14. `services/dataService.ts` — disposable reciter servers cache (`migrate: false`)
pub const KEY_CACHE_RECITER_SERVERS: &str = "bayaan_reciter_servers";

/// Complete list of all 14 raw/legacy AsyncStorage keys in Bayaan RN v2.1.2-v2.3.x.
pub const ALL_RAW_ASYNC_STORAGE_KEYS: [&str; 14] = [
    KEY_MUSHAF_SEARCH_HISTORY,
    KEY_RECENT_SEARCHES,
    KEY_ADHKAR_SESSION_V1,
    KEY_LAST_SEEN_CATALOG_VERSION,
    KEY_RECITER_MERGES_APPLIED,
    KEY_UPLOADS_LAST_ORPHAN_CHECK,
    KEY_HAS_RATED,
    KEY_LAST_SEEN_VERSION,
    KEY_LEGACY_FAVORITE_RECITERS,
    KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS,
    KEY_LEGACY_LAST_TRACK,
    KEY_LEGACY_LAST_POSITION,
    KEY_CACHE_RECITERS,
    KEY_CACHE_RECITER_SERVERS,
];

/// Disposable API cache keys that MUST NOT be migrated or rewritten during reciter merges.
pub const SKIPPED_CACHE_ASYNC_STORAGE_KEYS: [&str; 2] =
    [KEY_CACHE_RECITERS, KEY_CACHE_RECITER_SERVERS];

/// Default bundled Ibn Kathir tafseer identifier used when `tafseer-store` `version < 3` has null.
pub const DEFAULT_BUNDLED_TAFSEER_ID: &str = "169";

/// Returns `true` if `key` is one of the 18 persisted Zustand store keys.
pub fn is_persisted_zustand_key(key: &str) -> bool {
    ALL_PERSISTED_ZUSTAND_KEYS.contains(&key)
}

/// Returns `true` if `key` is one of the 14 raw/legacy AsyncStorage keys.
pub fn is_raw_async_storage_key(key: &str) -> bool {
    ALL_RAW_ASYNC_STORAGE_KEYS.contains(&key)
}

/// Returns `true` if `key` is a disposable catalog cache key (`bayaan_reciters`, `bayaan_reciter_servers`).
pub fn is_skipped_cache_async_storage_key(key: &str) -> bool {
    SKIPPED_CACHE_ASYNC_STORAGE_KEYS.contains(&key)
}
