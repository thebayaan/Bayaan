//! Pure-Rust, zero-`unsafe`, fuzz-resilient React Native AsyncStorage readers & Zustand parsers
//! for both iOS (`RCTAsyncLocalStorage_V1`) and Android (`RKStorage` / `catalystLocalStorage`).
//!
//! ## Wire Formats
//! - **iOS (`@react-native-async-storage/async-storage` 2.2.0 `RNCAsyncStorage.mm`)**:
//!   - Primary directory: `<Library>/Application Support/com.bayaan.app/RCTAsyncLocalStorage_V1/`
//!   - Legacy fallback directories: `<Documents>/RCTAsyncLocalStorage_V1/`,
//!     `<Documents>/RNCAsyncLocalStorage_V1/`, `<Documents>/RCTAsyncLocalStorage/`
//!   - `manifest.json`: UTF-8 JSON object mapping `key -> string | null`.
//!   - Values with UTF-16 length `<= 1024` are stored inline as JSON strings in `manifest.json`.
//!   - Values with UTF-16 length `> 1024` are stored as `null` in `manifest.json` with the raw
//!     UTF-8 value written to `<storageDir>/<lowercase_md5(utf8(key))>` (32 lowercase hex chars).
//! - **Android (`ReactDatabaseSupplier` / `RKStorage`)**:
//!   - SQLite database at `<databasesDir>/RKStorage` opened strictly with
//!     `SQLITE_OPEN_READ_ONLY` + `PRAGMA query_only = ON`.
//!   - Reads `SELECT key, value FROM catalystLocalStorage` without mutating or creating files.
//!
//! ## Authoritative Store Keys (17 Persisted Zustand Stores + 14 Raw/Legacy Keys = 31 Keys)
//! Matches `user_migration_contract_reference.json` extracted from `origin/develop@e7495f2e`,
//! including all 5 previously misnamed/stale keys fixed for M10 & Android `IR-AND-001`.

#![forbid(unsafe_code)]
#![deny(clippy::unwrap_used, clippy::expect_used)]

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use bayaan_models::{BayaanError, BayaanResult};
use rusqlite::{Connection, OpenFlags, types::ValueRef};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::sqlite::open_legacy_read_only;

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

/// Complete list of all 17 persisted Zustand store keys in Bayaan RN v2.1.2-v2.3.x.
pub const ALL_PERSISTED_ZUSTAND_KEYS: [&str; 17] = [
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

/// Returns `true` if `key` is one of the 17 persisted Zustand store keys.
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

// ── Pure-Rust RFC 1321 MD5 (Zero External Dependencies) ──────────────────────

/// Computes the 16-byte RFC 1321 MD5 digest of `input`.
///
/// Used exclusively to resolve React Native iOS `RCTAsyncLocalStorage_V1` external overflow
/// filenames (`RCTMD5Hash(key)` in `RCTUtils.mm`), NOT for cryptographic security.
pub fn md5_digest(input: &[u8]) -> [u8; 16] {
    const SHIFT: [u32; 64] = [
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5, 9, 14, 20, 5,
        9, 14, 20, 5, 9, 14, 20, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 6, 10,
        15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
    ];

    const K: [u32; 64] = [
        0xd76a_a478,
        0xe8c7_b756,
        0x2420_70db,
        0xc1bd_ceee,
        0xf57c_0faf,
        0x4787_c62a,
        0xa830_4613,
        0xfd46_9501,
        0x6980_98d8,
        0x8b44_f7af,
        0xffff_5bb1,
        0x895c_d7be,
        0x6b90_1122,
        0xfd98_7193,
        0xa679_438e,
        0x49b4_0821,
        0xf61e_2562,
        0xc040_b340,
        0x265e_5a51,
        0xe9b6_c7aa,
        0xd62f_105d,
        0x0244_1453,
        0xd8a1_e681,
        0xe7d3_fbc8,
        0x21e1_cde6,
        0xc337_07d6,
        0xf4d5_0d87,
        0x455a_14ed,
        0xa9e3_e905,
        0xfcef_a3f8,
        0x676f_02d9,
        0x8d2a_4c8a,
        0xfffa_3942,
        0x8771_f681,
        0x6d9d_6122,
        0xfde5_380c,
        0xa4be_ea44,
        0x4bde_cfa9,
        0xf6bb_4b60,
        0xbebf_bc70,
        0x289b_7ec6,
        0xeaa1_27fa,
        0xd4ef_3085,
        0x0488_1d05,
        0xd9d4_d039,
        0xe6db_99e5,
        0x1fa2_7cf8,
        0xc4ac_5665,
        0xf429_2244,
        0x432a_ff97,
        0xab94_23a7,
        0xfc93_a039,
        0x655b_59c3,
        0x8f0c_cc92,
        0xffef_f47d,
        0x8584_5dd1,
        0x6fa8_7e4f,
        0xfe2c_e6e0,
        0xa301_4314,
        0x4e08_11a1,
        0xf753_7e82,
        0xbd3a_f235,
        0x2ad7_d2bb,
        0xeb86_d391,
    ];

    let mut a0: u32 = 0x6745_2301;
    let mut b0: u32 = 0xefcd_ab89;
    let mut c0: u32 = 0x98ba_dcfe;
    let mut d0: u32 = 0x1032_5476;

    let bit_len = (input.len() as u64).wrapping_mul(8);
    let mut msg = Vec::with_capacity(input.len() + 72);
    msg.extend_from_slice(input);
    msg.push(0x80);
    while (msg.len() % 64) != 56 {
        msg.push(0x00);
    }
    msg.extend_from_slice(&bit_len.to_le_bytes());

    for chunk in msg.as_chunks::<64>().0 {
        let mut m = [0u32; 16];
        for (word, bytes) in m.iter_mut().zip(chunk.as_chunks::<4>().0) {
            *word = u32::from_le_bytes(*bytes);
        }

        let mut a = a0;
        let mut b = b0;
        let mut c = c0;
        let mut d = d0;

        for i in 0..64 {
            let (f, g) = match i {
                0..=15 => ((b & c) | ((!b) & d), i),
                16..=31 => ((d & b) | ((!d) & c), (5 * i + 1) % 16),
                32..=47 => (b ^ c ^ d, (3 * i + 5) % 16),
                _ => (c ^ (b | (!d)), (7 * i) % 16),
            };
            let temp = d;
            d = c;
            c = b;
            let sum = a
                .wrapping_add(f)
                .wrapping_add(K[i])
                .wrapping_add(m[g])
                .rotate_left(SHIFT[i]);
            b = b.wrapping_add(sum);
            a = temp;
        }

        a0 = a0.wrapping_add(a);
        b0 = b0.wrapping_add(b);
        c0 = c0.wrapping_add(c);
        d0 = d0.wrapping_add(d);
    }

    let mut digest = [0u8; 16];
    digest[0..4].copy_from_slice(&a0.to_le_bytes());
    digest[4..8].copy_from_slice(&b0.to_le_bytes());
    digest[8..12].copy_from_slice(&c0.to_le_bytes());
    digest[12..16].copy_from_slice(&d0.to_le_bytes());
    digest
}

/// Returns the 32-character lowercase hexadecimal RFC 1321 MD5 hash of `input`.
pub fn md5_hex(input: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let digest = md5_digest(input);
    let mut out = String::with_capacity(32);
    for byte in digest {
        out.push(char::from(HEX[usize::from(byte >> 4)]));
        out.push(char::from(HEX[usize::from(byte & 0x0F)]));
    }
    out
}

/// Computes the companion overflow filename `<lowercase_md5(utf8(key))>` used by iOS
/// `RCTAsyncLocalStorage_V1` when `manifest.json[key]` is `null`.
pub fn ios_async_storage_overflow_filename(key: &str) -> String {
    md5_hex(key.as_bytes())
}

// ── iOS RCTAsyncLocalStorage_V1 Reader & Writer ──────────────────────────────

/// Detailed diagnostics from reading an iOS `RCTAsyncLocalStorage_V1` directory.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct IosAsyncStorageReadReport {
    /// Decoded key -> value entries (inline strings + resolved MD5 overflow files).
    pub entries: BTreeMap<String, String>,
    /// Number of entries read inline from `manifest.json`.
    pub inline_count: usize,
    /// Number of entries read from companion `<md5(key)>` overflow files.
    pub overflow_count: usize,
    /// Manifest keys mapped to `null` whose companion MD5 file was missing on disk.
    pub missing_overflow_keys: Vec<String>,
    /// Manifest keys mapped to `null` whose companion MD5 file contained invalid UTF-8.
    pub invalid_utf8_overflow_keys: Vec<String>,
    /// Manifest keys whose value was neither a JSON string nor `null`.
    pub skipped_non_string_keys: Vec<String>,
    /// Directory where `manifest.json` was found (if any).
    pub source_dir: Option<PathBuf>,
}

