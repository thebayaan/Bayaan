//! Real Multi-Translation storage, catalog, parallel query, and FTS5 search engine.
//!
//! Schema-compatible with Bayaan's `TranslationDbService.ts` (`translations.db`) while
//! adding FTS5 full-text search, structured footnote preservation (Saheeh International),
//! Clear Quran global-index ingestion, AlQuran.cloud API ingestion, multi-edition
//! parallel queries, and PR #589 smart language catalog ranking.

use std::path::{Path, PathBuf};
use std::sync::Mutex;

use bayaan_models::{BayaanError, BayaanResult, TextDirection};
use rusqlite::{Connection, ErrorCode, OpenFlags};

#[cfg(doc)]
use crate::catalog_data::AVAILABLE_TRANSLATIONS;

mod catalog;
mod import;
mod language;
mod markup;
mod model;
mod query;
mod rn_qf;

pub use language::{
    capitalize_language_code_fallback, direction_for_language,
    english_translation_language_display_name, is_translation_deletable,
    normalize_language_sort_key, resolve_translation_fallback_after_delete,
    sort_translation_language_codes_by_display_name, sort_translation_language_codes_for_picker,
    static_translation_language_codes,
};
pub use markup::strip_translation_markup;
pub(crate) use markup::{
    build_fts5_query, decode_html_entities, find_ignore_ascii_case, starts_with_ignore_ascii_case,
};
pub use model::{
    EditionInstallState, SurahVerseTranslations, TranslationCatalogEntry, TranslationEditionMeta,
    TranslationSearchHit, TranslationVerseInput, VerseTranslation,
};
pub use rn_qf::{
    footnotes_of_verse, is_qf_translation_id, native_translation_id,
    normalize_qf_translation_markup, translation_language_code,
};

/// Default AlQuran.cloud REST API base URL (`AlQuranCloudTranslationProvider.ts`).
pub const ALQURAN_CLOUD_API_BASE: &str = "https://api.alquran.cloud/v1";

/// Number of offline bundled English translations (`saheeh`, `clear-quran`).
pub const BUNDLED_TRANSLATIONS_COUNT: usize = 2;

/// Number of static downloadable translation editions (`data/availableTranslations.ts`).
pub const STATIC_REMOTE_TRANSLATIONS_COUNT: usize = 117;

/// Number of distinct ISO-639 language codes across [`AVAILABLE_TRANSLATIONS`].
pub const STATIC_REMOTE_TRANSLATION_LANGUAGES_COUNT: usize = 48;

/// Fallback translation identifier selected if the user deletes the currently active translation
/// (`components/screens/translations/TranslationsTab.tsx`, `DEFAULT_TRANSLATION_ID`).
pub const DELETE_ACTIVE_TRANSLATION_FALLBACK_ID: &str = CLEAR_QURAN_ID;

const SAHEEH_ID: &str = "saheeh";
const CLEAR_QURAN_ID: &str = "clear-quran";

/// Exact RTL language codes recognized by `AlQuranCloudTranslationProvider.ts`.
pub const RTL_TRANSLATION_LANGUAGES: [&str; 9] =
    ["ar", "fa", "ur", "he", "ps", "sd", "ku", "ug", "dv"];

/// Thread-safe WAL-mode SQLite + FTS5 multi-translation engine.
pub struct TranslationEngine {
    conn: Mutex<Connection>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<TranslationEngine>();
};

impl TranslationEngine {
    /// Opens (or creates) `translations.db` at `path` in WAL mode.
    ///
    /// A file that is not a database, or is corrupt, is moved to `<path>.corrupt` and replaced by
    /// an empty one, so that the bundled editions can be imported again.
    pub fn open(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let path_ref = path.as_ref();
        if let Some(parent) = path_ref.parent()
            && !parent.as_os_str().is_empty()
        {
            std::fs::create_dir_all(parent).map_err(|e| BayaanError::IoError {
                message: format!("failed to create directory '{}': {e}", parent.display()),
            })?;
        }
        let conn = match open_initialized(path_ref) {
            Err(e) if is_corruption(&e) => {
                set_corrupt_db_aside(path_ref)?;
                open_initialized(path_ref)
            }
            opened => opened,
        }
        .map_err(map_db)?;
        Ok(Self {
            conn: Mutex::new(conn),
        })
    }

    /// Opens an in-memory [`TranslationEngine`] (ideal for unit tests).
    pub fn open_in_memory() -> BayaanResult<Self> {
        let conn = Connection::open_in_memory().map_err(map_db)?;
        Self::from_connection(conn)
    }

    /// Initializes schema & FTS5 index on an existing SQLite connection.
    pub fn from_connection(conn: Connection) -> BayaanResult<Self> {
        init_schema(&conn).map_err(map_db)?;
        Ok(Self {
            conn: Mutex::new(conn),
        })
    }
}

// ── Public URL & Text Sanitization Helpers ──────────────────────────────────

/// Returns AlQuran.cloud editions discovery URL.
pub fn alquran_cloud_editions_url() -> String {
    format!("{ALQURAN_CLOUD_API_BASE}/edition?format=text&type=translation")
}

