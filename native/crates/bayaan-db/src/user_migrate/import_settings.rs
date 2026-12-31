//! Key-value importers for Mushaf settings, tafseer, khatmah, search history and the MMKV stores.

use super::*;

pub(super) fn import_mushaf_settings_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    mmkv_session_last_page: Option<u16>,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok((state, version)) = unwrap_zustand_state_with_version(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    let Some(raw_obj) = state.as_object() else {
        report.skipped_invalid += 1;
        return Ok(());
    };

    // Clone & normalize across Zustand schema versions 0..22 (`store/mushafSettingsStore.ts:492-616`)
    let mut obj = raw_obj.clone();

    // v0: QPC -> Uthmani
    if version == 0 && obj.get("arabicFontFamily").and_then(Value::as_str) == Some("QPC") {
        obj.insert(
            "arabicFontFamily".to_owned(),
            Value::String("Uthmani".to_owned()),
        );
    }
    // v2: default legacy uthmaniFont = 'v2'
    if version < 2 {
        obj.insert("uthmaniFont".to_owned(), Value::String("v2".to_owned()));
    }
    // v3: derive mushafRenderer from legacy uthmaniFont ('v1' -> 'dk_v1', else 'dk_v2')
    //     and migrate old 'Indopak' arabicFontFamily -> 'Uthmani'
    if version < 3 {
        let derived_renderer = if obj.get("uthmaniFont").and_then(Value::as_str) == Some("v1") {
            "dk_v1"
        } else {
            "dk_v2"
        };
        obj.insert(
            "mushafRenderer".to_owned(),
            Value::String(derived_renderer.to_owned()),
        );
        if obj.get("arabicFontFamily").and_then(Value::as_str) == Some("Indopak") {
            obj.insert(
                "arabicFontFamily".to_owned(),
                Value::String("Uthmani".to_owned()),
            );
        }
    }
    // v9: viewMode 'reading' -> 'list', default scrollDirection = 'horizontal'
    if obj.get("viewMode").and_then(Value::as_str) == Some("reading") {
        obj.insert("viewMode".to_owned(), Value::String("list".to_owned()));
    }
    // v6: those stores are from when Saheeh International was the only translation, and today's app
    // keeps their reader on it. A new install starts with The Clear Quran instead.
    if version < 6 && !obj.contains_key("selectedTranslationId") {
        obj.insert(
            "selectedTranslationId".to_owned(),
            Value::String("saheeh".to_owned()),
        );
    }
    if version < 9 && !obj.contains_key("scrollDirection") {
        obj.insert(
            "scrollDirection".to_owned(),
            Value::String("horizontal".to_owned()),
        );
    }
    // v16: legacy qcf_v2 pinned hafs and disabled tajweed/rewayah diffs (before v19/v21 restored defaults)
    if version < 16 && obj.get("mushafRenderer").and_then(Value::as_str) == Some("qcf_v2") {
        obj.insert("showTajweed".to_owned(), Value::Bool(false));
        obj.insert("rewayah".to_owned(), Value::String("hafs".to_owned()));
        obj.insert("showRewayahDiffs".to_owned(), Value::Bool(false));
    }

    let canonical_rewayah_slug = obj
        .get("rewayah")
        .and_then(Value::as_str)
        .map(migrate_persisted_rewayah_id)
        .unwrap_or(REWAYAH_UNKNOWN_FALLBACK);
    let rewayah = RewayahId::parse(canonical_rewayah_slug).unwrap_or(RewayahId::Hafs);

    // v18: dk_indopak + non-Hafs fallback -> dk_v2
    if version < 18
        && obj.get("mushafRenderer").and_then(Value::as_str) == Some("dk_indopak")
        && canonical_rewayah_slug != "hafs"
    {
        obj.insert(
            "mushafRenderer".to_owned(),
            Value::String("dk_v2".to_owned()),
        );
        obj.insert("uthmaniFont".to_owned(), Value::String("v2".to_owned()));
    }
    // v19: Mushaf 1440 (`qcf_v2`) restored showTajweed = true default
    if version < 19 && obj.get("mushafRenderer").and_then(Value::as_str) == Some("qcf_v2") {
        obj.insert("showTajweed".to_owned(), Value::Bool(true));
    }
    // v20: drop showRecitationTracking; default recitationHideText = false
    if version < 20 {
        obj.remove("showRecitationTracking");
        if !obj.contains_key("recitationHideText") {
            obj.insert("recitationHideText".to_owned(), Value::Bool(false));
        }
    }
    // v21: Mushaf 1440 (`qcf_v2`) no longer pins Hafs -> restored showRewayahDiffs = true default
    if version < 21 && obj.get("mushafRenderer").and_then(Value::as_str) == Some("qcf_v2") {
        obj.insert("showRewayahDiffs".to_owned(), Value::Bool(true));
    }

    // v22 per-language readingAidsByLanguage <-> top-level reading aids sync
    const READING_AID_FIELDS: [&str; 4] = [
        "showTranslation",
        "showTransliteration",
        "wbwShowTranslation",
        "wbwShowTransliteration",
    ];
    if let Some(by_lang) = obj.get("readingAidsByLanguage").and_then(Value::as_object) {
        let primary_aids = by_lang
            .get("en")
            .and_then(Value::as_object)
            .or_else(|| by_lang.values().find_map(Value::as_object));
        if let Some(aids) = primary_aids {
            let mut to_backfill = Vec::new();
            for field in READING_AID_FIELDS {
                if !obj.contains_key(field)
                    && let Some(v) = aids.get(field)
                {
                    to_backfill.push((field, v.clone()));
                }
            }
            for (field, v) in to_backfill {
                obj.insert(field.to_owned(), v);
            }
        }
    } else {
        let mut en_aids = Map::new();
        for field in READING_AID_FIELDS {
            if let Some(v) = obj.get(field) {
                en_aids.insert(field.to_owned(), v.clone());
            }
        }
        if !en_aids.is_empty() {
            let mut by_lang = Map::new();
            by_lang.insert("en".to_owned(), Value::Object(en_aids));
            obj.insert("readingAidsByLanguage".to_owned(), Value::Object(by_lang));
        }
    }

    // 1. Extract reading progress from authoritative MMKV `mushaf-session.lastReadPage`
    //    or `recentPages[0]` + canonical `rewayah`
    let mut pages_seen: Vec<u16> = obj
        .get("recentPages")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|p| p.get("page").and_then(Value::as_u64))
                .filter(|&p| (1..=610).contains(&p))
                .map(|p| p as u16)
                .collect()
        })
        .unwrap_or_default();

    let latest_recent = obj
        .get("recentPages")
        .and_then(Value::as_array)
        .and_then(|arr| arr.first());
    let recent_page = latest_recent
        .and_then(|latest| latest.get("page").and_then(Value::as_u64))
        .filter(|&p| (1..=610).contains(&p))
        .map(|p| p as u16);

    if let Some(last_page) = mmkv_session_last_page.or(recent_page) {
        if !pages_seen.contains(&last_page) {
            pages_seen.push(last_page);
        }
        let ts = latest_recent
            .and_then(|latest| latest.get("timestamp").and_then(Value::as_i64))
            .map(normalize_timestamp_ms)
            .unwrap_or(migrated_at_ms);
        let pages_json = serde_json::to_string(&pages_seen).unwrap_or_else(|_| "[]".to_owned());
        let changed = tx
            .execute(
                "INSERT OR IGNORE INTO reading_progress (
                    id, last_page, last_verse_key, rewayah, scroll_offset,
                    pages_read_json, khatm_count, updated_at_ms
                 ) VALUES ('default', ?1, NULL, ?2, 0.0, ?3, 0, ?4)",
                params![
                    i64::from(last_page),
                    rewayah.canonical_slug(),
                    pages_json,
                    ts
                ],
            )
            .map_err(map_sqlite_err)?;
        report.reading_progress_imported += changed;
    }

    // 2. Persist all v0..v22 Mushaf preferences into `user_preferences`
    let pref_keys = [
        "readingAidsByLanguage",
        "showTranslation",
        "showTransliteration",
        "showTajweed",
        "showThemes",
        "showWBW",
        "wbwShowTranslation",
        "wbwShowTransliteration",
        "arabicFontFamily",
        "uthmaniFont",
        "arabicFontSize",
        "translationFontSize",
        "transliterationFontSize",
        "arabicTextWeight",
        "showAllahNameHighlight",
        "allahNameHighlightColor",
        "showCommunityReflections",
        "mushafRenderer",
        "viewMode",
        "scrollDirection",
        "pageLayout",
        "selectedTranslationId",
        "lightThemeId",
        "darkThemeId",
        "rewayah",
        "showRewayahDiffs",
        "recitationHideText",
        "recitationCheckMistakes",
        "recitationMistakeHaptics",
        "recentPages",
    ];
    for key in pref_keys {
        if let Some(val) = obj.get(key) {
            let encoded = if key == "rewayah" {
                serde_json::to_string(rewayah.canonical_slug())
                    .unwrap_or_else(|_| "\"hafs\"".to_owned())
            } else {
                serde_json::to_string(val).unwrap_or_else(|_| "null".to_owned())
            };
            let pref_name = format!("mushaf.{key}");
            report.preferences_imported += if key == "recentPages" {
                insert_or_extend_list_pref(tx, &pref_name, val, migrated_at_ms, |read| {
                    read.get("page").cloned().unwrap_or(Value::Null)
                })?
            } else {
                insert_pref_if_absent(tx, &pref_name, &encoded, migrated_at_ms)?
            };
        }
    }

    Ok(())
}

