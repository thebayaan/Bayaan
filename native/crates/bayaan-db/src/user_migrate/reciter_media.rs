//! Merged reciter id remapping, rewayah id migration, widget preference key classification
//! and the read-only media continuity inspection.

use super::*;

// ── Public Reciter Merge, Rewayah & Media Continuity Helpers ────────────────

/// Maps a reciter ID through `RECITER_MERGES`, returning the canonical target ID.
pub fn canonical_reciter_id(id: &str) -> &str {
    for rule in RECITER_MERGES {
        if id == rule.from_id {
            return rule.to_id;
        }
    }
    id
}

/// Remaps a string through `RECITER_MERGES` matching `utils/reciterMerges.ts`:
/// - exact `from_id`, `from_slug`, `from_name`
/// - prefixed composite IDs `<from_id>-...` and `<from_id>:...`
/// - intentionally leaves filenames like `001_<from_id>_123.mp3` untouched!
pub fn remap_reciter_string(text: &str) -> String {
    for rule in RECITER_MERGES {
        if text == rule.from_id {
            return rule.to_id.to_owned();
        }
        if text == rule.from_slug {
            return rule.to_slug.to_owned();
        }
        if text == rule.from_name {
            return rule.to_name.to_owned();
        }
        if let Some(rest) = text.strip_prefix(rule.from_id)
            && (rest.starts_with('-') || rest.starts_with(':'))
        {
            return format!("{}{}", rule.to_id, rest);
        }
    }
    text.to_owned()
}

/// Recursively remaps `RECITER_MERGES` references inside any JSON value, deduplicating
/// string arrays and preserving existing target keys on object-key collisions.
pub fn remap_merged_reciter_value(value: &Value) -> (Value, bool) {
    match value {
        Value::String(s) => {
            let next = remap_reciter_string(s);
            let changed = next != *s;
            (Value::String(next), changed)
        }
        Value::Array(items) => {
            let mut next_items = Vec::with_capacity(items.len());
            let mut changed = false;
            for item in items {
                let (mapped, c) = remap_merged_reciter_value(item);
                if c {
                    changed = true;
                }
                next_items.push(mapped);
            }
            if !changed {
                return (value.clone(), false);
            }
            if next_items.iter().all(Value::is_string) {
                let mut seen = HashSet::new();
                let mut deduped = Vec::with_capacity(next_items.len());
                for item in next_items {
                    if let Value::String(ref s) = item
                        && seen.insert(s.clone())
                    {
                        deduped.push(item);
                    }
                }
                return (Value::Array(deduped), true);
            }
            (Value::Array(next_items), true)
        }
        Value::Object(map) => {
            let mut next = Map::with_capacity(map.len());
            let mut changed = false;
            for (k, v) in map {
                let next_key = remap_reciter_string(k);
                let (next_val, c) = remap_merged_reciter_value(v);
                if next_key != *k || c {
                    changed = true;
                }
                if next_key != *k && map.contains_key(&next_key) {
                    continue;
                }
                next.insert(next_key, next_val);
            }
            if changed {
                (Value::Object(next), true)
            } else {
                (value.clone(), false)
            }
        }
        _ => (value.clone(), false),
    }
}

/// Merges `agg.reciters[fromId]` into `agg.reciters[toId]` by summing milliseconds and
/// deleting `fromId` (`services/analytics/LocalAggregationStore.ts::remapReciterId`).
pub fn remap_analytics_daily_reciters(value: &Value) -> (Value, bool) {
    let Some(obj) = value.as_object() else {
        return (value.clone(), false);
    };
    let Some(reciters_obj) = obj.get("reciters").and_then(Value::as_object) else {
        return (value.clone(), false);
    };
    let mut new_reciters = reciters_obj.clone();
    let mut changed = false;
    for rule in RECITER_MERGES {
        if let Some(from_val) = new_reciters.remove(rule.from_id) {
            let from_ms = from_val
                .as_i64()
                .or_else(|| from_val.as_f64().map(|f| f.round() as i64))
                .unwrap_or(0)
                .max(0);
            let existing_ms = new_reciters
                .get(rule.to_id)
                .and_then(|v| v.as_i64().or_else(|| v.as_f64().map(|f| f.round() as i64)))
                .unwrap_or(0)
                .max(0);
            new_reciters.insert(
                rule.to_id.to_owned(),
                Value::from(existing_ms.saturating_add(from_ms)),
            );
            changed = true;
        }
    }
    if !changed {
        return (value.clone(), false);
    }
    let mut next_obj = obj.clone();
    next_obj.insert("reciters".to_owned(), Value::Object(new_reciters));
    (Value::Object(next_obj), true)
}

