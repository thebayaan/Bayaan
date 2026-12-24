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

use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::sync::Mutex;

use bayaan_models::{BayaanError, BayaanResult, LanguageCode, TextDirection, VerseKey};
use rusqlite::{Connection, OpenFlags, OptionalExtension};
use serde::{Deserialize, Serialize};

use crate::catalog_data::AVAILABLE_TAFASEER;
use crate::downloads::sha256_hex_file;
use crate::recommended::{BUNDLED_TAFSEER_ID, is_recommended_tafseer};
use crate::translations::{
    EditionInstallState, build_fts5_query, decode_html_entities, direction_for_language,
    find_ignore_ascii_case, starts_with_ignore_ascii_case,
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

// ── Domain Models ───────────────────────────────────────────────────────────

/// Metadata for a tafseer edition stored in SQLite.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TafseerEditionMeta {
    pub identifier: String,
    pub name: String,
    pub english_name: String,
    pub author_name: Option<String>,
    pub language: String,
    pub direction: TextDirection,
}

/// One entry in the unified Tafseer catalog manifest.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TafseerCatalogEntry {
    pub identifier: String,
    pub language: String,
    pub name: String,
    pub english_name: String,
    pub author_name: Option<String>,
    pub direction: TextDirection,
    pub install_state: EditionInstallState,
    pub is_recommended: bool,
    pub verse_count: u32,
    pub downloaded_at_ms: Option<i64>,
}

/// Input row for saving a batch of tafseer entries.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TafseerVerseInput {
    pub verse_key: VerseKey,
    pub text_html: String,
    pub group_verse_key: Option<String>,
    pub from_ayah: Option<u16>,
    pub to_ayah: Option<u16>,
}

/// Semantic inline span kind inside a tafseer paragraph (mirrors `tafseerHtmlParser.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum TafseerSpanKind {
    Text,
    Narrator,
    Hadith,
    QuranQuote,
    Reference,
}

/// One styled inline text span inside a parsed tafseer paragraph.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TafseerInlineSpan {
    pub kind: TafseerSpanKind,
    pub text: String,
}

/// One structured block section produced by [`parse_tafseer_html`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum TafseerSectionNode {
    Heading { level: u8, text: String },
    Paragraph { spans: Vec<TafseerInlineSpan> },
}

/// Sanitized & parsed representation of one tafseer passage.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SanitizedTafseer {
    pub sections: Vec<TafseerSectionNode>,
    pub plain_text: String,
}

/// One resolved tafseer entry returned for a verse.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct VerseTafseer {
    pub edition_id: String,
    pub edition_name: String,
    pub author_name: Option<String>,
    pub language: String,
    pub direction: TextDirection,
    pub surah_number: u16,
    pub from_ayah: u16,
    pub to_ayah: u16,
    pub group_verse_key: String,
    pub raw_html: String,
    pub plain_text: String,
    pub sections: Vec<TafseerSectionNode>,
}

