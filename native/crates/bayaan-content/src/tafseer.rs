//! Real Multi-Tafseer storage, catalog, HTML/section sanitizer, and parallel query engine.
//!
//! Schema-compatible with Bayaan's `TafseerDbService.ts` (`tafaseer.db`) and
//! `tafseerHtmlParser.ts`:
//! - Full 20-edition curated catalog (`AVAILABLE_TAFASEER`) + custom downloaded editions.
//! - Compact Ibn Kathir (`ibn-kathir-tafseer-compact.json`, 1,895 grouped entries)
//!   expander into per-verse SQLite rows with `group_verse_key`, `from_ayah`, `to_ayah`.
//! - Quran.com v4 `/api/v4/tafsirs/{id}/by_chapter/{ch}` response parser (handling
//!   grouped empty/null verse entries identical to `QuranComTafsirProvider.ts`).
//! - Safe zero-regex HTML/section sanitizer stripping `<script>`/`<style>`, decoding
//!   entities, and emitting both structured [`TafseerSectionNode`] blocks (`Heading`,
//!   `Paragraph` with `Narrator`/`Hadith`/`QuranQuote`/`Reference` inline spans) and
//!   clean `plain_text`.
//! - Parallel multi-tafseer verse queries with nearest-previous group fallback + FTS5 search.

use std::path::Path;
use std::sync::Mutex;

use bayaan_models::{BayaanError, BayaanResult, LanguageCode, TextDirection, VerseKey};
use rusqlite::{Connection, OpenFlags};

#[cfg(doc)]
use crate::catalog_data::AVAILABLE_TAFASEER;
use crate::recommended::BUNDLED_TAFSEER_ID;
use crate::translations::set_corrupt_db_aside;

mod catalog;
mod html;
mod import;
mod model;
mod query;

pub use html::{parse_tafseer_sections, sanitize_tafseer_html};
pub use model::{
    SanitizedTafseer, TafseerCatalogEntry, TafseerEditionMeta, TafseerInlineSpan, TafseerSearchHit,
    TafseerSectionNode, TafseerSpanKind, TafseerVerseInput, VerseTafseer,
};

/// Default Quran.com v4 REST API base URL (`QuranComTafsirProvider.ts`).
pub const QURAN_COM_API_BASE: &str = "https://api.quran.com/api/v4";

/// Number of static curated tafseer editions (`data/availableTafaseer.ts`).
pub const STATIC_TAFASEER_COUNT: usize = 20;

/// Number of surahs a surah-by-surah download must save before its edition is installed.
const SURAH_COUNT: i64 = 114;

/// Verses requested per page of a chapter download; the longest surah has 286.
const CHAPTER_VERSES_PER_PAGE: u16 = 300;

/// Exact 6 distinct languages represented across [`AVAILABLE_TAFASEER`] (sorted alphabetically).
pub const STATIC_TAFASEER_LANGUAGES: [&str; 6] =
    ["Arabic", "Bengali", "English", "Kurdish", "Russian", "Urdu"];

/// Exact 5 RTL tafseer language names recognized by `QuranComTafsirProvider.ts`.
pub const RTL_TAFSEER_LANGUAGES: [&str; 5] = ["arabic", "urdu", "kurdish", "persian", "pashto"];

/// Bundled Ibn Kathir (Abridged) identifier auto-imported on first launch (`TafseerDbService.ts`).
pub const BUNDLED_IBN_KATHIR_ID: &str = BUNDLED_TAFSEER_ID;
/// Bundled Ibn Kathir (Abridged) display name.
pub const BUNDLED_IBN_KATHIR_NAME: &str = "Ibn Kathir (Abridged)";
/// Bundled Ibn Kathir (Abridged) author name.
pub const BUNDLED_IBN_KATHIR_AUTHOR: &str = "Hafiz Ibn Kathir";
/// Bundled Ibn Kathir (Abridged) language label.
pub const BUNDLED_IBN_KATHIR_LANGUAGE: &str = "English";
/// Relative source path of the bundled compact Ibn Kathir dataset (`m8_fixtures/MANIFEST.json`).
pub const BUNDLED_IBN_KATHIR_COMPACT_ASSET: &str = "data/ibn-kathir-tafseer-compact.json";
/// Number of grouped commentary entries in `ibn-kathir-tafseer-compact.json`.
pub const BUNDLED_IBN_KATHIR_COMPACT_GROUP_COUNT: usize = 1_895;
/// Exact byte length of `data/ibn-kathir-tafseer-compact.json` pinned in `m8_fixtures/MANIFEST.json`.
pub const BUNDLED_IBN_KATHIR_COMPACT_BYTES: u64 = 11_134_698;
/// Exact SHA-256 digest of `data/ibn-kathir-tafseer-compact.json` pinned in `m8_fixtures/MANIFEST.json`.
pub const BUNDLED_IBN_KATHIR_COMPACT_SHA256: &str =
    "511692b2f1e9cf01ebe4936cea5990b6152f4337d9bfceb262993cd0b6beee89";