/// Returns AlQuran.cloud full-Quran download URL for `edition_id`.
pub fn alquran_cloud_download_url(edition_id: &str) -> String {
    format!("{ALQURAN_CLOUD_API_BASE}/quran/{edition_id}")
}

// ── Private Helpers ─────────────────────────────────────────────────────────

fn parse_direction(raw: &str) -> TextDirection {
    if raw.trim().eq_ignore_ascii_case("rtl") {
        TextDirection::Rtl
    } else {
        TextDirection::Ltr
    }
}

fn map_db(e: rusqlite::Error) -> BayaanError {
    BayaanError::DatabaseError {
        message: e.to_string(),
    }
}

fn lock_conn(mutex: &Mutex<Connection>) -> BayaanResult<std::sync::MutexGuard<'_, Connection>> {
    mutex.lock().map_err(|_| BayaanError::DatabaseError {
        message: "translations database mutex poisoned".to_owned(),
    })
}

fn col_exists(conn: &Connection, table: &str, col: &str) -> rusqlite::Result<bool> {
    let sql = format!("PRAGMA table_info(\"{}\")", table.replace('"', "\"\""));
    let mut stmt = conn.prepare(&sql)?;
    let rows = stmt.query_map([], |r| r.get::<_, String>(1))?;
    for r in rows {
        if r? == col {
            return Ok(true);
        }
    }
    Ok(false)
}

fn open_initialized(path: &Path) -> rusqlite::Result<Connection> {
    let conn = Connection::open_with_flags(
        path,
        OpenFlags::SQLITE_OPEN_READ_WRITE
            | OpenFlags::SQLITE_OPEN_CREATE
            | OpenFlags::SQLITE_OPEN_NO_MUTEX,
    )?;
    init_schema(&conn)?;
    // The schema batch reads little beyond page 1. Every query needs this table, so damage in it
    // makes the whole file useless.
    conn.query_row(
        "SELECT COUNT(identifier || name) FROM translation_metadata",
        [],
        |_| Ok(()),
    )?;
    Ok(conn)
}

fn init_schema(conn: &Connection) -> rusqlite::Result<()> {
    conn.execute_batch(
        "PRAGMA journal_mode = WAL;
         PRAGMA synchronous = NORMAL;
         PRAGMA busy_timeout = 5000;

         CREATE TABLE IF NOT EXISTS translation_metadata (
            identifier TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            english_name TEXT NOT NULL,
            language TEXT NOT NULL,
            direction TEXT NOT NULL DEFAULT 'ltr',
            downloaded_at INTEGER NOT NULL,
            verse_count INTEGER NOT NULL DEFAULT 0
         );

         CREATE TABLE IF NOT EXISTS bundled_sources (
            identifier TEXT PRIMARY KEY,
            sha256 TEXT NOT NULL
         );

         CREATE TABLE IF NOT EXISTS translations (
            identifier TEXT NOT NULL,
            verse_key TEXT NOT NULL,
            surah_number INTEGER NOT NULL,
            ayah_number INTEGER NOT NULL,
            text TEXT NOT NULL,
            plain_text TEXT NOT NULL DEFAULT '',
            footnotes_json TEXT,
            PRIMARY KEY (identifier, verse_key)
         );

         CREATE INDEX IF NOT EXISTS idx_translations_surah
            ON translations (identifier, surah_number, ayah_number);

         CREATE VIRTUAL TABLE IF NOT EXISTS translations_fts USING fts5(
            identifier UNINDEXED,
            verse_key UNINDEXED,
            surah_number UNINDEXED,
            ayah_number UNINDEXED,
            plain_text,
            tokenize = 'unicode61 remove_diacritics 2'
         );",
    )?;

    // Backwards-compatible additive columns for legacy RN `translations.db` files
    if !col_exists(conn, "translations", "plain_text")? {
        conn.execute_batch(
            "ALTER TABLE translations ADD COLUMN plain_text TEXT NOT NULL DEFAULT '';",
        )?;
    }
    if !col_exists(conn, "translations", "footnotes_json")? {
        conn.execute_batch("ALTER TABLE translations ADD COLUMN footnotes_json TEXT;")?;
    }

    Ok(())
}

fn is_corruption(e: &rusqlite::Error) -> bool {
    matches!(
        e.sqlite_error_code(),
        Some(ErrorCode::NotADatabase | ErrorCode::DatabaseCorrupt)
    )
}

/// Renames a damaged database to `<path>.corrupt`, replacing an earlier one. The WAL files go
/// first so that a new database can never pick up the old log.
pub(crate) fn set_corrupt_db_aside(path: &Path) -> BayaanResult<()> {
    let sibling = |suffix: &str| {
        let mut name = path.as_os_str().to_owned();
        name.push(suffix);
        PathBuf::from(name)
    };
    for suffix in ["-wal", "-shm", ""] {
        let from = sibling(suffix);
        match std::fs::rename(&from, sibling(&format!(".corrupt{suffix}"))) {
            Err(e) if !(suffix.starts_with('-') && e.kind() == std::io::ErrorKind::NotFound) => {
                return Err(BayaanError::IoError {
                    message: format!("failed to set aside '{}': {e}", from.display()),
                });
            }
            _ => {}
        }
    }
    Ok(())
}