pub(super) fn import_tafseer_store_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok((state, version)) = unwrap_zustand_state_with_version(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    let selected = match state.get("selectedTafseerId") {
        Some(Value::Null) | None if version < 3 => Some(Value::String("169".to_owned())),
        Some(v) => Some(v.clone()),
        None => None,
    };
    if let Some(sel) = selected {
        let encoded = serde_json::to_string(&sel).unwrap_or_else(|_| "\"169\"".to_owned());
        let changed =
            insert_pref_if_absent(tx, "tafseer.selectedTafseerId", &encoded, migrated_at_ms)?;
        report.preferences_imported += changed;
    }
    Ok(())
}

pub(super) fn import_khatmah_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok(parsed) = serde_json::from_str::<Value>(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    let Some(id) = parsed.get("id").and_then(Value::as_str) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    let started_iso = parsed
        .get("startedAt")
        .and_then(Value::as_str)
        .unwrap_or("");
    let start_date_ymd = if started_iso.len() >= 10
        && started_iso.is_char_boundary(10)
        && parse_ymd(&started_iso[..10]).is_ok()
    {
        started_iso[..10].to_owned()
    } else {
        epoch_ms_to_local_ymd(tx, migrated_at_ms)?
    };
    let completed_count = parsed
        .get("surahsCompleted")
        .and_then(Value::as_array)
        .map_or(0usize, Vec::len);
    let est_page = (((completed_count.min(114) * 604) / 114) as i64).clamp(1, 604);
    let completed_at_ms = parsed
        .get("completedAt")
        .and_then(Value::as_str)
        .map(|_| migrated_at_ms);

    let changed = tx
        .execute(
            "INSERT OR IGNORE INTO khatmah_plans (
                id, title, start_page, end_page, current_page, target_days,
                start_date_ymd, completed_at_ms, is_active, rewayah,
                reminder_time, created_at_ms, updated_at_ms
             ) VALUES (?1, 'Migrated Khatmah', 1, 604, ?2, 30, ?3, ?4, 1, 'hafs', NULL, ?5, ?5)",
            params![
                id,
                est_page,
                &start_date_ymd,
                completed_at_ms,
                migrated_at_ms
            ],
        )
        .map_err(map_sqlite_err)?;
    report.khatmah_plans_imported += changed;

    if let Some(surahs) = parsed.get("surahsCompleted") {
        let encoded = serde_json::to_string(surahs).unwrap_or_else(|_| "[]".to_owned());
        report.preferences_imported += insert_pref_if_absent(
            tx,
            "khatmah.legacy_surahs_completed",
            &encoded,
            migrated_at_ms,
        )?;
    }

    Ok(())
}

