//! Verification of a finished migration against the row counts expected from the legacy sources.

use super::*;

impl UserDb {
    /// Verifies that every legacy source database, AsyncStorage/MMKV category, reciter
    /// merge invariant, rewayah canonicalization invariant, migration journal stage, and
    /// on-disk media directory matches the migrated [`UserDb`] state.
    ///
    /// A category passes when its rows are there now, or were there when its stage committed:
    /// rows missing since then were removed by the user, not lost by the import.
    pub fn verify_rn_v2_migration(
        &self,
        bundle: &RnV2MigrationBundle,
    ) -> BayaanResult<MigrationVerificationReport> {
        self.ensure_migration_tables()?;

        let journal = self.list_migration_journal()?;
        let mut bundle = without_damaged_user_databases(bundle, &mut BTreeMap::new())?;
        // Nothing is expected from the content the import had no room for.
        for entry in &journal {
            if entry.checksum != disk_full_checksum(&entry.stage) {
                continue;
            }
            if entry.stage == MigrationStage::TimestampsCache.as_str() {
                bundle.timestamps_v5_db = None;
            } else if entry.stage == MigrationStage::OfflineEditions.as_str() {
                bundle.tafaseer_db = None;
                bundle.translations_db = None;
            }
        }
        let bundle = &bundle;
        let merged_kv = collect_legacy_kv_map(bundle, &mut BTreeMap::new())?;
        let expected = compute_source_expected_counts(bundle, &merged_kv)?;
        let migration_completed = self.is_full_v2_migration_completed()?;

        let conn = lock_mutex(&self.conn, "user")?;
        let imported = read_imported_counts(&conn, &journal)?;

        let mut categories = Vec::new();
        let mut mismatches = Vec::new();

        for (name, in_source) in expected.by_category() {
            let table = IMPORTED_CATEGORIES
                .iter()
                .find(|(category, _, _)| *category == name)
                .map_or(name, |(_, table, _)| table);
            let mut migrated_count = count_table_rows(&conn, table)?;
            let recorded = imported.get(name).copied();
            // An import from before the category existed did not bring it over.
            let source_count = if recorded == Some(None) { 0 } else { in_source };
            let imported_count = recorded.flatten().unwrap_or(0);
            // The staging copies are removed once the live databases are verified.
            if table.starts_with("migrated_") && migrated_count < imported_count {
                migrated_count = imported_count.min(source_count.max(migrated_count));
            }
            let passed = migrated_count >= source_count || imported_count >= source_count;
            if !passed {
                mismatches.push(format!(
                    "category '{name}' count mismatch: source={source_count}, migrated={migrated_count}"
                ));
            }
            categories.push(CategoryVerification {
                category: name.to_owned(),
                source_count,
                migrated_count,
                passed,
                note: (passed && migrated_count < source_count)
                    .then(|| "rows removed after the import".to_owned()),
            });
        }

        // Post-condition 1: ZERO legacy merged reciter from_ids remain in UserDb tables
        for rule in RECITER_MERGES {
            for (table, col) in [
                ("favorite_reciters", "reciter_id"),
                ("favorite_surahs", "reciter_id"),
                ("playlist_items", "reciter_id"),
                ("user_uploads", "reciter_id"),
                ("downloaded_surahs", "reciter_id"),
                ("listening_history", "reciter_id"),
            ] {
                let sql = format!("SELECT COUNT(*) FROM {table} WHERE {col} = ?1");
                let stale: i64 = conn
                    .query_row(&sql, [rule.from_id], |row| row.get(0))
                    .map_err(map_sqlite_err)?;
                if stale > 0 {
                    mismatches.push(format!(
                        "unmerged reciter '{}' still present in {table}.{col} ({stale} rows)",
                        rule.from_id
                    ));
                }
            }
        }

        // Post-condition 2: ZERO pre-canonical rewayah slugs remain in annotation/progress tables
        let pre_canonical = ["shouba", "bazzi", "qumbul", "qaloon", "doori", "soosi"];
        for (table, col) in [
            ("bookmarks", "rewayah_id"),
            ("verse_notes", "rewayah_id"),
            ("verse_highlights", "rewayah_id"),
            ("reading_progress", "rewayah"),
        ] {
            for old_slug in pre_canonical {
                let sql = format!("SELECT COUNT(*) FROM {table} WHERE LOWER({col}) = ?1");
                let stale: i64 = conn
                    .query_row(&sql, [old_slug], |row| row.get(0))
                    .map_err(map_sqlite_err)?;
                if stale > 0 {
                    mismatches.push(format!(
                        "unmigrated rewayah slug '{old_slug}' still present in {table}.{col} ({stale} rows)"
                    ));
                }
            }
        }

        // Collect tracked upload filenames for media continuity check
        let tracked_uploads = {
            let mut stmt = conn
                .prepare("SELECT local_path FROM user_uploads ORDER BY id ASC")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| row.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            let mut paths = Vec::new();
            for row in rows {
                paths.push(row.map_err(map_sqlite_err)?);
            }
            paths
        };

        drop(conn);

        let media_continuity = match bundle.documents_dir.as_deref() {
            Some(dir) if dir.is_dir() => {
                inspect_media_continuity(dir, bundle.models_dir.as_deref(), &tracked_uploads)
            }
            _ => MediaContinuityReport::default(),
        };

        let journal_stages_total = MigrationStage::ALL.len();
        let journal_stages_completed = journal.iter().filter(|e| e.status == "completed").count();

        if !migration_completed {
            mismatches.push("migration_v2_full_completed flag is not set".to_owned());
        }
        if journal_stages_completed < journal_stages_total {
            mismatches.push(format!(
                "migration_journal incomplete: {journal_stages_completed}/{journal_stages_total} stages completed"
            ));
        }

        // Deterministic verification checksum over category counts & journal entries
        let mut checksum_buf = String::new();
        for cat in &categories {
            checksum_buf.push_str(&format!(
                "{}:{}:{}:{};",
                cat.category, cat.source_count, cat.migrated_count, cat.passed
            ));
        }
        for entry in &journal {
            checksum_buf.push_str(&format!(
                "j:{}:{}:{};",
                entry.stage, entry.status, entry.checksum
            ));
        }
        let verification_checksum = sha256_hex(checksum_buf.as_bytes());
        let passed = mismatches.is_empty();

        Ok(MigrationVerificationReport {
            passed,
            migration_completed,
            journal_stages_completed,
            journal_stages_total,
            categories,
            media_continuity,
            verification_checksum,
            mismatches,
        })
    }
}

