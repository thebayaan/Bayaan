//! Legacy SQLite classification, platform sandbox paths, legacy-data detection and the
//! read-only loading of a [`RnV2MigrationBundle`] from them.

use super::*;

// ── Classification, Discovery & Platform Path Structs ───────────────────────

/// Classification of a legacy SQLite filename found in `Documents/SQLite/` or Android `databases/`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum LegacySqliteDbClass {
    UserMigratable,
    BundledReadOnly,
    RetiredLegacy,
    Unknown,
}

/// Classifies a SQLite filename against the M10 contract (`USER_MIGRATABLE_SQLITE_DBS` vs
/// `bundled_and_retired_sqlite_dbs_do_not_migrate`).
pub fn classify_legacy_sqlite_db(filename: &str) -> LegacySqliteDbClass {
    let base = extract_basename(filename);
    if USER_MIGRATABLE_SQLITE_DBS.contains(&base) {
        return LegacySqliteDbClass::UserMigratable;
    }
    if BUNDLED_READONLY_SQLITE_EXACT.contains(&base)
        || ((base.starts_with("dk_words.")
            || base.starts_with("dk_words_")
            || base.starts_with("dk_readings."))
            && base.ends_with(".db"))
    {
        return LegacySqliteDbClass::BundledReadOnly;
    }
    if RETIRED_LEGACY_SQLITE_EXACT.contains(&base)
        || (base.starts_with("dk_layout") && base.ends_with(".db"))
    {
        return LegacySqliteDbClass::RetiredLegacy;
    }
    LegacySqliteDbClass::Unknown
}

/// Result of non-destructively discovering migratable legacy SQLite files in a directory.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DiscoveredSqliteDbs {
    pub verse_annotations_db: Option<PathBuf>,
    pub playlists_db: Option<PathBuf>,
    pub adhkar_db: Option<PathBuf>,
    pub uploads_db: Option<PathBuf>,
    pub recitation_log_db: Option<PathBuf>,
    pub timestamps_v5_db: Option<PathBuf>,
    pub tafaseer_db: Option<PathBuf>,
    pub translations_db: Option<PathBuf>,
    pub skipped_bundled_or_retired: Vec<String>,
}

/// Scans `sqlite_dir` and returns only the 8 user/app migratable SQLite databases,
/// explicitly skipping bundled read-only DBs and retired DBs (`timestamps_v3.db`,
/// `timestamps_v4.db`, `dk_layout*.db`, `irab-v1.db`).
pub fn discover_legacy_sqlite_dbs(sqlite_dir: &Path) -> DiscoveredSqliteDbs {
    let mut out = DiscoveredSqliteDbs::default();
    let existing = |name: &str| -> Option<PathBuf> {
        let p = sqlite_dir.join(name);
        p.is_file().then_some(p)
    };
    out.verse_annotations_db = existing("verse-annotations.db");
    out.playlists_db = existing("playlists.db");
    out.adhkar_db = existing("adhkar.db");
    out.uploads_db = existing("uploads.db");
    out.recitation_log_db = existing("recitation-log.db");
    out.timestamps_v5_db = existing("timestamps_v5.db");
    out.tafaseer_db = existing("tafaseer.db");
    out.translations_db = existing("translations.db");

    if let Ok(entries) = std::fs::read_dir(sqlite_dir) {
        for entry in entries.flatten() {
            if !entry.path().is_file() {
                continue;
            }
            if let Some(name) = entry.file_name().to_str() {
                match classify_legacy_sqlite_db(name) {
                    LegacySqliteDbClass::BundledReadOnly | LegacySqliteDbClass::RetiredLegacy => {
                        out.skipped_bundled_or_retired.push(name.to_owned());
                    }
                    LegacySqliteDbClass::UserMigratable | LegacySqliteDbClass::Unknown => {}
                }
            }
        }
    }
    out.skipped_bundled_or_retired.sort();
    out
}

/// Android RN v2.x sandbox paths matching `IR-AND-001` (`FfiAndroidMigrationPaths`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct AndroidMigrationPaths {
    pub files_dir: String,
    pub sqlite_dir: String,
    pub rk_storage_db_path: Option<String>,
    pub mmkv_dir: Option<String>,
    pub widgets_prefs_json: Option<String>,
    pub i18n_util_prefs_json: Option<String>,
    pub current_system_locales: Vec<String>,
}