/// The text that finds a `SearchHistoryItem` (`MushafSearchView.tsx`) again: native history rows
/// are put back in the search field. A verse is named by its Hafs location (the label of a verse
/// searched in another rewayah carries that rewayah's number), anything else by its label.
fn mushaf_search_history_query(item: &Value) -> String {
    let surah = item.get("surahId").and_then(Value::as_u64);
    let verse = item.get("verse").and_then(Value::as_u64);
    if let Some(anchor) = item.get("anchor").and_then(Value::as_str) {
        let mut parts = anchor.split(':');
        if let (Some(s), Some(a)) = (parts.next(), parts.next()) {
            return format!("{s}:{a}");
        }
    } else if let (Some(s), Some(a)) = (surah, verse) {
        return format!("{s}:{a}");
    }
    item.get("label")
        .and_then(Value::as_str)
        .map(|label| label.trim().to_owned())
        .unwrap_or_default()
}

pub(super) fn import_mushaf_search_history_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok(items) = serde_json::from_str::<Vec<Value>>(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    for (idx, item) in items.iter().take(10).enumerate() {
        let query = match item {
            Value::String(s) => s.trim().to_owned(),
            other => mushaf_search_history_query(other),
        };
        if query.is_empty() {
            report.skipped_invalid += 1;
            continue;
        }
        let ts = item
            .get("timestamp")
            .and_then(Value::as_i64)
            .filter(|&t| t > 0)
            .map_or_else(
                || migrated_at_ms.saturating_sub(idx as i64),
                normalize_timestamp_ms,
            );
        let payload = item.is_object().then(|| item.to_string());
        let changed = tx
            .execute(
                "INSERT OR IGNORE INTO search_history (scope, query, query_norm, payload_json, updated_at_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
                params![
                    MUSHAF_SEARCH_HISTORY_SCOPE,
                    &query,
                    query.to_lowercase(),
                    payload,
                    ts
                ],
            )
            .map_err(map_sqlite_err)?;
        report.search_history_imported += changed;
    }
    report.preferences_imported += insert_or_extend_list_pref(
        tx,
        "mushaf-search-history",
        &Value::Array(items),
        migrated_at_ms,
        |item| {
            // The place it opens (`opensSamePlace`), whatever it was called then.
            let mut place = item.clone();
            if let Some(fields) = place.as_object_mut() {
                fields.retain(|name, value| {
                    !matches!(name.as_str(), "label" | "timestamp" | "flash") && !value.is_null()
                });
            }
            place
        },
    )?;
    Ok(())
}

