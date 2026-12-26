//! Stage 5: the `recitation-log.db` import, covering its schema variants.

use super::*;

impl UserDb {
    // ── Stage 5: recitation-log.db (v1–v4 schema variants) ──────────────────

    pub(super) fn run_stage_recitation_log(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::RecitationLog.as_str();
        let checksum = match bundle.recitation_log_db.as_deref() {
            Some(p) if p.is_file() => file_input_checksum(stage_name, p)?,
            _ => sha256_hex(format!("{stage_name}:absent").as_bytes()),
        };

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut takes = Vec::new();
        let mut take_ayat = Vec::new();
        let mut word_results = Vec::new();
        let mut dismissed_flags = Vec::new();

        if let Some(ref path) = bundle.recitation_log_db
            && path.is_file()
        {
            let legacy = open_legacy_read_only(path)?;

            // v1+: takes
            if table_exists(&legacy, "takes")? {
                let mut stmt = legacy
                    .prepare(
                        "SELECT id, purpose, started_at, ended_at, hidden, stop_reason,
                                ayat_count, flag_count, peek_count, stall_count, payload
                           FROM takes",
                    )
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, String>(1)?,
                            row.get::<_, i64>(2)?,
                            row.get::<_, i64>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, String>(5)?,
                            row.get::<_, i64>(6)?,
                            row.get::<_, i64>(7)?,
                            row.get::<_, i64>(8)?,
                            row.get::<_, i64>(9)?,
                            row.get::<_, String>(10)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    takes.push(row.map_err(map_sqlite_err)?);
                }
            }

            // v1+: take_ayat
            if table_exists(&legacy, "take_ayat")? {
                let mut stmt = legacy
                    .prepare(
                        "SELECT take_id, ordinal, surah, ayah, recited, hidden,
                                flags, peeks, stalls, recited_at
                           FROM take_ayat",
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
                            row.get::<_, i64>(6)?,
                            row.get::<_, i64>(7)?,
                            row.get::<_, i64>(8)?,
                            row.get::<_, i64>(9)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    take_ayat.push(row.map_err(map_sqlite_err)?);
                }
            }

            // v2+: dismissed_flags
            if table_exists(&legacy, "dismissed_flags")? {
                let mut stmt = legacy
                    .prepare(
                        "SELECT key, kind, surah, ayah, word, dismissed_at
                           FROM dismissed_flags",
                    )
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, String>(1)?,
                            row.get::<_, i64>(2)?,
                            row.get::<_, i64>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, i64>(5)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    dismissed_flags.push(row.map_err(map_sqlite_err)?);
                }
            }

            // v3 (no `added` column) & v4 (with `added` column): word_results
            if table_exists(&legacy, "word_results")? {
                let has_added = column_exists(&legacy, "word_results", "added")?;
                let sql = if has_added {
                    "SELECT take_id, surah, ayah, word, result, kind, hidden, at, added
                       FROM word_results"
                } else {
                    "SELECT take_id, surah, ayah, word, result, kind, hidden, at, 0
                       FROM word_results"
                };
                let mut stmt = legacy.prepare(sql).map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, i64>(1)?,
                            row.get::<_, i64>(2)?,
                            row.get::<_, i64>(3)?,
                            row.get::<_, String>(4)?,
                            row.get::<_, Option<String>>(5)?,
                            row.get::<_, i64>(6)?,
                            row.get::<_, i64>(7)?,
                            row.get::<_, i64>(8)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    word_results.push(row.map_err(map_sqlite_err)?);
                }
            }
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for (
            id,
            purpose,
            started_at,
            ended_at,
            hidden,
            stop_reason,
            ayat_count,
            flag_count,
            peek_count,
            stall_count,
            payload,
        ) in &takes
        {
            if id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO recitation_takes (
                        id, purpose, started_at_ms, ended_at_ms, hidden, stop_reason,
                        ayat_count, flag_count, peek_count, stall_count, payload
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
                    params![
                        id,
                        purpose,
                        normalize_timestamp_ms(*started_at),
                        normalize_timestamp_ms(*ended_at),
                        if *hidden != 0 { 1i64 } else { 0i64 },
                        stop_reason,
                        (*ayat_count).max(0),
                        (*flag_count).max(0),
                        (*peek_count).max(0),
                        (*stall_count).max(0),
                        payload,
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.recitation_takes_imported += changed;
            imported_rows += changed;
        }

        for (take_id, ordinal, surah, ayah, recited, hidden, flags, peeks, stalls, recited_at) in
            &take_ayat
        {
            let parent_exists: bool = tx
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM recitation_takes WHERE id = ?1 LIMIT 1)",
                    [take_id],
                    |row| row.get::<_, i64>(0),
                )
                .map_err(map_sqlite_err)?
                != 0;
            if !parent_exists {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO recitation_take_ayat (
                        take_id, ordinal, surah, ayah, recited, hidden,
                        flags, peeks, stalls, recited_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                    params![
                        take_id,
                        (*ordinal).max(0),
                        *surah,
                        *ayah,
                        if *recited != 0 { 1i64 } else { 0i64 },
                        if *hidden != 0 { 1i64 } else { 0i64 },
                        (*flags).max(0),
                        (*peeks).max(0),
                        (*stalls).max(0),
                        normalize_timestamp_ms(*recited_at),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.recitation_take_ayat_imported += changed;
            imported_rows += changed;
        }

        for (take_id, surah, ayah, word, result, kind, hidden, at, added) in &word_results {
            let parent_exists: bool = tx
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM recitation_takes WHERE id = ?1 LIMIT 1)",
                    [take_id],
                    |row| row.get::<_, i64>(0),
                )
                .map_err(map_sqlite_err)?
                != 0;
            if !parent_exists {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO recitation_word_results (
                        take_id, surah, ayah, word, result, kind, hidden, at_ms, added
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
                    params![
                        take_id,
                        *surah,
                        *ayah,
                        *word,
                        result,
                        kind.as_deref(),
                        if *hidden != 0 { 1i64 } else { 0i64 },
                        normalize_timestamp_ms(*at),
                        if *added != 0 { 1i64 } else { 0i64 },
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.recitation_word_results_imported += changed;
            imported_rows += changed;
        }

        for (key, kind, surah, ayah, word, dismissed_at) in &dismissed_flags {
            if key.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO recitation_dismissed_flags (
                        key, kind, surah, ayah, word, dismissed_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![
                        key,
                        kind,
                        *surah,
                        *ayah,
                        *word,
                        normalize_timestamp_ms(*dismissed_at),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.recitation_dismissed_flags_imported += changed;
            imported_rows += changed;
        }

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