/// iOS RN v2.x sandbox paths matching `FfiIosMigrationPaths`.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct IosMigrationPaths {
    pub documents_dir: String,
    pub sqlite_dir: String,
    pub async_storage_dir: String,
    pub app_group_dir: String,
    pub legacy_documents_mmkv_dir: Option<String>,
    pub app_group_defaults_json: Option<String>,
    pub current_apple_languages: Vec<String>,
}

/// Converts a decoded [`MmkvMigrationSnapshot`] (from [`crate::mmkv_v4::read_all_migratable_mmkv_stores`])
/// into the `store_id -> { key -> JSON Value }` map consumed by [`RnV2MigrationBundle::mmkv_values`].
///
/// Explicitly skips the 2 disposable Mushaf cache stores (`mushaf-layouts`, `mushaf-line-fits`).
pub fn mmkv_snapshot_to_json_map(
    snapshot: &MmkvMigrationSnapshot,
) -> BTreeMap<String, BTreeMap<String, Value>> {
    let mut out: BTreeMap<String, BTreeMap<String, Value>> = BTreeMap::new();

    // 1. "i18n"
    let mut i18n_map = BTreeMap::new();
    if let Some(ref lang) = snapshot.i18n.language_preference {
        i18n_map.insert(
            "language_preference".to_owned(),
            Value::String(lang.clone()),
        );
    }
    if let Some(store) = snapshot.stores.get("i18n")
        && store.exists
    {
        for key in store.keys() {
            if key == "language_preference" {
                continue;
            }
            if let Some(s) = store.get_string(key) {
                i18n_map.insert(key.to_owned(), Value::String(s));
            } else if let Some(b) = store.get_bool(key) {
                i18n_map.insert(key.to_owned(), Value::Bool(b));
            } else if let Some(n) = store.get_f64(key)
                && let Some(num) = serde_json::Number::from_f64(n)
            {
                i18n_map.insert(key.to_owned(), Value::Number(num));
            }
        }
    }
    if !i18n_map.is_empty() {
        out.insert("i18n".to_owned(), i18n_map);
    }

    // 2. "tablet-sidebar"
    if let Some(collapsed) = snapshot.tablet_sidebar.collapsed {
        let mut m = BTreeMap::new();
        m.insert("collapsed".to_owned(), Value::Bool(collapsed));
        out.insert("tablet-sidebar".to_owned(), m);
    }

    // 3. "analytics"
    if let Some(ref device_id) = snapshot.analytics.device_id {
        let mut m = BTreeMap::new();
        m.insert("device_id".to_owned(), Value::String(device_id.clone()));
        out.insert("analytics".to_owned(), m);
    }

    // 4. "analytics-aggregation"
    let mut agg_map = BTreeMap::new();
    for (date, val) in &snapshot.analytics_aggregation.daily_aggregates {
        agg_map.insert(format!("analytics:daily:{date}"), val.clone());
    }
    if let Some(ref raw) = snapshot.analytics_aggregation.khatmah_current_raw {
        agg_map.insert(
            "analytics:khatmah:current".to_owned(),
            Value::String(raw.clone()),
        );
    } else if let Some(ref val) = snapshot.analytics_aggregation.khatmah_current {
        agg_map.insert("analytics:khatmah:current".to_owned(), val.clone());
    }
    if let Some(goal) = snapshot.analytics_aggregation.daily_goal_minutes {
        if goal.fract() == 0.0 && (0.0..=(i64::MAX as f64)).contains(&goal) {
            agg_map.insert("analytics:goal".to_owned(), Value::from(goal as i64));
        } else if let Some(num) = serde_json::Number::from_f64(goal) {
            agg_map.insert("analytics:goal".to_owned(), Value::Number(num));
        }
    }
    if !agg_map.is_empty() {
        out.insert("analytics-aggregation".to_owned(), agg_map);
    }

    // 5. "mushaf-session"
    let mut session_map = BTreeMap::new();
    if let Some(v) = snapshot.mushaf_session.last_screen_was_mushaf {
        session_map.insert("lastScreenWasMushaf".to_owned(), Value::Bool(v));
    }
    if let Some(v) = snapshot.mushaf_session.last_read_page {
        session_map.insert("lastReadPage".to_owned(), Value::from(v));
    }
    if let Some(v) = snapshot.mushaf_session.last_read_surah_id {
        session_map.insert("lastReadSurahId".to_owned(), Value::from(v));
    }
    if let Some(v) = snapshot.mushaf_session.last_read_surah_page {
        session_map.insert("lastReadSurahPage".to_owned(), Value::from(v));
    }
    if let Some(v) = snapshot.mushaf_session.last_opening_page {
        session_map.insert("lastOpeningPage".to_owned(), Value::from(v));
    }
    if let Some(ref v) = snapshot.mushaf_session.last_opening_text {
        session_map.insert("lastOpeningText".to_owned(), Value::String(v.clone()));
    }
    // Signed in to an account, the RN app keeps the reading place under keys that name it.
    if let Some(store) = snapshot.stores.get("mushaf-session")
        && store.exists
    {
        for key in store
            .keys()
            .filter(|key| key.starts_with("lastReadPage:qf:"))
        {
            // Pages, surahs and times of change are all whole numbers.
            if let Some(n) = store
                .get_f64(key)
                .filter(|n| n.is_finite() && *n >= 0.0 && n.fract() == 0.0)
            {
                session_map.insert(key.to_owned(), Value::from(n as u64));
            }
        }
    }
    if !session_map.is_empty() {
        out.insert("mushaf-session".to_owned(), session_map);
    }

    // 6. "timing-set-rewayah"
    if !snapshot.timing_set_rewayah.entries.is_empty() {
        let mut tmap = BTreeMap::new();
        for (rewayat_id, slug) in &snapshot.timing_set_rewayah.entries {
            tmap.insert(rewayat_id.clone(), Value::String(slug.clone()));
        }
        out.insert("timing-set-rewayah".to_owned(), tmap);
    }

    out
}