/// Full-text search hit across installed tafaseer.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TafseerSearchHit {
    pub edition_id: String,
    pub edition_name: String,
    pub language: String,
    pub direction: TextDirection,
    pub surah_number: u16,
    pub from_ayah: u16,
    pub to_ayah: u16,
    pub group_verse_key: String,
    pub snippet: String,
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
    pub fn open(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let path_ref = path.as_ref();
        if let Some(parent) = path_ref.parent()
            && !parent.as_os_str().is_empty()
        {
            std::fs::create_dir_all(parent).map_err(|e| BayaanError::IoError {
                message: format!("failed to create directory '{}': {e}", parent.display()),
            })?;
        }
        let conn = Connection::open_with_flags(
            path_ref,
            OpenFlags::SQLITE_OPEN_READ_WRITE
                | OpenFlags::SQLITE_OPEN_CREATE
                | OpenFlags::SQLITE_OPEN_NO_MUTEX,
        )
        .map_err(map_db)?;
        Self::from_connection(conn)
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

    // ── Ingestion / Persistence ─────────────────────────────────────────────

    /// Atomically saves a full tafseer edition and indexes deduplicated groups in FTS5.
    pub fn save_tafseer_verses(
        &self,
        meta: &TafseerEditionMeta,
        verses: &[TafseerVerseInput],
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        if meta.identifier.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "tafseer identifier must be non-empty".to_owned(),
            });
        }

        let mut conn = lock_conn(&self.conn)?;
        let tx = conn.transaction().map_err(map_db)?;

        tx.execute(
            "DELETE FROM tafaseer WHERE identifier = ?1",
            [&meta.identifier],
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM tafaseer_fts WHERE identifier = ?1",
            [&meta.identifier],
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM tafseer_metadata WHERE identifier = ?1",
            [&meta.identifier],
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM tafseer_import_progress WHERE identifier = ?1",
            [&meta.identifier],
        )
        .map_err(map_db)?;
        // Whatever is saved here is no longer known to come from the recorded bundled file.
        tx.execute(
            "DELETE FROM bundled_sources WHERE identifier = ?1",
            [&meta.identifier],
        )
        .map_err(map_db)?;

        let mut inserted = 0usize;
        let mut indexed_groups: HashSet<String> = HashSet::new();
        {
            let mut insert_row = tx
                .prepare(
                    "INSERT OR REPLACE INTO tafaseer (
                        identifier, verse_key, surah_number, ayah_number,
                        text, group_verse_key, from_ayah, to_ayah
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                )
                .map_err(map_db)?;
            let mut insert_fts = tx
                .prepare(
                    "INSERT INTO tafaseer_fts (
                        identifier, group_verse_key, surah_number, from_ayah, to_ayah, plain_text
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                )
                .map_err(map_db)?;

            for v in verses {
                v.verse_key.validate()?;
                let vk_str = v.verse_key.as_key_string();
                let from_ayah = v.from_ayah.unwrap_or(v.verse_key.ayah);
                let to_ayah = v.to_ayah.unwrap_or(v.verse_key.ayah);
                let group_key = v
                    .group_verse_key
                    .clone()
                    .unwrap_or_else(|| format!("{}:{from_ayah}", v.verse_key.surah));

                insert_row
                    .execute((
                        &meta.identifier,
                        &vk_str,
                        i64::from(v.verse_key.surah),
                        i64::from(v.verse_key.ayah),
                        &v.text_html,
                        &group_key,
                        i64::from(from_ayah),
                        i64::from(to_ayah),
                    ))
                    .map_err(map_db)?;

                if indexed_groups.insert(group_key.clone()) {
                    let sanitized = sanitize_tafseer_html(&v.text_html);
                    insert_fts
                        .execute((
                            &meta.identifier,
                            &group_key,
                            i64::from(v.verse_key.surah),
                            i64::from(from_ayah),
                            i64::from(to_ayah),
                            &sanitized.plain_text,
                        ))
                        .map_err(map_db)?;
                }

                inserted += 1;
            }
        }

        let dir_str = match meta.direction {
            TextDirection::Ltr => "ltr",
            TextDirection::Rtl => "rtl",
        };
        tx.execute(
            "INSERT INTO tafseer_metadata (
                identifier, name, english_name, language, direction,
                downloaded_at, verse_count, author_name
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            (
                &meta.identifier,
                &meta.name,
                &meta.english_name,
                &meta.language,
                dir_str,
                downloaded_at_ms,
                inserted as i64,
                meta.author_name.as_deref(),
            ),
        )
        .map_err(map_db)?;

        tx.commit().map_err(map_db)?;
        Ok(inserted)
    }

    /// Incrementally saves or replaces ONE surah chapter (`1..=114`) of a tafseer edition
    /// in O(chapter_size) time without rewriting other already-imported surahs.
    ///
    /// Replaces only rows matching `(meta.identifier, surah)` in `tafaseer` and `tafaseer_fts`
    /// and updates `tafseer_metadata.verse_count` incrementally in O(1) via delta arithmetic.
    ///
    /// A new edition only counts as installed once all 114 surahs have been saved, so an
    /// interrupted download stays available for download (RN's `saveTafseer` writes the whole
    /// edition or nothing). Its saved surahs stay readable.
    pub fn save_tafseer_chapter(
        &self,
        meta: &TafseerEditionMeta,
        surah: u16,
        verses: &[TafseerVerseInput],
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        if meta.identifier.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "tafseer identifier must be non-empty".to_owned(),
            });
        }
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        for v in verses {
            v.verse_key.validate()?;
            if v.verse_key.surah != surah {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "save_tafseer_chapter(surah={surah}) received verse {}",
                        v.verse_key
                    ),
                });
            }
        }

        let mut conn = lock_conn(&self.conn)?;
        let tx = conn.transaction().map_err(map_db)?;

        let surah_i = i64::from(surah);
        let old_chapter_count: i64 = tx
            .query_row(
                "SELECT COUNT(*) FROM tafaseer WHERE identifier = ?1 AND surah_number = ?2",
                (&meta.identifier, surah_i),
                |row| row.get(0),
            )
            .map_err(map_db)?;

        tx.execute(
            "DELETE FROM tafaseer WHERE identifier = ?1 AND surah_number = ?2",
            (&meta.identifier, surah_i),
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM tafaseer_fts WHERE identifier = ?1 AND surah_number = ?2",
            (&meta.identifier, surah_i),
        )
        .map_err(map_db)?;

        let mut inserted = 0usize;
        let mut indexed_groups: HashSet<String> = HashSet::new();
        {
            let mut insert_row = tx
                .prepare(
                    "INSERT OR REPLACE INTO tafaseer (
                        identifier, verse_key, surah_number, ayah_number,
                        text, group_verse_key, from_ayah, to_ayah
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                )
                .map_err(map_db)?;
            let mut insert_fts = tx
                .prepare(
                    "INSERT INTO tafaseer_fts (
                        identifier, group_verse_key, surah_number, from_ayah, to_ayah, plain_text
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                )
                .map_err(map_db)?;

            for v in verses {
                let vk_str = v.verse_key.as_key_string();
                let from_ayah = v.from_ayah.unwrap_or(v.verse_key.ayah);
                let to_ayah = v.to_ayah.unwrap_or(v.verse_key.ayah);
                let group_key = v
                    .group_verse_key
                    .clone()
                    .unwrap_or_else(|| format!("{}:{from_ayah}", v.verse_key.surah));

                insert_row
                    .execute((
                        &meta.identifier,
                        &vk_str,
                        surah_i,
                        i64::from(v.verse_key.ayah),
                        &v.text_html,
                        &group_key,
                        i64::from(from_ayah),
                        i64::from(to_ayah),
                    ))
                    .map_err(map_db)?;

                if indexed_groups.insert(group_key.clone()) {
                    let sanitized = sanitize_tafseer_html(&v.text_html);
                    insert_fts
                        .execute((
                            &meta.identifier,
                            &group_key,
                            surah_i,
                            i64::from(from_ayah),
                            i64::from(to_ayah),
                            &sanitized.plain_text,
                        ))
                        .map_err(map_db)?;
                }

                inserted += 1;
            }
        }

        let dir_str = match meta.direction {
            TextDirection::Ltr => "ltr",
            TextDirection::Rtl => "rtl",
        };
        let inserted_i = i64::try_from(inserted).unwrap_or(i64::MAX);
        let delta = inserted_i.saturating_sub(old_chapter_count);
        tx.execute(
            "INSERT INTO tafseer_metadata (
                identifier, name, english_name, language, direction,
                downloaded_at, verse_count, author_name, is_complete
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, 0)
             ON CONFLICT(identifier) DO UPDATE SET
                name = excluded.name,
                english_name = excluded.english_name,
                language = excluded.language,
                direction = excluded.direction,
                downloaded_at = excluded.downloaded_at,
                verse_count = MAX(0, tafseer_metadata.verse_count + ?9),
                author_name = COALESCE(excluded.author_name, tafseer_metadata.author_name)",
            (
                &meta.identifier,
                &meta.name,
                &meta.english_name,
                &meta.language,
                dir_str,
                downloaded_at_ms,
                inserted_i,
                meta.author_name.as_deref(),
                delta,
            ),
        )
        .map_err(map_db)?;

        // Progress is recorded per saved surah, not per stored row: a surah whose entries are all
        // empty upstream (edition 157, surah 114) stores no rows.
        tx.execute(
            "INSERT OR IGNORE INTO tafseer_import_progress (identifier, surah_number)
             VALUES (?1, ?2)",
            (&meta.identifier, surah_i),
        )
        .map_err(map_db)?;
        tx.execute(
            "UPDATE tafseer_metadata SET is_complete = 1
              WHERE identifier = ?1
                AND (SELECT COUNT(*) FROM tafseer_import_progress WHERE identifier = ?1) = ?2",
            (&meta.identifier, SURAH_COUNT),
        )
        .map_err(map_db)?;

        tx.commit().map_err(map_db)?;
        Ok(inserted)
    }

    /// Parses a Quran.com v4 chapter JSON payload and persists ONLY that surah incrementally
    /// via [`Self::save_tafseer_chapter`] (O(chapter_size)).
    pub fn import_quran_com_chapter_json(
        &self,
        meta: &TafseerEditionMeta,
        surah: u16,
        chapter_json: &str,
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        let verses = Self::parse_quran_com_chapter_json(chapter_json)?;
        self.save_tafseer_chapter(meta, surah, &verses, downloaded_at_ms)
    }

    /// Parses ALL paginated Quran.com v4 chapter JSON responses (`page=1..N`) for a single
    /// surah, links empty/null grouped verses across page boundaries, and persists the full
    /// surah atomically in a single [`Self::save_tafseer_chapter`] transaction so earlier pages
    /// are never overwritten (`M8-B1`).
    pub fn import_quran_com_chapter_pages_json(
        &self,
        meta: &TafseerEditionMeta,
        surah: u16,
        pages_json: &[&str],
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        let verses = Self::parse_quran_com_chapter_pages_json(pages_json)?;
        self.save_tafseer_chapter(meta, surah, &verses, downloaded_at_ms)
    }

    /// Extracts `pagination.next_page` from a Quran.com v4 `/api/v4/tafsirs/{id}/by_chapter/{ch}`
    /// response payload (`None` on the final page or when `pagination.next_page` is `null`).
    pub fn extract_quran_com_next_page(page_json: &str) -> BayaanResult<Option<u32>> {
        let resp: RawQfTafsirResponse =
            serde_json::from_str(page_json).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to parse Quran.com tafsir JSON: {e}"),
            })?;
        Ok(resp
            .pagination
            .and_then(|p| p.next_page)
            .filter(|&next| next > 0))
    }

    /// Lists sorted surah numbers (`1..=114`) currently persisted for `edition_id`.
    pub fn installed_chapters(&self, edition_id: &str) -> BayaanResult<Vec<u16>> {
        let conn = lock_conn(&self.conn)?;
        let mut stmt = conn
            .prepare(
                "SELECT DISTINCT surah_number
                   FROM tafaseer
                  WHERE identifier = ?1
                  ORDER BY surah_number ASC",
            )
            .map_err(map_db)?;
        let rows = stmt
            .query_map([edition_id], |row| row.get::<_, i64>(0))
            .map_err(map_db)?;
        let mut out = Vec::new();
        for r in rows {
            let s = r.map_err(map_db)?;
            if let Ok(surah) = u16::try_from(s)
                && (1..=114).contains(&surah)
            {
                out.push(surah);
            }
        }
        Ok(out)
    }

    /// Expands & imports compact grouped tafseer JSON (`[{"s":1,"f":1,"t":1,"text":"..."}]`,
    /// such as `ibn-kathir-tafseer-compact.json`) into per-verse SQLite rows.
    pub fn import_compact_json_str(
        &self,
        meta: &TafseerEditionMeta,
        json: &str,
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        let compact: Vec<RawCompactTafseerEntry> =
            serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to parse compact tafseer JSON: {e}"),
            })?;

        let mut verses = Vec::with_capacity(compact.len() * 3);
        for entry in compact {
            let group_key = format!("{}:{}", entry.s, entry.f);
            for ayah in entry.f..=entry.t {
                if let Ok(vk) = VerseKey::new(entry.s, ayah) {
                    verses.push(TafseerVerseInput {
                        verse_key: vk,
                        text_html: entry.text.clone(),
                        group_verse_key: Some(group_key.clone()),
                        from_ayah: Some(entry.f),
                        to_ayah: Some(entry.t),
                    });
                }
            }
        }

        self.save_tafseer_verses(meta, &verses, downloaded_at_ms)
    }

    /// Imports Bayaan's bundled Ibn Kathir Abridged (`"169"`) from `ibn-kathir-tafseer-compact.json`.
    pub fn import_bundled_ibn_kathir_file(
        &self,
        path: impl AsRef<Path>,
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        let content = std::fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!("failed to read '{}': {e}", path.as_ref().display()),
        })?;
        let meta = bundled_ibn_kathir_meta();
        self.import_compact_json_str(&meta, &content, downloaded_at_ms)
    }

    /// Imports the bundled Ibn Kathir file unless this exact file is already imported, so that a
    /// text corrected in an app update reaches existing installs. Returns whether it imported;
    /// on an error the stored text is unchanged.
    pub fn import_bundled_ibn_kathir_if_changed(
        &self,
        path: impl AsRef<Path>,
        downloaded_at_ms: i64,
    ) -> BayaanResult<bool> {
        let path = path.as_ref();
        let (_, sha256) = sha256_hex_file(path)?;
        let stored: Option<String> = lock_conn(&self.conn)?
            .query_row(
                "SELECT s.sha256 FROM bundled_sources s
                   JOIN tafseer_metadata m ON m.identifier = s.identifier
                  WHERE s.identifier = ?1 AND m.is_complete = 1",
                [BUNDLED_IBN_KATHIR_ID],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_db)?;
        if stored.as_deref() == Some(sha256.as_str()) {
            return Ok(false);
        }

        self.import_bundled_ibn_kathir_file(path, downloaded_at_ms)?;
        lock_conn(&self.conn)?
            .execute(
                "INSERT OR REPLACE INTO bundled_sources (identifier, sha256) VALUES (?1, ?2)",
                [BUNDLED_IBN_KATHIR_ID, sha256.as_str()],
            )
            .map_err(map_db)?;
        Ok(true)
    }

    /// Parses a Quran.com v4 `/api/v4/tafsirs/{id}/by_chapter/{ch}` JSON response into
    /// grouped [`TafseerVerseInput`] records (handling empty/null grouped members identically
    /// to `QuranComTafsirProvider.ts`). A page that is not the last one is an error.
    pub fn parse_quran_com_chapter_json(
        chapter_json: &str,
    ) -> BayaanResult<Vec<TafseerVerseInput>> {
        Self::parse_quran_com_chapter_pages_json(&[chapter_json])
    }

    /// Parses one or more paginated Quran.com v4 `/api/v4/tafsirs/{id}/by_chapter/{ch}?page=N`
    /// JSON responses in page order into grouped [`TafseerVerseInput`] records, linking
    /// empty/null grouped members even when a commentary group spans across page boundaries.
    ///
    /// The last page must not name a next one. A surah saved without its last verses would show
    /// the commentary of an earlier verse for them.
    pub fn parse_quran_com_chapter_pages_json(
        pages_json: &[&str],
    ) -> BayaanResult<Vec<TafseerVerseInput>> {
        if pages_json.is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "tafseer chapter pages_json must be non-empty".to_owned(),
            });
        }

        let mut all_items: Vec<RawQfTafsirItem> = Vec::new();
        let mut missing_page = None;
        for page_json in pages_json {
            let resp: RawQfTafsirResponse =
                serde_json::from_str(page_json).map_err(|e| BayaanError::SerializationError {
                    message: format!("failed to parse Quran.com tafsir JSON: {e}"),
                })?;
            missing_page = resp.pagination.and_then(|p| p.next_page);
            all_items.extend(resp.tafsirs);
        }
        if let Some(page) = missing_page.filter(|&next| next > 0) {
            return Err(BayaanError::InvalidArgument {
                message: format!("tafseer chapter is truncated: page {page} is missing"),
            });
        }

        let mut groups: Vec<(VerseKey, String, Vec<VerseKey>)> = Vec::new();
        for item in all_items {
            let Ok(vk) = VerseKey::parse(&item.verse_key) else {
                continue;
            };
            let text_opt = item.text.filter(|t| !t.trim().is_empty());
            if let Some(text) = text_opt {
                groups.push((vk, text, vec![vk]));
            } else if let Some(last_group) = groups.last_mut()
                && last_group.0.surah == vk.surah
            {
                last_group.2.push(vk);
            }
        }

        let mut out = Vec::new();
        for (leader_vk, html, members) in groups {
            let from_ayah = leader_vk.ayah;
            let to_ayah = members.last().map_or(leader_vk.ayah, |m| m.ayah);
            let group_key = leader_vk.as_key_string();
            for member in members {
                out.push(TafseerVerseInput {
                    verse_key: member,
                    text_html: html.clone(),
                    group_verse_key: Some(group_key.clone()),
                    from_ayah: Some(from_ayah),
                    to_ayah: Some(to_ayah),
                });
            }
        }
        Ok(out)
    }

    /// Deletes an installed tafseer edition and its FTS5 search index rows.
    pub fn delete_tafseer(&self, edition_id: &str) -> BayaanResult<bool> {
        let mut conn = lock_conn(&self.conn)?;
        let tx = conn.transaction().map_err(map_db)?;
        tx.execute("DELETE FROM tafaseer WHERE identifier = ?1", [edition_id])
            .map_err(map_db)?;
        tx.execute(
            "DELETE FROM tafaseer_fts WHERE identifier = ?1",
            [edition_id],
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM tafseer_import_progress WHERE identifier = ?1",
            [edition_id],
        )
        .map_err(map_db)?;
        let deleted = tx
            .execute(
                "DELETE FROM tafseer_metadata WHERE identifier = ?1",
                [edition_id],
            )
            .map_err(map_db)?;
        tx.commit().map_err(map_db)?;
        Ok(deleted > 0)
    }

    // ── Catalog Manifest & Installation State ───────────────────────────────

    /// Returns the set of all fully installed tafseer IDs in SQLite.
    pub fn installed_edition_ids(&self) -> BayaanResult<HashSet<String>> {
        let conn = lock_conn(&self.conn)?;
        let mut stmt = conn
            .prepare("SELECT identifier FROM tafseer_metadata WHERE is_complete = 1")
            .map_err(map_db)?;
        let rows = stmt
            .query_map([], |row| row.get::<_, String>(0))
            .map_err(map_db)?;
        let mut out = HashSet::new();
        for r in rows {
            out.insert(r.map_err(map_db)?);
        }
        Ok(out)
    }

    /// Returns `true` if `edition_id` is fully installed offline in SQLite.
    pub fn is_installed(&self, edition_id: &str) -> BayaanResult<bool> {
        let conn = lock_conn(&self.conn)?;
        let found: Option<i64> = conn
            .query_row(
                "SELECT 1 FROM tafseer_metadata WHERE identifier = ?1 AND is_complete = 1 LIMIT 1",
                [edition_id],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_db)?;
        Ok(found.is_some())
    }

    /// Returns the persisted verse count for `edition_id` (counting the surahs saved so far for
    /// an incomplete download), or `None` if nothing is stored.
    pub fn edition_verse_count(&self, edition_id: &str) -> BayaanResult<Option<u32>> {
        let conn = lock_conn(&self.conn)?;
        let found: Option<i64> = conn
            .query_row(
                "SELECT verse_count FROM tafseer_metadata WHERE identifier = ?1 LIMIT 1",
                [edition_id],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_db)?;
        Ok(found.map(|n| u32::try_from(n.max(0)).unwrap_or(u32::MAX)))
    }

    /// Returns the unified Tafseer catalog manifest (all 20 curated editions + any custom
    /// downloaded editions), tagged with `Bundled`/`Installed`/`Available` and ranked for `user_lang`.
    pub fn catalog(
        &self,
        user_lang: Option<LanguageCode>,
    ) -> BayaanResult<Vec<TafseerCatalogEntry>> {
        let installed_meta = self.read_all_metadata()?;
        let mut seen = HashSet::new();
        let mut entries = Vec::with_capacity(AVAILABLE_TAFASEER.len() + installed_meta.len());

        for static_ed in &AVAILABLE_TAFASEER {
            seen.insert(static_ed.identifier);
            let db_row = installed_meta.get(static_ed.identifier);
            let is_complete = db_row.is_some_and(|m| m.is_complete);
            let install_state = match (static_ed.is_bundled, is_complete) {
                (true, true) => EditionInstallState::Bundled,
                (false, true) => EditionInstallState::Installed,
                (_, false) => EditionInstallState::Available,
            };
            entries.push(TafseerCatalogEntry {
                identifier: static_ed.identifier.to_owned(),
                language: static_ed.language.to_owned(),
                name: static_ed.name.to_owned(),
                english_name: static_ed.english_name.to_owned(),
                author_name: Some(static_ed.author_name.to_owned()),
                direction: static_ed.direction,
                install_state,
                is_recommended: user_lang
                    .is_some_and(|l| is_recommended_tafseer(static_ed.identifier, l)),
                verse_count: db_row.map_or(0, |m| m.verse_count),
                downloaded_at_ms: db_row.filter(|m| m.is_complete).map(|m| m.downloaded_at_ms),
            });
        }

        for (ident, row) in &installed_meta {
            if seen.contains(ident.as_str()) {
                continue;
            }
            entries.push(TafseerCatalogEntry {
                identifier: ident.clone(),
                language: row.meta.language.clone(),
                name: row.meta.name.clone(),
                english_name: row.meta.english_name.clone(),
                author_name: row.meta.author_name.clone(),
                direction: row.meta.direction,
                install_state: if !row.is_complete {
                    EditionInstallState::Available
                } else if ident == BUNDLED_TAFSEER_ID {
                    EditionInstallState::Bundled
                } else {
                    EditionInstallState::Installed
                },
                is_recommended: user_lang.is_some_and(|l| is_recommended_tafseer(ident, l)),
                verse_count: row.verse_count,
                downloaded_at_ms: row.is_complete.then_some(row.downloaded_at_ms),
            });
        }

        let target_lang_name = user_lang.map(language_english_name);
        entries.sort_by(|a, b| {
            let rank = |e: &TafseerCatalogEntry| -> (u8, u8, u8) {
                let rec = if e.is_recommended { 0 } else { 1 };
                let lang_match =
                    if target_lang_name.is_some_and(|n| e.language.eq_ignore_ascii_case(n)) {
                        0
                    } else {
                        1
                    };
                let state = match e.install_state {
                    EditionInstallState::Bundled => 0,
                    EditionInstallState::Installed => 1,
                    EditionInstallState::Available => 2,
                };
                (rec, lang_match, state)
            };
            rank(a)
                .cmp(&rank(b))
                .then_with(|| a.language.cmp(&b.language))
                .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
        });

        Ok(entries)
    }

    // ── Multi-Tafseer Query Engine ──────────────────────────────────────────

    /// Fetches one tafseer edition for `verse_key` (with nearest-previous group fallback in the
    /// same surah, matching `TafseerDbService.ts`), returning sanitized HTML sections + plain text.
    pub fn get_verse_tafseer(
        &self,
        verse_key: VerseKey,
        edition_id: &str,
    ) -> BayaanResult<Option<VerseTafseer>> {
        let mut results = self.get_verse_tafaseer(verse_key, &[edition_id])?;
        Ok(results.pop())
    }

    /// Queries MULTIPLE active tafaseer for `verse_key` in exact caller order.
    pub fn get_verse_tafaseer(
        &self,
        verse_key: VerseKey,
        edition_ids: &[&str],
    ) -> BayaanResult<Vec<VerseTafseer>> {
        verse_key.validate()?;
        if edition_ids.is_empty() {
            return Ok(Vec::new());
        }

        let meta_map = self.read_all_metadata()?;
        let vk_str = verse_key.as_key_string();
        let conn = lock_conn(&self.conn)?;

        let mut exact_stmt = conn
            .prepare(
                "SELECT text, surah_number, group_verse_key, from_ayah, to_ayah
                   FROM tafaseer
                  WHERE identifier = ?1 AND verse_key = ?2",
            )
            .map_err(map_db)?;
        let mut fallback_stmt = conn
            .prepare(
                "SELECT text, surah_number, group_verse_key, from_ayah, to_ayah
                   FROM tafaseer
                  WHERE identifier = ?1 AND surah_number = ?2 AND ayah_number < ?3
                  ORDER BY ayah_number DESC
                  LIMIT 1",
            )
            .map_err(map_db)?;

        let mut out = Vec::with_capacity(edition_ids.len());
        for &ed_id in edition_ids {
            let exact = exact_stmt
                .query_row((ed_id, &vk_str), |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, Option<String>>(2)?,
                        r.get::<_, Option<i64>>(3)?,
                        r.get::<_, Option<i64>>(4)?,
                    ))
                })
                .optional()
                .map_err(map_db)?;

            let row = match exact {
                Some(r) => Some(r),
                None => fallback_stmt
                    .query_row(
                        (ed_id, i64::from(verse_key.surah), i64::from(verse_key.ayah)),
                        |r| {
                            Ok((
                                r.get::<_, String>(0)?,
                                r.get::<_, i64>(1)?,
                                r.get::<_, Option<String>>(2)?,
                                r.get::<_, Option<i64>>(3)?,
                                r.get::<_, Option<i64>>(4)?,
                            ))
                        },
                    )
                    .optional()
                    .map_err(map_db)?,
            };

            let Some((raw_html, surah_i, group_opt, from_opt, to_opt)) = row else {
                continue;
            };

            let surah_number = u16::try_from(surah_i.max(1)).unwrap_or(verse_key.surah);
            let from_ayah = from_opt
                .and_then(|v| u16::try_from(v).ok())
                .unwrap_or(verse_key.ayah);
            let to_ayah = to_opt
                .and_then(|v| u16::try_from(v).ok())
                .unwrap_or(verse_key.ayah);
            let group_verse_key =
                group_opt.unwrap_or_else(|| format!("{surah_number}:{from_ayah}"));
            let sanitized = sanitize_tafseer_html(&raw_html);
            let (name, author_name, language, direction) =
                resolve_tafseer_display(ed_id, &meta_map);

            out.push(VerseTafseer {
                edition_id: ed_id.to_owned(),
                edition_name: name,
                author_name,
                language,
                direction,
                surah_number,
                from_ayah,
                to_ayah,
                group_verse_key,
                raw_html,
                plain_text: sanitized.plain_text,
                sections: sanitized.sections,
            });
        }

        Ok(out)
    }

    /// Full-text FTS5 search across installed tafaseer.
    pub fn search(
        &self,
        query: &str,
        edition_ids: Option<&[&str]>,
        limit: usize,
        offset: usize,
    ) -> BayaanResult<Vec<TafseerSearchHit>> {
        if limit == 0 {
            return Ok(Vec::new());
        }
        let Some(fts_query) = build_fts5_query(query) else {
            return Ok(Vec::new());
        };

        let meta_map = self.read_all_metadata()?;
        let conn = lock_conn(&self.conn)?;

        let mut sql = String::from(
            "SELECT identifier, group_verse_key, surah_number, from_ayah, to_ayah,
                    snippet(tafaseer_fts, 5, '«', '»', '…', 20)
               FROM tafaseer_fts
              WHERE tafaseer_fts MATCH ?1",
        );
        let mut params: Vec<rusqlite::types::Value> = vec![fts_query.into()];

        if let Some(ed_list) = edition_ids
            && !ed_list.is_empty()
        {
            let placeholders: Vec<String> = ed_list
                .iter()
                .map(|id| {
                    params.push((*id).to_owned().into());
                    format!("?{}", params.len())
                })
                .collect();
            sql.push_str(&format!(" AND identifier IN ({})", placeholders.join(",")));
        }

        params.push((limit as i64).into());
        let limit_idx = params.len();
        params.push((offset as i64).into());
        let offset_idx = params.len();
        sql.push_str(&format!(
            " ORDER BY bm25(tafaseer_fts), surah_number ASC, from_ayah ASC LIMIT ?{limit_idx} OFFSET ?{offset_idx}"
        ));

        let mut stmt = conn.prepare(&sql).map_err(map_db)?;
        let rows = stmt
            .query_map(rusqlite::params_from_iter(params), |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, i64>(2)?,
                    r.get::<_, i64>(3)?,
                    r.get::<_, i64>(4)?,
                    r.get::<_, String>(5)?,
                ))
            })
            .map_err(map_db)?;

        let mut out = Vec::new();
        for row in rows {
            let (ed_id, group_verse_key, surah_i, from_i, to_i, snippet) = row.map_err(map_db)?;
            let (name, _, language, direction) = resolve_tafseer_display(&ed_id, &meta_map);
            out.push(TafseerSearchHit {
                edition_id: ed_id,
                edition_name: name,
                language,
                direction,
                surah_number: u16::try_from(surah_i.max(1)).unwrap_or(1),
                from_ayah: u16::try_from(from_i.max(1)).unwrap_or(1),
                to_ayah: u16::try_from(to_i.max(1)).unwrap_or(1),
                group_verse_key,
                snippet,
            });
        }
        Ok(out)
    }

    fn read_all_metadata(&self) -> BayaanResult<HashMap<String, StoredTafseerMeta>> {
        let conn = lock_conn(&self.conn)?;
        let mut stmt = conn
            .prepare(
                "SELECT identifier, name, english_name, language, direction,
                        downloaded_at, verse_count, author_name, is_complete
                   FROM tafseer_metadata",
            )
            .map_err(map_db)?;
        let rows = stmt
            .query_map([], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, i64>(5)?,
                    r.get::<_, i64>(6)?,
                    r.get::<_, Option<String>>(7)?,
                    r.get::<_, bool>(8)?,
                ))
            })
            .map_err(map_db)?;

        let mut out = HashMap::new();
        for row in rows {
            let (
                identifier,
                name,
                english_name,
                language,
                dir_s,
                downloaded_at_ms,
                vc_i,
                author_name,
                is_complete,
            ) = row.map_err(map_db)?;
            let direction = if dir_s.trim().eq_ignore_ascii_case("rtl") {
                TextDirection::Rtl
            } else {
                TextDirection::Ltr
            };
            out.insert(
                identifier.clone(),
                StoredTafseerMeta {
                    meta: TafseerEditionMeta {
                        identifier,
                        name,
                        english_name,
                        author_name,
                        language,
                        direction,
                    },
                    downloaded_at_ms,
                    verse_count: u32::try_from(vc_i.max(0)).unwrap_or(0),
                    is_complete,
                },
            );
        }
        Ok(out)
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

