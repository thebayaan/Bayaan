//! Stage 7: the widget and App Group drain, pending tasbeeh taps and tasbih target reconciliation.

use super::*;

impl UserDb {
    /// Number of `pendingTasbeeh` items in a widget preferences JSON that the import has already
    /// added to the counts, or 0 unless that is all of them. When it is, the live queue can be
    /// cleared, also when an earlier run did the adding.
    pub fn count_applied_pending_tasbeeh(&self, raw_json: &str) -> BayaanResult<usize> {
        let Ok(Value::Object(map)) = serde_json::from_str::<Value>(raw_json) else {
            return Ok(0);
        };
        let conn = lock_mutex(&self.conn, "user")?;
        for (key, source_tag) in [
            ("widgets.pendingTasbeeh", IOS_APP_GROUP_SOURCE),
            ("pendingTasbeeh", ANDROID_WIDGETS_SOURCE),
        ] {
            let Some(items) = map.get(key).map(parse_json_array_or_stringified_array) else {
                continue;
            };
            let applied =
                read_user_meta(&conn, &format!("{APPLIED_TASBEEH_META_PREFIX}{source_tag}"))?;
            let count = items.len();
            if count > 0
                && applied.is_some_and(|raw| {
                    serde_json::from_str::<Vec<Value>>(&raw)
                        .is_ok_and(|applied| unapplied_pending_tasbeeh(&applied, items).is_empty())
                })
            {
                return Ok(count);
            }
        }
        Ok(0)
    }

