//! Exhaustive unit & fixture tests for M10 pure-Rust MMKVCore 2.4.0 Meta v4
//! and iOS `RCTAsyncLocalStorage_V1` / Android `RKStorage` readers.

mod async_storage;
mod key_fixture;
mod mmkv;
mod saved_keys;

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_db::async_storage::{
    ALL_PERSISTED_ZUSTAND_KEYS, ALL_RAW_ASYNC_STORAGE_KEYS, DEFAULT_BUNDLED_TAFSEER_ID,
    IOS_ASYNC_STORAGE_INLINE_THRESHOLD, IOS_ASYNC_STORAGE_LEGACY_FALLBACK_SUBPATHS,
    IOS_ASYNC_STORAGE_PRIMARY_SUBPATH, KEY_ADHKAR_SESSION_V1, KEY_ADHKAR_SETTINGS,
    KEY_AMBIENT_STORE, KEY_ANALYTICS_CONSENT_STORE, KEY_CACHE_RECITER_SERVERS, KEY_CACHE_RECITERS,
    KEY_DEV_SETTINGS_STORE, KEY_DOWNLOADS_STORE, KEY_FOLLOW_ALONG_STORE, KEY_HAS_RATED,
    KEY_LAST_SEEN_CATALOG_VERSION, KEY_LAST_SEEN_VERSION, KEY_LEGACY_FAVORITE_RECITERS,
    KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS, KEY_LEGACY_LAST_POSITION, KEY_LEGACY_LAST_TRACK,
    KEY_LOVED_TRACKS_STORE, KEY_MUSHAF_PLAYER_STORE, KEY_MUSHAF_SEARCH_HISTORY,
    KEY_MUSHAF_SETTINGS, KEY_PLAY_COUNT_STORAGE, KEY_PLAYER_FAVORITE_RECITERS,
    KEY_PLAYER_RECENTLY_PLAYED, KEY_PLAYER_STORE, KEY_RECENT_SEARCHES, KEY_RECITER_MERGES_APPLIED,
    KEY_RECITER_STORAGE, KEY_REMINDERS_STORE, KEY_SETTINGS_STORAGE, KEY_TAFSEER_STORE,
    KEY_THEME_STORAGE, KEY_UPLOADS_LAST_ORPHAN_CHECK, LegacyRecentlyPlayedTrack,
    RemindersStoreData, extract_download_filename, ios_async_storage_overflow_filename, md5_hex,
    parse_async_storage_map, parse_zustand_envelope, read_and_parse_android_rk_storage,
    read_and_parse_ios_async_storage, read_android_rk_storage, read_ios_async_storage,
    read_ios_async_storage_detailed, read_ios_async_storage_with_fallbacks,
    write_android_rk_storage, write_ios_async_storage,
};
use bayaan_db::mmkv_v4::{
    self, MMKV_ALL_STORE_IDS, MMKV_FLAG_ENABLE_KEY_EXPIRE, MMKV_META_INFO_SIZE,
    MMKV_META_VERSION_DEFAULT, MMKV_META_VERSION_FLAG, MMKV_META_VERSION_RANDOM_IV,
    MMKV_META_VERSION_SEQUENCE, MMKV_MIGRATABLE_STORE_IDS, MMKV_SKIPPED_CACHE_STORE_IDS,
    MMKV_STORE_ANALYTICS, MMKV_STORE_ANALYTICS_AGGREGATION, MMKV_STORE_I18N,
    MMKV_STORE_MUSHAF_LAYOUTS, MMKV_STORE_MUSHAF_LINE_FITS, MMKV_STORE_MUSHAF_SESSION,
    MMKV_STORE_TABLET_SIDEBAR, MMKV_STORE_TIMING_SET_REWAYAH, MmkvSourceOrigin, MmkvV4Builder,
    decode_mmkv_bool, decode_mmkv_bytes, decode_mmkv_f64, decode_mmkv_string,
    is_skipped_mmkv_cache_store, parse_mmkv_bytes, parse_mmkv_meta_info,
    read_all_migratable_mmkv_stores, read_mmkv_store_dir, read_mmkv_store_file,
};
use bayaan_models::BayaanError;
use key_fixture::build_full_32_key_fixture;
use serde_json::json;

struct TempDirGuard {
    path: PathBuf,
}

impl TempDirGuard {
    fn new(label: &str) -> Self {
        static COUNTER: AtomicU64 = AtomicU64::new(0);
        let id = COUNTER.fetch_add(1, Ordering::Relaxed);
        let path =
            std::env::temp_dir().join(format!("bayaan_m10_{label}_{}_{}", std::process::id(), id));
        let _ = std::fs::remove_dir_all(&path);
        std::fs::create_dir_all(&path).expect("create temp test dir");
        Self { path }
    }

    fn path(&self) -> &std::path::Path {
        &self.path
    }
}

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.path);
    }
}
