//! The additive v2 schema migration and the idempotent M7 schema extensions.

use super::split_verse_range_tag;
use crate::rn_annotations::REWAYAH_PERSISTED_ID_MIGRATIONS;
use crate::sqlite::{column_exists, map_sqlite_err};
use bayaan_models::BayaanResult;
use rusqlite::Connection;

// ── Schema v2 Migration Helper ──────────────────────────────────────────────

pub(crate) fn run_v2_migration(conn: &mut Connection) -> BayaanResult<()> {
    let tx = conn.transaction().map_err(map_sqlite_err)?;

    tx.execute_batch(
        "CREATE TABLE IF NOT EXISTS bookmark_folders (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            color TEXT NOT NULL DEFAULT '#10B981',
            icon TEXT,
            sort_order INTEGER NOT NULL DEFAULT 0,
            created_at_ms INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL
         );

         CREATE TABLE IF NOT EXISTS favorite_surahs (
            id TEXT PRIMARY KEY,
            surah_number INTEGER NOT NULL,
            reciter_id TEXT NOT NULL DEFAULT '',
            rewayat_id TEXT NOT NULL DEFAULT '',
            user_recitation_id TEXT,
            created_at_ms INTEGER NOT NULL,
            UNIQUE(surah_number, reciter_id, rewayat_id)
         );
         CREATE INDEX IF NOT EXISTS idx_favorite_surahs_surah
            ON favorite_surahs(surah_number);

         CREATE TABLE IF NOT EXISTS favorite_adhkar (
            dhikr_id TEXT PRIMARY KEY,
            created_at_ms INTEGER NOT NULL
         );

         CREATE TABLE IF NOT EXISTS tasbih_daily_counts (
            dhikr_key TEXT NOT NULL,
            date_ymd TEXT NOT NULL,
            count INTEGER NOT NULL DEFAULT 0,
            target_count INTEGER NOT NULL DEFAULT 1,
            completed INTEGER NOT NULL DEFAULT 0,
            updated_at_ms INTEGER NOT NULL,
            PRIMARY KEY (dhikr_key, date_ymd)
         );
         CREATE INDEX IF NOT EXISTS idx_tasbih_daily_date
            ON tasbih_daily_counts(date_ymd);

         CREATE TABLE IF NOT EXISTS listening_history (
            id TEXT PRIMARY KEY,
            reciter_id TEXT NOT NULL,
            rewayat_id TEXT NOT NULL DEFAULT '',
            surah_number INTEGER NOT NULL DEFAULT 0,
            position_ms INTEGER NOT NULL DEFAULT 0,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            is_user_upload INTEGER NOT NULL DEFAULT 0,
            user_recitation_id TEXT,
            title_override TEXT,
            artist_override TEXT,
            play_count INTEGER NOT NULL DEFAULT 1,
            updated_at_ms INTEGER NOT NULL
         );
         CREATE INDEX IF NOT EXISTS idx_listening_history_updated
            ON listening_history(updated_at_ms DESC);
         CREATE INDEX IF NOT EXISTS idx_listening_history_reciter_surah
            ON listening_history(reciter_id, rewayat_id, surah_number);

         CREATE TABLE IF NOT EXISTS khatmah_plans (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            start_page INTEGER NOT NULL DEFAULT 1,
            end_page INTEGER NOT NULL DEFAULT 604,
            current_page INTEGER NOT NULL DEFAULT 1,
            target_days INTEGER NOT NULL,
            start_date_ymd TEXT NOT NULL,
            completed_at_ms INTEGER,
            is_active INTEGER NOT NULL DEFAULT 1,
            rewayah TEXT NOT NULL DEFAULT 'hafs',
            reminder_time TEXT,
            created_at_ms INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL
         );
         CREATE INDEX IF NOT EXISTS idx_khatmah_plans_active
            ON khatmah_plans(is_active, updated_at_ms DESC);

         CREATE TABLE IF NOT EXISTS khatmah_daily_logs (
            id TEXT PRIMARY KEY,
            plan_id TEXT NOT NULL,
            date_ymd TEXT NOT NULL,
            from_page INTEGER NOT NULL,
            to_page INTEGER NOT NULL,
            pages_read INTEGER NOT NULL,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            logged_at_ms INTEGER NOT NULL,
            FOREIGN KEY (plan_id) REFERENCES khatmah_plans(id) ON DELETE CASCADE
         );
         CREATE INDEX IF NOT EXISTS idx_khatmah_logs_plan_date
            ON khatmah_daily_logs(plan_id, date_ymd);
         CREATE INDEX IF NOT EXISTS idx_khatmah_logs_date
            ON khatmah_daily_logs(date_ymd);

         CREATE TABLE IF NOT EXISTS custom_reciters (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            image_uri TEXT,
            created_at_ms INTEGER NOT NULL
         );

         CREATE TABLE IF NOT EXISTS user_uploads (
            id TEXT PRIMARY KEY,
            local_path TEXT NOT NULL,
            original_filename TEXT NOT NULL,
            title TEXT,
            reciter_id TEXT,
            custom_reciter_id TEXT,
            surah_number INTEGER,
            start_verse INTEGER,
            end_verse INTEGER,
            duration_ms INTEGER,
            upload_type TEXT,
            category TEXT,
            rewayah TEXT,
            style TEXT,
            recording_type TEXT,
            is_personal INTEGER NOT NULL DEFAULT 0,
            created_at_ms INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL,
            FOREIGN KEY (custom_reciter_id) REFERENCES custom_reciters(id) ON DELETE SET NULL
         );
         CREATE INDEX IF NOT EXISTS idx_user_uploads_surah
            ON user_uploads(surah_number);
         CREATE INDEX IF NOT EXISTS idx_user_uploads_reciter
            ON user_uploads(reciter_id);
         CREATE INDEX IF NOT EXISTS idx_user_uploads_custom_reciter
            ON user_uploads(custom_reciter_id);

         CREATE TABLE IF NOT EXISTS offline_downloads (
            pack_id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            status TEXT NOT NULL,
            bytes_downloaded INTEGER NOT NULL DEFAULT 0,
            total_bytes INTEGER NOT NULL DEFAULT 0,
            local_path TEXT,
            sha256 TEXT,
            metadata_json TEXT NOT NULL DEFAULT '{}',
            error_message TEXT,
            created_at_ms INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL
         );
         CREATE INDEX IF NOT EXISTS idx_offline_downloads_kind_status
            ON offline_downloads(kind, status);

         CREATE TABLE IF NOT EXISTS user_preferences (
            key TEXT PRIMARY KEY,
            value_json TEXT NOT NULL,
            updated_at_ms INTEGER NOT NULL
         );",
    )
    .map_err(map_sqlite_err)?;

    if !crate::sqlite::column_exists(&tx, "playlist_items", "user_recitation_id")? {
        tx.execute_batch("ALTER TABLE playlist_items ADD COLUMN user_recitation_id TEXT;")
            .map_err(map_sqlite_err)?;
    }

    tx.execute_batch("PRAGMA user_version = 2;")
        .map_err(map_sqlite_err)?;
    tx.commit().map_err(map_sqlite_err)?;
    Ok(())
}

