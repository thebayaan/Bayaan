//! Conversion of the legacy player stores and repeat mode into the native main player session.

use super::*;

impl UserDb {
    /// Turns the queue saved in the imported `player-store` into the paused session the native
    /// main player restores on launch (`BayaanAudioPlayer.PersistedMainPlayerSession` JSON), as
    /// `restoreSession.ts` did: every url is chosen afresh, uploads that were deleted are left
    /// out, and there is no session when the current track is one of them.
    ///
    /// `stream_url` gives the catalogue's url for a `(reciter_id, rewayat_id, surah)`.
    pub fn build_rn_main_player_session(
        &self,
        stream_url: impl Fn(&str, Option<&str>, u16) -> Option<String>,
        now_ms: i64,
    ) -> BayaanResult<Option<String>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let saved: Option<String> = conn
            .query_row(
                "SELECT value_json FROM user_preferences WHERE key = 'player-store'",
                [],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?;
        let Some((state, _)) = saved.and_then(|raw| unwrap_zustand_state_with_version(&raw).ok())
        else {
            return Ok(None);
        };
        let queue = state.get("queue");
        let Some(saved_tracks) = queue
            .and_then(|q| q.get("tracks"))
            .and_then(Value::as_array)
        else {
            return Ok(None);
        };
        let text = |v: &Value, key: &str| {
            v.get(key)
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_owned)
        };
        let seconds = |v: Option<&Value>, key: &str| {
            v.and_then(|v| v.get(key))
                .and_then(Value::as_f64)
                .map_or(0, seconds_or_ms_to_ms)
        };
        // Links to the servers the audio has left: RN drops the whole queue.
        if saved_tracks.iter().any(|t| {
            text(t, "url").is_some_and(|u| u.contains("mp3quran.net") || u.contains("supabase.co"))
        }) {
            return Ok(None);
        }
        let saved_index = queue
            .and_then(|q| q.get("currentIndex"))
            .and_then(Value::as_u64)
            .unwrap_or(0);

        let mut tracks = Vec::new();
        let mut current = None;
        for (i, saved_track) in saved_tracks.iter().enumerate() {
            let Some(track) = session_track(&conn, saved_track, &text, &stream_url)? else {
                continue;
            };
            if u64::try_from(i).ok() == Some(saved_index) {
                current = Some((tracks.len(), saved_track));
            }
            tracks.push(track);
        }
        let Some((current_index, current_track)) = current else {
            return Ok(None);
        };

        let playback = state.get("playback");
        let mut position_ms = seconds(playback, "position");
        let mut duration_ms = seconds(playback, "duration");
        if position_ms == 0 && text(current_track, "userRecitationId").is_none() {
            // Some RN builds saved 0:00 after a restore while the recent card kept the real place.
            let recent: Option<(i64, i64)> = conn
                .query_row(
                    "SELECT position_ms, duration_ms
                       FROM (SELECT * FROM listening_history ORDER BY updated_at_ms DESC LIMIT 1)
                      WHERE is_user_upload = 0 AND reciter_id = ?1 AND rewayat_id = ?2
                        AND CAST(surah_number AS TEXT) = ?3",
                    params![
                        text(current_track, "reciterId").unwrap_or_default(),
                        text(current_track, "rewayatId").unwrap_or_default(),
                        text(current_track, "surahId").unwrap_or_default(),
                    ],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            if let Some((position, duration)) = recent.filter(|&(p, d)| p > 0 && p < d) {
                position_ms = position;
                duration_ms = duration;
            }
        }
        let rate = playback
            .and_then(|p| p.get("rate"))
            .and_then(Value::as_f64)
            .filter(|r| r.is_finite() && *r > 0.0)
            .unwrap_or(1.0);
        Ok(Some(
            serde_json::json!({
                "tracks": tracks,
                "currentIndex": current_index,
                "positionMs": position_ms,
                "durationMs": duration_ms,
                "playbackRate": rate,
                "repeatModeRaw": legacy_repeat_mode(&state.to_string()).unwrap_or("off"),
                "updatedAtMs": now_ms,
            })
            .to_string(),
        ))
    }
}

pub(super) fn normalize_player_store_json(
    raw: &str,
    report: &mut RnV2FullMigrationReport,
) -> String {
    let Ok((state, version)) = unwrap_zustand_state_with_version(raw) else {
        return raw.to_owned();
    };
    let (remapped, changed) = remap_merged_reciter_value(&state);
    if changed {
        report.reciter_merges_applied += 1;
    }
    let Some(mut obj) = remapped.as_object().cloned() else {
        return remapped.to_string();
    };
    if let Some(settings) = obj.get_mut("settings").and_then(Value::as_object_mut) {
        settings.remove("sleepTimerInterval");
    }
    if let Some(playback) = obj.get_mut("playback").and_then(Value::as_object_mut) {
        playback.insert("state".to_owned(), Value::String("paused".to_owned()));
        playback.insert("buffering".to_owned(), Value::Bool(false));
    }
    serde_json::json!({ "state": obj, "version": version }).to_string()
}

