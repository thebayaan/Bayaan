//! Small shared helpers: cancellation, row counting, stage checksums, file name tests and
//! timestamp unit conversion.

use super::*;

// ── Low-Level Utilities & Pure-Rust SHA-256 ─────────────────────────────────

pub(super) fn check_cancel(cancel: Option<&AtomicBool>) -> BayaanResult<()> {
    if let Some(flag) = cancel
        && flag.load(Ordering::SeqCst)
    {
        return Err(BayaanError::Cancelled);
    }
    Ok(())
}

pub(super) fn is_allowed_timestamps_v5_path(path: &Path) -> bool {
    let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
        return false;
    };
    let lower = name.to_ascii_lowercase();
    if lower.contains("timestamps_v3") || lower.contains("timestamps_v4") {
        return false;
    }
    !matches!(
        classify_legacy_sqlite_db(name),
        LegacySqliteDbClass::RetiredLegacy | LegacySqliteDbClass::BundledReadOnly
    )
}

pub(super) fn count_table_rows(conn: &Connection, table: &str) -> BayaanResult<usize> {
    count_rows_where(conn, table, "1")
}

pub(super) fn count_rows_where(
    conn: &Connection,
    table: &str,
    condition: &str,
) -> BayaanResult<usize> {
    let sql = format!("SELECT COUNT(*) FROM \"{table}\" WHERE {condition}");
    let count: i64 = conn
        .query_row(&sql, [], |r| r.get(0))
        .map_err(map_sqlite_err)?;
    Ok(usize::try_from(count.max(0)).unwrap_or(0))
}

pub(super) fn file_input_checksum(tag: &str, path: &Path) -> BayaanResult<String> {
    // Read in pieces: these databases can be larger than the memory the app may take.
    let mut hasher = Sha256::new();
    std::fs::File::open(path)
        .and_then(|mut file| std::io::copy(&mut file, &mut hasher))
        .map_err(|e| BayaanError::IoError {
            message: format!("failed to read legacy source '{}': {e}", path.display()),
        })?;
    let file_hash = hasher.finish_hex();
    Ok(sha256_hex(format!("{tag}:{file_hash}").as_bytes()))
}

pub(super) fn compute_kv_mmkv_stage_checksum(
    bundle: &RnV2MigrationBundle,
    kv: &BTreeMap<String, String>,
) -> String {
    let mut buf = String::from("kv_mmkv:");
    for (k, v) in kv {
        buf.push_str(k);
        buf.push('=');
        buf.push_str(v);
        buf.push(';');
    }
    for (store, entries) in &bundle.mmkv_values {
        if SKIPPED_MMKV_CACHE_STORES.contains(&store.as_str()) {
            continue;
        }
        buf.push_str("mmkv:");
        buf.push_str(store);
        buf.push(':');
        for (k, v) in entries {
            buf.push_str(k);
            buf.push('=');
            buf.push_str(&v.to_string());
            buf.push(',');
        }
        buf.push(';');
    }
    for (k, v) in &bundle.extra_preferences {
        buf.push_str("extra:");
        buf.push_str(k);
        buf.push('=');
        buf.push_str(v);
        buf.push(';');
    }
    if let Some(ref lang) = bundle.language_preference {
        buf.push_str("lang:");
        buf.push_str(lang);
        buf.push(';');
    }
    if let Some(ref i18n_prefs) = bundle.i18n_util_prefs_json {
        buf.push_str("i18n_util:");
        buf.push_str(i18n_prefs);
        buf.push(';');
    }
    // The system locales and the documents path are left out: they change by themselves, and the
    // legacy data has not changed when they do.
    sha256_hex(buf.as_bytes())
}

pub(super) fn compute_finalize_checksum(
    bundle: &RnV2MigrationBundle,
    kv: &BTreeMap<String, String>,
) -> String {
    let mut parts = String::from("finalize:");
    for p in [
        bundle.verse_annotations_db.as_deref(),
        bundle.playlists_db.as_deref(),
        bundle.adhkar_db.as_deref(),
        bundle.uploads_db.as_deref(),
        bundle.recitation_log_db.as_deref(),
        bundle.timestamps_v5_db.as_deref(),
        bundle.tafaseer_db.as_deref(),
        bundle.translations_db.as_deref(),
        bundle.android_rk_storage_db.as_deref(),
    ]
    .into_iter()
    .flatten()
    {
        parts.push_str(&p.to_string_lossy());
        parts.push(';');
    }
    parts.push_str(&format!(
        "kv={};mmkv={};extra={};ag={};wp={}",
        kv.len(),
        bundle.mmkv_values.len(),
        bundle.extra_preferences.len(),
        bundle.app_group_defaults_json.is_some(),
        bundle.widgets_prefs_json.is_some(),
    ));
    sha256_hex(parts.as_bytes())
}