/// Sanitizes tafseer HTML (removing `<script>`/`<style>` blocks and unsafe markup)
/// and parses it into structured [`TafseerSectionNode`] blocks plus clean `plain_text`.
pub fn sanitize_tafseer_html(html: &str) -> SanitizedTafseer {
    let stripped_unsafe = strip_script_and_style_blocks(html);
    let sections = parse_tafseer_sections(&stripped_unsafe);

    let mut plain_lines = Vec::with_capacity(sections.len());
    for section in &sections {
        match section {
            TafseerSectionNode::Heading { text, .. } => {
                if !text.is_empty() {
                    plain_lines.push(text.clone());
                }
            }
            TafseerSectionNode::Paragraph { spans } => {
                // Spans carry their own spacing, exactly as the apps draw them.
                let text: String = spans.iter().map(|s| s.text.as_str()).collect();
                if !text.is_empty() {
                    plain_lines.push(text);
                }
            }
        }
    }

    SanitizedTafseer {
        sections,
        plain_text: plain_lines.join("\n\n"),
    }
}

/// Parses sanitized tafseer HTML into structured headings & styled inline paragraphs
/// matching `Bayaan/utils/tafseerHtmlParser.ts`.
///
/// Concatenating a paragraph's span texts gives its text: a space next to a span boundary stays
/// in one of the two spans. HTML without block tags (Kurdish edition 804) is laid out with raw
/// newlines, so those are kept as `\n`; next to block tags a newline is only source formatting.
pub fn parse_tafseer_sections(html: &str) -> Vec<TafseerSectionNode> {
    let trimmed = html.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }

    let keep_newlines = find_next_block_tag(trimmed).is_none();
    let mut nodes: Vec<TafseerSectionNode> = Vec::new();
    let mut cursor = 0usize;

    while cursor < trimmed.len() {
        let rest = &trimmed[cursor..];
        let Some((open_rel, tag_name, content_start_rel, close_tag)) = find_next_block_tag(rest)
        else {
            break;
        };

        // Any loose content before this block tag
        let before = &rest[..open_rel];
        push_inline_paragraph(&mut nodes, before, keep_newlines);

        let after_open = &rest[content_start_rel..];
        if let Some(close_rel) = find_ignore_ascii_case(after_open, close_tag) {
            let inner = &after_open[..close_rel];
            match tag_name {
                "h1" => push_heading(&mut nodes, 1, inner),
                "h2" => push_heading(&mut nodes, 2, inner),
                "h3" => push_heading(&mut nodes, 3, inner),
                _ => push_inline_paragraph(&mut nodes, inner, keep_newlines),
            }
            cursor += content_start_rel + close_rel + close_tag.len();
        } else {
            // Unclosed tag — treat remainder gracefully as plain content
            push_inline_paragraph(&mut nodes, after_open, keep_newlines);
            cursor = trimmed.len();
        }
    }

    if cursor < trimmed.len() {
        push_inline_paragraph(&mut nodes, &trimmed[cursor..], keep_newlines);
    }

    nodes
}

