//! Stages 8 and 9: the legacy timestamp, tafseer and translation caches, their readers, and
//! the handling of downloadable content on a full or damaged disk.

use super::*;

/// The Quran Foundation id of Saheeh International. The RN app no longer bundles the edition and
/// downloads it under this id. The native apps still bundle it, with its footnotes, as `saheeh`,
/// so the downloaded copy is not imported as a second one.
pub const RN_QF_SAHEEH_TRANSLATION_ID: &str = "20";

impl UserDb {
    // ── Content that can be downloaded again, on a full disk ────────────────

    /// Runs a stage whose content the apps can download again. When the disk has no room for it,
    /// the stage is rolled back and journaled as skipped, so that the import still finishes. A
    /// later run of an unfinished import tries it again.
    pub(super) fn run_downloadable_stage(
        &self,
        stage: MigrationStage,
        sources: &[(&str, Option<&Path>)],
        updated_at: i64,
        report: &mut RnV2FullMigrationReport,
        run: impl FnOnce(&mut RnV2FullMigrationReport) -> BayaanResult<()>,
    ) -> BayaanResult<()> {
        let before = report.clone();
        let result = run(report);
        let mut conn = lock_mutex(&self.conn, "user")?;
        // Gives the room the stage took in the write-ahead log back to what is written next.
        let _ = conn.execute_batch("PRAGMA wal_checkpoint(TRUNCATE);");
        let reason = match result {
            Err(e) if is_disk_full(&e) => e.to_string(),
            other => return other,
        };
        *report = before;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;
        record_skipped_sources(
            &tx,
            sources
                .iter()
                .filter(|(_, path)| path.is_some_and(Path::is_file))
                .map(|(source, _)| (*source, reason.as_str())),
        )?;
        let stage_name = stage.as_str();
        record_journal_completed(
            &tx,
            stage_name,
            &disk_full_checksum(stage_name),
            0,
            updated_at,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Gives up the imported tafseer (`source` `tafaseer.db`) or translation (`translations.db`)
    /// edition for which the live database has no room: it then counts as not downloaded.
    pub fn skip_migrated_edition(
        &self,
        source: &str,
        identifier: &str,
        reason: &str,
    ) -> BayaanResult<()> {
        let (verses, metadata, pack) = match source {
            "tafaseer.db" => ("migrated_tafaseer", "migrated_tafseer_metadata", "tafseer"),
            "translations.db" => (
                "migrated_translations",
                "migrated_translation_metadata",
                "translation",
            ),
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: format!("'{source}' holds no editions"),
                });
            }
        };
        let mut deletes = vec![
            (
                format!("DELETE FROM {verses} WHERE identifier = ?1"),
                Some(identifier.to_owned()),
            ),
            (
                format!("DELETE FROM {metadata} WHERE identifier = ?1"),
                Some(identifier.to_owned()),
            ),
            (
                "DELETE FROM offline_downloads WHERE pack_id = ?1".to_owned(),
                Some(format!("{pack}:{identifier}")),
            ),
        ];
        if pack == "translation" {
            deletes.push((
                "DELETE FROM migrated_translation_footnotes WHERE identifier = ?1".to_owned(),
                Some(identifier.to_owned()),
            ));
        }
        self.drop_migrated_content(&deletes, source, &format!("{identifier}: {reason}"))
    }

    /// Gives up the imported verse timings for which the live cache has no room.
    pub fn skip_migrated_timestamps(&self, reason: &str) -> BayaanResult<()> {
        self.drop_migrated_content(
            &[
                ("DELETE FROM migrated_ayah_timestamps".to_owned(), None),
                ("DELETE FROM migrated_cached_surahs".to_owned(), None),
            ],
            "timestamps_v5.db",
            reason,
        )
    }

    fn drop_migrated_content(
        &self,
        deletes: &[(String, Option<String>)],
        source: &str,
        reason: &str,
    ) -> BayaanResult<()> {
        self.ensure_migration_tables()?;
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;
        for (sql, param) in deletes {
            tx.execute(sql, rusqlite::params_from_iter(param))
                .map_err(map_sqlite_err)?;
        }
        record_skipped_sources(&tx, [(source, reason)])?;
        tx.commit().map_err(map_sqlite_err)?;
        // Makes room for what still has to be written. It can fail on a full disk.
        let _ = conn.execute_batch("VACUUM; PRAGMA wal_checkpoint(TRUNCATE);");
        Ok(())
    }

    // ── Stage 8: timestamps_v5.db (strictly ignores v3/v4 + cached_surahs join guard) ──

    pub(super) fn run_stage_timestamps_v5(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::TimestampsCache.as_str();
        let valid_v5_path = bundle
            .timestamps_v5_db
            .as_deref()
            .filter(|p| p.is_file() && is_allowed_timestamps_v5_path(p));

        let mut checksum = match valid_v5_path {
            Some(p) => cache_input_checksum(stage_name, p)?,
            None => sha256_hex(format!("{stage_name}:absent").as_bytes()),
        };

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        // Verse timings are downloaded again when missing: a file that cannot be read is skipped.
        let (
            LegacyTimestamps {
                cached_surahs,
                ayahs: ayah_rows,
            },
            unreadable,
        ) = read_cache_source(valid_v5_path, read_legacy_timestamps)?;
        if unreadable.is_some() {
            checksum = sha256_hex(format!("{checksum}:unreadable").as_bytes());
            if self.stage_already_committed(stage_name, &checksum)? {
                return Ok(());
            }
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for (rewayat_id, surah_num, source, fetched_at, data_version) in &cached_surahs {
            if rewayat_id.trim().is_empty() || !(1..=114).contains(surah_num) {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_cached_surahs (
                        rewayat_id, surah_number, source, fetched_at_ms, data_version
                     ) VALUES (?1, ?2, ?3, ?4, ?5)",
                    params![
                        rewayat_id,
                        *surah_num,
                        source,
                        normalize_timestamp_ms(*fetched_at),
                        (*data_version).max(0),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.timestamps_cached_surahs_imported += changed;
            imported_rows += changed;
        }

        for (rewayat_id, surah_num, ayah_num, from_ms, to_ms, dur_ms) in &ayah_rows {
            if rewayat_id.trim().is_empty() || !(1..=114).contains(surah_num) || *ayah_num < 0 {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_ayah_timestamps (
                        rewayat_id, surah_number, ayah_number,
                        timestamp_from_ms, timestamp_to_ms, duration_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![
                        rewayat_id,
                        *surah_num,
                        *ayah_num,
                        (*from_ms).max(0),
                        (*to_ms).max((*from_ms).max(0)),
                        (*dur_ms).max(0),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.timestamps_ayahs_imported += changed;
            imported_rows += changed;
        }

        record_skipped_sources(&tx, unreadable.as_deref().map(|e| ("timestamps_v5.db", e)))?;
        record_journal_completed(
            &tx,
            stage_name,
            &checksum,
            imported_rows,
            bundle.migrated_at_ms,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── Stage 9: tafaseer.db & translations.db (offline editions) ───────────

    pub(super) fn run_stage_offline_editions(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::OfflineEditions.as_str();
        let tafaseer_db = bundle.tafaseer_db.as_deref().filter(|p| p.is_file());
        let translations_db = bundle.translations_db.as_deref().filter(|p| p.is_file());
        let mut taf_sig = match tafaseer_db {
            Some(p) => cache_input_checksum("tafaseer", p)?,
            None => "none".to_owned(),
        };
        let mut tr_sig = match translations_db {
            Some(p) => cache_input_checksum("translations", p)?,
            None => "none".to_owned(),
        };
        let mut checksum = sha256_hex(format!("{stage_name}:{taf_sig}:{tr_sig}").as_bytes());

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        // Editions can be downloaded again: a file that cannot be read is skipped, and does not
        // keep the other file's editions from being imported.
        let (
            LegacyTafaseer {
                editions: taf_meta,
                verses: taf_verses,
            },
            taf_unreadable,
        ) = read_cache_source(tafaseer_db, read_legacy_tafaseer)?;
        let (
            LegacyTranslations {
                editions: tr_meta,
                verses: tr_verses,
                footnotes: tr_footnotes,
            },
            tr_unreadable,
        ) = read_cache_source(translations_db, read_legacy_translations)?;
        if taf_unreadable.is_some() {
            taf_sig.push_str(":unreadable");
        }
        if tr_unreadable.is_some() {
            tr_sig.push_str(":unreadable");
        }
        if taf_unreadable.is_some() || tr_unreadable.is_some() {
            checksum = sha256_hex(format!("{stage_name}:{taf_sig}:{tr_sig}").as_bytes());
            if self.stage_already_committed(stage_name, &checksum)? {
                return Ok(());
            }
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for (id, name, en_name, lang, dir_opt, dl_at, vc) in &taf_meta {
            if id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let dir = dir_opt.as_deref().unwrap_or("rtl");
            let ts_ms = normalize_timestamp_ms(*dl_at);
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_tafseer_metadata (
                        identifier, name, english_name, language, direction, downloaded_at_ms, verse_count
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
                    params![id, name, en_name, lang, dir, ts_ms, (*vc).max(0)],
                )
                .map_err(map_sqlite_err)?;
            report.tafaseer_editions_imported += changed;
            imported_rows += changed;

            let pack_id = format!("tafseer:{id}");
            let meta_json = serde_json::json!({
                "identifier": id,
                "name": name,
                "english_name": en_name,
                "language": lang,
                "direction": dir,
                "verse_count": (*vc).max(0),
            })
            .to_string();
            let _ = tx
                .execute(
                    "INSERT OR IGNORE INTO offline_downloads (
                        pack_id, kind, status, bytes_downloaded, total_bytes,
                        local_path, sha256, metadata_json, error_message,
                        created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, 0, 0, 'tafaseer.db', NULL, ?4, NULL, ?5, ?5)",
                    params![
                        &pack_id,
                        DownloadPackKind::Tafseer.as_str(),
                        DownloadStatus::Completed.as_str(),
                        &meta_json,
                        ts_ms,
                    ],
                )
                .map_err(map_sqlite_err)?;
        }

        for (id, vk, surah, ayah, text, group_opt, from_opt, to_opt) in &taf_verses {
            if id.trim().is_empty() || vk.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let group_vk = group_opt
                .as_deref()
                .filter(|s| !s.trim().is_empty())
                .unwrap_or(vk.as_str());
            let from_a = from_opt.unwrap_or(*ayah);
            let to_a = to_opt.unwrap_or(*ayah);
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_tafaseer (
                        identifier, verse_key, surah_number, ayah_number, text,
                        group_verse_key, from_ayah, to_ayah
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                    params![id, vk, *surah, *ayah, text, group_vk, from_a, to_a],
                )
                .map_err(map_sqlite_err)?;
            report.tafaseer_verses_imported += changed;
            imported_rows += changed;
        }

        for (id, name, en_name, lang, dir_opt, dl_at, vc) in &tr_meta {
            if id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let dir = dir_opt.as_deref().unwrap_or("ltr");
            let ts_ms = normalize_timestamp_ms(*dl_at);
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_translation_metadata (
                        identifier, name, english_name, language, direction, downloaded_at_ms, verse_count
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
                    params![id, name, en_name, lang, dir, ts_ms, (*vc).max(0)],
                )
                .map_err(map_sqlite_err)?;
            report.translation_editions_imported += changed;
            imported_rows += changed;

            let pack_id = format!("translation:{id}");
            let meta_json = serde_json::json!({
                "identifier": id,
                "name": name,
                "english_name": en_name,
                "language": lang,
                "direction": dir,
                "verse_count": (*vc).max(0),
            })
            .to_string();
            let _ = tx
                .execute(
                    "INSERT OR IGNORE INTO offline_downloads (
                        pack_id, kind, status, bytes_downloaded, total_bytes,
                        local_path, sha256, metadata_json, error_message,
                        created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, 0, 0, 'translations.db', NULL, ?4, NULL, ?5, ?5)",
                    params![
                        &pack_id,
                        DownloadPackKind::Translation.as_str(),
                        DownloadStatus::Completed.as_str(),
                        &meta_json,
                        ts_ms,
                    ],
                )
                .map_err(map_sqlite_err)?;
        }

        for (id, vk, surah, ayah, text) in &tr_verses {
            if id.trim().is_empty() || vk.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_translations (
                        identifier, verse_key, surah_number, ayah_number, text
                     ) VALUES (?1, ?2, ?3, ?4, ?5)",
                    params![id, vk, *surah, *ayah, text],
                )
                .map_err(map_sqlite_err)?;
            report.translation_verses_imported += changed;
            imported_rows += changed;
        }

        for (id, footnote_id, text) in &tr_footnotes {
            if id.trim().is_empty() || footnote_id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            imported_rows += tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_translation_footnotes (
                        identifier, footnote_id, text
                     ) VALUES (?1, ?2, ?3)",
                    params![id, footnote_id, text],
                )
                .map_err(map_sqlite_err)?;
        }

        record_skipped_sources(
            &tx,
            [
                ("tafaseer.db", taf_unreadable.as_deref()),
                ("translations.db", tr_unreadable.as_deref()),
            ]
            .into_iter()
            .filter_map(|(source, reason)| Some((source, reason?))),
        )?;
        record_journal_completed(
            &tx,
            stage_name,
            &checksum,
            imported_rows,
            bundle.migrated_at_ms,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }
}

// ── Offline Cache Sources (`timestamps_v5.db`, `tafaseer.db`, `translations.db`) ──

/// Whether reading a legacy source failed for a reason that can pass, so that trying again is
/// better than going on without it.
fn is_passing_error(err: &BayaanError) -> bool {
    let (BayaanError::DatabaseError { message } | BayaanError::IoError { message }) = err else {
        return true;
    };
    let lower = message.to_ascii_lowercase();
    [
        "is locked",
        "is full",
        "no space left",
        "out of memory",
        "too many open files",
    ]
    .iter()
    .any(|cause| lower.contains(cause))
}

/// Whether writing failed because the disk has no room left (`SQLITE_FULL`, or the same from the
/// file system while a legacy database is copied to be recovered).
pub fn is_disk_full(err: &BayaanError) -> bool {
    matches!(err, BayaanError::DatabaseError { message } | BayaanError::IoError { message }
        if message.contains("database or disk is full")
            || message.contains("No space left on device"))
}

/// Journal checksum of a stage that was skipped on a full disk. No input has it, so the stage is
/// not taken for imported.
pub(super) fn disk_full_checksum(stage: &str) -> String {
    sha256_hex(format!("{stage}:disk_full").as_bytes())
}

/// Whether SQLite says the file itself is corrupt, so that no later try can read it either. A file
/// that is locked, protected or on a failing disk is not: its data must not be given up.
pub(super) fn is_damaged_database(err: &BayaanError) -> bool {
    matches!(err, BayaanError::DatabaseError { message }
        if message.contains("malformed") || message.contains("not a database"))
}

/// `bundle` without the user databases that are corrupt, which are noted in `skipped_sources`.
///
/// The RN app could not read such a file either, and failing on it would keep the user out of the
/// app for good. The file stays where it is.
pub(super) fn without_damaged_user_databases(
    bundle: &RnV2MigrationBundle,
    skipped_sources: &mut BTreeMap<String, String>,
) -> BayaanResult<RnV2MigrationBundle> {
    let mut usable = bundle.clone();
    for (source, path) in [
        ("verse-annotations.db", &mut usable.verse_annotations_db),
        ("playlists.db", &mut usable.playlists_db),
        ("adhkar.db", &mut usable.adhkar_db),
        ("uploads.db", &mut usable.uploads_db),
        ("recitation-log.db", &mut usable.recitation_log_db),
    ] {
        let Some(file) = path.as_deref().filter(|p| p.is_file()) else {
            continue;
        };
        match read_every_row(file) {
            Err(e) if is_damaged_database(&e) => {
                skipped_sources.insert(source.to_owned(), e.to_string());
                *path = None;
            }
            // The stage that needs the file reports any other error.
            _ => {}
        }
    }
    Ok(usable)
}

/// Reads all tables of a legacy database to its last row, which finds damage on any page they use.
fn read_every_row(path: &Path) -> BayaanResult<()> {
    let conn = open_legacy_read_only(path)?;
    let tables: Vec<String> = conn
        .prepare("SELECT name FROM sqlite_master WHERE type = 'table' AND sql NOT LIKE 'CREATE VIRTUAL%'")
        .map_err(map_sqlite_err)?
        .query_map([], |row| row.get(0))
        .map_err(map_sqlite_err)?
        .collect::<Result<_, _>>()
        .map_err(map_sqlite_err)?;
    for table in tables {
        let sql = format!("SELECT * FROM \"{}\"", table.replace('"', "\"\""));
        let mut stmt = conn.prepare(&sql).map_err(map_sqlite_err)?;
        let columns = stmt.column_count();
        let mut rows = stmt.query([]).map_err(map_sqlite_err)?;
        while let Some(row) = rows.next().map_err(map_sqlite_err)? {
            for column in 0..columns {
                row.get_ref(column).map_err(map_sqlite_err)?;
            }
        }
    }
    Ok(())
}

/// Reads a legacy cache database whose contents can be downloaded again. When it cannot be read
/// it counts as empty, and the reason is returned beside it: the RN app ran without it too.
pub(super) fn read_cache_source<T: Default>(
    path: Option<&Path>,
    read: impl FnOnce(&Path) -> BayaanResult<T>,
) -> BayaanResult<(T, Option<String>)> {
    let Some(path) = path else {
        return Ok((T::default(), None));
    };
    match read(path) {
        Ok(rows) => Ok((rows, None)),
        Err(e) if is_passing_error(&e) => Err(e),
        Err(e) => Ok((T::default(), Some(e.to_string()))),
    }
}

/// [`file_input_checksum`] of a cache database; a file whose bytes cannot be read has a fixed one.
fn cache_input_checksum(tag: &str, path: &Path) -> BayaanResult<String> {
    match file_input_checksum(tag, path) {
        Err(e) if !is_passing_error(&e) => Ok(sha256_hex(format!("{tag}:unreadable").as_bytes())),
        other => other,
    }
}

/// Records which legacy sources a stage skipped, and why.
pub(super) fn record_skipped_sources<'a>(
    tx: &rusqlite::Transaction<'_>,
    skipped: impl IntoIterator<Item = (&'a str, &'a str)>,
) -> BayaanResult<()> {
    let mut skipped = skipped.into_iter().peekable();
    if skipped.peek().is_none() {
        return Ok(());
    }
    let mut all: BTreeMap<String, String> = read_user_meta(tx, SKIPPED_SOURCES_META_KEY)?
        .and_then(|raw| serde_json::from_str(&raw).ok())
        .unwrap_or_default();
    for (source, reason) in skipped {
        all.insert(source.to_owned(), reason.to_owned());
    }
    write_user_meta(
        tx,
        SKIPPED_SOURCES_META_KEY,
        &serde_json::to_string(&all).unwrap_or_default(),
    )
}

/// Rows of `timestamps_v5.db`: `cached_surahs`, and the `ayah_timestamps` of those surahs.
#[derive(Default)]
struct LegacyTimestamps {
    cached_surahs: Vec<(String, i64, String, i64, i64)>,
    ayahs: Vec<(String, i64, i64, i64, i64, i64)>,
}

fn read_legacy_timestamps(path: &Path) -> BayaanResult<LegacyTimestamps> {
    let mut cached_surahs = Vec::new();
    let mut ayah_rows = Vec::new();
    let legacy = open_legacy_read_only(path)?;
    if table_exists(&legacy, "cached_surahs")? {
        let has_data_version = column_exists(&legacy, "cached_surahs", "data_version")?;
        let dv_col = if has_data_version {
            "data_version"
        } else {
            "0"
        };
        let sql = format!(
            "SELECT rewayat_id, surah_number, source, fetched_at, {dv_col}
               FROM cached_surahs"
        );
        let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, i64>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            cached_surahs.push(row.map_err(map_sqlite_err)?);
        }

        // Only import ayah_timestamps that have a matching committed cached_surahs row!
        if table_exists(&legacy, "ayah_timestamps")? {
            let mut stmt = legacy
                .prepare(
                    "SELECT a.rewayat_id, a.surah_number, a.ayah_number,
                            a.timestamp_from, a.timestamp_to, a.duration_ms
                       FROM ayah_timestamps a
                      INNER JOIN cached_surahs c
                         ON c.rewayat_id = a.rewayat_id AND c.surah_number = a.surah_number",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, i64>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, i64>(3)?,
                        row.get::<_, i64>(4)?,
                        row.get::<_, i64>(5)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            for row in rows {
                ayah_rows.push(row.map_err(map_sqlite_err)?);
            }
        }
    }
    Ok(LegacyTimestamps {
        cached_surahs,
        ayahs: ayah_rows,
    })
}

type LegacyEditionMeta = (String, String, String, String, Option<String>, i64, i64);

/// Rows of `tafaseer.db`.
#[derive(Default)]
struct LegacyTafaseer {
    editions: Vec<LegacyEditionMeta>,
    #[allow(clippy::type_complexity)]
    verses: Vec<(
        String,
        String,
        i64,
        i64,
        String,
        Option<String>,
        Option<i64>,
        Option<i64>,
    )>,
}

fn read_legacy_tafaseer(path: &Path) -> BayaanResult<LegacyTafaseer> {
    let mut taf_meta = Vec::new();
    let mut taf_verses = Vec::new();
    let legacy = open_legacy_read_only(path)?;
    if table_exists(&legacy, "tafseer_metadata")? {
        let mut stmt = legacy
            .prepare(
                "SELECT identifier, name, english_name, language, direction, downloaded_at, verse_count
                   FROM tafseer_metadata",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, Option<String>>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            taf_meta.push(row.map_err(map_sqlite_err)?);
        }
    }
    if table_exists(&legacy, "tafaseer")? {
        let has_group = column_exists(&legacy, "tafaseer", "group_verse_key")?;
        let has_from = column_exists(&legacy, "tafaseer", "from_ayah")?;
        let has_to = column_exists(&legacy, "tafaseer", "to_ayah")?;
        let g_col = if has_group { "group_verse_key" } else { "NULL" };
        let f_col = if has_from { "from_ayah" } else { "NULL" };
        let t_col = if has_to { "to_ayah" } else { "NULL" };
        let sql = format!(
            "SELECT identifier, verse_key, surah_number, ayah_number, text, {g_col}, {f_col}, {t_col}
               FROM tafaseer"
        );
        let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, String>(4)?,
                    row.get::<_, Option<String>>(5)?,
                    row.get::<_, Option<i64>>(6)?,
                    row.get::<_, Option<i64>>(7)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            taf_verses.push(row.map_err(map_sqlite_err)?);
        }
    }
    Ok(LegacyTafaseer {
        editions: taf_meta,
        verses: taf_verses,
    })
}

/// Rows of `translations.db`.
#[derive(Default)]
struct LegacyTranslations {
    editions: Vec<LegacyEditionMeta>,
    verses: Vec<(String, String, i64, i64, String)>,
    /// `(identifier, footnote_id, text)`; the table is there since Quran Foundation downloads.
    footnotes: Vec<(String, String, String)>,
}

fn read_legacy_translations(path: &Path) -> BayaanResult<LegacyTranslations> {
    let mut tr_meta = Vec::new();
    let mut tr_verses = Vec::new();
    let legacy = open_legacy_read_only(path)?;
    if table_exists(&legacy, "translation_metadata")? {
        let mut stmt = legacy
            .prepare(
                "SELECT identifier, name, english_name, language, direction, downloaded_at, verse_count
                   FROM translation_metadata
                  WHERE identifier <> ?1",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([RN_QF_SAHEEH_TRANSLATION_ID], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, Option<String>>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            tr_meta.push(row.map_err(map_sqlite_err)?);
        }
    }
    if table_exists(&legacy, "translations")? {
        let mut stmt = legacy
            .prepare(
                "SELECT identifier, verse_key, surah_number, ayah_number, text
                   FROM translations
                  WHERE identifier <> ?1",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([RN_QF_SAHEEH_TRANSLATION_ID], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, String>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            tr_verses.push(row.map_err(map_sqlite_err)?);
        }
    }
    let mut tr_footnotes = Vec::new();
    if table_exists(&legacy, "translation_footnotes")? {
        let mut stmt = legacy
            .prepare(
                "SELECT identifier, footnote_id, text
                   FROM translation_footnotes
                  WHERE identifier <> ?1",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([RN_QF_SAHEEH_TRANSLATION_ID], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            tr_footnotes.push(row.map_err(map_sqlite_err)?);
        }
    }
    Ok(LegacyTranslations {
        editions: tr_meta,
        verses: tr_verses,
        footnotes: tr_footnotes,
    })
}