/// One track of a saved RN queue (`types/audio.ts`) as a native `AudioTrack`, or `None` when
/// there is nothing left to play it from.
fn session_track(
    conn: &Connection,
    saved: &Value,
    text: &impl Fn(&Value, &str) -> Option<String>,
    stream_url: &impl Fn(&str, Option<&str>, u16) -> Option<String>,
) -> BayaanResult<Option<Value>> {
    let saved_url = text(saved, "url").unwrap_or_default();
    let reciter_id = text(saved, "reciterId");
    let mut rewayah_id = text(saved, "rewayatId");
    let surah = text(saved, "surahId")
        .and_then(|s| s.parse::<u16>().ok())
        .filter(|s| (1..=114).contains(s));
    let is_remote = |url: &str| url.starts_with("https://") || url.starts_with("http://");

    let (id, url, local_path) = if let Some(upload_id) = text(saved, "userRecitationId") {
        let upload: Option<(String, Option<String>)> = conn
            .query_row(
                "SELECT local_path, rewayah FROM user_uploads WHERE id = ?1",
                [&upload_id],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .optional()
            .map_err(map_sqlite_err)?;
        let Some((file, rewayah)) = upload else {
            return Ok(None);
        };
        rewayah_id = rewayah;
        let id = format!("upload-{upload_id}");
        (id, format!("user-recitations/{file}"), Some(file))
    } else {
        let (Some(reciter), Some(surah)) = (reciter_id.as_deref(), surah) else {
            return Ok(None);
        };
        let rewayat = rewayah_id.as_deref();
        let downloaded: Option<String> = conn
            .query_row(
                "SELECT local_path FROM downloaded_surahs
                  WHERE reciter_id = ?1 AND rewayat_id = ?2 AND surah_number = ?3
                    AND local_path <> ''",
                params![reciter, rewayat.unwrap_or(""), i64::from(surah)],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?;
        let without_query = |url: &str| url.split('?').next().unwrap_or_default().to_owned();
        let best = stream_url(reciter, rewayat, surah);
        let url = match best {
            // The same file, perhaps replaced since (`?v=`), or a saved local path, which is dead.
            Some(best)
                if !is_remote(&saved_url) || without_query(&best) == without_query(&saved_url) =>
            {
                best
            }
            _ if is_remote(&saved_url) => saved_url,
            _ => match downloaded.clone() {
                Some(file) => file,
                None => return Ok(None),
            },
        };
        let id = match rewayat {
            Some(rewayat) => format!("{reciter}-{rewayat}-{surah}"),
            None => format!("{reciter}:{surah}"),
        };
        (id, url, downloaded)
    };

    let mut track = serde_json::json!({
        "id": id,
        "source": "main",
        "title": text(saved, "title").unwrap_or_default(),
        "subtitle": "",
        "artist": text(saved, "artist").unwrap_or_default(),
        "url": url,
    });
    let duration_ms = saved
        .get("duration")
        .and_then(Value::as_f64)
        .map(seconds_or_ms_to_ms)
        .filter(|&ms| ms > 0);
    for (key, value) in [
        (
            "artworkUrl",
            text(saved, "artwork")
                .filter(|a| is_remote(a))
                .map(Value::from),
        ),
        ("durationMs", duration_ms.map(Value::from)),
        ("surah", surah.map(Value::from)),
        ("localPath", local_path.map(Value::from)),
        ("reciterId", reciter_id.map(Value::from)),
        ("rewayahId", rewayah_id.map(Value::from)),
    ] {
        if let Some(value) = value {
            track[key] = value;
        }
    }
    Ok(Some(track))
}

/// `player-store.settings.repeatMode` as the native player names it.
pub(super) fn legacy_repeat_mode(player_store: &str) -> Option<&'static str> {
    let (state, _) = unwrap_zustand_state_with_version(player_store).ok()?;
    match state.get("settings")?.get("repeatMode")?.as_str()? {
        "track" => Some("one"),
        "queue" => Some("all"),
        _ => None,
    }
}

pub(super) fn normalize_mushaf_player_store_json(
    raw: &str,
    report: &mut RnV2FullMigrationReport,
) -> String {
    let Ok((state, version)) = unwrap_zustand_state_with_version(raw) else {
        return raw.to_owned();
    };
    let (remapped, changed) = remap_merged_reciter_value(&state);
    if changed {
        report.reciter_merges_applied += 1;
    }
    let Some(mut obj) = remapped.as_object().cloned() else {
        return remapped.to_string();
    };
    if version < 1 {
        let (verse, range) = saved_repeat_counts_from_v0(&Value::Object(obj.clone()));
        obj.remove("verseRepeatCount");
        obj.remove("rangeRepeatCount");
        obj.insert("savedVerseRepeatCount".to_owned(), Value::from(verse));
        obj.insert("savedRangeRepeatCount".to_owned(), Value::from(range));
    }
    serde_json::json!({ "state": obj, "version": 1 }).to_string()
}

pub(super) fn normalize_reciter_storage_json(
    raw: &str,
    report: &mut RnV2FullMigrationReport,
) -> String {
    let Ok((state, version)) = unwrap_zustand_state_with_version(raw) else {
        return raw.to_owned();
    };
    let Some(mut obj) = state.as_object().cloned() else {
        return raw.to_owned();
    };
    if version < 1
        && !obj.contains_key("defaultReciterId")
        && let Some(id_val) = obj.get("defaultReciter").and_then(|r| r.get("id")).cloned()
    {
        obj.insert("defaultReciterId".to_owned(), id_val);
        obj.remove("defaultReciter");
    }
    let (remapped, changed) = remap_merged_reciter_value(&Value::Object(obj));
    if changed {
        report.reciter_merges_applied += 1;
    }
    serde_json::json!({ "state": remapped, "version": 1 }).to_string()
}

pub(super) fn remap_json_string_if_valid(
    raw: &str,
    report: &mut RnV2FullMigrationReport,
) -> String {
    let Ok(parsed) = serde_json::from_str::<Value>(raw) else {
        return remap_reciter_string(raw);
    };
    let (remapped, changed) = remap_merged_reciter_value(&parsed);
    if changed {
        report.reciter_merges_applied += 1;
        remapped.to_string()
    } else {
        raw.to_owned()
    }
}