/// Idempotent additive M7 schema extensions preserving `PRAGMA user_version = 3` compatibility:
/// - `rewayah_id` on `bookmarks`, `verse_notes`, `verse_highlights` (+ NULL backfill & slug rename)
/// - `verse_keys` comma-separated Hafs anchors on `verse_notes`
/// - Upload-isolated partial unique indexes on `favorite_surahs`
/// - `search_history` table (for M5) & `share_extension_handoffs` table (for iOS ShareExtension)
/// - `idx_user_uploads_type` index (`uploads.db` parity)
pub(crate) fn ensure_m7_schema(conn: &mut Connection) -> BayaanResult<()> {
    let tx = conn.transaction().map_err(map_sqlite_err)?;

    // 1. Additive rewayah_id & multi-verse note anchor columns
    for (table, col, ddl) in [
        (
            "bookmarks",
            "rewayah_id",
            "ALTER TABLE bookmarks ADD COLUMN rewayah_id TEXT NOT NULL DEFAULT 'hafs';",
        ),
        (
            "verse_notes",
            "verse_keys",
            "ALTER TABLE verse_notes ADD COLUMN verse_keys TEXT;",
        ),
        (
            "verse_notes",
            "rewayah_id",
            "ALTER TABLE verse_notes ADD COLUMN rewayah_id TEXT NOT NULL DEFAULT 'hafs';",
        ),
        (
            "verse_highlights",
            "rewayah_id",
            "ALTER TABLE verse_highlights ADD COLUMN rewayah_id TEXT NOT NULL DEFAULT 'hafs';",
        ),
    ] {
        if !column_exists(&tx, table, col)? {
            tx.execute_batch(ddl).map_err(map_sqlite_err)?;
        }
    }

    // Backfill NULLs & rename pre-canonical TestFlight slugs idempotently
    for table in ["bookmarks", "verse_notes", "verse_highlights"] {
        tx.execute(
            &format!(
                "UPDATE {table} SET rewayah_id = 'hafs' WHERE rewayah_id IS NULL OR rewayah_id = ''"
            ),
            [],
        )
        .map_err(map_sqlite_err)?;
        for (old_id, new_id) in REWAYAH_PERSISTED_ID_MIGRATIONS {
            tx.execute(
                &format!("UPDATE {table} SET rewayah_id = ?1 WHERE rewayah_id = ?2"),
                (new_id, old_id),
            )
            .map_err(map_sqlite_err)?;
        }
    }

    // Range notes used to be saved with their verses in a `verse_keys:` tag that nothing read.
    let tagged: Vec<(String, String)> = {
        let mut stmt = tx
            .prepare(
                "SELECT id, tags_json FROM verse_notes
                  WHERE COALESCE(verse_keys, '') = '' AND tags_json LIKE '%\"verse_keys:%'",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))
            .map_err(map_sqlite_err)?;
        rows.collect::<Result<_, _>>().map_err(map_sqlite_err)?
    };
    for (id, tags_json) in tagged {
        if let Ok(tags) = serde_json::from_str::<Vec<String>>(&tags_json)
            && let Some((verse_keys, rest)) = split_verse_range_tag(&tags)
            && let Ok(rest_json) = serde_json::to_string(&rest)
        {
            tx.execute(
                "UPDATE verse_notes SET verse_keys = ?1, tags_json = ?2 WHERE id = ?3",
                (verse_keys, rest_json, id),
            )
            .map_err(map_sqlite_err)?;
        }
    }

    // 2. Rebuild `favorite_surahs` if the legacy 3-column UNIQUE(surah_number, reciter_id, rewayat_id)
    //    constraint exists so personal uploads never collide with catalogue recitations.
    if has_legacy_favorite_surahs_unique(&tx)? {
        tx.execute_batch(
            "DROP TABLE IF EXISTS favorite_surahs_rebuild;
             CREATE TABLE favorite_surahs_rebuild (
                 id TEXT PRIMARY KEY,
                 surah_number INTEGER NOT NULL,
                 reciter_id TEXT NOT NULL DEFAULT '',
                 rewayat_id TEXT NOT NULL DEFAULT '',
                 user_recitation_id TEXT,
                 created_at_ms INTEGER NOT NULL
             );
             INSERT INTO favorite_surahs_rebuild (
                 id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
             )
             SELECT id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
               FROM favorite_surahs;
             DROP TABLE favorite_surahs;
             ALTER TABLE favorite_surahs_rebuild RENAME TO favorite_surahs;",
        )
        .map_err(map_sqlite_err)?;
    }

    tx.execute_batch(
        "CREATE INDEX IF NOT EXISTS idx_favorite_surahs_surah
            ON favorite_surahs(surah_number);
         CREATE UNIQUE INDEX IF NOT EXISTS idx_favorite_surahs_catalogue_unique
            ON favorite_surahs(surah_number, reciter_id, rewayat_id)
            WHERE user_recitation_id IS NULL OR user_recitation_id = '';
         CREATE UNIQUE INDEX IF NOT EXISTS idx_favorite_surahs_upload_unique
            ON favorite_surahs(user_recitation_id)
            WHERE user_recitation_id IS NOT NULL AND user_recitation_id != '';

         CREATE INDEX IF NOT EXISTS idx_user_uploads_type
            ON user_uploads(upload_type);

         CREATE TABLE IF NOT EXISTS search_history (
            scope TEXT NOT NULL,
            query TEXT NOT NULL,
            query_norm TEXT NOT NULL,
            payload_json TEXT,
            updated_at_ms INTEGER NOT NULL,
            PRIMARY KEY (scope, query_norm)
         );
         CREATE INDEX IF NOT EXISTS idx_search_history_scope_updated
            ON search_history(scope, updated_at_ms DESC);

         CREATE TABLE IF NOT EXISTS share_extension_handoffs (
            id TEXT PRIMARY KEY,
            nonce TEXT,
            app_group_id TEXT NOT NULL,
            defaults_key TEXT NOT NULL,
            redirect_type TEXT,
            files_json TEXT NOT NULL,
            skipped_non_audio_count INTEGER NOT NULL DEFAULT 0,
            received_at_ms INTEGER NOT NULL,
            processed_at_ms INTEGER
         );
         CREATE UNIQUE INDEX IF NOT EXISTS idx_share_extension_handoffs_nonce
            ON share_extension_handoffs(nonce)
            WHERE nonce IS NOT NULL AND nonce != '';
         CREATE INDEX IF NOT EXISTS idx_share_extension_handoffs_pending
            ON share_extension_handoffs(processed_at_ms, received_at_ms ASC);",
    )
    .map_err(map_sqlite_err)?;

    tx.commit().map_err(map_sqlite_err)?;
    Ok(())
}

fn has_legacy_favorite_surahs_unique(conn: &Connection) -> BayaanResult<bool> {
    let mut stmt = conn
        .prepare("SELECT name, \"unique\", origin FROM pragma_index_list('favorite_surahs')")
        .map_err(map_sqlite_err)?;
    let indexes: Vec<(String, i64, String)> = stmt
        .query_map([], |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)))
        .map_err(map_sqlite_err)?
        .collect::<Result<Vec<_>, _>>()
        .map_err(map_sqlite_err)?;

    for (name, unique, origin) in indexes {
        if origin != "u" || unique != 1 {
            continue;
        }
        let mut info_stmt = conn
            .prepare("SELECT name FROM pragma_index_info(?1)")
            .map_err(map_sqlite_err)?;
        let cols: Vec<String> = info_stmt
            .query_map([&name], |row| row.get::<_, String>(0))
            .map_err(map_sqlite_err)?
            .collect::<Result<Vec<_>, _>>()
            .map_err(map_sqlite_err)?;
        if cols == ["surah_number", "reciter_id", "rewayat_id"] {
            return Ok(true);
        }
    }
    Ok(false)
}