/// Reads an iOS `RCTAsyncLocalStorage_V1` directory in read-only mode.
///
/// - Returns an empty map if `dir` or `dir/manifest.json` does not exist or `manifest.json` is empty.
/// - Non-null JSON string values in `manifest.json` are returned directly (inline `<= 1024` UTF-16 units).
/// - JSON `null` values in `manifest.json` resolve companion file `<dir>/<lowercase_md5(utf8(key))>`.
/// - Missing or invalid-UTF-8 companion files are skipped safely without aborting other keys.
pub fn read_ios_async_storage(dir: &Path) -> BayaanResult<BTreeMap<String, String>> {
    Ok(read_ios_async_storage_detailed(dir)?.entries)
}

/// Reads an iOS `RCTAsyncLocalStorage_V1` directory and returns both entries and integrity diagnostics.
pub fn read_ios_async_storage_detailed(dir: &Path) -> BayaanResult<IosAsyncStorageReadReport> {
    let mut report = IosAsyncStorageReadReport::default();
    let manifest_path = dir.join(IOS_ASYNC_STORAGE_MANIFEST_FILENAME);
    if !manifest_path.is_file() {
        return Ok(report);
    }

    report.source_dir = Some(dir.to_path_buf());
    let manifest_raw =
        std::fs::read_to_string(&manifest_path).map_err(|e| BayaanError::IoError {
            message: format!(
                "failed to read iOS AsyncStorage manifest '{}': {e}",
                manifest_path.display()
            ),
        })?;

    if manifest_raw.trim().is_empty() {
        return Ok(report);
    }

    let manifest_val: Value =
        serde_json::from_str(&manifest_raw).map_err(|e| BayaanError::SerializationError {
            message: format!(
                "invalid JSON in iOS AsyncStorage manifest '{}': {e}",
                manifest_path.display()
            ),
        })?;

    let Some(obj) = manifest_val.as_object() else {
        return Err(BayaanError::SerializationError {
            message: format!(
                "iOS AsyncStorage manifest '{}' root must be a JSON object",
                manifest_path.display()
            ),
        });
    };

    for (key, value) in obj {
        match value {
            Value::String(inline) => {
                report.entries.insert(key.clone(), inline.clone());
                report.inline_count += 1;
            }
            Value::Null => {
                let overflow_path = dir.join(ios_async_storage_overflow_filename(key));
                if !overflow_path.is_file() {
                    report.missing_overflow_keys.push(key.clone());
                    continue;
                }
                let raw_bytes =
                    std::fs::read(&overflow_path).map_err(|e| BayaanError::IoError {
                        message: format!(
                            "failed to read iOS AsyncStorage overflow file '{}' for key '{key}': {e}",
                            overflow_path.display()
                        ),
                    })?;
                match String::from_utf8(raw_bytes) {
                    Ok(content) => {
                        report.entries.insert(key.clone(), content);
                        report.overflow_count += 1;
                    }
                    Err(_) => {
                        report.invalid_utf8_overflow_keys.push(key.clone());
                    }
                }
            }
            _ => {
                report.skipped_non_string_keys.push(key.clone());
            }
        }
    }

    Ok(report)
}