// ── Verification Expected Source Counter ────────────────────────────────────

#[derive(Debug, Default)]
struct ExpectedSourceCounts {
    bookmarks: usize,
    notes: usize,
    highlights: usize,
    playlists: usize,
    playlist_items: usize,
    favorite_adhkar: usize,
    tasbih_daily_counts: usize,
    custom_reciters: usize,
    user_uploads: usize,
    recitation_takes: usize,
    recitation_take_ayat: usize,
    recitation_word_results: usize,
    recitation_dismissed_flags: usize,
    timestamps_cached_surahs: usize,
    timestamps_ayahs: usize,
    tafaseer_editions: usize,
    tafaseer_verses: usize,
    translation_editions: usize,
    translation_verses: usize,
    translation_footnotes: usize,
    favorite_reciters: usize,
    favorite_surahs: usize,
    listening_history: usize,
    downloaded_surahs: usize,
    khatmah_plans: usize,
}

impl ExpectedSourceCounts {
    fn by_category(&self) -> [(&'static str, usize); 25] {
        [
            ("bookmarks", self.bookmarks),
            ("notes", self.notes),
            ("highlights", self.highlights),
            ("playlists", self.playlists),
            ("playlist_items", self.playlist_items),
            ("favorite_adhkar", self.favorite_adhkar),
            ("tasbih_daily_counts", self.tasbih_daily_counts),
            ("custom_reciters", self.custom_reciters),
            ("user_uploads", self.user_uploads),
            ("recitation_takes", self.recitation_takes),
            ("recitation_take_ayat", self.recitation_take_ayat),
            ("recitation_word_results", self.recitation_word_results),
            (
                "recitation_dismissed_flags",
                self.recitation_dismissed_flags,
            ),
            ("timestamps_cached_surahs", self.timestamps_cached_surahs),
            ("timestamps_ayahs", self.timestamps_ayahs),
            ("tafaseer_editions", self.tafaseer_editions),
            ("tafaseer_verses", self.tafaseer_verses),
            ("translation_editions", self.translation_editions),
            ("translation_verses", self.translation_verses),
            ("translation_footnotes", self.translation_footnotes),
            ("favorite_reciters", self.favorite_reciters),
            ("favorite_surahs", self.favorite_surahs),
            ("listening_history", self.listening_history),
            ("downloaded_surahs", self.downloaded_surahs),
            ("khatmah_plans", self.khatmah_plans),
        ]
    }
}

fn compute_source_expected_counts(
    bundle: &RnV2MigrationBundle,
    kv: &BTreeMap<String, String>,
) -> BayaanResult<ExpectedSourceCounts> {
    let mut exp = ExpectedSourceCounts::default();

    // 1. verse-annotations.db
    if let Some(ref p) = bundle.verse_annotations_db
        && p.is_file()
    {
        let conn = open_legacy_read_only(p)?;
        let mut ignored = 0usize;
        let bms = read_legacy_annotations_bookmarks(&conn, None, &mut ignored)?;
        let unique_bm_keys: HashSet<&str> = bms.iter().map(|b| b.verse_key.as_str()).collect();
        exp.bookmarks = unique_bm_keys.len();

        let notes = read_legacy_annotations_notes(&conn, &mut ignored)?;
        exp.notes = notes.len();

        let hls = read_legacy_annotations_highlights(&conn, None, &mut ignored)?;
        let unique_hl_keys: HashSet<&str> = hls.iter().map(|h| h.verse_key.as_str()).collect();
        exp.highlights = unique_hl_keys.len();
    }

    // 2. playlists.db
    if let Some(ref p) = bundle.playlists_db
        && p.is_file()
    {
        let conn = open_legacy_read_only(p)?;
        let mut valid_pids = HashSet::new();
        if table_exists(&conn, "user_playlists")? {
            let mut stmt = conn
                .prepare("SELECT id FROM user_playlists")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| r.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            for r in rows {
                let id = r.map_err(map_sqlite_err)?;
                if !id.trim().is_empty() {
                    valid_pids.insert(id);
                }
            }
            exp.playlists = valid_pids.len();
        }
        if table_exists(&conn, "playlist_items")? {
            let has_up = column_exists(&conn, "playlist_items", "user_recitation_id")?;
            let sql = if has_up {
                "SELECT playlist_id, surah_id, user_recitation_id, reciter_id, rewayat_id FROM playlist_items"
            } else {
                "SELECT playlist_id, surah_id, NULL, reciter_id, rewayat_id FROM playlist_items"
            };
            let removed_ids = crate::removed_reciters::removed_reciter_ids_in_kv(kv);
            let mut stmt = conn.prepare(sql).map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, Option<String>>(2)?,
                        r.get::<_, String>(3)?,
                        r.get::<_, Option<String>>(4)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            for r in rows {
                let (pid, s_str, up, reciter_id, rewayat_id) = r.map_err(map_sqlite_err)?;
                if crate::removed_reciters::is_removed_playlist_item(
                    &reciter_id,
                    rewayat_id.as_deref(),
                    &removed_ids,
                ) {
                    continue;
                }
                let valid_surah = match s_str.trim().parse::<u16>() {
                    Ok(0) => up.is_some(),
                    Ok(n) => VerseKey::max_ayah_for_surah(n).is_ok(),
                    Err(_) => false,
                };
                if valid_surah && valid_pids.contains(&pid) {
                    exp.playlist_items += 1;
                }
            }
        }
    }

    // 3. adhkar.db + pendingTasbeeh keys
    //
    // A dhikr_counts row (or a tap without a day) is filed under a day that depends on the device
    // time zone, which may have changed since the import. So it only counts when no dated tap
    // names the same dhikr: the two may have become one row.
    let mut dated_taps: HashSet<(String, String)> = HashSet::new();
    let mut undated_ids: HashSet<String> = HashSet::new();
    if let Some(ref p) = bundle.adhkar_db
        && p.is_file()
    {
        let conn = open_legacy_read_only(p)?;
        if table_exists(&conn, "dhikr_favorites")? {
            let mut stmt = conn
                .prepare("SELECT dhikr_id FROM dhikr_favorites")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| r.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            for r in rows {
                if !r.map_err(map_sqlite_err)?.trim().is_empty() {
                    exp.favorite_adhkar += 1;
                }
            }
        }
        if table_exists(&conn, "dhikr_counts")? {
            let mut stmt = conn
                .prepare("SELECT dhikr_id, count FROM dhikr_counts")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)))
                .map_err(map_sqlite_err)?;
            for r in rows {
                let (dk, cnt) = r.map_err(map_sqlite_err)?;
                if !dk.trim().is_empty() && cnt >= 0 {
                    undated_ids.insert(dk);
                }
            }
        }
    }
    for widget_json in [
        bundle.app_group_defaults_json.as_deref(),
        bundle.widgets_prefs_json.as_deref(),
    ]
    .into_iter()
    .flatten()
    {
        if let Ok(Value::Object(map)) = serde_json::from_str::<Value>(widget_json) {
            for k in ["widgets.pendingTasbeeh", "pendingTasbeeh"] {
                if let Some(val) = map.get(k) {
                    for item in parse_json_array_or_stringified_array(val) {
                        if let Some(id) = item
                            .get("dhikrId")
                            .and_then(Value::as_str)
                            .map(str::trim)
                            .filter(|s| !s.is_empty())
                        {
                            let day_raw = item.get("day").and_then(Value::as_str).unwrap_or("");
                            if parse_ymd(day_raw).is_ok() {
                                dated_taps.insert((id.to_owned(), day_raw.trim().to_owned()));
                            } else {
                                undated_ids.insert(id.to_owned());
                            }
                        }
                    }
                }
            }
        }
    }
    undated_ids.retain(|id| !dated_taps.iter().any(|(dated, _)| dated == id));
    exp.tasbih_daily_counts = dated_taps.len() + undated_ids.len();

    // 4. uploads.db
    if let Some(ref p) = bundle.uploads_db
        && p.is_file()
    {
        let conn = open_legacy_read_only(p)?;
        if table_exists(&conn, "custom_reciters")? {
            exp.custom_reciters = count_rows_where(&conn, "custom_reciters", "TRIM(id) <> ''")?;
        }
        if table_exists(&conn, "uploaded_recitations")? {
            exp.user_uploads = count_rows_where(
                &conn,
                "uploaded_recitations",
                "TRIM(id) <> '' AND TRIM(file_path) <> ''",
            )?;
        }
    }

    // 5. recitation-log.db
    if let Some(ref p) = bundle.recitation_log_db
        && p.is_file()
    {
        let conn = open_legacy_read_only(p)?;
        let mut take_ids = HashSet::new();
        if table_exists(&conn, "takes")? {
            let mut stmt = conn
                .prepare("SELECT id FROM takes")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| r.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            for r in rows {
                let id = r.map_err(map_sqlite_err)?;
                if !id.trim().is_empty() {
                    take_ids.insert(id);
                }
            }
            exp.recitation_takes = take_ids.len();
        }
        if table_exists(&conn, "take_ayat")? {
            let mut stmt = conn
                .prepare("SELECT take_id FROM take_ayat")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| r.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            for r in rows {
                if take_ids.contains(&r.map_err(map_sqlite_err)?) {
                    exp.recitation_take_ayat += 1;
                }
            }
        }
        if table_exists(&conn, "word_results")? {
            let mut stmt = conn
                .prepare("SELECT take_id FROM word_results")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| r.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            for r in rows {
                if take_ids.contains(&r.map_err(map_sqlite_err)?) {
                    exp.recitation_word_results += 1;
                }
            }
        }
        if table_exists(&conn, "dismissed_flags")? {
            exp.recitation_dismissed_flags =
                count_rows_where(&conn, "dismissed_flags", "TRIM(key) <> ''")?;
        }
    }

    // 6-8. Offline caches (strictly ignoring timestamps v3/v4!). One that cannot be read was
    // skipped by the import, so nothing is expected from it.
    let timestamps_db = bundle
        .timestamps_v5_db
        .as_deref()
        .filter(|p| p.is_file() && is_allowed_timestamps_v5_path(p));
    ((exp.timestamps_cached_surahs, exp.timestamps_ayahs), _) =
        read_cache_source(timestamps_db, |p| {
            let conn = open_legacy_read_only(p)?;
            if !table_exists(&conn, "cached_surahs")? {
                return Ok((0, 0));
            }
            const VALID_SURAH: &str = "TRIM(rewayat_id) <> '' AND surah_number BETWEEN 1 AND 114";
            let surahs = count_rows_where(&conn, "cached_surahs", VALID_SURAH)?;
            let ayahs = if table_exists(&conn, "ayah_timestamps")? {
                count_rows_where(
                    &conn,
                    "ayah_timestamps",
                    &format!(
                        "{VALID_SURAH} AND ayah_number >= 0
                         AND (rewayat_id, surah_number) IN
                             (SELECT rewayat_id, surah_number FROM cached_surahs)"
                    ),
                )?
            } else {
                0
            };
            Ok((surahs, ayahs))
        })?;

    let count = |conn: &Connection, table: &str, valid: &str| {
        if table_exists(conn, table)? {
            count_rows_where(conn, table, valid)
        } else {
            Ok(0)
        }
    };
    ((exp.tafaseer_editions, exp.tafaseer_verses), _) = read_cache_source(
        bundle.tafaseer_db.as_deref().filter(|p| p.is_file()),
        |p: &Path| {
            let conn = open_legacy_read_only(p)?;
            Ok((
                count(&conn, "tafseer_metadata", "TRIM(identifier) <> ''")?,
                count(
                    &conn,
                    "tafaseer",
                    "TRIM(identifier) <> '' AND TRIM(verse_key) <> ''",
                )?,
            ))
        },
    )?;
    // The downloaded Saheeh International is not imported: the bundled one stands for it.
    let count_translations = |p: &Path| {
        let conn = open_legacy_read_only(p)?;
        let imported = |also: &str| {
            format!(
                "TRIM(identifier) <> '' AND identifier <> '{RN_QF_SAHEEH_TRANSLATION_ID}'{also}"
            )
        };
        Ok((
            count(&conn, "translation_metadata", &imported(""))?,
            count(
                &conn,
                "translations",
                &imported(" AND TRIM(verse_key) <> ''"),
            )?,
            count(
                &conn,
                "translation_footnotes",
                &imported(" AND TRIM(footnote_id) <> ''"),
            )?,
        ))
    };
    (
        (
            exp.translation_editions,
            exp.translation_verses,
            exp.translation_footnotes,
        ),
        _,
    ) = read_cache_source(
        bundle.translations_db.as_deref().filter(|p| p.is_file()),
        count_translations,
    )?;

    // 9. AsyncStorage / MMKV expected canonical counts
    if let Some(raw) = kv
        .get("player-favorite-reciters-storage")
        .or_else(|| kv.get("favoriteReciters"))
        && let Ok((state, _)) = unwrap_zustand_state_with_version(raw)
    {
        let mut unique_ids = HashSet::new();
        if let Some(obj) = state.as_object() {
            if let Some(ids) = obj.get("favoriteReciterIds").and_then(Value::as_array) {
                for item in ids {
                    if let Some(id) = item
                        .as_str()
                        .or_else(|| item.get("id").and_then(Value::as_str))
                        .filter(|s| !s.trim().is_empty())
                    {
                        unique_ids.insert(canonical_reciter_id(id).to_owned());
                    }
                }
            }
            if let Some(map) = obj.get("favoriteReciters").and_then(Value::as_object) {
                for id in map.keys().filter(|s| !s.trim().is_empty()) {
                    unique_ids.insert(canonical_reciter_id(id).to_owned());
                }
            }
        } else if let Some(arr) = state.as_array() {
            for item in arr {
                if let Some(id) = item
                    .as_str()
                    .or_else(|| item.get("id").and_then(Value::as_str))
                    .filter(|s| !s.trim().is_empty())
                {
                    unique_ids.insert(canonical_reciter_id(id).to_owned());
                }
            }
        }
        exp.favorite_reciters = unique_ids.len();
    }

    if let Some(raw) = kv.get("loved-tracks-store")
        && let Ok((state, _)) = unwrap_zustand_state_with_version(raw)
        && let Some(tracks) = state.get("tracks").and_then(Value::as_array)
    {
        let mut unique_keys = HashSet::new();
        for t in tracks {
            let rid =
                canonical_reciter_id(t.get("reciterId").and_then(Value::as_str).unwrap_or(""));
            let rw = t.get("rewayatId").and_then(Value::as_str).unwrap_or("");
            let up = t
                .get("userRecitationId")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty());
            let surah_opt = t.get("surahId").and_then(|v| {
                v.as_u64()
                    .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
            });
            if let Some(uid) = up {
                unique_keys.insert(format!("up:{uid}"));
            } else if let Some(s) = surah_opt.filter(|&n| (1..=114).contains(&n)) {
                unique_keys.insert(format!("cat:{s}:{rid}:{rw}"));
            }
        }
        exp.favorite_surahs = unique_keys.len();
    }

    if let Some(raw) = kv.get("player-recently-played-storage")
        && let Ok((state, _)) = unwrap_zustand_state_with_version(raw)
        && let Some(tracks) = state.get("recentTracks").and_then(Value::as_array)
    {
        let mut unique_ids = HashSet::new();
        for t in tracks {
            let Some(rid_raw) = t
                .get("reciter")
                .and_then(|r| r.get("id"))
                .and_then(Value::as_str)
                .or_else(|| t.get("reciterId").and_then(Value::as_str))
            else {
                continue;
            };
            let rid = canonical_reciter_id(rid_raw);
            let rw = t.get("rewayatId").and_then(Value::as_str).unwrap_or("");
            let is_up = t
                .get("isUserUpload")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            let up = t.get("userRecitationId").and_then(Value::as_str);
            let surah_opt = t
                .get("surah")
                .and_then(|s| s.get("id"))
                .and_then(Value::as_u64)
                .or_else(|| {
                    t.get("surahId").and_then(|v| {
                        v.as_u64()
                            .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
                    })
                });
            let surah_i = match surah_opt {
                Some(s) if (1..=114).contains(&s) => s as i64,
                _ if is_up => 0,
                _ => continue,
            };
            let id = match up {
                Some(uid) => format!("upload-{uid}"),
                None => format!("{rid}:{rw}:{surah_i}"),
            };
            unique_ids.insert(id);
        }
        exp.listening_history = unique_ids.len();
    }

    if let Some(raw) = kv.get("downloads-store")
        && let Ok((state, _)) = unwrap_zustand_state_with_version(raw)
        && let Some(dls) = state.get("downloads").and_then(Value::as_array)
    {
        let mut unique_dls = HashSet::new();
        for dl in dls {
            let Some(rid_raw) = dl.get("reciterId").and_then(Value::as_str) else {
                continue;
            };
            let surah_opt = dl.get("surahId").and_then(|v| {
                v.as_u64()
                    .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
            });
            let Some(s) = surah_opt.filter(|&n| (1..=114).contains(&n)) else {
                continue;
            };
            let status = dl
                .get("status")
                .and_then(Value::as_str)
                .and_then(DownloadStatus::parse)
                .unwrap_or(DownloadStatus::Completed);
            if status == DownloadStatus::Completed {
                let rid = canonical_reciter_id(rid_raw);
                let rw = dl.get("rewayatId").and_then(Value::as_str).unwrap_or("");
                unique_dls.insert((rid.to_owned(), rw.to_owned(), s));
            }
        }
        exp.downloaded_surahs = unique_dls.len();
    }

    let khatmah_raw = bundle
        .khatmah_json
        .clone()
        .or_else(|| {
            mmkv_get_string(
                &bundle.mmkv_values,
                "analytics-aggregation",
                "analytics:khatmah:current",
            )
        })
        .or_else(|| kv.get("analytics:khatmah:current").cloned());
    if let Some(raw) = khatmah_raw
        && let Ok(parsed) = serde_json::from_str::<Value>(&raw)
        && parsed.get("id").and_then(Value::as_str).is_some()
    {
        exp.khatmah_plans = 1;
    }

    Ok(exp)
}