pub(super) fn import_recent_searches_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok(parsed) = serde_json::from_str::<Value>(raw) else {
        return Ok(());
    };
    let (remapped_val, changed_merge) = remap_merged_reciter_value(&parsed);
    if changed_merge {
        report.reciter_merges_applied += 1;
    }
    let Some(arr) = remapped_val.as_array() else {
        return Ok(());
    };
    // Skip legacy plain string[] format (`SearchView.tsx` clears legacy string[])
    if arr.iter().all(Value::is_string) {
        return Ok(());
    }

    for (idx, item) in arr.iter().take(10).enumerate() {
        let Some(kind_str) = item.get("type").and_then(Value::as_str) else {
            continue;
        };
        let Some(kind) = RecentSearchItemKind::parse(kind_str) else {
            continue;
        };
        let ts = item
            .get("timestamp")
            .and_then(Value::as_i64)
            .map(normalize_timestamp_ms)
            .unwrap_or_else(|| migrated_at_ms.saturating_sub(idx as i64));

        let (target_id, positions, display_label) = match kind {
            RecentSearchItemKind::Verse => {
                let Some(vk) = item.get("verseKey").and_then(Value::as_str) else {
                    continue;
                };
                let pos: Vec<u32> = item
                    .get("positions")
                    .and_then(Value::as_array)
                    .map(|a| {
                        a.iter()
                            .filter_map(Value::as_u64)
                            .filter_map(|n| u32::try_from(n).ok())
                            .collect()
                    })
                    .unwrap_or_default();
                (vk.to_owned(), pos, Some(vk.to_owned()))
            }
            RecentSearchItemKind::Surah | RecentSearchItemKind::Reciter => {
                let Some(inner) = item.get("item") else {
                    continue;
                };
                let id_str = inner
                    .get("id")
                    .and_then(|v| {
                        v.as_str()
                            .map(str::to_owned)
                            .or_else(|| v.as_u64().map(|n| n.to_string()))
                    })
                    .unwrap_or_default();
                if id_str.is_empty() {
                    continue;
                }
                let final_id = if kind == RecentSearchItemKind::Reciter {
                    canonical_reciter_id(&id_str).to_owned()
                } else {
                    id_str
                };
                let label = inner.get("name").and_then(Value::as_str).map(str::to_owned);
                (final_id, Vec::new(), label)
            }
        };

        let recent_item = RecentSearchItem {
            kind,
            target_id: target_id.clone(),
            positions,
            display_label,
            payload_json: Some(item.to_string()),
            timestamp_ms: ts,
        };
        let query_key = format!("{}:{}", kind.as_str(), target_id);
        let query_norm = query_key.to_lowercase();
        let encoded = serde_json::to_string(&recent_item).unwrap_or_else(|_| "{}".to_owned());
        let changed = tx
            .execute(
                "INSERT OR IGNORE INTO search_history (scope, query, query_norm, payload_json, updated_at_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
                params![RECENT_SEARCH_ITEMS_SCOPE, &query_key, &query_norm, &encoded, ts],
            )
            .map_err(map_sqlite_err)?;
        report.search_history_imported += changed;
    }

    let remapped_str = remapped_val.to_string();
    report.preferences_imported +=
        insert_pref_if_absent(tx, "recentSearches", &remapped_str, migrated_at_ms)?;
    Ok(())
}