    /// Reconciles `tasbih_daily_counts` rows imported without catalog repeat targets
    /// (`target_count == 1`) against authoritative catalog `repeat_count` values (`dhikr_id -> target`),
    /// stripping optional `"morning:"` / `"evening:"` / `"morning-adhkar:"` / `"evening-adhkar:"`
    /// scope prefixes when looking up the dhikr target.
    pub fn reconcile_tasbih_targets_from_catalog(
        &self,
        targets: &BTreeMap<String, u32>,
    ) -> BayaanResult<usize> {
        if targets.is_empty() {
            return Ok(0);
        }
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut rows_to_update: Vec<(String, String, i64, u32)> = Vec::new();
        {
            let mut stmt = tx
                .prepare(
                    "SELECT dhikr_key, date_ymd, count
                       FROM tasbih_daily_counts
                      WHERE target_count <= 1",
                )
                .map_err(map_sqlite_err)?;
            let mapped = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, i64>(2)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            for item in mapped {
                let (dhikr_key, date_ymd, count_i) = item.map_err(map_sqlite_err)?;
                let base_id = dhikr_key
                    .rsplit_once(':')
                    .map(|(_, id)| id)
                    .unwrap_or(dhikr_key.as_str());
                let resolved_target = targets
                    .get(&dhikr_key)
                    .or_else(|| targets.get(base_id))
                    .copied();
                if let Some(target) = resolved_target {
                    rows_to_update.push((dhikr_key, date_ymd, count_i, target.max(1)));
                }
            }
        }

        let mut updated = 0usize;
        for (dhikr_key, date_ymd, count_i, target) in rows_to_update {
            let completed = if count_i >= i64::from(target) {
                1i64
            } else {
                0i64
            };
            updated += tx
                .execute(
                    "UPDATE tasbih_daily_counts
                        SET target_count = ?1, completed = ?2
                      WHERE dhikr_key = ?3 AND date_ymd = ?4",
                    params![i64::from(target), completed, &dhikr_key, &date_ymd],
                )
                .map_err(map_sqlite_err)?;
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(updated)
    }

    // ── Stage 7: App Group UserDefaults (iOS 9 keys) & bayaan_widgets.xml (Android) ──

    pub(super) fn run_stage_widgets_and_app_group(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::WidgetsAndAppGroup.as_str();
        let checksum = compute_widget_drain_checksum(
            stage_name,
            bundle.app_group_defaults_json.as_deref(),
            bundle.widgets_prefs_json.as_deref(),
        );

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let before_total = report_row_sum(report);

        if let Some(ref ios_json) = bundle.app_group_defaults_json {
            let _summary = drain_widget_and_app_group_json(
                &tx,
                IOS_APP_GROUP_SOURCE,
                ios_json,
                bundle.migrated_at_ms,
                report,
            )?;
        }

        if let Some(ref android_json) = bundle.widgets_prefs_json {
            let _summary = drain_widget_and_app_group_json(
                &tx,
                ANDROID_WIDGETS_SOURCE,
                android_json,
                bundle.migrated_at_ms,
                report,
            )?;
        }

        let after_total = report_row_sum(report);
        let imported_rows = after_total.saturating_sub(before_total);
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

// ── Widget State & App Group UserDefaults Drain ─────────────────────────────

fn compute_widget_drain_checksum(
    stage_name: &str,
    ios_json: Option<&str>,
    android_json: Option<&str>,
) -> String {
    fn canonical_drainable_subset(raw_opt: Option<&str>) -> String {
        let Some(raw) = raw_opt else {
            return String::new();
        };
        let Ok(Value::Object(map)) = serde_json::from_str::<Value>(raw) else {
            return String::new();
        };
        let mut filtered: BTreeMap<String, Value> = BTreeMap::new();
        for (k, v) in map {
            // Strictly hash only drained migration queues (ignoring `config.*` and mutable
            // ephemeral widget keys like `widgets.adhkarSession`, `widgets.playbackOverride`, etc.).
            if matches!(
                k.as_str(),
                "widgets.pendingTasbeeh" | "pendingTasbeeh" | "bayaanShareKey"
            ) {
                filtered.insert(k, v);
            }
        }
        serde_json::to_string(&filtered).unwrap_or_default()
    }
    sha256_hex(
        format!(
            "{stage_name}:{}:{}",
            canonical_drainable_subset(ios_json),
            canonical_drainable_subset(android_json),
        )
        .as_bytes(),
    )
}

fn tasbeeh_item_count(item: &Value) -> i64 {
    item.get("count")
        .and_then(Value::as_i64)
        .unwrap_or(0)
        .max(0)
}

/// What `current` holds beyond the items of an earlier state of the same queue that were already
/// applied. The widget only ever adds to the count of the last item or appends an item, and drops
/// the items of earlier days (`appendPending`); any other queue is a new one.
fn unapplied_pending_tasbeeh(applied: &[Value], current: Vec<Value>) -> Vec<Value> {
    let field = |item: &Value, key: &str| item.get(key).cloned().unwrap_or(Value::Null);
    let is_reset = |item: &Value| item.get("reset").and_then(Value::as_bool).unwrap_or(false);
    let days: Vec<Value> = current.iter().map(|item| field(item, "day")).collect();
    let applied: Vec<&Value> = applied
        .iter()
        .filter(|item| days.contains(&field(item, "day")))
        .collect();
    let Some(last) = applied.len().checked_sub(1) else {
        return current;
    };
    let continues = applied.len() <= current.len()
        && applied.iter().zip(&current).enumerate().all(|(i, (a, c))| {
            let (before, now) = (tasbeeh_item_count(a), tasbeeh_item_count(c));
            field(a, "dhikrId") == field(c, "dhikrId")
                && field(a, "day") == field(c, "day")
                && is_reset(a) == is_reset(c)
                && (now == before || (i == last && !is_reset(c) && now > before))
        });
    if !continues {
        return current;
    }
    let last_applied = tasbeeh_item_count(applied[last]);
    let mut rest = Vec::new();
    for (i, mut item) in current.into_iter().enumerate().skip(last) {
        if i == last {
            let more = tasbeeh_item_count(&item) - last_applied;
            if more == 0 {
                continue;
            }
            item["count"] = Value::from(more);
        }
        rest.push(item);
    }
    rest
}

fn drain_widget_and_app_group_json(
    tx: &rusqlite::Transaction<'_>,
    source_tag: &str,
    raw_json: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<WidgetPrefsDrainSummary> {
    let mut summary = WidgetPrefsDrainSummary::default();
    let Ok(parsed) = serde_json::from_str::<Value>(raw_json) else {
        report.skipped_invalid += 1;
        return Ok(summary);
    };
    let Some(map) = parsed.as_object() else {
        report.skipped_invalid += 1;
        return Ok(summary);
    };

    for (key, value) in map {
        // Android widget instance configs (`config.<appWidgetId>`) MUST be left untouched!
        if key.starts_with("config.") {
            summary.preserved_config_keys.push(key.clone());
            continue;
        }

        match key.as_str() {
            "widgets.pendingTasbeeh" | "pendingTasbeeh" => {
                let items = parse_json_array_or_stringified_array(value);
                // The taps are added to the counts, so remember in this same transaction which ones
                // were. If the app is killed before the live queue is cleared, the next run sees
                // the same queue again, perhaps with more taps at its end.
                let canonical_items = serde_json::to_string(&items).unwrap_or_default();
                let applied_key = format!("{APPLIED_TASBEEH_META_PREFIX}{source_tag}");
                let applied: Vec<Value> = read_user_meta(tx, &applied_key)?
                    .and_then(|raw| serde_json::from_str(&raw).ok())
                    .unwrap_or_default();
                // Marker of a queue applied by a build that kept only its fingerprint.
                let fingerprint_key = format!(
                    "migration_v2_pending_tasbeeh_applied:{source_tag}:{}",
                    sha256_hex(canonical_items.as_bytes())
                );
                let new_items = if read_user_meta(tx, &fingerprint_key)?.is_some() {
                    Vec::new()
                } else {
                    unapplied_pending_tasbeeh(&applied, items)
                };

                for item in new_items {
                    let Some(dhikr_id) = item
                        .get("dhikrId")
                        .and_then(Value::as_str)
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                    else {
                        report.skipped_invalid += 1;
                        continue;
                    };
                    let count = item
                        .get("count")
                        .and_then(Value::as_i64)
                        .unwrap_or(0)
                        .max(0);
                    let day_raw = item.get("day").and_then(Value::as_str).unwrap_or("");
                    let date_ymd = if parse_ymd(day_raw).is_ok() {
                        day_raw.trim().to_owned()
                    } else {
                        epoch_ms_to_local_ymd(tx, migrated_at_ms)?
                    };
                    let reset = item.get("reset").and_then(Value::as_bool).unwrap_or(false);

                    if reset {
                        tx.execute(
                            "INSERT INTO tasbih_daily_counts (
                                dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                             ) VALUES (?1, ?2, ?3, 1, 0, ?4)
                             ON CONFLICT(dhikr_key, date_ymd) DO UPDATE SET
                                count = excluded.count,
                                completed = CASE WHEN excluded.count >= target_count THEN 1 ELSE 0 END,
                                updated_at_ms = MAX(updated_at_ms, excluded.updated_at_ms)",
                            params![dhikr_id, &date_ymd, count, migrated_at_ms],
                        )
                        .map_err(map_sqlite_err)?;
                    } else {
                        tx.execute(
                            "INSERT INTO tasbih_daily_counts (
                                dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                             ) VALUES (?1, ?2, ?3, 1, 0, ?4)
                             ON CONFLICT(dhikr_key, date_ymd) DO UPDATE SET
                                count = count + excluded.count,
                                completed = CASE WHEN count + excluded.count >= target_count THEN 1 ELSE completed END,
                                updated_at_ms = MAX(updated_at_ms, excluded.updated_at_ms)",
                            params![dhikr_id, &date_ymd, count, migrated_at_ms],
                        )
                        .map_err(map_sqlite_err)?;
                    }
                    summary.pending_tasbeeh_applied += 1;
                    report.widget_pending_tasbeeh_drained += 1;
                }
                write_user_meta(tx, &applied_key, &canonical_items)?;
                summary.drained_keys.push(key.clone());
            }
            "widgets.adhkarSession" | "adhkarSession" => {
                let encoded = value_to_canonical_json_string(value);
                if !encoded.is_empty() && encoded != "null" {
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "widgets.adhkarSession",
                        &encoded,
                        migrated_at_ms,
                    )?;
                    summary.adhkar_session_preserved = true;
                    summary.drained_keys.push(key.clone());
                }
            }
            "widgets.artworkRequests" | "artworkRequests" => {
                let encoded = value_to_canonical_json_string(value);
                if !encoded.is_empty() && encoded != "null" {
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "widgets.artworkRequests",
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
            "widgets.commandsHandledThrough" | "commandsHandledThrough" => {
                let encoded = value_to_canonical_json_string(value);
                if !encoded.is_empty() && encoded != "null" {
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "widgets.commandsHandledThrough",
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
            "widgets.adhkarPlaybackOverride" | "adhkarPlaybackOverride" => {
                let encoded = value_to_canonical_json_string(value);
                if !encoded.is_empty() && encoded != "null" {
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "widgets.adhkarPlaybackOverride",
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
            "widgets.playbackOverride" | "playbackOverride" => {
                let encoded = value_to_canonical_json_string(value);
                if !encoded.is_empty() && encoded != "null" {
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "widgets.playbackOverride",
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
            "widgets.commandQueue" | "commandQueue" => {
                let cmds = parse_json_array_or_stringified_array(value);
                let fresh: Vec<Value> = cmds
                    .into_iter()
                    .filter(|c| {
                        if migrated_at_ms <= 0 {
                            return true;
                        }
                        let enq = c
                            .get("enqueuedAt")
                            .and_then(|v| {
                                v.as_i64().or_else(|| v.as_f64().map(|f| f.round() as i64))
                            })
                            .map(normalize_timestamp_ms)
                            .unwrap_or(0);
                        migrated_at_ms.saturating_sub(enq) <= COMMAND_QUEUE_FRESH_TTL_MS
                    })
                    .collect();
                if !fresh.is_empty() {
                    let encoded = serde_json::to_string(&fresh).unwrap_or_else(|_| "[]".to_owned());
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "widgets.commandQueue",
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
            "bayaanShareKey" => {
                let raw_str = value_to_canonical_json_string(value);
                if !raw_str.is_empty() && raw_str != "null" {
                    if let Ok(handoff) = parse_share_extension_payload(&raw_str, None)
                        && !handoff.audio_files.is_empty()
                    {
                        let files_json = serde_json::to_string(&handoff.audio_files)
                            .unwrap_or_else(|_| "[]".to_owned());
                        let id = format!(
                            "migrated-share-{}",
                            &sha256_hex(files_json.as_bytes())[..16]
                        );
                        let changed = tx
                            .execute(
                                "INSERT OR IGNORE INTO share_extension_handoffs (
                                    id, nonce, app_group_id, defaults_key, redirect_type,
                                    files_json, skipped_non_audio_count, received_at_ms, processed_at_ms
                                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, NULL)",
                                params![
                                    &id,
                                    handoff.nonce.as_deref(),
                                    &handoff.app_group_id,
                                    &handoff.defaults_key,
                                    handoff.redirect_type.as_deref(),
                                    &files_json,
                                    i64::try_from(handoff.skipped_non_audio_count).unwrap_or(0),
                                    migrated_at_ms,
                                ],
                            )
                            .map_err(map_sqlite_err)?;
                        report.share_handoffs_imported += changed;
                        summary.share_handoffs_imported += changed;
                    }
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "app_group:bayaanShareKey",
                        &raw_str,
                        migrated_at_ms,
                    )?;
                    summary.drained_keys.push(key.clone());
                }
            }
            // `pendingEvents` stays in the live queue: the widget sync sends each event once, when
            // analytics is ready and the user has consented.
            _ => {}
        }
    }

    Ok(summary)
}