/// Discovers and reads all legacy iOS React Native v2.x storage sources in strictly read-only mode:
/// - All 8 user-migratable SQLite DBs in `sqlite_dir` (skipping bundled & retired DBs)
/// - `RCTAsyncLocalStorage_V1` (`manifest.json` + MD5 overflow files, plus legacy `<Documents>` fallbacks)
/// - MMKVCore 2.4.0 Meta v4 stores from `app_group_dir` (primary) and `legacy_documents_mmkv_dir`
///   or `<documents_dir>/mmkv` (fallback), explicitly skipping `mushaf-layouts` & `mushaf-line-fits`
/// - App Group `UserDefaults` JSON and `AppleLanguages`.
pub fn load_ios_rn_v2_bundle(
    paths: &IosMigrationPaths,
    migrated_at_ms: i64,
) -> BayaanResult<RnV2MigrationBundle> {
    let mut unreadable_sources = BTreeMap::new();
    let primary_async = Path::new(paths.async_storage_dir.trim());
    let mut fallback_owned: Vec<PathBuf> = Vec::new();
    if !paths.documents_dir.trim().is_empty() {
        let docs = Path::new(paths.documents_dir.trim());
        for sub in IOS_ASYNC_STORAGE_LEGACY_FALLBACK_SUBPATHS {
            let cand = docs.join(sub);
            if cand != primary_async {
                fallback_owned.push(cand);
            }
        }
    }
    let fallback_refs: Vec<&Path> = fallback_owned.iter().map(PathBuf::as_path).collect();
    let async_kv = if paths.async_storage_dir.trim().is_empty() && fallback_refs.is_empty() {
        BTreeMap::new()
    } else {
        match read_ios_async_storage_with_fallbacks(primary_async, &fallback_refs) {
            Ok(report) => report.entries,
            // `RCTAsyncLocalStorage` starts a new manifest when it cannot parse the saved one.
            Err(BayaanError::SerializationError { message }) => {
                unreadable_sources.insert("async_storage".to_owned(), message);
                BTreeMap::new()
            }
            Err(e) => return Err(e),
        }
    };

    let mmkv_fallback: Option<PathBuf> = paths
        .legacy_documents_mmkv_dir
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .or_else(|| {
            let docs = paths.documents_dir.trim();
            (!docs.is_empty()).then(|| Path::new(docs).join("mmkv"))
        });
    let mmkv_primary = Path::new(paths.app_group_dir.trim());
    let mmkv_values = if paths.app_group_dir.trim().is_empty() && mmkv_fallback.is_none() {
        BTreeMap::new()
    } else {
        let snapshot = read_all_migratable_mmkv_stores(mmkv_primary, mmkv_fallback.as_deref())?;
        mmkv_snapshot_to_json_map(&snapshot)
    };

    Ok(RnV2MigrationBundle {
        unreadable_sources,
        ..build_ios_rn_v2_bundle(paths, async_kv, mmkv_values, migrated_at_ms)
    })
}

