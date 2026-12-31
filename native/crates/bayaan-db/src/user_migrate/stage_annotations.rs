//! Stage 1: bookmarks, notes and highlights read from the legacy `verse-annotations.db`.

use super::*;

impl UserDb {
    // ── Stage 1: verse-annotations.db (bookmarks, notes, highlights, orphan notes_new) ──

    pub(super) fn run_stage_verse_annotations(
        &self,
        bundle: &RnV2MigrationBundle,
        account: Option<&str>,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::VerseAnnotations.as_str();
        let checksum = match bundle.verse_annotations_db.as_deref() {
            Some(p) if p.is_file() => file_input_checksum(stage_name, p)?,
            _ => sha256_hex(format!("{stage_name}:absent").as_bytes()),
        };

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut bookmarks = Vec::new();
        let mut notes = Vec::new();
        let mut highlights = Vec::new();
        let mut skipped = 0usize;

        if let Some(ref path) = bundle.verse_annotations_db
            && path.is_file()
        {
            let legacy = open_legacy_read_only(path)?;
            bookmarks = read_legacy_annotations_bookmarks(&legacy, account, &mut skipped)?;
            notes = read_legacy_annotations_notes(&legacy, &mut skipped)?;
            highlights = read_legacy_annotations_highlights(&legacy, account, &mut skipped)?;
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for bm in &bookmarks {
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO bookmarks (
                        id, verse_key, surah_number, ayah_number,
                        page_number, folder_id, label, rewayah_id, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, NULL, NULL, NULL, ?5, ?6, ?6)",
                    params![
                        &bm.id,
                        &bm.verse_key,
                        i64::from(bm.surah_number),
                        i64::from(bm.ayah_number),
                        &bm.rewayah_id,
                        bm.created_at_ms,
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.bookmarks_imported += changed;
            imported_rows += changed;
        }

        for note in &notes {
            let tags_json = serde_json::to_string(&note.tags).unwrap_or_else(|_| "[]".to_owned());
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO verse_notes (
                        id, verse_key, surah_number, ayah_number, body, tags_json,
                        verse_keys, rewayah_id, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                    params![
                        &note.id,
                        &note.verse_key,
                        i64::from(note.surah_number),
                        i64::from(note.ayah_number),
                        &note.content,
                        tags_json,
                        note.verse_keys_csv.as_deref(),
                        &note.rewayah_id,
                        note.created_at_ms,
                        note.updated_at_ms,
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.notes_imported += changed;
            imported_rows += changed;
        }

        for hl in &highlights {
            let exists_for_anchor: bool = tx
                .query_row(
                    "SELECT EXISTS(
                        SELECT 1 FROM verse_highlights
                         WHERE id = ?1 OR (verse_key = ?2 AND word_from IS NULL AND word_to IS NULL)
                         LIMIT 1
                     )",
                    params![&hl.id, &hl.verse_key],
                    |row| row.get::<_, i64>(0),
                )
                .map_err(map_sqlite_err)?
                != 0;
            if exists_for_anchor {
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO verse_highlights (
                        id, verse_key, surah_number, ayah_number, page_number,
                        word_from, word_to, color_hex, rewayah_id, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, NULL, NULL, NULL, ?5, ?6, ?7, ?7)",
                    params![
                        &hl.id,
                        &hl.verse_key,
                        i64::from(hl.surah_number),
                        i64::from(hl.ayah_number),
                        &hl.color_hex,
                        &hl.rewayah_id,
                        hl.created_at_ms,
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.highlights_imported += changed;
            imported_rows += changed;
        }

        report.skipped_invalid += skipped;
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

// ── Legacy `verse-annotations.db` Read-Only Importers ───────────────────────

pub(super) struct LegacyBookmarkRow {
    id: String,
    pub(super) verse_key: String,
    surah_number: u16,
    ayah_number: u16,
    rewayah_id: String,
    created_at_ms: i64,
}

pub(super) struct LegacyNoteRow {
    id: String,
    verse_key: String,
    surah_number: u16,
    ayah_number: u16,
    content: String,
    verse_keys_csv: Option<String>,
    tags: Vec<String>,
    rewayah_id: String,
    created_at_ms: i64,
    updated_at_ms: i64,
}

pub(super) struct LegacyHighlightRow {
    id: String,
    pub(super) verse_key: String,
    surah_number: u16,
    ayah_number: u16,
    color_hex: String,
    rewayah_id: String,
    created_at_ms: i64,
}

/// Parses an annotation anchor `"S:A"` or `"S:A:W"` (Hafs split-verse anchor or non-Hafs ayah
/// count), falling back to explicit `(surah_col, ayah_col)` when valid.
fn parse_annotation_anchor(
    raw_vk: &str,
    surah_col: Option<i64>,
    ayah_col: Option<i64>,
) -> Option<(String, u16, u16)> {
    let trimmed = raw_vk.trim();
    if trimmed.is_empty() {
        return None;
    }
    let parts: Vec<&str> = trimmed.split(':').collect();
    if parts.len() == 2 || parts.len() == 3 {
        let s = parts[0].trim().parse::<u16>().ok()?;
        let a = parts[1].trim().parse::<u16>().ok()?;
        if !(1..=114).contains(&s) || a == 0 {
            return None;
        }
        if parts.len() == 3 {
            let w = parts[2].trim().parse::<u16>().ok()?;
            if w == 0 {
                return None;
            }
            return Some((format!("{s}:{a}:{w}"), s, a));
        }
        return Some((format!("{s}:{a}"), s, a));
    }
    if let (Some(s_i), Some(a_i)) = (surah_col, ayah_col)
        && (1..=114).contains(&s_i)
        && a_i >= 1
        && let (Ok(s), Ok(a)) = (u16::try_from(s_i), u16::try_from(a_i))
    {
        return Some((format!("{s}:{a}"), s, a));
    }
    None
}

pub(super) fn read_legacy_annotations_bookmarks(
    legacy: &Connection,
    account: Option<&str>,
    skipped_invalid: &mut usize,
) -> BayaanResult<Vec<LegacyBookmarkRow>> {
    if !table_exists(legacy, "bookmarks")? {
        return Ok(Vec::new());
    }
    let has_rewayah = column_exists(legacy, "bookmarks", "rewayah_id")?;
    let has_surah = column_exists(legacy, "bookmarks", "surah_number")?;
    let has_ayah = column_exists(legacy, "bookmarks", "ayah_number")?;
    let s_col = if has_surah { "surah_number" } else { "NULL" };
    let a_col = if has_ayah { "ayah_number" } else { "NULL" };
    let r_col = if has_rewayah { "rewayah_id" } else { "NULL" };
    let (order, shown) = visible_rows_first(legacy, "bookmarks", account)?;
    let sql = format!(
        "SELECT id, verse_key, {s_col}, {a_col}, created_at, {r_col} FROM bookmarks{order}"
    );
    let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map(rusqlite::params_from_iter(shown), |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, Option<i64>>(2)?,
                row.get::<_, Option<i64>>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, Option<String>>(5)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, vk_raw, surah_opt, ayah_opt, created_at, rewayah_opt) =
            row.map_err(map_sqlite_err)?;
        if id.trim().is_empty() {
            *skipped_invalid += 1;
            continue;
        }
        let Some((verse_key, surah_number, ayah_number)) =
            parse_annotation_anchor(&vk_raw, surah_opt, ayah_opt)
        else {
            *skipped_invalid += 1;
            continue;
        };
        let rewayah_id = rewayah_opt
            .as_deref()
            .map(migrate_persisted_rewayah_id)
            .unwrap_or(REWAYAH_UNKNOWN_FALLBACK)
            .to_owned();
        out.push(LegacyBookmarkRow {
            id,
            verse_key,
            surah_number,
            ayah_number,
            rewayah_id,
            created_at_ms: normalize_timestamp_ms(created_at),
        });
    }
    Ok(out)
}

fn read_legacy_notes_table(
    legacy: &Connection,
    table_name: &str,
    seen_ids: &mut HashSet<String>,
    skipped_invalid: &mut usize,
    out: &mut Vec<LegacyNoteRow>,
) -> BayaanResult<()> {
    if !table_exists(legacy, table_name)? {
        return Ok(());
    }
    let row_count = count_table_rows(legacy, table_name)?;
    if row_count == 0 {
        return Ok(());
    }
    let has_verse_keys = column_exists(legacy, table_name, "verse_keys")?;
    let has_rewayah = column_exists(legacy, table_name, "rewayah_id")?;
    let has_surah = column_exists(legacy, table_name, "surah_number")?;
    let has_ayah = column_exists(legacy, table_name, "ayah_number")?;
    let s_col = if has_surah { "surah_number" } else { "NULL" };
    let a_col = if has_ayah { "ayah_number" } else { "NULL" };
    let vk_col = if has_verse_keys { "verse_keys" } else { "NULL" };
    let r_col = if has_rewayah { "rewayah_id" } else { "NULL" };
    let sql = format!(
        "SELECT id, verse_key, {s_col}, {a_col}, content, created_at, updated_at, {vk_col}, {r_col}
           FROM \"{table_name}\""
    );
    let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, Option<i64>>(2)?,
                row.get::<_, Option<i64>>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, i64>(6)?,
                row.get::<_, Option<String>>(7)?,
                row.get::<_, Option<String>>(8)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    for row in rows {
        let (id, vk_raw, surah_opt, ayah_opt, content, created_at, updated_at, vk_csv_opt, rew_opt) =
            row.map_err(map_sqlite_err)?;
        if id.trim().is_empty() || !seen_ids.insert(id.clone()) {
            continue;
        }
        let Some((verse_key, surah_number, ayah_number)) =
            parse_annotation_anchor(&vk_raw, surah_opt, ayah_opt)
        else {
            *skipped_invalid += 1;
            continue;
        };
        let rewayah_id = rew_opt
            .as_deref()
            .map(migrate_persisted_rewayah_id)
            .unwrap_or(REWAYAH_UNKNOWN_FALLBACK)
            .to_owned();
        let linked = vk_csv_opt
            .as_deref()
            .map(parse_legacy_verse_keys_list)
            .unwrap_or_default();
        let verse_keys_csv = if linked.is_empty() {
            None
        } else {
            Some(linked.join(","))
        };
        let mut tags = Vec::new();
        tags.push(format!("rewayah:{rewayah_id}"));
        for k in &linked {
            tags.push(format!("verse:{k}"));
        }
        out.push(LegacyNoteRow {
            id,
            verse_key,
            surah_number,
            ayah_number,
            content,
            verse_keys_csv,
            tags,
            rewayah_id,
            created_at_ms: normalize_timestamp_ms(created_at),
            updated_at_ms: normalize_timestamp_ms(updated_at),
        });
    }
    Ok(())
}

pub(super) fn read_legacy_annotations_notes(
    legacy: &Connection,
    skipped_invalid: &mut usize,
) -> BayaanResult<Vec<LegacyNoteRow>> {
    let mut out = Vec::new();
    let mut seen_ids = HashSet::new();
    read_legacy_notes_table(legacy, "notes", &mut seen_ids, skipped_invalid, &mut out)?;
    // Preserve any non-empty orphan `notes_new` rows; gracefully ignore empty 0-row orphan table.
    read_legacy_notes_table(
        legacy,
        "notes_new",
        &mut seen_ids,
        skipped_invalid,
        &mut out,
    )?;
    Ok(out)
}

pub(super) fn read_legacy_annotations_highlights(
    legacy: &Connection,
    account: Option<&str>,
    skipped_invalid: &mut usize,
) -> BayaanResult<Vec<LegacyHighlightRow>> {
    if !table_exists(legacy, "highlights")? {
        return Ok(Vec::new());
    }
    let has_rewayah = column_exists(legacy, "highlights", "rewayah_id")?;
    let has_surah = column_exists(legacy, "highlights", "surah_number")?;
    let has_ayah = column_exists(legacy, "highlights", "ayah_number")?;
    let s_col = if has_surah { "surah_number" } else { "NULL" };
    let a_col = if has_ayah { "ayah_number" } else { "NULL" };
    let r_col = if has_rewayah { "rewayah_id" } else { "NULL" };
    let (order, shown) = visible_rows_first(legacy, "highlights", account)?;
    let sql = format!(
        "SELECT id, verse_key, {s_col}, {a_col}, color, created_at, {r_col} FROM highlights{order}"
    );
    let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map(rusqlite::params_from_iter(shown), |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, Option<i64>>(2)?,
                row.get::<_, Option<i64>>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, Option<String>>(6)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, vk_raw, surah_opt, ayah_opt, color_raw, created_at, rewayah_opt) =
            row.map_err(map_sqlite_err)?;
        if id.trim().is_empty() {
            *skipped_invalid += 1;
            continue;
        }
        let Some((verse_key, surah_number, ayah_number)) =
            parse_annotation_anchor(&vk_raw, surah_opt, ayah_opt)
        else {
            *skipped_invalid += 1;
            continue;
        };
        let rewayah_id = rewayah_opt
            .as_deref()
            .map(migrate_persisted_rewayah_id)
            .unwrap_or(REWAYAH_UNKNOWN_FALLBACK)
            .to_owned();
        out.push(LegacyHighlightRow {
            id,
            verse_key,
            surah_number,
            ayah_number,
            color_hex: normalize_highlight_color_hex(&color_raw),
            rewayah_id,
            created_at_ms: normalize_timestamp_ms(created_at),
        });
    }
    Ok(out)
}

fn parse_legacy_verse_keys_list(raw: &str) -> Vec<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    if trimmed.starts_with('[')
        && let Ok(arr) = serde_json::from_str::<Vec<String>>(trimmed)
    {
        return arr
            .into_iter()
            .map(|s| s.trim().to_owned())
            .filter(|s| !s.is_empty())
            .collect();
    }
    trimmed
        .split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .collect()
}

fn normalize_highlight_color_hex(raw: &str) -> String {
    match raw.trim().to_ascii_lowercase().as_str() {
        "yellow" | "#fff3b0" => "#FFF3B0".to_owned(),
        "green" | "#b8f0c0" => "#B8F0C0".to_owned(),
        "blue" | "#b0d4ff" => "#B0D4FF".to_owned(),
        "orange" | "#ffd4b0" => "#FFD4B0".to_owned(),
        "purple" | "#d4b0ff" => "#D4B0FF".to_owned(),
        _ => raw.trim().to_owned(),
    }
}