pub(super) fn report_row_sum(r: &RnV2FullMigrationReport) -> usize {
    r.bookmarks_imported
        + r.notes_imported
        + r.highlights_imported
        + r.playlists_imported
        + r.playlist_items_imported
        + r.reading_progress_imported
        + r.listening_history_imported
        + r.favorite_reciters_imported
        + r.favorite_surahs_imported
        + r.favorite_adhkar_imported
        + r.tasbih_counts_imported
        + r.khatmah_plans_imported
        + r.custom_reciters_imported
        + r.user_uploads_imported
        + r.downloads_imported
        + r.preferences_imported
        + r.recitation_takes_imported
        + r.recitation_take_ayat_imported
        + r.recitation_word_results_imported
        + r.recitation_dismissed_flags_imported
        + r.timestamps_cached_surahs_imported
        + r.timestamps_ayahs_imported
        + r.tafaseer_editions_imported
        + r.tafaseer_verses_imported
        + r.translation_editions_imported
        + r.translation_verses_imported
        + r.search_history_imported
        + r.share_handoffs_imported
        + r.widget_pending_tasbeeh_drained
        + r.widget_pending_events_drained
}

pub(super) fn extract_basename(path: &str) -> &str {
    let trimmed = path.trim();
    trimmed
        .rsplit(['/', '\\'])
        .find(|seg| !seg.is_empty())
        .unwrap_or(trimmed)
}

pub(super) fn is_surah_mp3_filename(name: &str) -> bool {
    let bytes = name.as_bytes();
    bytes.len() > 8
        && bytes[0].is_ascii_digit()
        && bytes[1].is_ascii_digit()
        && bytes[2].is_ascii_digit()
        && bytes[3] == b'_'
        && name.ends_with(".mp3")
}

pub(super) fn is_qcf_v4_font_filename(name: &str) -> bool {
    let Some(rest) = name.strip_prefix('p') else {
        return false;
    };
    let Some(num_str) = rest.strip_suffix("-v4.ttf") else {
        return false;
    };
    num_str.parse::<u16>().is_ok_and(|p| (1..=604).contains(&p))
}

pub(super) fn is_legacy_qcf_v2_font_filename(name: &str) -> bool {
    let Some(rest) = name.strip_prefix("QCF2") else {
        return false;
    };
    let num_part = rest
        .strip_suffix(".ttf.download")
        .or_else(|| rest.strip_suffix(".ttf"));
    matches!(
        num_part,
        Some(s) if s.len() == 3 && s.bytes().all(|b| b.is_ascii_digit())
    )
}

pub(super) fn collect_onnx_files(dir: &Path, out: &mut BTreeSet<PathBuf>) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let p = entry.path();
        if p.is_dir() {
            collect_onnx_files(&p, out);
        } else if p.is_file()
            && p.extension()
                .and_then(|e| e.to_str())
                .is_some_and(|e| e.eq_ignore_ascii_case("onnx"))
        {
            out.insert(p);
        }
    }
}

pub(super) fn normalize_timestamp_ms(raw: i64) -> i64 {
    if raw <= 0 {
        0
    } else if raw < 10_000_000_000 {
        raw.saturating_mul(1000)
    } else {
        raw
    }
}

pub(super) fn seconds_or_ms_to_ms(raw: f64) -> i64 {
    if raw <= 0.0 || !raw.is_finite() {
        return 0;
    }
    // RN track player stores duration in seconds (< 86,400s for any surah)
    if raw < 86_400.0 {
        (raw * 1000.0).round() as i64
    } else {
        raw.round() as i64
    }
}

/// Converts `player-recently-played-storage` `progress` to elapsed milliseconds.
///
/// In `origin/develop` (`recentlyPlayedStore.ts`), `progress` is a fraction in `[0.0, 1.0]`
/// of `duration` (seconds): `elapsed_ms = round(progress * duration_ms)`.
/// Values `> 1.0` are treated as legacy seconds/ms for backward compatibility.
pub(super) fn recently_played_progress_to_ms(raw_progress: f64, duration_ms: i64) -> i64 {
    if !raw_progress.is_finite() || raw_progress <= 0.0 {
        return 0;
    }
    if raw_progress <= 1.0 && duration_ms > 0 {
        ((raw_progress * duration_ms as f64).round() as i64).clamp(0, duration_ms)
    } else {
        seconds_or_ms_to_ms(raw_progress)
    }
}