/// Discovers and reads all legacy Android React Native v2.x storage sources (`IR-AND-001`) in
/// strictly read-only mode:
/// - All 8 user-migratable SQLite DBs in `sqlite_dir` (skipping bundled & retired DBs)
/// - `<databasesDir>/RKStorage` (`catalystLocalStorage`)
/// - MMKVCore 2.4.0 Meta v4 stores from `mmkv_dir` (or `<files_dir>/mmkv`), explicitly skipping
///   `mushaf-layouts` & `mushaf-line-fits`
/// - `bayaan_widgets.xml` JSON, `i18n_util` prefs JSON, and `current_system_locales`.
pub fn load_android_rn_v2_bundle(
    paths: &AndroidMigrationPaths,
    migrated_at_ms: i64,
) -> BayaanResult<RnV2MigrationBundle> {
    let mmkv_dir_opt: Option<PathBuf> = paths
        .mmkv_dir
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .or_else(|| {
            let files = paths.files_dir.trim();
            (!files.is_empty()).then(|| Path::new(files).join("mmkv"))
        });
    let mmkv_values = match mmkv_dir_opt {
        Some(ref dir) if dir.is_dir() => {
            let snapshot = read_all_migratable_mmkv_stores(dir, None)?;
            mmkv_snapshot_to_json_map(&snapshot)
        }
        _ => BTreeMap::new(),
    };

    let mut effective_paths = paths.clone();
    if effective_paths.rk_storage_db_path.is_none() && !paths.sqlite_dir.trim().is_empty() {
        let default_rk = Path::new(paths.sqlite_dir.trim()).join("RKStorage");
        if default_rk.is_file() {
            effective_paths.rk_storage_db_path = Some(default_rk.to_string_lossy().into_owned());
        }
    }

    Ok(build_android_rn_v2_bundle(
        &effective_paths,
        mmkv_values,
        migrated_at_ms,
    ))
}

/// Lightweight, read-only filesystem probe returning `true` if any migratable iOS React Native
/// v2.x storage source exists (one of the 8 user SQLite DBs, `RCTAsyncLocalStorage_V1` manifest,
/// or one of the 6 migratable MMKV stores).
///
/// App Group widget and share keys alone are no evidence of RN data: the native widgets and
/// share extension write the same keys.
///
/// Explicitly ignores bundled/retired SQLite DBs and disposable MMKV cache stores.
pub fn has_ios_rn_v2_legacy_data(paths: &IosMigrationPaths) -> bool {
    if !paths.sqlite_dir.trim().is_empty() {
        let d = discover_legacy_sqlite_dbs(Path::new(paths.sqlite_dir.trim()));
        if d.verse_annotations_db.is_some()
            || d.playlists_db.is_some()
            || d.adhkar_db.is_some()
            || d.uploads_db.is_some()
            || d.recitation_log_db.is_some()
            || d.timestamps_v5_db.is_some()
            || d.tafaseer_db.is_some()
            || d.translations_db.is_some()
        {
            return true;
        }
    }

    if !paths.async_storage_dir.trim().is_empty()
        && Path::new(paths.async_storage_dir.trim())
            .join(IOS_ASYNC_STORAGE_MANIFEST_FILENAME)
            .is_file()
    {
        return true;
    }
    if !paths.documents_dir.trim().is_empty() {
        let docs = Path::new(paths.documents_dir.trim());
        for sub in IOS_ASYNC_STORAGE_LEGACY_FALLBACK_SUBPATHS {
            if docs
                .join(sub)
                .join(IOS_ASYNC_STORAGE_MANIFEST_FILENAME)
                .is_file()
            {
                return true;
            }
        }
    }

    let mut mmkv_dirs: Vec<PathBuf> = Vec::new();
    if !paths.app_group_dir.trim().is_empty() {
        mmkv_dirs.push(PathBuf::from(paths.app_group_dir.trim()));
    }
    if let Some(ref fb) = paths.legacy_documents_mmkv_dir
        && !fb.trim().is_empty()
    {
        mmkv_dirs.push(PathBuf::from(fb.trim()));
    } else if !paths.documents_dir.trim().is_empty() {
        mmkv_dirs.push(Path::new(paths.documents_dir.trim()).join("mmkv"));
    }
    for dir in mmkv_dirs {
        for store_id in MMKV_MIGRATABLE_STORE_IDS {
            if dir.join(store_id).is_file() {
                return true;
            }
        }
    }

    false
}

