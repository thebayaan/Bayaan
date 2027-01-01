//! The migration runner: public entry points, stage order, the `migration_journal` tables
//! and checksums, the finalize stage and `user_meta` bookkeeping.

use super::*;

// ── UserDb Migration & Verification Entry Points ────────────────────────────

impl UserDb {
    /// Returns `true` if `migrate_rn_v2_bundle` has completed on this database.
    pub fn is_full_v2_migration_completed(&self) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare("SELECT value FROM user_meta WHERE key = 'migration_v2_full_completed'")
            .map_err(map_sqlite_err)?;
        let mut rows = stmt.query([]).map_err(map_sqlite_err)?;
        if let Some(row) = rows.next().map_err(map_sqlite_err)? {
            let val: String = row.get(0).map_err(map_sqlite_err)?;
            return Ok(val == "1");
        }
        Ok(false)
    }

    /// Runs a complete, non-destructive, transactional, idempotent RN v2 -> Bayaan 4.0
    /// migration across all 8 legacy SQLite databases, AsyncStorage/RKStorage, MMKV v4
    /// store maps, and iOS/Android widget state.
    pub fn migrate_rn_v2_bundle(
        &self,
        bundle: &RnV2MigrationBundle,
    ) -> BayaanResult<RnV2FullMigrationReport> {
        self.migrate_rn_v2_bundle_with_options(bundle, None, |_| {})
    }

    /// Runs the transactional, journaled RN v2 -> Bayaan 4.0 migration with inter-stage
    /// cancellation (`AtomicBool`) and strictly monotonic progress callbacks.
    ///
    /// If `cancel` becomes `true` before any stage begins, returns `Err(BayaanError::Cancelled)`
    /// leaving all previously committed stages durable in `migration_journal` and the interrupted
    /// stage cleanly untouched so a subsequent retry resumes seamlessly.
    pub fn migrate_rn_v2_bundle_with_options<F>(
        &self,
        bundle: &RnV2MigrationBundle,
        cancel: Option<&AtomicBool>,
        mut on_progress: F,
    ) -> BayaanResult<RnV2FullMigrationReport>
    where
        F: FnMut(MigrationProgressUpdate),
    {
        self.ensure_migration_tables()?;

        let mut report = RnV2FullMigrationReport::default();
        let total_stages = MigrationStage::ALL.len() as u32;

        // Pre-compute the merged KV map & effective language/consent once (read-only).
        let mut skipped_sources = bundle.unreadable_sources.clone();
        let bundle = &without_damaged_user_databases(bundle, &mut skipped_sources)?;
        let merged_kv = collect_legacy_kv_map(bundle, &mut skipped_sources)?;
        let account = shown_account_scope(bundle, &merged_kv)?;
        let bundle = &with_account_reading_place(bundle, account.as_deref());

        for stage in MigrationStage::ALL {
            check_cancel(cancel)?;
            on_progress(MigrationProgressUpdate::for_step(
                stage,
                stage.zero_based_index(),
                total_stages,
            ));
            check_cancel(cancel)?;

            match stage {
                MigrationStage::VerseAnnotations => {
                    self.run_stage_verse_annotations(bundle, account.as_deref(), &mut report)?;
                }
                MigrationStage::Playlists => {
                    self.run_stage_playlists(bundle, &merged_kv, &mut report)?;
                }
                MigrationStage::Adhkar => {
                    self.run_stage_adhkar(bundle, &mut report)?;
                }
                MigrationStage::Uploads => {
                    self.run_stage_uploads(bundle, &mut report)?;
                }
                MigrationStage::RecitationLog => {
                    self.run_stage_recitation_log(bundle, &mut report)?;
                }
                MigrationStage::TimestampsCache => {
                    self.run_downloadable_stage(
                        stage,
                        &[("timestamps_v5.db", bundle.timestamps_v5_db.as_deref())],
                        bundle.migrated_at_ms,
                        &mut report,
                        |report| self.run_stage_timestamps_v5(bundle, report),
                    )?;
                }
                MigrationStage::OfflineEditions => {
                    self.run_downloadable_stage(
                        stage,
                        &[
                            ("tafaseer.db", bundle.tafaseer_db.as_deref()),
                            ("translations.db", bundle.translations_db.as_deref()),
                        ],
                        bundle.migrated_at_ms,
                        &mut report,
                        |report| self.run_stage_offline_editions(bundle, report),
                    )?;
                }
                MigrationStage::KeyValueAndMmkv => {
                    self.run_stage_key_value_and_mmkv(
                        bundle,
                        &merged_kv,
                        &skipped_sources,
                        &mut report,
                    )?;
                }
                MigrationStage::WidgetsAndAppGroup => {
                    self.run_stage_widgets_and_app_group(bundle, &mut report)?;
                }
                MigrationStage::Finalize => {
                    self.run_stage_finalize(bundle, &merged_kv)?;
                }
            }
        }

        on_progress(MigrationProgressUpdate::for_step(
            MigrationStage::Finalize,
            total_stages,
            total_stages,
        ));
        Ok(report)
    }

    /// End-to-end pure-Rust iOS React Native v2.x upgrade migrator: reads MMKVCore 2.4.0 Meta v4
    /// (App Group root primary + `<Documents>/mmkv` fallback), `RCTAsyncLocalStorage_V1` (inline +
    /// MD5 overflow files), all 8 legacy SQLite DBs, and App Group `UserDefaults` JSON in strictly
    /// read-only mode, executing inside 10 atomic `BEGIN IMMEDIATE` journaled stages.
    pub fn migrate_ios_rn_v2<F>(
        &self,
        paths: &IosMigrationPaths,
        migrated_at_ms: i64,
        cancel: Option<&AtomicBool>,
        on_progress: F,
    ) -> BayaanResult<RnV2FullMigrationReport>
    where
        F: FnMut(MigrationProgressUpdate),
    {
        check_cancel(cancel)?;
        let bundle = load_ios_rn_v2_bundle(paths, migrated_at_ms)?;
        self.migrate_rn_v2_bundle_with_options(&bundle, cancel, on_progress)
    }

    /// End-to-end pure-Rust iOS React Native v2.x verification checking every source category,
    /// `RECITER_MERGES` invariant, `rewayah_id` canonicalization, journal completeness, and
    /// read-only on-disk media continuity.
    pub fn verify_ios_rn_v2_migration(
        &self,
        paths: &IosMigrationPaths,
    ) -> BayaanResult<MigrationVerificationReport> {
        let ts = self.latest_migration_journal_timestamp_ms()?.unwrap_or(0);
        let bundle = load_ios_rn_v2_bundle(paths, ts)?;
        self.verify_rn_v2_migration(&bundle)
    }

    /// End-to-end pure-Rust Android React Native v2.x upgrade migrator (`IR-AND-001`): reads
    /// `<databasesDir>/RKStorage`, `<filesDir>/mmkv` (Meta v4), all 8 legacy SQLite DBs,
    /// `bayaan_widgets.xml` JSON, `i18n_util` prefs JSON, and `current_system_locales` in strictly
    /// read-only mode, executing inside 10 atomic `BEGIN IMMEDIATE` journaled stages.
    pub fn migrate_android_rn_v2<F>(
        &self,
        paths: &AndroidMigrationPaths,
        migrated_at_ms: i64,
        cancel: Option<&AtomicBool>,
        on_progress: F,
    ) -> BayaanResult<RnV2FullMigrationReport>
    where
        F: FnMut(MigrationProgressUpdate),
    {
        check_cancel(cancel)?;
        let bundle = load_android_rn_v2_bundle(paths, migrated_at_ms)?;
        self.migrate_rn_v2_bundle_with_options(&bundle, cancel, on_progress)
    }

    /// End-to-end pure-Rust Android React Native v2.x verification (`IR-AND-001`) checking every
    /// source category, `RECITER_MERGES` invariant, `rewayah_id` canonicalization, journal
    /// completeness, and read-only on-disk media continuity.
    pub fn verify_android_rn_v2_migration(
        &self,
        paths: &AndroidMigrationPaths,
    ) -> BayaanResult<MigrationVerificationReport> {
        let ts = self.latest_migration_journal_timestamp_ms()?.unwrap_or(0);
        let bundle = load_android_rn_v2_bundle(paths, ts)?;
        self.verify_rn_v2_migration(&bundle)
    }

    fn latest_migration_journal_timestamp_ms(&self) -> BayaanResult<Option<i64>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let ts: Option<i64> = conn
            .query_row("SELECT MAX(updated_at) FROM migration_journal", [], |r| {
                r.get(0)
            })
            .map_err(map_sqlite_err)?;
        Ok(ts)
    }

    /// Convenience helper migrating directly from an Android React Native `RKStorage` SQLite DB.
    pub fn migrate_from_android_rk_storage(
        &self,
        rk_storage_path: impl AsRef<Path>,
        migrated_at_ms: i64,
    ) -> BayaanResult<RnV2FullMigrationReport> {
        let bundle = RnV2MigrationBundle {
            android_rk_storage_db: Some(rk_storage_path.as_ref().to_path_buf()),
            migrated_at_ms,
            ..Default::default()
        };
        self.migrate_rn_v2_bundle(&bundle)
    }

    /// Returns all persisted rows from `migration_journal`, ordered by `stage ASC`.
    pub fn list_migration_journal(&self) -> BayaanResult<Vec<MigrationJournalEntry>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT stage, status, schema_version, checksum, rows_imported, updated_at
                   FROM migration_journal
                  ORDER BY stage ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, i64>(4)?,
                    row.get::<_, i64>(5)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (stage, status, schema_ver, checksum, rows_imported, updated_at) =
                row.map_err(map_sqlite_err)?;
            out.push(MigrationJournalEntry {
                stage,
                status,
                schema_version: u32::try_from(schema_ver.max(0)).unwrap_or(0),
                checksum,
                rows_imported: usize::try_from(rows_imported.max(0)).unwrap_or(0),
                updated_at,
            });
        }
        Ok(out)
    }

    /// Returns the committed `migration_journal.checksum` for `stage`, if completed.
    pub fn migration_stage_checksum(&self, stage: MigrationStage) -> BayaanResult<Option<String>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.query_row(
            "SELECT checksum FROM migration_journal WHERE stage = ?1 AND status = 'completed'",
            [stage.as_str()],
            |row| row.get::<_, String>(0),
        )
        .optional()
        .map_err(map_sqlite_err)
    }

    /// Reads an arbitrary key from `user_meta`.
    pub fn get_migration_meta(&self, key: &str) -> BayaanResult<Option<String>> {
        let conn = lock_mutex(&self.conn, "user")?;
        read_user_meta(&conn, key)
    }

    /// Whether the upgrade could not read the old app's file `source`, so that its data is missing
    /// here. A record that cannot be read counts as skipped.
    pub(crate) fn upgrade_skipped_source(&self, source: &str) -> BayaanResult<bool> {
        let Some(raw) = self.get_migration_meta(SKIPPED_SOURCES_META_KEY)? else {
            return Ok(false);
        };
        Ok(serde_json::from_str::<BTreeMap<String, String>>(&raw)
            .map_or(true, |skipped| skipped.contains_key(source)))
    }

    /// Upserts a key into `user_meta`.
    pub fn set_migration_meta(&self, key: &str, value: &str) -> BayaanResult<()> {
        let conn = lock_mutex(&self.conn, "user")?;
        write_user_meta(&conn, key, value)
    }

    // ── Additive Schema Initialization for Journal & Preserved Cache Tables ─

    pub(super) fn ensure_migration_tables(&self) -> BayaanResult<()> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;
        tx.execute_batch(
            "CREATE TABLE IF NOT EXISTS migration_journal (
                stage TEXT PRIMARY KEY,
                status TEXT NOT NULL,
                schema_version INTEGER NOT NULL,
                checksum TEXT NOT NULL,
                rows_imported INTEGER NOT NULL DEFAULT 0,
                updated_at INTEGER NOT NULL
             );

             CREATE TABLE IF NOT EXISTS migrated_cached_surahs (
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                source TEXT NOT NULL,
                fetched_at_ms INTEGER NOT NULL,
                data_version INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (rewayat_id, surah_number)
             );

             CREATE TABLE IF NOT EXISTS migrated_ayah_timestamps (
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                timestamp_from_ms INTEGER NOT NULL,
                timestamp_to_ms INTEGER NOT NULL,
                duration_ms INTEGER NOT NULL,
                PRIMARY KEY (rewayat_id, surah_number, ayah_number)
             );

             CREATE TABLE IF NOT EXISTS migrated_tafseer_metadata (
                identifier TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                english_name TEXT NOT NULL,
                language TEXT NOT NULL,
                direction TEXT NOT NULL DEFAULT 'rtl',
                downloaded_at_ms INTEGER NOT NULL,
                verse_count INTEGER NOT NULL DEFAULT 0
             );

             CREATE TABLE IF NOT EXISTS migrated_tafaseer (
                identifier TEXT NOT NULL,
                verse_key TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                text TEXT NOT NULL,
                group_verse_key TEXT NOT NULL,
                from_ayah INTEGER NOT NULL,
                to_ayah INTEGER NOT NULL,
                PRIMARY KEY (identifier, verse_key)
             );
             CREATE INDEX IF NOT EXISTS idx_migrated_tafaseer_surah
                ON migrated_tafaseer(identifier, surah_number, ayah_number);

             CREATE TABLE IF NOT EXISTS migrated_translation_metadata (
                identifier TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                english_name TEXT NOT NULL,
                language TEXT NOT NULL,
                direction TEXT NOT NULL DEFAULT 'ltr',
                downloaded_at_ms INTEGER NOT NULL,
                verse_count INTEGER NOT NULL DEFAULT 0
             );

             CREATE TABLE IF NOT EXISTS migrated_translations (
                identifier TEXT NOT NULL,
                verse_key TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                text TEXT NOT NULL,
                PRIMARY KEY (identifier, verse_key)
             );
             CREATE INDEX IF NOT EXISTS idx_migrated_translations_surah
                ON migrated_translations(identifier, surah_number, ayah_number);

             CREATE TABLE IF NOT EXISTS migrated_translation_footnotes (
                identifier TEXT NOT NULL,
                footnote_id TEXT NOT NULL,
                text TEXT NOT NULL,
                PRIMARY KEY (identifier, footnote_id)
             );",
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── Stage 10: Finalize completion flags & merge signature ───────────────

    fn run_stage_finalize(
        &self,
        bundle: &RnV2MigrationBundle,
        kv: &BTreeMap<String, String>,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::Finalize.as_str();
        let checksum = compute_finalize_checksum(bundle, kv);

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        tx.execute(
            "INSERT OR REPLACE INTO user_meta (key, value) VALUES ('migration_v2_completed', '1')",
            [],
        )
        .map_err(map_sqlite_err)?;
        tx.execute(
            "INSERT OR REPLACE INTO user_meta (key, value) VALUES ('migration_v2_full_completed', '1')",
            [],
        )
        .map_err(map_sqlite_err)?;
        tx.execute(
            "INSERT OR REPLACE INTO user_meta (key, value) VALUES (?1, ?2)",
            params![RECITER_MERGE_APPLIED_KEY, RECITER_MERGE_SIGNATURE],
        )
        .map_err(map_sqlite_err)?;

        record_journal_completed(&tx, stage_name, &checksum, 0, bundle.migrated_at_ms)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Whether `stage` was committed, from whatever input, by an import that ran to its end.
    pub(super) fn stage_committed_and_finalized(&self, stage: &str) -> BayaanResult<bool> {
        if !self.is_full_v2_migration_completed()? {
            return Ok(false);
        }
        let conn = lock_mutex(&self.conn, "user")?;
        conn.query_row(
            "SELECT EXISTS(
                SELECT 1 FROM migration_journal WHERE stage = ?1 AND status = 'completed'
             )",
            [stage],
            |row| row.get(0),
        )
        .map_err(map_sqlite_err)
    }

    pub(super) fn stage_already_committed(
        &self,
        stage: &str,
        expected_checksum: &str,
    ) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let row: Option<(String, String)> = conn
            .query_row(
                "SELECT status, checksum FROM migration_journal WHERE stage = ?1",
                [stage],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()
            .map_err(map_sqlite_err)?;
        Ok(matches!(
            row,
            Some((status, checksum)) if status == "completed" && checksum == expected_checksum
        ))
    }
}