fn find_next_block_tag(s: &str) -> Option<(usize, &'static str, usize, &'static str)> {
    let candidates: [(&str, &str); 6] = [
        ("h1", "</h1>"),
        ("h2", "</h2>"),
        ("h3", "</h3>"),
        ("p", "</p>"),
        ("li", "</li>"),
        ("blockquote", "</blockquote>"),
    ];

    let mut best: Option<(usize, &'static str, usize, &'static str)> = None;
    let bytes = s.as_bytes();
    let mut i = 0;

    while i < bytes.len() {
        if bytes[i] == b'<' {
            let rest = &s[i..];
            for &(tag, close) in &candidates {
                let open_prefix_len = 1 + tag.len();
                if rest.len() > open_prefix_len
                    && rest.is_char_boundary(open_prefix_len)
                    && rest[1..open_prefix_len].eq_ignore_ascii_case(tag)
                {
                    let next_byte = rest.as_bytes()[open_prefix_len];
                    if (next_byte == b'>' || next_byte.is_ascii_whitespace())
                        && let Some(gt) = rest.find('>')
                    {
                        best = Some((i, tag, i + gt + 1, close));
                        return best;
                    }
                }
            }
        }
        if let Some(ch) = s[i..].chars().next() {
            i += ch.len_utf8();
        } else {
            break;
        }
    }

    best
}