/// Lightweight, read-only filesystem probe returning `true` if any migratable Android React Native
/// v2.x storage source (`IR-AND-001`) exists (one of the 8 user SQLite DBs, `RKStorage`, or one
/// of the 6 migratable MMKV stores). Widget keys alone are no evidence of RN data: the native
/// widgets write the same keys to the same file.
pub fn has_android_rn_v2_legacy_data(paths: &AndroidMigrationPaths) -> bool {
    if !paths.sqlite_dir.trim().is_empty() {
        let sqlite_dir = Path::new(paths.sqlite_dir.trim());
        let d = discover_legacy_sqlite_dbs(sqlite_dir);
        if d.verse_annotations_db.is_some()
            || d.playlists_db.is_some()
            || d.adhkar_db.is_some()
            || d.uploads_db.is_some()
            || d.recitation_log_db.is_some()
            || d.timestamps_v5_db.is_some()
            || d.tafaseer_db.is_some()
            || d.translations_db.is_some()
        {
            return true;
        }
        if paths.rk_storage_db_path.is_none() && sqlite_dir.join("RKStorage").is_file() {
            return true;
        }
    }

    if let Some(ref rk) = paths.rk_storage_db_path
        && Path::new(rk.trim()).is_file()
    {
        return true;
    }

    let mmkv_dir_opt: Option<PathBuf> = paths
        .mmkv_dir
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .or_else(|| {
            let files = paths.files_dir.trim();
            (!files.is_empty()).then(|| Path::new(files).join("mmkv"))
        });
    if let Some(dir) = mmkv_dir_opt {
        for store_id in MMKV_MIGRATABLE_STORE_IDS {
            if dir.join(store_id).is_file() {
                return true;
            }
        }
    }

    false
}

/// Builds an [`RnV2MigrationBundle`] from [`AndroidMigrationPaths`] (`IR-AND-001`) plus
/// pre-decoded MMKV v4 store maps (populated by Wave 2 `mmkv_v4` reader or tests).
pub fn build_android_rn_v2_bundle(
    paths: &AndroidMigrationPaths,
    mmkv_values: BTreeMap<String, BTreeMap<String, Value>>,
    migrated_at_ms: i64,
) -> RnV2MigrationBundle {
    let discovered = discover_legacy_sqlite_dbs(Path::new(&paths.sqlite_dir));
    let rk_db = paths
        .rk_storage_db_path
        .as_deref()
        .map(PathBuf::from)
        .filter(|p| p.is_file());
    let docs_dir = if paths.files_dir.trim().is_empty() {
        None
    } else {
        Some(PathBuf::from(&paths.files_dir))
    };

    RnV2MigrationBundle {
        verse_annotations_db: discovered.verse_annotations_db,
        playlists_db: discovered.playlists_db,
        adhkar_db: discovered.adhkar_db,
        uploads_db: discovered.uploads_db,
        recitation_log_db: discovered.recitation_log_db,
        timestamps_v5_db: discovered.timestamps_v5_db,
        tafaseer_db: discovered.tafaseer_db,
        translations_db: discovered.translations_db,
        android_rk_storage_db: rk_db,
        documents_dir: docs_dir,
        mmkv_values,
        widgets_prefs_json: paths.widgets_prefs_json.clone(),
        i18n_util_prefs_json: paths.i18n_util_prefs_json.clone(),
        current_system_locales: paths.current_system_locales.clone(),
        migrated_at_ms,
        ..RnV2MigrationBundle::default()
    }
}

/// Builds an [`RnV2MigrationBundle`] from [`IosMigrationPaths`] plus pre-decoded
/// `RCTAsyncLocalStorage_V1` key-value entries and MMKV v4 store maps.
pub fn build_ios_rn_v2_bundle(
    paths: &IosMigrationPaths,
    async_storage_kv: BTreeMap<String, String>,
    mmkv_values: BTreeMap<String, BTreeMap<String, Value>>,
    migrated_at_ms: i64,
) -> RnV2MigrationBundle {
    let discovered = discover_legacy_sqlite_dbs(Path::new(&paths.sqlite_dir));
    let docs_dir = if paths.documents_dir.trim().is_empty() {
        None
    } else {
        Some(PathBuf::from(&paths.documents_dir))
    };

    RnV2MigrationBundle {
        verse_annotations_db: discovered.verse_annotations_db,
        playlists_db: discovered.playlists_db,
        adhkar_db: discovered.adhkar_db,
        uploads_db: discovered.uploads_db,
        recitation_log_db: discovered.recitation_log_db,
        timestamps_v5_db: discovered.timestamps_v5_db,
        tafaseer_db: discovered.tafaseer_db,
        translations_db: discovered.translations_db,
        documents_dir: docs_dir,
        async_storage_kv,
        mmkv_values,
        app_group_defaults_json: paths.app_group_defaults_json.clone(),
        current_system_locales: paths.current_apple_languages.clone(),
        migrated_at_ms,
        ..RnV2MigrationBundle::default()
    }
}