/// Canonical metadata for Bayaan's bundled Ibn Kathir (Abridged) tafseer (`id = "169"`).
pub fn bundled_ibn_kathir_meta() -> TafseerEditionMeta {
    TafseerEditionMeta {
        identifier: BUNDLED_IBN_KATHIR_ID.to_owned(),
        name: BUNDLED_IBN_KATHIR_NAME.to_owned(),
        english_name: BUNDLED_IBN_KATHIR_NAME.to_owned(),
        author_name: Some(BUNDLED_IBN_KATHIR_AUTHOR.to_owned()),
        language: BUNDLED_IBN_KATHIR_LANGUAGE.to_owned(),
        direction: TextDirection::Ltr,
    }
}

/// Resolves the next active tafseer ID after deleting `deleted_id` (`store/tafseerStore.ts:83-88`):
/// if the active edition was deleted, falls back to the first remaining installed tafseer ID,
/// or `None` when no downloaded tafaseer remain. Any other selection, also none, is kept.
/// Pass `remaining_installed_ids` newest download first, as RN lists them.
pub fn resolve_tafseer_fallback_after_delete(
    active_id: Option<&str>,
    deleted_id: &str,
    remaining_installed_ids: &[&str],
) -> Option<String> {
    match active_id {
        Some(active) if active == deleted_id => remaining_installed_ids
            .iter()
            .copied()
            .find(|&id| id != deleted_id)
            .map(str::to_owned),
        kept => kept.map(str::to_owned),
    }
}

/// Returns `true` when `Settings -> Translations & Tafaseer` should default to the `Tafaseer` tab
/// rather than `Translations` (`components/screens/TranslationsContent.tsx:240-242`: `understandsArabic`).
pub const fn default_translations_tab_is_tafseer(lang: LanguageCode) -> bool {
    matches!(lang, LanguageCode::Ar)
}

// ── Multi-Tafseer Engine ────────────────────────────────────────────────────

/// Thread-safe WAL-mode SQLite + FTS5 multi-tafseer engine.
pub struct TafseerEngine {
    conn: Mutex<Connection>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<TafseerEngine>();
};

impl TafseerEngine {
    /// Opens (or creates) `tafaseer.db` at `path` in WAL mode.
    ///
    /// A file that is not a database, or is corrupt, is moved to `<path>.corrupt` and replaced by
    /// an empty one, so that the bundled edition can be imported again.
    pub fn open(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let path_ref = path.as_ref();
        if let Some(parent) = path_ref.parent()
            && !parent.as_os_str().is_empty()
        {
            std::fs::create_dir_all(parent).map_err(|e| BayaanError::IoError {
                message: format!("failed to create directory '{}': {e}", parent.display()),
            })?;
        }
        match Self::open_checked(path_ref) {
            Err(e) if is_corruption(&e) => {
                set_corrupt_db_aside(path_ref)?;
                Self::open_checked(path_ref)
            }
            opened => opened,
        }
    }

    fn open_checked(path: &Path) -> BayaanResult<Self> {
        let conn = Connection::open_with_flags(
            path,
            OpenFlags::SQLITE_OPEN_READ_WRITE
                | OpenFlags::SQLITE_OPEN_CREATE
                | OpenFlags::SQLITE_OPEN_NO_MUTEX,
        )
        .map_err(map_db)?;
        let engine = Self::from_connection(conn)?;
        // The schema batch reads little beyond page 1. Every query needs this table, so damage in
        // it makes the whole file useless.
        lock_conn(&engine.conn)?
            .query_row(
                "SELECT COUNT(identifier || name) FROM tafseer_metadata",
                [],
                |_| Ok(()),
            )
            .map_err(map_db)?;
        Ok(engine)
    }

    /// Opens an in-memory [`TafseerEngine`] for tests.
    pub fn open_in_memory() -> BayaanResult<Self> {
        let conn = Connection::open_in_memory().map_err(map_db)?;
        Self::from_connection(conn)
    }