/// Reads iOS AsyncStorage from `primary_dir`, falling back in order to the first directory in
/// `fallback_dirs` that contains a `manifest.json` file.
pub fn read_ios_async_storage_with_fallbacks(
    primary_dir: &Path,
    fallback_dirs: &[&Path],
) -> BayaanResult<IosAsyncStorageReadReport> {
    if primary_dir
        .join(IOS_ASYNC_STORAGE_MANIFEST_FILENAME)
        .is_file()
    {
        return read_ios_async_storage_detailed(primary_dir);
    }
    for &fb in fallback_dirs {
        if fb.join(IOS_ASYNC_STORAGE_MANIFEST_FILENAME).is_file() {
            return read_ios_async_storage_detailed(fb);
        }
    }
    Ok(IosAsyncStorageReadReport::default())
}

/// Synthesizes an authentic iOS `RCTAsyncLocalStorage_V1` directory (`manifest.json` + MD5
/// overflow files using the exact UTF-16 `NSString.length > 1024` threshold) for tests/fixtures.
pub fn write_ios_async_storage(dir: &Path, entries: &BTreeMap<String, String>) -> BayaanResult<()> {
    std::fs::create_dir_all(dir).map_err(|e| BayaanError::IoError {
        message: format!(
            "failed to create iOS AsyncStorage directory '{}': {e}",
            dir.display()
        ),
    })?;

    let mut manifest = serde_json::Map::new();
    for (key, value) in entries {
        if value.encode_utf16().count() <= IOS_ASYNC_STORAGE_INLINE_THRESHOLD {
            manifest.insert(key.clone(), Value::String(value.clone()));
        } else {
            manifest.insert(key.clone(), Value::Null);
            let overflow_path = dir.join(ios_async_storage_overflow_filename(key));
            std::fs::write(&overflow_path, value.as_bytes()).map_err(|e| BayaanError::IoError {
                message: format!(
                    "failed to write iOS AsyncStorage overflow file '{}': {e}",
                    overflow_path.display()
                ),
            })?;
        }
    }

    let manifest_json = serde_json::to_string_pretty(&Value::Object(manifest)).map_err(|e| {
        BayaanError::SerializationError {
            message: format!("failed to serialize iOS AsyncStorage manifest: {e}"),
        }
    })?;
    let manifest_path = dir.join(IOS_ASYNC_STORAGE_MANIFEST_FILENAME);
    std::fs::write(&manifest_path, manifest_json.as_bytes()).map_err(|e| BayaanError::IoError {
        message: format!(
            "failed to write iOS AsyncStorage manifest '{}': {e}",
            manifest_path.display()
        ),
    })?;
    Ok(())
}

// ── Android RKStorage SQLite Reader & Writer ─────────────────────────────────

/// Reads an Android React Native `RKStorage` SQLite database (`catalystLocalStorage` table)
/// in strict `SQLITE_OPEN_READ_ONLY` mode with `PRAGMA query_only = ON`, recovering a private copy
/// when the old app was killed while writing.
///
/// - Never creates, mutates, or touches the source SQLite database file.
/// - Returns `Ok(BTreeMap::new())` if the database is valid SQLite without a `catalystLocalStorage`
///   table (fresh/empty DB).
/// - Returns `Err(BayaanError::IoError)` if `db_path` does not exist.
/// - Returns `Err(BayaanError::DatabaseError)` if `db_path` is corrupt/not a SQLite DB.
pub fn read_android_rk_storage(db_path: &Path) -> BayaanResult<BTreeMap<String, String>> {
    if !db_path.is_file() {
        return Err(BayaanError::IoError {
            message: format!(
                "Android RKStorage database file does not exist: {}",
                db_path.display()
            ),
        });
    }

    let conn = open_legacy_read_only(db_path)?;

    let table_present: i64 = conn
        .query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = ?1",
            [ANDROID_RK_STORAGE_TABLE],
            |row| row.get(0),
        )
        .map_err(map_sqlite_err)?;
    if table_present == 0 {
        return Ok(BTreeMap::new());
    }

    let mut stmt = conn
        .prepare("SELECT key, value FROM catalystLocalStorage")
        .map_err(map_sqlite_err)?;

    let mut out = BTreeMap::new();
    let mut rows = stmt.query([]).map_err(map_sqlite_err)?;
    while let Some(row) = rows.next().map_err(map_sqlite_err)? {
        let key_opt = match row.get_ref(0).map_err(map_sqlite_err)? {
            ValueRef::Text(bytes) => std::str::from_utf8(bytes).ok().map(str::to_owned),
            ValueRef::Blob(bytes) => std::str::from_utf8(bytes).ok().map(str::to_owned),
            ValueRef::Integer(i) => Some(i.to_string()),
            ValueRef::Real(f) => Some(f.to_string()),
            ValueRef::Null => None,
        };
        let Some(key) = key_opt else {
            continue;
        };

        let val_opt = match row.get_ref(1).map_err(map_sqlite_err)? {
            ValueRef::Text(bytes) => std::str::from_utf8(bytes).ok().map(str::to_owned),
            ValueRef::Blob(bytes) => std::str::from_utf8(bytes).ok().map(str::to_owned),
            ValueRef::Integer(i) => Some(i.to_string()),
            ValueRef::Real(f) => Some(f.to_string()),
            ValueRef::Null => None,
        };
        if let Some(val) = val_opt {
            out.insert(key, val);
        }
    }

    Ok(out)
}