pub(super) fn record_journal_completed(
    tx: &rusqlite::Transaction<'_>,
    stage: &str,
    checksum: &str,
    rows_imported: usize,
    updated_at: i64,
) -> BayaanResult<()> {
    tx.execute(
        "INSERT INTO migration_journal (stage, status, schema_version, checksum, rows_imported, updated_at)
         VALUES (?1, 'completed', ?2, ?3, ?4, ?5)
         ON CONFLICT(stage) DO UPDATE SET
            status = excluded.status,
            schema_version = excluded.schema_version,
            checksum = excluded.checksum,
            rows_imported = excluded.rows_imported,
            updated_at = excluded.updated_at",
        params![
            stage,
            i64::from(MIGRATION_JOURNAL_SCHEMA_VERSION),
            checksum,
            i64::try_from(rows_imported).unwrap_or(i64::MAX),
            updated_at,
        ],
    )
    .map_err(map_sqlite_err)?;

    // What the user removes later must not look like rows the import lost.
    let mut counts: BTreeMap<&str, usize> = BTreeMap::new();
    for (category, table, _) in IMPORTED_CATEGORIES
        .iter()
        .filter(|(_, _, s)| s.as_str() == stage)
    {
        counts.insert(category, count_table_rows(tx, table)?);
    }
    if !counts.is_empty() {
        write_user_meta(
            tx,
            &format!("{IMPORTED_COUNTS_META_PREFIX}{stage}"),
            &serde_json::to_string(&counts).unwrap_or_default(),
        )?;
    }
    Ok(())
}

