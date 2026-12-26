//! Paths and reports for the import of React Native v2 data.

use bayaan_db::V2MigrationReport;

/// Summary of records imported during a non-destructive RN v2 -> Bayaan 4.0 migration.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, uniffi::Record)]
pub struct FfiV2MigrationReport {
    pub bookmarks_imported: u32,
    pub notes_imported: u32,
    pub highlights_imported: u32,
    pub playlists_imported: u32,
    pub playlist_items_imported: u32,
    pub skipped_invalid: u32,
}

impl From<V2MigrationReport> for FfiV2MigrationReport {
    fn from(r: V2MigrationReport) -> Self {
        let clamp = |v: usize| v.min(u32::MAX as usize) as u32;
        Self {
            bookmarks_imported: clamp(r.bookmarks_imported),
            notes_imported: clamp(r.notes_imported),
            highlights_imported: clamp(r.highlights_imported),
            playlists_imported: clamp(r.playlists_imported),
            playlist_items_imported: clamp(r.playlist_items_imported),
            skipped_invalid: clamp(r.skipped_invalid),
        }
    }
}

/// Paths passed by iOS to `migrate_ios_rn_v2` and `verify_ios_rn_v2_migration` (`FFI_SPEC.md` §3.8).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiIosMigrationPaths {
    pub documents_dir: String,
    pub sqlite_dir: String,
    pub async_storage_dir: String,
    pub app_group_dir: String,
    pub legacy_documents_mmkv_dir: Option<String>,
    pub app_group_defaults_json: Option<String>,
    pub current_apple_languages: Vec<String>,
}

impl From<&FfiIosMigrationPaths> for bayaan_db::IosMigrationPaths {
    fn from(p: &FfiIosMigrationPaths) -> Self {
        Self {
            documents_dir: p.documents_dir.clone(),
            sqlite_dir: p.sqlite_dir.clone(),
            async_storage_dir: p.async_storage_dir.clone(),
            app_group_dir: p.app_group_dir.clone(),
            legacy_documents_mmkv_dir: p.legacy_documents_mmkv_dir.clone(),
            app_group_defaults_json: p.app_group_defaults_json.clone(),
            current_apple_languages: p.current_apple_languages.clone(),
        }
    }
}

/// Paths passed by Android to `migrate_android_rn_v2` and `verify_android_rn_v2_migration` (`IR-AND-001`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAndroidMigrationPaths {
    pub files_dir: String,
    pub sqlite_dir: String,
    pub rk_storage_db_path: Option<String>,
    pub mmkv_dir: Option<String>,
    pub widgets_prefs_json: Option<String>,
    pub i18n_util_prefs_json: Option<String>,
    pub current_system_locales: Vec<String>,
}

impl From<&FfiAndroidMigrationPaths> for bayaan_db::AndroidMigrationPaths {
    fn from(p: &FfiAndroidMigrationPaths) -> Self {
        Self {
            files_dir: p.files_dir.clone(),
            sqlite_dir: p.sqlite_dir.clone(),
            rk_storage_db_path: p.rk_storage_db_path.clone(),
            mmkv_dir: p.mmkv_dir.clone(),
            widgets_prefs_json: p.widgets_prefs_json.clone(),
            i18n_util_prefs_json: p.i18n_util_prefs_json.clone(),
            current_system_locales: p.current_system_locales.clone(),
        }
    }
}
