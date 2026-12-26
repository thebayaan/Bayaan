//! Key-value importers for recently played, the last track, favorite reciters, loved tracks
//! and downloads.

use super::*;

pub(super) fn import_recently_played_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok((state, _)) = unwrap_zustand_state_with_version(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };

    if let Some(dismissed) = state.get("dismissedKey").and_then(Value::as_str)
        && !dismissed.trim().is_empty()
    {
        let remapped = remap_reciter_string(dismissed);
        if remapped != dismissed {
            report.reciter_merges_applied += 1;
        }
        let encoded = serde_json::to_string(&remapped).unwrap_or_else(|_| "\"\"".to_owned());
        report.preferences_imported += insert_pref_if_absent(
            tx,
            "player.recently_played_dismissed_key",
            &encoded,
            migrated_at_ms,
        )?;
    }

    let Some(tracks) = state.get("recentTracks").and_then(Value::as_array) else {
        return Ok(());
    };

    for track in tracks {
        let Some(reciter_id_raw) = track
            .get("reciter")
            .and_then(|r| r.get("id"))
            .and_then(Value::as_str)
            .or_else(|| track.get("reciterId").and_then(Value::as_str))
        else {
            report.skipped_invalid += 1;
            continue;
        };

        let reciter_id = canonical_reciter_id(reciter_id_raw);
        if reciter_id != reciter_id_raw {
            report.reciter_merges_applied += 1;
        }

        let surah_opt = track
            .get("surah")
            .and_then(|s| s.get("id"))
            .and_then(Value::as_u64)
            .or_else(|| {
                track.get("surahId").and_then(|v| {
                    v.as_u64()
                        .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
                })
            });

        let is_upload = track
            .get("isUserUpload")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let upload_id = track.get("userRecitationId").and_then(Value::as_str);
        let rewayat_id = track.get("rewayatId").and_then(Value::as_str).unwrap_or("");

        let surah_i = match surah_opt {
            Some(s) if (1..=114).contains(&s) => s as i64,
            _ if is_upload => 0,
            _ => {
                report.skipped_invalid += 1;
                continue;
            }
        };

        let raw_duration = track.get("duration").and_then(Value::as_f64).unwrap_or(0.0);
        let duration_ms = seconds_or_ms_to_ms(raw_duration);
        let raw_progress = track.get("progress").and_then(Value::as_f64).unwrap_or(0.0);
        let position_ms = recently_played_progress_to_ms(raw_progress, duration_ms);

        let updated_at_ms = track
            .get("timestamp")
            .and_then(Value::as_i64)
            .map(normalize_timestamp_ms)
            .unwrap_or(migrated_at_ms);

        let id = if let Some(uid) = upload_id {
            format!("upload-{uid}")
        } else {
            format!("{reciter_id}:{rewayat_id}:{surah_i}")
        };

        let changed = tx
            .execute(
                "INSERT OR IGNORE INTO listening_history (
                    id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                    is_user_upload, user_recitation_id, title_override, artist_override,
                    play_count, updated_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, 1, ?11)",
                params![
                    &id,
                    reciter_id,
                    rewayat_id,
                    surah_i,
                    position_ms,
                    duration_ms,
                    if is_upload { 1i64 } else { 0i64 },
                    upload_id,
                    track.get("uploadTitle").and_then(Value::as_str),
                    if is_upload {
                        track.get("uploadArtist").and_then(Value::as_str)
                    } else {
                        track
                            .get("reciter")
                            .and_then(|r| r.get("name"))
                            .and_then(Value::as_str)
                    },
                    updated_at_ms,
                ],
            )
            .map_err(map_sqlite_err)?;
        report.listening_history_imported += changed;
    }

    Ok(())
}