    /// Initializes `tafaseer.db` schema and FTS5 index on an existing SQLite connection.
    pub fn from_connection(conn: Connection) -> BayaanResult<Self> {
        conn.execute_batch(
            "PRAGMA journal_mode = WAL;
             PRAGMA synchronous = NORMAL;
             PRAGMA busy_timeout = 5000;

             CREATE TABLE IF NOT EXISTS tafseer_metadata (
                identifier TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                english_name TEXT NOT NULL,
                language TEXT NOT NULL,
                direction TEXT NOT NULL DEFAULT 'rtl',
                downloaded_at INTEGER NOT NULL,
                verse_count INTEGER NOT NULL DEFAULT 0,
                author_name TEXT,
                is_complete INTEGER NOT NULL DEFAULT 1
             );

             CREATE TABLE IF NOT EXISTS tafseer_import_progress (
                identifier TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                PRIMARY KEY (identifier, surah_number)
             ) WITHOUT ROWID;

             CREATE TABLE IF NOT EXISTS bundled_sources (
                identifier TEXT PRIMARY KEY,
                sha256 TEXT NOT NULL
             );

             CREATE TABLE IF NOT EXISTS tafaseer (
                identifier TEXT NOT NULL,
                verse_key TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                text TEXT NOT NULL,
                group_verse_key TEXT,
                from_ayah INTEGER,
                to_ayah INTEGER,
                PRIMARY KEY (identifier, verse_key)
             );

             CREATE INDEX IF NOT EXISTS idx_tafaseer_surah
                ON tafaseer (identifier, surah_number, ayah_number);

             CREATE VIRTUAL TABLE IF NOT EXISTS tafaseer_fts USING fts5(
                identifier UNINDEXED,
                group_verse_key UNINDEXED,
                surah_number UNINDEXED,
                from_ayah UNINDEXED,
                to_ayah UNINDEXED,
                plain_text,
                tokenize = 'unicode61 remove_diacritics 2'
             );",
        )
        .map_err(map_db)?;

        // Backwards-compatible additive columns for legacy RN `tafaseer.db`
        if !col_exists(&conn, "tafseer_metadata", "author_name")? {
            conn.execute_batch("ALTER TABLE tafseer_metadata ADD COLUMN author_name TEXT;")
                .map_err(map_db)?;
        }
        // Editions saved before this column existed count as complete (RN only ever wrote whole ones).
        if !col_exists(&conn, "tafseer_metadata", "is_complete")? {
            conn.execute_batch(
                "ALTER TABLE tafseer_metadata ADD COLUMN is_complete INTEGER NOT NULL DEFAULT 1;",
            )
            .map_err(map_db)?;
        }
        for col_ddl in [
            (
                "group_verse_key",
                "ALTER TABLE tafaseer ADD COLUMN group_verse_key TEXT;",
            ),
            (
                "from_ayah",
                "ALTER TABLE tafaseer ADD COLUMN from_ayah INTEGER;",
            ),
            (
                "to_ayah",
                "ALTER TABLE tafaseer ADD COLUMN to_ayah INTEGER;",
            ),
        ] {
            if !col_exists(&conn, "tafaseer", col_ddl.0)? {
                conn.execute_batch(col_ddl.1).map_err(map_db)?;
            }
        }

        Ok(Self {
            conn: Mutex::new(conn),
        })
    }
}

// ── Public URL Builders & HTML/Section Sanitizer ────────────────────────────

/// Returns Quran.com v4 tafsir catalog discovery URL.
pub fn quran_com_tafsirs_url() -> String {
    format!("{QURAN_COM_API_BASE}/resources/tafsirs")
}

/// Returns Quran.com v4 chapter tafsir download URL for `(edition_id, surah, page)`.
///
/// The API returns 10 verses per page by default. `per_page` puts any surah on page 1, which is
/// the only page Android requests. iOS replaces the text `page=1` to request later pages, so it
/// must occur once.
pub fn quran_com_chapter_tafseer_url(
    edition_id: &str,
    surah: u16,
    page: u16,
) -> BayaanResult<String> {
    let _ = VerseKey::max_ayah_for_surah(surah)?;
    Ok(format!(
        "{QURAN_COM_API_BASE}/tafsirs/{edition_id}/by_chapter/{surah}?page={}&per_page={CHAPTER_VERSES_PER_PAGE}",
        page.max(1)
    ))
}

// ── Private Helpers ─────────────────────────────────────────────────────────

/// Whether SQLite says the file itself is damaged, and not merely locked or out of reach.
fn is_corruption(e: &BayaanError) -> bool {
    matches!(e, BayaanError::DatabaseError { message }
        if message.contains("malformed") || message.contains("not a database"))
}

fn map_db(e: rusqlite::Error) -> BayaanError {
    BayaanError::DatabaseError {
        message: e.to_string(),
    }
}

fn lock_conn(mutex: &Mutex<Connection>) -> BayaanResult<std::sync::MutexGuard<'_, Connection>> {
    mutex.lock().map_err(|_| BayaanError::DatabaseError {
        message: "tafseer database mutex poisoned".to_owned(),
    })
}

fn col_exists(conn: &Connection, table: &str, col: &str) -> BayaanResult<bool> {
    let sql = format!("PRAGMA table_info(\"{}\")", table.replace('"', "\"\""));
    let mut stmt = conn.prepare(&sql).map_err(map_db)?;
    let rows = stmt
        .query_map([], |r| r.get::<_, String>(1))
        .map_err(map_db)?;
    for r in rows {
        if r.map_err(map_db)? == col {
            return Ok(true);
        }
    }
    Ok(false)
}
