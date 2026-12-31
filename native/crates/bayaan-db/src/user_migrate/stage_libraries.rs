//! Stages 2 to 4: the `playlists.db`, `adhkar.db` and `uploads.db` imports.

use super::*;

impl UserDb {
    // ── Stage 2: playlists.db (+ RECITER_MERGES) ────────────────────────────

    pub(super) fn run_stage_playlists(
        &self,
        bundle: &RnV2MigrationBundle,
        merged_kv: &BTreeMap<String, String>,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        // Items of removed reciters are left behind (`utils/removedReciters.ts`).
        let removed_ids = crate::removed_reciters::removed_reciter_ids_in_kv(merged_kv);
        let stage_name = MigrationStage::Playlists.as_str();
        let checksum = match bundle.playlists_db.as_deref() {
            Some(p) if p.is_file() => file_input_checksum(stage_name, p)?,
            _ => sha256_hex(format!("{stage_name}:absent").as_bytes()),
        };

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut playlists = Vec::new();
        let mut items = Vec::new();

        if let Some(ref path) = bundle.playlists_db
            && path.is_file()
        {
            let legacy = open_legacy_read_only(path)?;
            if table_exists(&legacy, "user_playlists")? {
                let mut stmt = legacy
                    .prepare(
                        "SELECT id, name, description, color, created_at, updated_at
                           FROM user_playlists",
                    )
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, String>(1)?,
                            row.get::<_, Option<String>>(2)?,
                            row.get::<_, String>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, i64>(5)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    playlists.push(row.map_err(map_sqlite_err)?);
                }
            }

            if table_exists(&legacy, "playlist_items")? {
                let has_upload_col =
                    column_exists(&legacy, "playlist_items", "user_recitation_id")?;
                let sql = if has_upload_col {
                    "SELECT id, playlist_id, surah_id, reciter_id, rewayat_id, order_index, added_at, user_recitation_id
                       FROM playlist_items"
                } else {
                    "SELECT id, playlist_id, surah_id, reciter_id, rewayat_id, order_index, added_at, NULL
                       FROM playlist_items"
                };
                let mut stmt = legacy.prepare(sql).map_err(map_sqlite_err)?;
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
                            row.get::<_, Option<String>>(7)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    items.push(row.map_err(map_sqlite_err)?);
                }
            }
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for (id, name, desc, color, created_at, updated_at) in &playlists {
            if id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO playlists (id, name, description, color, created_at_ms, updated_at_ms)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![
                        id,
                        name,
                        desc.as_deref(),
                        color,
                        normalize_timestamp_ms(*created_at),
                        normalize_timestamp_ms(*updated_at),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.playlists_imported += changed;
            imported_rows += changed;
        }

        for (id, pid, surah_str, reciter_id_raw, rewayat_id, order_i, added_at, upload_id) in &items
        {
            let surah_num = match surah_str.trim().parse::<u16>() {
                Ok(n) if n == 0 && upload_id.is_some() => 0,
                Ok(n) if VerseKey::max_ayah_for_surah(n).is_ok() => n,
                _ => {
                    report.skipped_invalid += 1;
                    continue;
                }
            };
            let parent_exists: bool = tx
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM playlists WHERE id = ?1 LIMIT 1)",
                    [pid],
                    |row| row.get::<_, i64>(0),
                )
                .map_err(map_sqlite_err)?
                != 0;
            if !parent_exists {
                report.skipped_invalid += 1;
                continue;
            }
            if crate::removed_reciters::is_removed_playlist_item(
                reciter_id_raw,
                rewayat_id.as_deref(),
                &removed_ids,
            ) {
                continue;
            }
            let canonical_reciter = canonical_reciter_id(reciter_id_raw);
            if canonical_reciter != reciter_id_raw {
                report.reciter_merges_applied += 1;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO playlist_items (
                        id, playlist_id, surah_number, reciter_id, rewayat_id,
                        order_index, added_at_ms, user_recitation_id
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                    params![
                        id,
                        pid,
                        i64::from(surah_num),
                        canonical_reciter,
                        rewayat_id.as_deref(),
                        (*order_i).max(0),
                        normalize_timestamp_ms(*added_at),
                        upload_id.as_deref(),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.playlist_items_imported += changed;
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

    // ── Stage 3: adhkar.db (dhikr_favorites + dhikr_counts ONLY) ────────────

    pub(super) fn run_stage_adhkar(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::Adhkar.as_str();
        let checksum = match bundle.adhkar_db.as_deref() {
            Some(p) if p.is_file() => file_input_checksum(stage_name, p)?,
            _ => sha256_hex(format!("{stage_name}:absent").as_bytes()),
        };

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut favs = Vec::new();
        let mut counts = Vec::new();

        if let Some(ref path) = bundle.adhkar_db
            && path.is_file()
        {
            let legacy = open_legacy_read_only(path)?;
            if table_exists(&legacy, "dhikr_favorites")? {
                let mut stmt = legacy
                    .prepare("SELECT dhikr_id, created_at FROM dhikr_favorites")
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((row.get::<_, String>(0)?, row.get::<_, Option<i64>>(1)?))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    favs.push(row.map_err(map_sqlite_err)?);
                }
            }
            if table_exists(&legacy, "dhikr_counts")? {
                let mut stmt = legacy
                    .prepare("SELECT dhikr_id, count, last_updated FROM dhikr_counts")
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, i64>(1)?,
                            row.get::<_, Option<i64>>(2)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    counts.push(row.map_err(map_sqlite_err)?);
                }
            }
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for (dhikr_id, created_opt) in &favs {
            if dhikr_id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let ts_ms = normalize_timestamp_ms(created_opt.unwrap_or(0));
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO favorite_adhkar (dhikr_id, created_at_ms) VALUES (?1, ?2)",
                    params![dhikr_id, ts_ms],
                )
                .map_err(map_sqlite_err)?;
            report.favorite_adhkar_imported += changed;
            imported_rows += changed;
        }

        for (dhikr_key, count_i, updated_opt) in &counts {
            if dhikr_key.trim().is_empty() || *count_i < 0 {
                report.skipped_invalid += 1;
                continue;
            }
            let ts_ms = normalize_timestamp_ms(updated_opt.unwrap_or(0));
            let date_ymd = epoch_ms_to_local_ymd(&tx, ts_ms)?;
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO tasbih_daily_counts (
                        dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                     ) VALUES (?1, ?2, ?3, 1, 0, ?4)",
                    params![dhikr_key, &date_ymd, *count_i, ts_ms],
                )
                .map_err(map_sqlite_err)?;
            report.tasbih_counts_imported += changed;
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

    // ── Stage 4: uploads.db (optional style/recording_type + RECITER_MERGES) ─

    pub(super) fn run_stage_uploads(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::Uploads.as_str();
        let checksum = match bundle.uploads_db.as_deref() {
            Some(p) if p.is_file() => file_input_checksum(stage_name, p)?,
            _ => sha256_hex(format!("{stage_name}:absent").as_bytes()),
        };

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut reciters = Vec::new();
        let mut uploads = Vec::new();

        if let Some(ref path) = bundle.uploads_db
            && path.is_file()
        {
            let legacy = open_legacy_read_only(path)?;
            if table_exists(&legacy, "custom_reciters")? {
                let mut stmt = legacy
                    .prepare("SELECT id, name, image_uri, created_at FROM custom_reciters")
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, String>(1)?,
                            row.get::<_, Option<String>>(2)?,
                            row.get::<_, i64>(3)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    reciters.push(row.map_err(map_sqlite_err)?);
                }
            }

            if table_exists(&legacy, "uploaded_recitations")? {
                let has_style = column_exists(&legacy, "uploaded_recitations", "style")?;
                let has_rec_type =
                    column_exists(&legacy, "uploaded_recitations", "recording_type")?;
                let style_col = if has_style { "style" } else { "NULL" };
                let rec_col = if has_rec_type {
                    "recording_type"
                } else {
                    "NULL"
                };
                let sql = format!(
                    "SELECT id, file_path, original_filename, duration, date_added,
                            type, surah_number, start_verse, end_verse, title,
                            category, reciter_id, custom_reciter_id, is_personal, rewayah,
                            {style_col}, {rec_col}
                       FROM uploaded_recitations"
                );
                let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, String>(1)?,
                            row.get::<_, String>(2)?,
                            row.get::<_, Option<f64>>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, Option<String>>(5)?,
                            row.get::<_, Option<i64>>(6)?,
                            row.get::<_, Option<i64>>(7)?,
                            row.get::<_, Option<i64>>(8)?,
                            row.get::<_, Option<String>>(9)?,
                            row.get::<_, Option<String>>(10)?,
                            row.get::<_, Option<String>>(11)?,
                            row.get::<_, Option<String>>(12)?,
                            row.get::<_, Option<i64>>(13)?,
                            row.get::<_, Option<String>>(14)?,
                            row.get::<_, Option<String>>(15)?,
                            row.get::<_, Option<String>>(16)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    uploads.push(row.map_err(map_sqlite_err)?);
                }
            }
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for (id, name, image_uri, created_at) in &reciters {
            if id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO custom_reciters (id, name, image_uri, created_at_ms)
                     VALUES (?1, ?2, ?3, ?4)",
                    params![
                        id,
                        name,
                        image_uri.as_deref(),
                        normalize_timestamp_ms(*created_at),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.custom_reciters_imported += changed;
            imported_rows += changed;
        }

        for (
            id,
            file_path,
            original_filename,
            dur_opt,
            date_added,
            upload_type,
            surah_opt,
            start_opt,
            end_opt,
            title,
            category,
            reciter_id_opt,
            custom_reciter_id_opt,
            personal_opt,
            rewayah_opt,
            style,
            recording_type,
        ) in &uploads
        {
            if id.trim().is_empty() || file_path.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let dur_ms_opt = dur_opt.map(seconds_or_ms_to_ms);
            let ts_ms = normalize_timestamp_ms(*date_added);
            let canonical_reciter = reciter_id_opt.as_deref().map(|raw| {
                let mapped = canonical_reciter_id(raw);
                if mapped != raw {
                    report.reciter_merges_applied += 1;
                }
                mapped
            });
            let valid_custom_reciter = match custom_reciter_id_opt.as_deref() {
                Some(cid) if !cid.trim().is_empty() => {
                    let exists: bool = tx
                        .query_row(
                            "SELECT EXISTS(SELECT 1 FROM custom_reciters WHERE id = ?1 LIMIT 1)",
                            [cid],
                            |row| row.get::<_, i64>(0),
                        )
                        .map_err(map_sqlite_err)?
                        != 0;
                    if exists { Some(cid) } else { None }
                }
                _ => None,
            };
            // RN stores the display name picked in the Organize sheet ("Warsh A'n Nafi'"), and so
            // do the native upload screens. Only the old slugs have a new form.
            let canonical_rewayah = rewayah_opt
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(|raw| {
                    REWAYAH_PERSISTED_ID_MIGRATIONS_ALL_8
                        .iter()
                        .find(|(legacy, _)| raw.eq_ignore_ascii_case(legacy))
                        .map_or(raw, |(_, canonical)| canonical)
                });

            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO user_uploads (
                        id, local_path, original_filename, title, reciter_id, custom_reciter_id,
                        surah_number, start_verse, end_verse, duration_ms, upload_type, category,
                        rewayah, style, recording_type, is_personal, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18)",
                    params![
                        id,
                        extract_basename(file_path),
                        original_filename,
                        title.as_deref(),
                        canonical_reciter,
                        valid_custom_reciter,
                        *surah_opt,
                        *start_opt,
                        *end_opt,
                        dur_ms_opt,
                        upload_type.as_deref(),
                        category.as_deref(),
                        canonical_rewayah,
                        style.as_deref(),
                        recording_type.as_deref(),
                        if personal_opt.unwrap_or(0) != 0 { 1i64 } else { 0i64 },
                        ts_ms,
                        ts_ms,
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.user_uploads_imported += changed;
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
