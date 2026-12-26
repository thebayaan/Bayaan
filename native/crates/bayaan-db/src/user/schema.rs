//! Versioned schema migrations tracked through `PRAGMA user_version`.

use crate::sqlite::map_sqlite_err;
use bayaan_models::BayaanResult;
use rusqlite::Connection;

// ── Schema Migrations (`PRAGMA user_version`) ───────────────────────────────

pub(super) fn run_migrations(conn: &mut Connection) -> BayaanResult<()> {
    let current: i64 = conn
        .pragma_query_value(None, "user_version", |row| row.get(0))
        .map_err(map_sqlite_err)?;

    if current < 1 {
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        tx.execute_batch(
            "CREATE TABLE IF NOT EXISTS user_meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
             );

             CREATE TABLE IF NOT EXISTS bookmarks (
                id TEXT PRIMARY KEY,
                verse_key TEXT NOT NULL UNIQUE,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                page_number INTEGER,
                folder_id TEXT,
                label TEXT,
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL
             );
             CREATE INDEX IF NOT EXISTS idx_bookmarks_surah
                ON bookmarks(surah_number, ayah_number);

             CREATE TABLE IF NOT EXISTS verse_notes (
                id TEXT PRIMARY KEY,
                verse_key TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                body TEXT NOT NULL,
                tags_json TEXT NOT NULL DEFAULT '[]',
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL
             );
             CREATE INDEX IF NOT EXISTS idx_verse_notes_verse
                ON verse_notes(verse_key);
             CREATE INDEX IF NOT EXISTS idx_verse_notes_surah
                ON verse_notes(surah_number, ayah_number);

             CREATE TABLE IF NOT EXISTS verse_highlights (
                id TEXT PRIMARY KEY,
                verse_key TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                page_number INTEGER,
                word_from INTEGER,
                word_to INTEGER,
                color_hex TEXT NOT NULL,
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL
             );
             CREATE INDEX IF NOT EXISTS idx_verse_highlights_verse
                ON verse_highlights(verse_key);
             CREATE INDEX IF NOT EXISTS idx_verse_highlights_surah
                ON verse_highlights(surah_number, ayah_number);
             CREATE INDEX IF NOT EXISTS idx_verse_highlights_page
                ON verse_highlights(page_number);

             CREATE TABLE IF NOT EXISTS reading_progress (
                id TEXT PRIMARY KEY,
                last_page INTEGER NOT NULL,
                last_verse_key TEXT,
                rewayah TEXT NOT NULL DEFAULT 'hafs',
                scroll_offset REAL NOT NULL DEFAULT 0.0,
                pages_read_json TEXT NOT NULL DEFAULT '[]',
                khatm_count INTEGER NOT NULL DEFAULT 0,
                updated_at_ms INTEGER NOT NULL
             );

             CREATE TABLE IF NOT EXISTS favorite_reciters (
                reciter_id TEXT PRIMARY KEY,
                rewayat_id TEXT,
                created_at_ms INTEGER NOT NULL
             );

             CREATE TABLE IF NOT EXISTS playlists (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                description TEXT,
                color TEXT NOT NULL,
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL
             );

             CREATE TABLE IF NOT EXISTS playlist_items (
                id TEXT PRIMARY KEY,
                playlist_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                reciter_id TEXT NOT NULL,
                rewayat_id TEXT,
                order_index INTEGER NOT NULL,
                added_at_ms INTEGER NOT NULL,
                FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE
             );
             CREATE INDEX IF NOT EXISTS idx_playlist_items_playlist
                ON playlist_items(playlist_id, order_index);

             CREATE TABLE IF NOT EXISTS downloaded_surahs (
                reciter_id TEXT NOT NULL,
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                local_path TEXT NOT NULL,
                file_size_bytes INTEGER NOT NULL,
                downloaded_at_ms INTEGER NOT NULL,
                PRIMARY KEY (reciter_id, rewayat_id, surah_number)
             );
             CREATE INDEX IF NOT EXISTS idx_downloaded_surahs_reciter
                ON downloaded_surahs(reciter_id, surah_number);

             PRAGMA user_version = 1;",
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
    }

    if current < 2 {
        crate::user_v2::run_v2_migration(conn)?;
    }

    if current < 3 {
        crate::recitation_log::run_v3_migration(conn)?;
    }

    // Additive, idempotent M7 schema extensions (rewayah_id / verse_keys columns,
    // upload-isolated favorite_surahs indexes, search_history & share_extension_handoffs tables)
    // preserving PRAGMA user_version = 3 compatibility.
    crate::user_v2::ensure_m7_schema(conn)?;
    crate::user_v2::ensure_surah_listening_schema(conn)?;

    Ok(())
}