fn push_heading(nodes: &mut Vec<TafseerSectionNode>, level: u8, inner_html: &str) {
    let text = collapse_ws(&decode_html_entities(&strip_all_tags(inner_html)));
    if !text.is_empty() {
        nodes.push(TafseerSectionNode::Heading { level, text });
    }
}

fn push_inline_paragraph(nodes: &mut Vec<TafseerSectionNode>, html: &str, keep_newlines: bool) {
    let spans = parse_inline_spans(html, keep_newlines);
    if !spans.is_empty() {
        nodes.push(TafseerSectionNode::Paragraph { spans });
    }
}

fn parse_inline_spans(html: &str, keep_newlines: bool) -> Vec<TafseerInlineSpan> {
    let mut spans: Vec<TafseerInlineSpan> = Vec::new();
    let mut push = |kind: TafseerSpanKind, piece: &str| {
        let text = decode_html_entities(&strip_all_tags(piece));
        push_span(
            &mut spans,
            kind,
            &collapse_ws_keep_edges(&text, keep_newlines),
        );
    };
    let mut cursor = 0usize;

    while cursor < html.len() {
        let rest = &html[cursor..];
        let Some(span_rel) = find_ignore_ascii_case(rest, "<span") else {
            break;
        };
        push(TafseerSpanKind::Text, &rest[..span_rel]);

        let from_span = &rest[span_rel..];
        let Some(gt_rel) = from_span.find('>') else {
            cursor = html.len();
            break;
        };
        let open_tag = &from_span[..gt_rel];
        let kind = classify_span_class(&extract_class_attr(open_tag).unwrap_or_default());
        let after_open = &from_span[gt_rel + 1..];

        if let Some(close_rel) = find_ignore_ascii_case(after_open, "</span>") {
            push(kind, &after_open[..close_rel]);
            cursor += span_rel + gt_rel + 1 + close_rel + "</span>".len();
        } else {
            push(kind, after_open);
            cursor = html.len();
        }
    }

    if cursor < html.len() {
        push(TafseerSpanKind::Text, &html[cursor..]);
    }

    if let Some(last) = spans.last_mut() {
        last.text.truncate(last.text.trim_end().len());
    }
    spans
}