/// Synthesizes an authentic Android `RKStorage` SQLite DB (`catalystLocalStorage`) for tests/fixtures.
pub fn write_android_rk_storage(
    db_path: &Path,
    entries: &BTreeMap<String, String>,
) -> BayaanResult<()> {
    if let Some(parent) = db_path.parent()
        && !parent.as_os_str().is_empty()
    {
        std::fs::create_dir_all(parent).map_err(|e| BayaanError::IoError {
            message: format!(
                "failed to create RKStorage parent dir '{}': {e}",
                parent.display()
            ),
        })?;
    }

    let flags = OpenFlags::SQLITE_OPEN_READ_WRITE
        | OpenFlags::SQLITE_OPEN_CREATE
        | OpenFlags::SQLITE_OPEN_NO_MUTEX;
    let mut conn =
        Connection::open_with_flags(db_path, flags).map_err(|e| BayaanError::DatabaseError {
            message: format!(
                "failed to open Android RKStorage '{}' for writing: {e}",
                db_path.display()
            ),
        })?;

    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS catalystLocalStorage (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
         );",
    )
    .map_err(map_sqlite_err)?;

    let tx = conn.transaction().map_err(map_sqlite_err)?;
    {
        let mut stmt = tx
            .prepare("INSERT OR REPLACE INTO catalystLocalStorage (key, value) VALUES (?1, ?2)")
            .map_err(map_sqlite_err)?;
        for (key, value) in entries {
            stmt.execute((key, value)).map_err(map_sqlite_err)?;
        }
    }
    tx.commit().map_err(map_sqlite_err)?;
    Ok(())
}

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

/// Complete structured parse of all 17 persisted Zustand stores + all 14 raw AsyncStorage keys.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct ParsedAsyncStorage {
    // ── Raw categorized maps ──
    pub zustand_envelopes: BTreeMap<String, ZustandEnvelope>,
    pub raw_keys: BTreeMap<String, String>,
    pub unknown_keys: BTreeMap<String, String>,
    pub malformed_keys: BTreeMap<String, String>,
    pub skipped_cache_keys_present: Vec<String>,

    // ── All 17 persisted Zustand stores ──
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

/// Convenience helper: reads an iOS `RCTAsyncLocalStorage_V1` directory and parses all 31 keys.
pub fn read_and_parse_ios_async_storage(dir: &Path) -> BayaanResult<ParsedAsyncStorage> {
    let raw = read_ios_async_storage(dir)?;
    Ok(parse_async_storage_map(&raw))
}

/// Convenience helper: reads an Android `RKStorage` SQLite DB read-only and parses all 31 keys.
pub fn read_and_parse_android_rk_storage(db_path: &Path) -> BayaanResult<ParsedAsyncStorage> {
    let raw = read_android_rk_storage(db_path)?;
    Ok(parse_async_storage_map(&raw))
}

// ── Individual Store & Raw Key Parsers ───────────────────────────────────────

fn parse_settings_storage(state: &Value) -> SettingsStorageData {
    let mut reciter_preferences = BTreeMap::new();
    if let Some(prefs) = state.get("reciterPreferences").and_then(Value::as_object) {
        for (reciter_id, rewayat_val) in prefs {
            if let Some(rewayat_id) = rewayat_val.as_str() {
                reciter_preferences.insert(reciter_id.clone(), rewayat_id.to_owned());
            }
        }
    }
    SettingsStorageData {
        ask_every_time: state.get("askEveryTime").and_then(Value::as_bool),
        default_reciter_selection: state
            .get("defaultReciterSelection")
            .and_then(Value::as_str)
            .map(str::to_owned),
        reciter_preferences,
        browse_view_mode: state
            .get("browseViewMode")
            .and_then(Value::as_str)
            .map(str::to_owned),
        browse_sort_option: state
            .get("browseSortOption")
            .and_then(Value::as_str)
            .map(str::to_owned),
        reciter_profile_view_mode: state
            .get("reciterProfileViewMode")
            .and_then(Value::as_str)
            .map(str::to_owned),
        reciter_profile_sort_option: state
            .get("reciterProfileSortOption")
            .and_then(Value::as_str)
            .map(str::to_owned),
        reciters_view_open_count: state.get("recitersViewOpenCount").and_then(Value::as_u64),
        raw_state: state.clone(),
    }
}