pub(super) fn import_mmkv_stores(
    tx: &rusqlite::Transaction<'_>,
    mmkv_values: &BTreeMap<String, BTreeMap<String, Value>>,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    for (store_id, entries) in mmkv_values {
        // Explicitly skip rebuildable caches (`mushaf-layouts` & `mushaf-line-fits`)
        if SKIPPED_MMKV_CACHE_STORES.contains(&store_id.as_str()) {
            continue;
        }
        match store_id.as_str() {
            "i18n" => {
                // `language_preference` already imported with highest precedence above;
                // import any additional keys cleanly.
                for (k, v) in entries {
                    if k == "language_preference" {
                        continue;
                    }
                    let encoded = serde_json::to_string(v).unwrap_or_else(|_| "null".to_owned());
                    report.preferences_imported +=
                        insert_pref_if_absent(tx, &format!("i18n.{k}"), &encoded, migrated_at_ms)?;
                }
            }
            "tablet-sidebar" => {
                if let Some(collapsed) = entries.get("collapsed") {
                    let encoded =
                        serde_json::to_string(collapsed).unwrap_or_else(|_| "false".to_owned());
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "tablet-sidebar.collapsed",
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
            "analytics" => {
                if let Some(device_id) = entries.get("device_id") {
                    let encoded =
                        serde_json::to_string(device_id).unwrap_or_else(|_| "\"\"".to_owned());
                    report.preferences_imported +=
                        insert_pref_if_absent(tx, "analytics.device_id", &encoded, migrated_at_ms)?;
                }
            }
            "analytics-aggregation" => {
                for (k, v) in entries {
                    if let Some(date_ymd) = k.strip_prefix("analytics:daily:") {
                        let parsed = match v {
                            Value::String(s) => {
                                serde_json::from_str::<Value>(s).unwrap_or_else(|_| v.clone())
                            }
                            other => other.clone(),
                        };
                        let (merged, changed) = remap_analytics_daily_reciters(&parsed);
                        if changed {
                            report.reciter_merges_applied += 1;
                        }
                        let encoded =
                            serde_json::to_string(&merged).unwrap_or_else(|_| "{}".to_owned());
                        report.preferences_imported +=
                            insert_pref_if_absent(tx, k, &encoded, migrated_at_ms)?;

                        // Project into native `analytics:daily:reading:<date>` & `analytics:daily:listening:<date>`
                        // keys consumed by `BayaanEngine::analytics_record_daily_{reading,listening}`.
                        if parse_ymd(date_ymd).is_ok()
                            && let Some(agg_obj) = merged.as_object()
                        {
                            if let Some(pages_read) = agg_obj
                                .get("pagesRead")
                                .and_then(|n| {
                                    n.as_u64().or_else(|| {
                                        n.as_f64()
                                            .filter(|f| f.is_finite() && *f >= 0.0)
                                            .map(|f| f.round() as u64)
                                    })
                                })
                                .filter(|&p| p > 0)
                            {
                                report.preferences_imported += insert_pref_if_absent(
                                    tx,
                                    &format!("analytics:daily:reading:{date_ymd}"),
                                    &pages_read.to_string(),
                                    migrated_at_ms,
                                )?;
                            }
                            if let Some(listening_ms) = agg_obj
                                .get("listeningMs")
                                .and_then(|n| {
                                    n.as_u64().or_else(|| {
                                        n.as_f64()
                                            .filter(|f| f.is_finite() && *f >= 0.0)
                                            .map(|f| f.round() as u64)
                                    })
                                })
                                .filter(|&ms| ms > 0)
                            {
                                report.preferences_imported += insert_pref_if_absent(
                                    tx,
                                    &format!("analytics:daily:listening:{date_ymd}"),
                                    &listening_ms.to_string(),
                                    migrated_at_ms,
                                )?;
                            }
                        }
                    } else if k == "analytics:goal" || k == "analytics:khatmah:current" {
                        let encoded = match v {
                            Value::String(s) => s.clone(),
                            other => other.to_string(),
                        };
                        report.preferences_imported +=
                            insert_pref_if_absent(tx, k, &encoded, migrated_at_ms)?;
                    }
                }
            }
            "mushaf-session" => {
                for (k, v) in entries {
                    let encoded = serde_json::to_string(v).unwrap_or_else(|_| "null".to_owned());
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        &format!("mushaf_session.{k}"),
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
                // Seed `reading_progress` from `mushaf-session.lastReadPage` if not already set
                if let Some(page_num) = entries
                    .get("lastReadPage")
                    .and_then(|v| v.as_u64().or_else(|| v.as_f64().map(|f| f.round() as u64)))
                    .filter(|&p| (1..=610).contains(&p))
                {
                    let changed = tx
                        .execute(
                            "INSERT OR IGNORE INTO reading_progress (
                                id, last_page, last_verse_key, rewayah, scroll_offset,
                                pages_read_json, khatm_count, updated_at_ms
                             ) VALUES ('default', ?1, NULL, 'hafs', 0.0, ?2, 0, ?3)",
                            params![page_num as i64, format!("[{page_num}]"), migrated_at_ms,],
                        )
                        .map_err(map_sqlite_err)?;
                    report.reading_progress_imported += changed;
                }
            }
            "timing-set-rewayah" => {
                // Non-destructively merge into the single canonical JSON map under
                // `timing-set-rewayah` (`REWAYAH_MEMORY_STORAGE_ID`) read by
                // `BayaanEngine::hydrate_timing_numbering_service`, while preserving per-key
                // `timing_set_rewayah.<id>` records for backwards compatibility.
                let mut merged_map: BTreeMap<String, String> = tx
                    .query_row(
                        "SELECT value_json FROM user_preferences WHERE key = 'timing-set-rewayah'",
                        [],
                        |row| row.get::<_, String>(0),
                    )
                    .optional()
                    .map_err(map_sqlite_err)?
                    .and_then(|raw| serde_json::from_str::<BTreeMap<String, String>>(&raw).ok())
                    .unwrap_or_default();
                let mut map_changed = false;
                for (rewayat_id, v) in entries {
                    if let Some(slug) = v.as_str() {
                        let canonical = migrate_persisted_rewayah_id(slug);
                        let encoded = serde_json::to_string(canonical)
                            .unwrap_or_else(|_| "\"hafs\"".to_owned());
                        report.preferences_imported += insert_pref_if_absent(
                            tx,
                            &format!("timing_set_rewayah.{rewayat_id}"),
                            &encoded,
                            migrated_at_ms,
                        )?;
                        if !merged_map.contains_key(rewayat_id) {
                            merged_map.insert(rewayat_id.clone(), canonical.to_owned());
                            map_changed = true;
                        }
                    }
                }
                if map_changed
                    && !merged_map.is_empty()
                    && let Ok(map_json) = serde_json::to_string(&merged_map)
                {
                    tx.execute(
                        "INSERT INTO user_preferences (key, value_json, updated_at_ms)
                         VALUES ('timing-set-rewayah', ?1, ?2)
                         ON CONFLICT(key) DO UPDATE SET
                            value_json = excluded.value_json,
                            updated_at_ms = excluded.updated_at_ms",
                        params![&map_json, migrated_at_ms],
                    )
                    .map_err(map_sqlite_err)?;
                    report.preferences_imported += 1;
                }
            }
            _ => {
                for (k, v) in entries {
                    let encoded = serde_json::to_string(v).unwrap_or_else(|_| "null".to_owned());
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        &format!("mmkv.{store_id}.{k}"),
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
        }
    }
    Ok(())
}