/// Appends a [`collapse_ws_keep_edges`] piece, keeping exactly one whitespace character between
/// two words on either side of a span boundary and none at the start of the paragraph.
fn push_span(spans: &mut Vec<TafseerInlineSpan>, kind: TafseerSpanKind, piece: &str) {
    let body = piece.trim_start();
    let leading = piece.chars().next().filter(|c| c.is_whitespace());
    let mut text = piece;
    match spans.last_mut() {
        None => text = body,
        Some(prev) if prev.text.ends_with([' ', '\n']) => {
            if leading == Some('\n') {
                prev.text.pop();
                prev.text.push('\n');
            }
            text = body;
        }
        Some(prev) if body.is_empty() => prev.text.extend(leading),
        Some(_) => {}
    }
    if !body.is_empty() {
        spans.push(TafseerInlineSpan {
            kind,
            text: text.to_owned(),
        });
    }
}

fn classify_span_class(class_name: &str) -> TafseerSpanKind {
    let lower = class_name.to_ascii_lowercase();
    if lower.contains("blue") {
        TafseerSpanKind::Narrator
    } else if lower.contains("red") {
        TafseerSpanKind::Hadith
    } else if lower.contains("arabic") || lower.contains("qpc-hafs") {
        TafseerSpanKind::QuranQuote
    } else if lower.contains("brown") || lower.contains("reference") {
        TafseerSpanKind::Reference
    } else {
        TafseerSpanKind::Text
    }
}