fn parse_downloads_store(state: &Value) -> DownloadsStoreData {
    let mut out = DownloadsStoreData::default();

    if let Some(downloads) = state.get("downloads").and_then(Value::as_array) {
        for item in downloads {
            let Some(reciter_id) = item
                .get("reciterId")
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
            else {
                out.skipped_invalid_entries += 1;
                continue;
            };
            let Some(surah_id) = item.get("surahId").and_then(parse_surah_id) else {
                out.skipped_invalid_entries += 1;
                continue;
            };
            let rewayat_id = item
                .get("rewayatId")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            let raw_file_path = item
                .get("filePath")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            let file_name = extract_download_filename(&raw_file_path);
            let file_size = item.get("fileSize").and_then(Value::as_u64).unwrap_or(0);
            let download_date_ms = item
                .get("downloadDate")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(0);
            let status = item
                .get("status")
                .and_then(Value::as_str)
                .unwrap_or("completed")
                .to_owned();

            out.downloads.push(LegacyDownloadedSurah {
                reciter_id: reciter_id.to_owned(),
                surah_id,
                rewayat_id,
                raw_file_path,
                file_name,
                file_size,
                download_date_ms,
                status,
            });
        }
    }

    if let Some(playlists) = state.get("playlists").and_then(Value::as_array) {
        for pl in playlists {
            let Some(id) = pl
                .get("id")
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
            else {
                out.skipped_invalid_entries += 1;
                continue;
            };
            let name = pl
                .get("name")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            let created_at_ms = pl
                .get("createdAt")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(0);
            let track_ids = pl
                .get("trackIds")
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter_map(Value::as_str)
                        .map(str::to_owned)
                        .collect()
                })
                .unwrap_or_default();
            out.playlists.push(LegacyDownloadPlaylist {
                id: id.to_owned(),
                name,
                created_at_ms,
                track_ids,
            });
        }
    }

    out
}

fn parse_favorite_reciters_store(state: &Value) -> FavoriteRecitersStoreData {
    let mut out = FavoriteRecitersStoreData::default();
    if let Some(ids) = state.get("favoriteReciterIds").and_then(Value::as_array) {
        for v in ids {
            if let Some(id) = v.as_str()
                && !id.trim().is_empty()
            {
                out.favorite_reciter_ids.push(id.to_owned());
            }
        }
    }
    if let Some(map) = state.get("favoriteReciters").and_then(Value::as_object) {
        for (id, reciter_val) in map {
            if id.trim().is_empty() {
                continue;
            }
            if let Some(ts) = reciter_val
                .get("favoritedAt")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
            {
                out.favorited_at_ms.insert(id.clone(), ts);
            }
            out.favorite_reciters
                .insert(id.clone(), reciter_val.clone());
        }
    }
    out
}

fn parse_loved_tracks_store(state: &Value) -> LovedTracksStoreData {
    let mut out = LovedTracksStoreData {
        last_synced_ms: state
            .get("lastSynced")
            .and_then(Value::as_i64)
            .map(normalize_timestamp_ms),
        ..Default::default()
    };

    if let Some(tracks) = state.get("tracks").and_then(Value::as_array) {
        for t in tracks {
            let Some(surah_id) = t.get("surahId").and_then(parse_surah_id) else {
                out.skipped_invalid_entries += 1;
                continue;
            };
            let reciter_id = t
                .get("reciterId")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            let rewayat_id = t
                .get("rewayatId")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            let timestamp_ms = t
                .get("timestamp")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(0);
            let user_recitation_id = t
                .get("userRecitationId")
                .and_then(Value::as_str)
                .map(str::to_owned);

            out.tracks.push(LegacyLovedTrack {
                reciter_id,
                surah_id,
                rewayat_id,
                timestamp_ms,
                user_recitation_id,
            });
        }
    }

    out
}

fn parse_recently_played_store(state: &Value) -> RecentlyPlayedStoreData {
    let mut out = RecentlyPlayedStoreData {
        dismissed_key: state
            .get("dismissedKey")
            .and_then(Value::as_str)
            .map(str::to_owned),
        ..Default::default()
    };

    if let Some(tracks) = state.get("recentTracks").and_then(Value::as_array) {
        for t in tracks {
            let Some(reciter_id) = t
                .get("reciter")
                .and_then(|r| r.get("id"))
                .and_then(Value::as_str)
                .or_else(|| t.get("reciterId").and_then(Value::as_str))
            else {
                out.skipped_invalid_entries += 1;
                continue;
            };

            let surah_id = t
                .get("surah")
                .and_then(|s| s.get("id"))
                .and_then(parse_surah_id)
                .or_else(|| t.get("surahId").and_then(parse_surah_id));

            let is_user_upload = t
                .get("isUserUpload")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            if surah_id.is_none() && !is_user_upload {
                out.skipped_invalid_entries += 1;
                continue;
            }

            let rewayat_id = t
                .get("rewayatId")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            let progress = t
                .get("progress")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite())
                .unwrap_or(0.0);
            let duration_sec = t
                .get("duration")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite())
                .unwrap_or(0.0);
            let timestamp_ms = t
                .get("timestamp")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(0);

            out.recent_tracks.push(LegacyRecentlyPlayedTrack {
                reciter_id: reciter_id.to_owned(),
                surah_id,
                rewayat_id,
                progress,
                duration_sec,
                timestamp_ms,
                is_user_upload,
                user_recitation_id: t
                    .get("userRecitationId")
                    .and_then(Value::as_str)
                    .map(str::to_owned),
                upload_title: t
                    .get("uploadTitle")
                    .and_then(Value::as_str)
                    .map(str::to_owned),
                upload_artist: t
                    .get("uploadArtist")
                    .and_then(Value::as_str)
                    .map(str::to_owned),
            });
        }
    }

    out
}

fn parse_player_store(state: &Value) -> PlayerStoreData {
    PlayerStoreData {
        settings: state.get("settings").cloned(),
        queue: state.get("queue").cloned(),
        playback: state.get("playback").cloned(),
        raw_state: state.clone(),
    }
}

fn parse_adhkar_settings(env: &ZustandEnvelope) -> AdhkarSettingsData {
    const AID_KEYS: [&str; 2] = ["showTranslation", "showTransliteration"];
    let state = &env.state;
    let reading_aids_by_language = extract_reading_aids_by_language(state, &AID_KEYS);

    AdhkarSettingsData {
        version: env.version,
        reading_aids_by_language,
        arabic_font_size: state.get("arabicFontSize").and_then(Value::as_f64),
        translation_font_size: state.get("translationFontSize").and_then(Value::as_f64),
        transliteration_font_size: state.get("transliterationFontSize").and_then(Value::as_f64),
        raw_state: state.clone(),
    }
}