pub(super) fn import_legacy_last_track(
    tx: &rusqlite::Transaction<'_>,
    last_track_raw: &str,
    last_position_raw: Option<&str>,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok(parsed) = serde_json::from_str::<Value>(last_track_raw) else {
        return Ok(());
    };
    let Some(reciter_id_raw) = parsed.get("reciterId").and_then(Value::as_str).or_else(|| {
        parsed
            .get("reciter")
            .and_then(|r| r.get("id"))
            .and_then(Value::as_str)
    }) else {
        return Ok(());
    };
    let reciter_id = canonical_reciter_id(reciter_id_raw);
    if reciter_id != reciter_id_raw {
        report.reciter_merges_applied += 1;
    }
    let surah_opt = parsed.get("surahId").and_then(|v| {
        v.as_u64()
            .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
    });
    let Some(surah_u64) = surah_opt.filter(|&s| (1..=114).contains(&s)) else {
        return Ok(());
    };
    let rewayat_id = parsed
        .get("rewayatId")
        .and_then(Value::as_str)
        .unwrap_or("");
    let pos_sec = last_position_raw
        .and_then(|s| s.trim().trim_matches('"').parse::<f64>().ok())
        .unwrap_or(0.0);
    let pos_ms = seconds_or_ms_to_ms(pos_sec);
    let dur_ms = parsed
        .get("duration")
        .and_then(Value::as_f64)
        .map(seconds_or_ms_to_ms)
        .unwrap_or(0);
    let id = format!("{reciter_id}:{rewayat_id}:{surah_u64}");
    let changed = tx
        .execute(
            "INSERT OR IGNORE INTO listening_history (
                id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                is_user_upload, user_recitation_id, title_override, artist_override,
                play_count, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, 0, NULL, NULL, NULL, 1, ?7)",
            params![
                &id,
                reciter_id,
                rewayat_id,
                surah_u64 as i64,
                pos_ms,
                dur_ms,
                migrated_at_ms,
            ],
        )
        .map_err(map_sqlite_err)?;
    report.listening_history_imported += changed;
    Ok(())
}