fn extract_class_attr(open_tag: &str) -> Option<String> {
    let idx = find_ignore_ascii_case(open_tag, "class=")?;
    let after = &open_tag[idx + "class=".len()..].trim_start();
    let quote = after.as_bytes().first().copied()?;
    if quote == b'"' || quote == b'\'' {
        let rest = &after[1..];
        let end = rest.find(quote as char)?;
        Some(rest[..end].to_owned())
    } else {
        let end = after
            .find(|c: char| c.is_whitespace() || c == '>')
            .unwrap_or(after.len());
        Some(after[..end].to_owned())
    }
}

fn strip_script_and_style_blocks(html: &str) -> String {
    let mut out = String::with_capacity(html.len());
    let mut cursor = 0usize;
    let bytes = html.as_bytes();

    while cursor < bytes.len() {
        if bytes[cursor] == b'<' {
            let rest = &html[cursor..];
            if starts_with_ignore_ascii_case(rest, "<script") {
                if let Some(end) = find_ignore_ascii_case(rest, "</script>") {
                    cursor += end + "</script>".len();
                    continue;
                } else {
                    break;
                }
            }
            if starts_with_ignore_ascii_case(rest, "<style") {
                if let Some(end) = find_ignore_ascii_case(rest, "</style>") {
                    cursor += end + "</style>".len();
                    continue;
                } else {
                    break;
                }
            }
        }
        if let Some(ch) = html[cursor..].chars().next() {
            out.push(ch);
            cursor += ch.len_utf8();
        } else {
            break;
        }
    }
    out
}