fn parse_ambient_store(state: &Value) -> AmbientStoreData {
    AmbientStoreData {
        current_sound: state
            .get("currentSound")
            .and_then(Value::as_str)
            .map(str::to_owned),
        volume: state
            .get("volume")
            .and_then(Value::as_f64)
            .filter(|v| v.is_finite()),
    }
}

fn parse_analytics_consent_store(state: &Value) -> AnalyticsConsentData {
    AnalyticsConsentData {
        analytics_enabled: state.get("analyticsEnabled").and_then(Value::as_bool),
    }
}

fn parse_dev_settings_store(state: &Value) -> DevSettingsData {
    DevSettingsData {
        show_floating_dev_menu: state.get("showFloatingDevMenu").and_then(Value::as_bool),
        force_network_banner: state.get("forceNetworkBanner").and_then(Value::as_bool),
        random_card_variant_index: state.get("randomCardVariantIndex").and_then(Value::as_i64),
    }
}

/// `migrateSavedRepeatCounts` (`store/mushafPlayerStore.ts`): the `(verse, range)` repeat choice
/// held by a v0 store. "Range: loop" with each verse once or looping is what a verse's one-off
/// Repeat left behind, so it starts over at once / once, as does anything that is not a count.
pub(crate) fn saved_repeat_counts_from_v0(state: &Value) -> (u64, u64) {
    let count = |key: &str| state.get(key).and_then(Value::as_u64);
    match (count("verseRepeatCount"), count("rangeRepeatCount")) {
        (Some(verse), Some(range)) if !(range == 0 && verse <= 1) => (verse, range),
        _ => (1, 1),
    }
}

fn parse_mushaf_player_store(env: &ZustandEnvelope) -> MushafPlayerStoreData {
    let state = &env.state;
    let saved = |key: &str| state.get(key).and_then(Value::as_u64);
    let (saved_verse_repeat_count, saved_range_repeat_count) = if env.version == Some(0) {
        let (verse, range) = saved_repeat_counts_from_v0(state);
        (Some(verse), Some(range))
    } else {
        (
            saved("savedVerseRepeatCount"),
            saved("savedRangeRepeatCount"),
        )
    };

    MushafPlayerStoreData {
        version: env.version,
        rewayat_id: state
            .get("rewayatId")
            .and_then(Value::as_str)
            .map(str::to_owned),
        reciter_name: state
            .get("reciterName")
            .and_then(Value::as_str)
            .map(str::to_owned),
        rate: state
            .get("rate")
            .and_then(Value::as_f64)
            .filter(|v| v.is_finite()),
        saved_verse_repeat_count,
        saved_range_repeat_count,
    }
}

fn parse_mushaf_settings(env: &ZustandEnvelope) -> MushafSettingsData {
    const AID_KEYS: [&str; 4] = [
        "showTranslation",
        "showTransliteration",
        "wbwShowTranslation",
        "wbwShowTransliteration",
    ];
    let state = &env.state;
    let reading_aids_by_language = extract_reading_aids_by_language(state, &AID_KEYS);

    let view_mode = state.get("viewMode").and_then(Value::as_str).map(|s| {
        if s == "reading" {
            "list".to_owned()
        } else {
            s.to_owned()
        }
    });

    let mut recent_pages = Vec::new();
    if let Some(arr) = state.get("recentPages").and_then(Value::as_array) {
        for item in arr {
            if let Some(page_u64) = item.get("page").and_then(Value::as_u64)
                && (1..=610).contains(&page_u64)
            {
                let timestamp_ms = item
                    .get("timestamp")
                    .and_then(Value::as_i64)
                    .map(normalize_timestamp_ms);
                recent_pages.push(LegacyRecentPage {
                    page: page_u64 as u16,
                    timestamp_ms,
                });
            }
        }
    }

    MushafSettingsData {
        version: env.version,
        reading_aids_by_language,
        arabic_font_family: state
            .get("arabicFontFamily")
            .and_then(Value::as_str)
            .map(str::to_owned),
        uthmani_font: state
            .get("uthmaniFont")
            .and_then(Value::as_str)
            .map(str::to_owned),
        mushaf_renderer: state
            .get("mushafRenderer")
            .and_then(Value::as_str)
            .map(str::to_owned),
        view_mode,
        scroll_direction: state
            .get("scrollDirection")
            .and_then(Value::as_str)
            .map(str::to_owned),
        page_layout: state
            .get("pageLayout")
            .and_then(Value::as_str)
            .map(str::to_owned),
        arabic_font_size: state.get("arabicFontSize").and_then(Value::as_f64),
        translation_font_size: state.get("translationFontSize").and_then(Value::as_f64),
        transliteration_font_size: state.get("transliterationFontSize").and_then(Value::as_f64),
        arabic_text_weight: state
            .get("arabicTextWeight")
            .and_then(Value::as_str)
            .map(str::to_owned),
        show_tajweed: state.get("showTajweed").and_then(Value::as_bool),
        show_themes: state.get("showThemes").and_then(Value::as_bool),
        show_wbw: state.get("showWBW").and_then(Value::as_bool),
        show_allah_name_highlight: state.get("showAllahNameHighlight").and_then(Value::as_bool),
        allah_name_highlight_color: state
            .get("allahNameHighlightColor")
            .and_then(Value::as_str)
            .map(str::to_owned),
        show_community_reflections: state
            .get("showCommunityReflections")
            .and_then(Value::as_bool),
        selected_translation_id: state
            .get("selectedTranslationId")
            .and_then(Value::as_str)
            .map(str::to_owned),
        light_theme_id: state
            .get("lightThemeId")
            .and_then(Value::as_str)
            .map(str::to_owned),
        dark_theme_id: state
            .get("darkThemeId")
            .and_then(Value::as_str)
            .map(str::to_owned),
        rewayah: state
            .get("rewayah")
            .and_then(Value::as_str)
            .map(str::to_owned),
        show_rewayah_diffs: state.get("showRewayahDiffs").and_then(Value::as_bool),
        recitation_hide_text: state.get("recitationHideText").and_then(Value::as_bool),
        recent_pages,
        raw_state: state.clone(),
    }
}