/// Migrates all 8 persisted rewayah slugs (and all 20 canonical slugs) with exact
/// `unknown_fallback = "hafs"`.
pub fn migrate_persisted_rewayah_id(raw: &str) -> &'static str {
    let trimmed = raw.trim().to_ascii_lowercase();
    for (legacy, canonical) in REWAYAH_PERSISTED_ID_MIGRATIONS_ALL_8 {
        if trimmed == legacy {
            return canonical;
        }
    }
    canonicalize_persisted_rewayah_id(&trimmed)
}

/// Classifies keys inside an Android `bayaan_widgets.xml` JSON object into
/// `(drainable_keys, preserved_config_keys)` so Android callers know which transient
/// widget keys to clear after verification passes while leaving `config.<appWidgetId>`
/// entries untouched in `SharedPreferences`. Queued analytics events (`pendingEvents`) are not
/// imported, so they are not drainable: the live widget sync sends them.
pub fn classify_widget_prefs_keys(raw_json: &str) -> (Vec<String>, Vec<String>) {
    let mut drainable = Vec::new();
    let mut preserved_configs = Vec::new();
    let Ok(Value::Object(map)) = serde_json::from_str::<Value>(raw_json) else {
        return (drainable, preserved_configs);
    };
    for key in map.keys() {
        if key.starts_with("config.") {
            preserved_configs.push(key.clone());
        } else if matches!(
            key.as_str(),
            "pendingTasbeeh"
                | "widgets.pendingTasbeeh"
                | "adhkarSession"
                | "widgets.adhkarSession"
                | "bayaanShareKey"
        ) {
            drainable.push(key.clone());
        }
    }
    drainable.sort();
    preserved_configs.sort();
    (drainable, preserved_configs)
}

/// Performs a strictly read-only filesystem audit of downloaded surah MP3s, QCF v4 fonts,
/// `user-recitations/`, and Tilawa ONNX model artifacts. Never modifies or deletes files.
pub fn inspect_media_continuity(
    documents_dir: &Path,
    models_dir: Option<&Path>,
    tracked_upload_paths: &[String],
) -> MediaContinuityReport {
    let mut report = MediaContinuityReport::default();

    // 1. Downloaded surah MP3s in `<documents_dir>/<padded3>_*.mp3` + stale `.part`
    if let Ok(entries) = std::fs::read_dir(documents_dir) {
        for entry in entries.flatten() {
            let path = entry.path();
            if !path.is_file() {
                continue;
            }
            let Some(name) = entry.file_name().to_str().map(str::to_owned) else {
                continue;
            };
            if name.ends_with(".part") {
                report.stale_part_files_detected += 1;
            } else if is_surah_mp3_filename(&name) {
                report.downloaded_mp3_files_found += 1;
                if let Ok(meta) = entry.metadata() {
                    report.downloaded_mp3_total_bytes =
                        report.downloaded_mp3_total_bytes.saturating_add(meta.len());
                }
            }
        }
    }

    // 2. QCF v4 fonts in `<documents_dir>/qcf-fonts/p{1..604}-v4.ttf`
    let qcf_dir = documents_dir.join("qcf-fonts");
    if let Ok(entries) = std::fs::read_dir(&qcf_dir) {
        for entry in entries.flatten() {
            if !entry.path().is_file() {
                continue;
            }
            if let Some(name) = entry.file_name().to_str() {
                if is_qcf_v4_font_filename(name) {
                    report.qcf_v4_fonts_preserved += 1;
                } else if is_legacy_qcf_v2_font_filename(name) {
                    report.legacy_qcf_v2_fonts_detected += 1;
                }
            }
        }
    }

    // 3. User uploaded recitations in `<documents_dir>/user-recitations/`
    let uploads_dir = documents_dir.join("user-recitations");
    let mut present_upload_names = HashSet::new();
    if let Ok(entries) = std::fs::read_dir(&uploads_dir) {
        for entry in entries.flatten() {
            if entry.path().is_file()
                && let Some(name) = entry.file_name().to_str()
            {
                report.user_recitation_files_found += 1;
                present_upload_names.insert(name.to_owned());
            }
        }
    }
    for tracked in tracked_upload_paths {
        let base = extract_basename(tracked);
        if !base.is_empty()
            && !present_upload_names.contains(base)
            && !uploads_dir.join(base).is_file()
        {
            report.missing_tracked_upload_files.push(base.to_owned());
        }
    }
    report.missing_tracked_upload_files.sort();

    // 4. Tilawa ONNX model artifacts (explicit `models_dir` or standard subdirs)
    let mut onnx_paths = BTreeSet::new();
    let mut candidate_dirs: Vec<PathBuf> = vec![
        documents_dir.join("models"),
        documents_dir.join("tilawa"),
        documents_dir.join("onnx"),
    ];
    if let Some(mdir) = models_dir {
        candidate_dirs.push(mdir.to_path_buf());
    }
    for dir in candidate_dirs {
        collect_onnx_files(&dir, &mut onnx_paths);
    }
    report.tilawa_onnx_models_found = onnx_paths.len();

    report
}