/// Rows each category held when its stage committed; `None` for a category added after that.
///
/// A stage commits its rows and its journal entry together, so a completed stage that recorded no
/// counts (an earlier build) did import everything.
pub(super) fn read_imported_counts(
    conn: &Connection,
    journal: &[MigrationJournalEntry],
) -> BayaanResult<BTreeMap<&'static str, Option<usize>>> {
    let mut out = BTreeMap::new();
    for entry in journal.iter().filter(|e| e.status == "completed") {
        let recorded = read_user_meta(
            conn,
            &format!("{IMPORTED_COUNTS_META_PREFIX}{}", entry.stage),
        )?
        .and_then(|raw| serde_json::from_str::<BTreeMap<String, usize>>(&raw).ok());
        for &(category, _, _) in IMPORTED_CATEGORIES
            .iter()
            .filter(|(_, _, s)| s.as_str() == entry.stage)
        {
            let count = match recorded {
                Some(ref counts) => counts.get(category).copied(),
                None => Some(usize::MAX),
            };
            let known = out.entry(category).or_insert(None);
            *known = count.max(*known);
        }
    }
    Ok(out)
}

pub(super) fn read_user_meta(conn: &Connection, key: &str) -> BayaanResult<Option<String>> {
    conn.query_row("SELECT value FROM user_meta WHERE key = ?1", [key], |row| {
        row.get(0)
    })
    .optional()
    .map_err(map_sqlite_err)
}

pub(super) fn write_user_meta(conn: &Connection, key: &str, value: &str) -> BayaanResult<()> {
    conn.execute(
        "INSERT INTO user_meta (key, value) VALUES (?1, ?2)
         ON CONFLICT(key) DO UPDATE SET value = excluded.value",
        params![key, value],
    )
    .map_err(map_sqlite_err)?;
    Ok(())
}