fn parse_play_count_store(state: &Value) -> PlayCountStoreData {
    let mut out = PlayCountStoreData::default();
    if let Some(arr) = state.get("playCounts").and_then(Value::as_array) {
        for item in arr {
            let Some(surah_id) = item.get("surahId").and_then(parse_surah_id) else {
                out.skipped_invalid_entries += 1;
                continue;
            };
            let count = item.get("count").and_then(Value::as_u64).unwrap_or(0);
            let last_played_ms = item
                .get("lastPlayed")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(0);
            out.play_counts.push(LegacyPlayCount {
                surah_id,
                count,
                last_played_ms,
            });
        }
    }
    out
}

fn parse_reciter_storage(env: &ZustandEnvelope) -> ReciterStorageData {
    let state = &env.state;
    // v1 stores `defaultReciterId`, v0 stored `defaultReciter: { id: "..." }`.
    let default_reciter_id = state
        .get("defaultReciterId")
        .and_then(Value::as_str)
        .filter(|s| !s.trim().is_empty())
        .or_else(|| {
            state
                .get("defaultReciter")
                .and_then(|r| r.get("id"))
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
        })
        .map(str::to_owned);

    ReciterStorageData {
        version: env.version,
        default_reciter_id,
    }
}

fn parse_tafseer_store(env: &ZustandEnvelope) -> TafseerStoreData {
    let saved = env
        .state
        .get("selectedTafseerId")
        .and_then(Value::as_str)
        .filter(|s| !s.trim().is_empty())
        .map(str::to_owned);

    // Matches `store/tafseerStore.ts:117-123`: version < 3 backfills null/empty to Ibn Kathir '169'.
    let selected_tafseer_id = match (saved, env.version) {
        (Some(id), _) => Some(id),
        (None, Some(v)) if v < 3 => Some(DEFAULT_BUNDLED_TAFSEER_ID.to_owned()),
        (None, _) => None,
    };

    TafseerStoreData {
        version: env.version,
        selected_tafseer_id,
    }
}

fn parse_theme_storage(state: &Value) -> ThemeStorageData {
    ThemeStorageData {
        theme_mode: state
            .get("themeMode")
            .and_then(Value::as_str)
            .map(str::to_owned),
        primary_color: state
            .get("primaryColor")
            .and_then(Value::as_str)
            .map(str::to_owned),
    }
}

fn parse_follow_along_store(state: &Value) -> FollowAlongStoreData {
    FollowAlongStoreData {
        follow_along_enabled: state.get("followAlongEnabled").and_then(Value::as_bool),
    }
}

fn parse_raw_key(key: &str, val: &str, out: &mut ParsedAsyncStorage) {
    match key {
        KEY_MUSHAF_SEARCH_HISTORY => match serde_json::from_str::<Vec<Value>>(val) {
            Ok(items) => out.mushaf_search_history = Some(items),
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid JSON array: {e}"));
            }
        },
        KEY_RECENT_SEARCHES => match serde_json::from_str::<Value>(val) {
            Ok(Value::Array(arr)) => {
                // `SearchView.tsx` clears legacy `string[]` entries and retains object entries.
                let valid_items: Vec<Value> =
                    arr.into_iter().filter(|item| item.is_object()).collect();
                out.recent_searches = Some(valid_items);
            }
            Ok(_) => {
                out.malformed_keys.insert(
                    key.to_owned(),
                    "recentSearches must be a JSON array".to_owned(),
                );
            }
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid JSON: {e}"));
            }
        },
        KEY_ADHKAR_SESSION_V1 => match serde_json::from_str::<Value>(val) {
            Ok(parsed) => {
                if let Some(session) = parse_adhkar_session(&parsed) {
                    out.adhkar_session_v1 = Some(session);
                } else {
                    out.malformed_keys.insert(
                        key.to_owned(),
                        "adhkar-session-v1 missing required fields".to_owned(),
                    );
                }
            }
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid JSON: {e}"));
            }
        },
        KEY_LAST_SEEN_CATALOG_VERSION => match val.trim().parse::<i64>() {
            Ok(v) => out.last_seen_catalog_version = Some(v),
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid integer: {e}"));
            }
        },
        KEY_RECITER_MERGES_APPLIED => {
            out.reciter_merges_applied = Some(val.to_owned());
        }
        KEY_UPLOADS_LAST_ORPHAN_CHECK => match val.trim().parse::<i64>() {
            Ok(ts) => out.uploads_last_orphan_check_ms = Some(normalize_timestamp_ms(ts)),
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid epoch timestamp: {e}"));
            }
        },
        KEY_HAS_RATED => {
            let trimmed = val.trim();
            if trimmed.eq_ignore_ascii_case("true") {
                out.has_rated = Some(true);
            } else if trimmed.eq_ignore_ascii_case("false") {
                out.has_rated = Some(false);
            } else {
                out.malformed_keys.insert(
                    key.to_owned(),
                    format!("unexpected boolean string '{trimmed}'"),
                );
            }
        }
        KEY_LAST_SEEN_VERSION => {
            let trimmed = val.trim();
            if !trimmed.is_empty() {
                out.last_seen_version = Some(trimmed.to_owned());
            }
        }
        KEY_LEGACY_FAVORITE_RECITERS => match serde_json::from_str::<Value>(val) {
            Ok(Value::Array(arr)) => {
                let ids = arr
                    .iter()
                    .filter_map(|item| {
                        item.as_str()
                            .or_else(|| item.get("id").and_then(Value::as_str))
                            .filter(|s| !s.trim().is_empty())
                            .map(str::to_owned)
                    })
                    .collect();
                out.legacy_favorite_reciters = Some(ids);
            }
            Ok(_) => {
                out.malformed_keys.insert(
                    key.to_owned(),
                    "favoriteReciters must be a JSON array".to_owned(),
                );
            }
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid JSON: {e}"));
            }
        },
        KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS => {
            match serde_json::from_str::<BTreeMap<String, i64>>(val) {
                Ok(map) => {
                    let normalized = map
                        .into_iter()
                        .map(|(k, ts)| (k, normalize_timestamp_ms(ts)))
                        .collect();
                    out.legacy_favorite_reciters_timestamps = Some(normalized);
                }
                Err(e) => {
                    out.malformed_keys
                        .insert(key.to_owned(), format!("invalid timestamp map: {e}"));
                }
            }
        }
        KEY_LEGACY_LAST_TRACK => match serde_json::from_str::<Value>(val) {
            Ok(track) if track.is_object() => out.legacy_last_track = Some(track),
            Ok(_) => {
                out.malformed_keys.insert(
                    key.to_owned(),
                    "@bayaan/last_track must be a JSON object".to_owned(),
                );
            }
            Err(e) => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid JSON: {e}"));
            }
        },
        KEY_LEGACY_LAST_POSITION => match val.trim().parse::<f64>() {
            Ok(pos) if pos.is_finite() && pos >= 0.0 => {
                out.legacy_last_position_sec = Some(pos);
            }
            _ => {
                out.malformed_keys
                    .insert(key.to_owned(), format!("invalid position float '{val}'"));
            }
        },
        _ => {}
    }
}