/// Imports favorite reciters from EITHER authoritative `player-favorite-reciters-storage`
/// (Zustand v0 object `{favoriteReciterIds, favoriteReciters}`) OR legacy pre-Zustand
/// `favoriteReciters` JSON array + `favoriteRecitersTimestamps`, applying `RECITER_MERGES`.
pub(super) fn import_favorite_reciters_any_format(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    raw_timestamps: Option<&str>,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok((state, _)) = unwrap_zustand_state_with_version(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    let fallback_timestamps: HashMap<String, i64> = raw_timestamps
        .and_then(|s| serde_json::from_str::<HashMap<String, i64>>(s).ok())
        .unwrap_or_default();

    let mut entries: Vec<(String, i64)> = Vec::new();
    let mut seen_raw = HashSet::new();

    if let Some(obj) = state.as_object() {
        let fav_map = obj.get("favoriteReciters").and_then(Value::as_object);
        if let Some(ids) = obj.get("favoriteReciterIds").and_then(Value::as_array) {
            for item in ids {
                let Some(rid) = item
                    .as_str()
                    .or_else(|| item.get("id").and_then(Value::as_str))
                else {
                    report.skipped_invalid += 1;
                    continue;
                };
                if rid.trim().is_empty() {
                    report.skipped_invalid += 1;
                    continue;
                }
                let ts = fav_map
                    .and_then(|m| m.get(rid))
                    .and_then(|rec| rec.get("favoritedAt"))
                    .and_then(Value::as_i64)
                    .or_else(|| fallback_timestamps.get(rid).copied())
                    .map(normalize_timestamp_ms)
                    .unwrap_or(migrated_at_ms);
                seen_raw.insert(rid.to_owned());
                entries.push((rid.to_owned(), ts));
            }
        }
        // Defensive: also include any reciter present in `favoriteReciters` object not listed in `favoriteReciterIds`
        if let Some(m) = fav_map {
            for (rid, rec) in m {
                if rid.trim().is_empty() || seen_raw.contains(rid) {
                    continue;
                }
                let ts = rec
                    .get("favoritedAt")
                    .and_then(Value::as_i64)
                    .or_else(|| fallback_timestamps.get(rid).copied())
                    .map(normalize_timestamp_ms)
                    .unwrap_or(migrated_at_ms);
                entries.push((rid.clone(), ts));
            }
        }
    } else if let Some(arr) = state.as_array() {
        for item in arr {
            let Some(rid) = item
                .as_str()
                .or_else(|| item.get("id").and_then(Value::as_str))
            else {
                report.skipped_invalid += 1;
                continue;
            };
            if rid.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let ts = fallback_timestamps
                .get(rid)
                .copied()
                .map(normalize_timestamp_ms)
                .unwrap_or(migrated_at_ms);
            entries.push((rid.to_owned(), ts));
        }
    } else {
        report.skipped_invalid += 1;
        return Ok(());
    }

    for (raw_id, created_at_ms) in entries {
        let canonical = canonical_reciter_id(&raw_id);
        if canonical != raw_id {
            report.reciter_merges_applied += 1;
        }
        let changed = tx
            .execute(
                "INSERT OR IGNORE INTO favorite_reciters (reciter_id, rewayat_id, created_at_ms)
                 VALUES (?1, NULL, ?2)",
                params![canonical, created_at_ms],
            )
            .map_err(map_sqlite_err)?;
        report.favorite_reciters_imported += changed;
    }

    Ok(())
}

pub(super) fn import_loved_tracks_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok((state, _)) = unwrap_zustand_state_with_version(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    let Some(tracks) = state.get("tracks").and_then(Value::as_array) else {
        return Ok(());
    };

    for track in tracks {
        let reciter_id_raw = track.get("reciterId").and_then(Value::as_str).unwrap_or("");
        let reciter_id = canonical_reciter_id(reciter_id_raw);
        if reciter_id != reciter_id_raw {
            report.reciter_merges_applied += 1;
        }
        let rewayat_id = track.get("rewayatId").and_then(Value::as_str).unwrap_or("");
        let upload_id = track
            .get("userRecitationId")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let surah_opt = track.get("surahId").and_then(|v| {
            v.as_u64()
                .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
        });

        let surah_u64 = match surah_opt {
            Some(s) if (1..=114).contains(&s) => s,
            _ if upload_id.is_some() => 0,
            _ => {
                report.skipped_invalid += 1;
                continue;
            }
        };

        let ts_ms = track
            .get("timestamp")
            .and_then(Value::as_i64)
            .map(normalize_timestamp_ms)
            .unwrap_or(migrated_at_ms);
        let id = if let Some(uid) = upload_id {
            format!("fav-upload:{uid}")
        } else {
            format!("fav-surah:{surah_u64}:{reciter_id}:{rewayat_id}")
        };
        let changed = tx
            .execute(
                "INSERT OR IGNORE INTO favorite_surahs (
                    id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![
                    &id,
                    surah_u64 as i64,
                    reciter_id,
                    rewayat_id,
                    upload_id,
                    ts_ms,
                ],
            )
            .map_err(map_sqlite_err)?;
        report.favorite_surahs_imported += changed;
    }
    Ok(())
}

pub(super) fn import_downloads_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    documents_dir: Option<&Path>,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok((state, _)) = unwrap_zustand_state_with_version(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    if let Some(downloads) = state.get("downloads").and_then(Value::as_array) {
        for dl in downloads {
            let Some(reciter_id_raw) = dl.get("reciterId").and_then(Value::as_str) else {
                report.skipped_invalid += 1;
                continue;
            };
            let surah_opt = dl.get("surahId").and_then(|v| {
                v.as_u64()
                    .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
            });
            let Some(surah_u64) = surah_opt.filter(|&s| (1..=114).contains(&s)) else {
                report.skipped_invalid += 1;
                continue;
            };

            let reciter_id = canonical_reciter_id(reciter_id_raw);
            if reciter_id != reciter_id_raw {
                report.reciter_merges_applied += 1;
            }
            let rewayat_id = dl.get("rewayatId").and_then(Value::as_str).unwrap_or("");
            // Extract basename from legacy absolute file:// or /.../Documents/ paths,
            // preserving original on-disk filename (NEVER renaming MP3 files!).
            let raw_file_path = dl.get("filePath").and_then(Value::as_str).unwrap_or("");
            let mut file_basename = extract_basename(raw_file_path).to_owned();

            let mut file_size = dl
                .get("fileSize")
                .and_then(Value::as_i64)
                .unwrap_or(0)
                .max(0);

            // Recompute fileSize == 0 from on-disk `<documents_dir>/<basename>` or `<padded3>_*.mp3`
            if file_size == 0
                && let Some(dir) = documents_dir
                && let Some((found_name, found_bytes)) = resolve_downloaded_mp3_on_disk(
                    dir,
                    &file_basename,
                    surah_u64 as u16,
                    reciter_id_raw,
                    reciter_id,
                    rewayat_id,
                )
            {
                if file_basename.is_empty() {
                    file_basename = found_name;
                }
                if found_bytes > 0 {
                    file_size = i64::try_from(found_bytes).unwrap_or(i64::MAX);
                    report.download_sizes_recomputed += 1;
                }
            }

            let download_date = dl
                .get("downloadDate")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(migrated_at_ms);
            let status = dl
                .get("status")
                .and_then(Value::as_str)
                .and_then(DownloadStatus::parse)
                .unwrap_or(DownloadStatus::Completed);

            if status == DownloadStatus::Completed {
                tx.execute(
                    "INSERT OR IGNORE INTO downloaded_surahs (
                        reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![
                        reciter_id,
                        rewayat_id,
                        surah_u64 as i64,
                        &file_basename,
                        file_size,
                        download_date,
                    ],
                )
                .map_err(map_sqlite_err)?;
            }

            let pack_id = format!("audio:{reciter_id}:{rewayat_id}:{surah_u64:03}");
            let meta = serde_json::json!({
                "reciter_id": reciter_id,
                "rewayat_id": rewayat_id,
                "surah_number": surah_u64,
            })
            .to_string();

            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO offline_downloads (
                        pack_id, kind, status, bytes_downloaded, total_bytes,
                        local_path, sha256, metadata_json, error_message,
                        created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, NULL, ?7, NULL, ?8, ?8)",
                    params![
                        &pack_id,
                        DownloadPackKind::AudioSurah.as_str(),
                        status.as_str(),
                        if status == DownloadStatus::Completed {
                            file_size
                        } else {
                            0
                        },
                        file_size,
                        if file_basename.is_empty() {
                            None
                        } else {
                            Some(file_basename.as_str())
                        },
                        &meta,
                        download_date,
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.downloads_imported += changed;
        }
    }

    // Legacy `downloads-store.playlists` fallback (if any pre-SQLite playlists remain)
    if let Some(legacy_playlists) = state.get("playlists").and_then(Value::as_array) {
        for pl in legacy_playlists {
            let Some(pid) = pl
                .get("id")
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
            else {
                continue;
            };
            let name = pl
                .get("name")
                .and_then(Value::as_str)
                .unwrap_or("Imported Playlist");
            let desc = pl.get("description").and_then(Value::as_str);
            let color = pl.get("color").and_then(Value::as_str).unwrap_or("#10B981");
            let created = pl
                .get("createdAt")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(migrated_at_ms);
            let updated = pl
                .get("updatedAt")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(created);
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO playlists (id, name, description, color, created_at_ms, updated_at_ms)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![pid, name, desc, color, created, updated],
                )
                .map_err(map_sqlite_err)?;
            report.playlists_imported += changed;
        }
    }

    Ok(())
}

fn resolve_downloaded_mp3_on_disk(
    documents_dir: &Path,
    basename: &str,
    surah_number: u16,
    raw_reciter_id: &str,
    canonical_reciter_id: &str,
    rewayat_id: &str,
) -> Option<(String, u64)> {
    if !basename.is_empty() {
        let direct = documents_dir.join(basename);
        if let Ok(meta) = std::fs::metadata(&direct)
            && meta.is_file()
        {
            return Some((basename.to_owned(), meta.len()));
        }
    }

    let padded = format!("{surah_number:03}");
    let san_raw = sanitize_download_id(raw_reciter_id);
    let san_can = sanitize_download_id(canonical_reciter_id);
    let san_rw = sanitize_download_id(rewayat_id);

    let mut candidates = Vec::new();
    if !san_rw.is_empty() {
        candidates.push(format!("{padded}_{san_raw}_{san_rw}.mp3"));
        if san_can != san_raw {
            candidates.push(format!("{padded}_{san_can}_{san_rw}.mp3"));
        }
    }
    candidates.push(format!("{padded}_{san_raw}.mp3"));
    if san_can != san_raw {
        candidates.push(format!("{padded}_{san_can}.mp3"));
    }

    for name in candidates {
        let p = documents_dir.join(&name);
        if let Ok(meta) = std::fs::metadata(&p)
            && meta.is_file()
        {
            return Some((name, meta.len()));
        }
    }

    // Fallback scan for `<padded3>_*.mp3` containing sanitized reciter id
    let prefix = format!("{padded}_");
    if let Ok(entries) = std::fs::read_dir(documents_dir) {
        for entry in entries.flatten() {
            let p = entry.path();
            if !p.is_file() {
                continue;
            }
            if let Some(name) = entry.file_name().to_str()
                && name.starts_with(&prefix)
                && name.ends_with(".mp3")
                && ((!san_raw.is_empty() && name.contains(&san_raw))
                    || (!san_can.is_empty() && name.contains(&san_can)))
                && let Ok(meta) = entry.metadata()
            {
                return Some((name.to_owned(), meta.len()));
            }
        }
    }
    None
}

fn sanitize_download_id(raw: &str) -> String {
    raw.chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
        .collect()
}