/// Tags that only style text: RN drops them without adding a space, so `(<b>x</b>)` stays tight.
const INLINE_TAGS: [&str; 12] = [
    "span", "b", "strong", "i", "em", "u", "a", "sup", "sub", "small", "font", "mark",
];

/// Removes every tag. A tag that is not in [`INLINE_TAGS`] (`<br>`, `<div>`) leaves a space.
fn strip_all_tags(html: &str) -> String {
    let mut out = String::with_capacity(html.len());
    let mut rest = html;
    while let Some(lt) = rest.find('<') {
        out.push_str(&rest[..lt]);
        let after = &rest[lt + 1..];
        let (tag, tail) = after.split_once('>').unwrap_or((after, ""));
        let name = tag
            .trim_start_matches('/')
            .split(|c: char| !c.is_ascii_alphanumeric())
            .next()
            .unwrap_or_default();
        if !INLINE_TAGS.iter().any(|t| t.eq_ignore_ascii_case(name)) {
            out.push(' ');
        }
        rest = tail;
    }
    out.push_str(rest);
    out
}

fn collapse_ws(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Collapses each whitespace run to one space without trimming the ends. With `keep_newlines`, a
/// run that contains a newline becomes one `\n` instead.
fn collapse_ws_keep_edges(s: &str, keep_newlines: bool) -> String {
    let mut out = String::with_capacity(s.len());
    let mut run: Option<char> = None;
    for ch in s.chars() {
        if ch.is_whitespace() {
            if keep_newlines && ch == '\n' {
                run = Some('\n');
            } else {
                run.get_or_insert(' ');
            }
        } else {
            out.extend(run.take());
            out.push(ch);
        }
    }
    out.extend(run);
    out
}

// ── Private Helpers ─────────────────────────────────────────────────────────

struct StoredTafseerMeta {
    meta: TafseerEditionMeta,
    downloaded_at_ms: i64,
    verse_count: u32,
    /// `false` while a surah-by-surah download has not saved all 114 surahs.
    is_complete: bool,
}

#[derive(Debug, Deserialize)]
struct RawCompactTafseerEntry {
    s: u16,
    f: u16,
    t: u16,
    text: String,
}

#[derive(Debug, Deserialize)]
struct RawQfPagination {
    #[serde(default)]
    next_page: Option<u32>,
}

#[derive(Debug, Deserialize)]
struct RawQfTafsirResponse {
    #[serde(default)]
    tafsirs: Vec<RawQfTafsirItem>,
    #[serde(default)]
    pagination: Option<RawQfPagination>,
}

#[derive(Debug, Deserialize)]
struct RawQfTafsirItem {
    verse_key: String,
    #[serde(default)]
    text: Option<String>,
}

fn resolve_tafseer_display(
    ed_id: &str,
    meta_map: &HashMap<String, StoredTafseerMeta>,
) -> (String, Option<String>, String, TextDirection) {
    if let Some(m) = meta_map.get(ed_id) {
        let author = m.meta.author_name.clone().or_else(|| {
            AVAILABLE_TAFASEER
                .iter()
                .find(|e| e.identifier == ed_id)
                .map(|e| e.author_name.to_owned())
        });
        return (
            m.meta.name.clone(),
            author,
            m.meta.language.clone(),
            m.meta.direction,
        );
    }
    if let Some(s) = AVAILABLE_TAFASEER.iter().find(|e| e.identifier == ed_id) {
        return (
            s.name.to_owned(),
            Some(s.author_name.to_owned()),
            s.language.to_owned(),
            s.direction,
        );
    }
    (
        ed_id.to_owned(),
        None,
        "Arabic".to_owned(),
        direction_for_language("ar"),
    )
}

const fn language_english_name(lang: LanguageCode) -> &'static str {
    match lang {
        LanguageCode::En => "English",
        LanguageCode::Ar => "Arabic",
        LanguageCode::Id => "Indonesian",
        LanguageCode::Ur => "Urdu",
        LanguageCode::Tr => "Turkish",
        LanguageCode::Fr => "French",
        LanguageCode::Bn => "Bengali",
        LanguageCode::Ms => "Malay",
        LanguageCode::Fa => "Persian",
        LanguageCode::Es => "Spanish",
        LanguageCode::De => "German",
        LanguageCode::Ru => "Russian",
        LanguageCode::Hi => "Hindi",
        LanguageCode::Sw => "Swahili",
        LanguageCode::Ha => "Hausa",
        LanguageCode::Uz => "Uzbek",
        LanguageCode::Bs => "Bosnian",
        LanguageCode::Nl => "Dutch",
        LanguageCode::Ml => "Malayalam",
        LanguageCode::Ta => "Tamil",
    }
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