fn parse_adhkar_session(v: &Value) -> Option<LegacyAdhkarSession> {
    let list_id = v.get("listId")?.as_str()?.to_owned();
    let list_title = v.get("listTitle")?.as_str()?.to_owned();
    let mode = v.get("mode")?.as_str()?;
    if mode != "single" && mode != "all" {
        return None;
    }
    let loop_enabled = v.get("loop")?.as_bool()?;
    let dhikr_id = v.get("dhikrId")?.as_str()?.to_owned();
    let position_sec = v.get("positionSec")?.as_f64().filter(|x| x.is_finite())?;
    let duration_sec = match v.get("durationSec") {
        None | Some(Value::Null) => None,
        Some(val) => Some(val.as_f64().filter(|x| x.is_finite())?),
    };
    let last_active_at_ms = v
        .get("lastActiveAt")?
        .as_i64()
        .map(normalize_timestamp_ms)?;

    Some(LegacyAdhkarSession {
        list_id,
        list_title,
        mode: mode.to_owned(),
        loop_enabled,
        dhikr_id,
        position_sec,
        duration_sec,
        last_active_at_ms,
    })
}

/// Extracts `readingAidsByLanguage` from modern stores OR migrates legacy top-level reading-aid
/// booleans into `"en"` (matching `store/readingAidsByLanguage.ts:moveSingleValuesToEnglish`).
fn extract_reading_aids_by_language(
    state: &Value,
    aid_keys: &[&str],
) -> BTreeMap<String, BTreeMap<String, bool>> {
    let mut by_lang: BTreeMap<String, BTreeMap<String, bool>> = BTreeMap::new();

    if let Some(langs_obj) = state
        .get("readingAidsByLanguage")
        .and_then(Value::as_object)
    {
        for (lang, saved_val) in langs_obj {
            if let Some(saved_obj) = saved_val.as_object() {
                let mut picked = BTreeMap::new();
                for &k in aid_keys {
                    if let Some(b) = saved_obj.get(k).and_then(Value::as_bool) {
                        picked.insert(k.to_owned(), b);
                    }
                }
                if !picked.is_empty() {
                    by_lang.insert(lang.clone(), picked);
                }
            }
        }
    }

    if by_lang.is_empty() {
        let mut english = BTreeMap::new();
        for &k in aid_keys {
            if let Some(b) = state.get(k).and_then(Value::as_bool) {
                english.insert(k.to_owned(), b);
            }
        }
        if !english.is_empty() {
            by_lang.insert("en".to_owned(), english);
        }
    }

    by_lang
}

fn parse_surah_id(val: &Value) -> Option<u16> {
    let n = val
        .as_u64()
        .or_else(|| val.as_str().and_then(|s| s.trim().parse::<u64>().ok()))?;
    if (1..=114).contains(&n) {
        Some(n as u16)
    } else {
        None
    }
}

fn normalize_timestamp_ms(raw: i64) -> i64 {
    if raw <= 0 {
        0
    } else if raw < 10_000_000_000 {
        raw.saturating_mul(1000)
    } else {
        raw
    }
}

fn seconds_or_ms_to_ms(raw: f64) -> i64 {
    if !raw.is_finite() || raw <= 0.0 {
        return 0;
    }
    if raw < 86_400.0 {
        (raw * 1000.0).round() as i64
    } else {
        raw.round() as i64
    }
}

fn map_sqlite_err(err: rusqlite::Error) -> BayaanError {
    BayaanError::DatabaseError {
        message: err.to_string(),
    }
}
