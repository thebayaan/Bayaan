//! One parser for each persisted Zustand store.

use std::collections::BTreeMap;

use serde_json::Value;

use super::*;

// ── Individual Store & Raw Key Parsers ───────────────────────────────────────

pub(super) fn parse_settings_storage(state: &Value) -> SettingsStorageData {
    let mut reciter_preferences = BTreeMap::new();
    if let Some(prefs) = state.get("reciterPreferences").and_then(Value::as_object) {
        for (reciter_id, rewayat_val) in prefs {
            if let Some(rewayat_id) = rewayat_val.as_str() {
                reciter_preferences.insert(reciter_id.clone(), rewayat_id.to_owned());
            }
        }
    }
    SettingsStorageData {
        ask_every_time: state.get("askEveryTime").and_then(Value::as_bool),
        default_reciter_selection: state
            .get("defaultReciterSelection")
            .and_then(Value::as_str)
            .map(str::to_owned),
        reciter_preferences,
        browse_view_mode: state
            .get("browseViewMode")
            .and_then(Value::as_str)
            .map(str::to_owned),
        browse_sort_option: state
            .get("browseSortOption")
            .and_then(Value::as_str)
            .map(str::to_owned),
        reciter_profile_view_mode: state
            .get("reciterProfileViewMode")
            .and_then(Value::as_str)
            .map(str::to_owned),
        reciter_profile_sort_option: state
            .get("reciterProfileSortOption")
            .and_then(Value::as_str)
            .map(str::to_owned),
        reciters_view_open_count: state.get("recitersViewOpenCount").and_then(Value::as_u64),
        raw_state: state.clone(),
    }
}

pub(super) fn parse_downloads_store(state: &Value) -> DownloadsStoreData {
    let mut out = DownloadsStoreData::default();

    if let Some(downloads) = state.get("downloads").and_then(Value::as_array) {
        for item in downloads {
            let Some(reciter_id) = item
                .get("reciterId")
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
            else {
                out.skipped_invalid_entries += 1;
                continue;
            };
            let Some(surah_id) = item.get("surahId").and_then(parse_surah_id) else {
                out.skipped_invalid_entries += 1;
                continue;
            };
            let rewayat_id = item
                .get("rewayatId")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            let raw_file_path = item
                .get("filePath")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            let file_name = extract_download_filename(&raw_file_path);
            let file_size = item.get("fileSize").and_then(Value::as_u64).unwrap_or(0);
            let download_date_ms = item
                .get("downloadDate")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(0);
            let status = item
                .get("status")
                .and_then(Value::as_str)
                .unwrap_or("completed")
                .to_owned();

            out.downloads.push(LegacyDownloadedSurah {
                reciter_id: reciter_id.to_owned(),
                surah_id,
                rewayat_id,
                raw_file_path,
                file_name,
                file_size,
                download_date_ms,
                status,
            });
        }
    }

    if let Some(playlists) = state.get("playlists").and_then(Value::as_array) {
        for pl in playlists {
            let Some(id) = pl
                .get("id")
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
            else {
                out.skipped_invalid_entries += 1;
                continue;
            };
            let name = pl
                .get("name")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            let created_at_ms = pl
                .get("createdAt")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(0);
            let track_ids = pl
                .get("trackIds")
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter_map(Value::as_str)
                        .map(str::to_owned)
                        .collect()
                })
                .unwrap_or_default();
            out.playlists.push(LegacyDownloadPlaylist {
                id: id.to_owned(),
                name,
                created_at_ms,
                track_ids,
            });
        }
    }

    out
}

pub(super) fn parse_favorite_reciters_store(state: &Value) -> FavoriteRecitersStoreData {
    let mut out = FavoriteRecitersStoreData::default();
    if let Some(ids) = state.get("favoriteReciterIds").and_then(Value::as_array) {
        for v in ids {
            if let Some(id) = v.as_str()
                && !id.trim().is_empty()
            {
                out.favorite_reciter_ids.push(id.to_owned());
            }
        }
    }
    if let Some(map) = state.get("favoriteReciters").and_then(Value::as_object) {
        for (id, reciter_val) in map {
            if id.trim().is_empty() {
                continue;
            }
            if let Some(ts) = reciter_val
                .get("favoritedAt")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
            {
                out.favorited_at_ms.insert(id.clone(), ts);
            }
            out.favorite_reciters
                .insert(id.clone(), reciter_val.clone());
        }
    }
    out
}

pub(super) fn parse_loved_tracks_store(state: &Value) -> LovedTracksStoreData {
    let mut out = LovedTracksStoreData {
        last_synced_ms: state
            .get("lastSynced")
            .and_then(Value::as_i64)
            .map(normalize_timestamp_ms),
        ..Default::default()
    };

    if let Some(tracks) = state.get("tracks").and_then(Value::as_array) {
        for t in tracks {
            let Some(surah_id) = t.get("surahId").and_then(parse_surah_id) else {
                out.skipped_invalid_entries += 1;
                continue;
            };
            let reciter_id = t
                .get("reciterId")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            let rewayat_id = t
                .get("rewayatId")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            let timestamp_ms = t
                .get("timestamp")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(0);
            let user_recitation_id = t
                .get("userRecitationId")
                .and_then(Value::as_str)
                .map(str::to_owned);

            out.tracks.push(LegacyLovedTrack {
                reciter_id,
                surah_id,
                rewayat_id,
                timestamp_ms,
                user_recitation_id,
            });
        }
    }

    out
}

pub(super) fn parse_recently_played_store(state: &Value) -> RecentlyPlayedStoreData {
    let mut out = RecentlyPlayedStoreData {
        dismissed_key: state
            .get("dismissedKey")
            .and_then(Value::as_str)
            .map(str::to_owned),
        ..Default::default()
    };

    if let Some(tracks) = state.get("recentTracks").and_then(Value::as_array) {
        for t in tracks {
            let Some(reciter_id) = t
                .get("reciter")
                .and_then(|r| r.get("id"))
                .and_then(Value::as_str)
                .or_else(|| t.get("reciterId").and_then(Value::as_str))
            else {
                out.skipped_invalid_entries += 1;
                continue;
            };

            let surah_id = t
                .get("surah")
                .and_then(|s| s.get("id"))
                .and_then(parse_surah_id)
                .or_else(|| t.get("surahId").and_then(parse_surah_id));

            let is_user_upload = t
                .get("isUserUpload")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            if surah_id.is_none() && !is_user_upload {
                out.skipped_invalid_entries += 1;
                continue;
            }

            let rewayat_id = t
                .get("rewayatId")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_owned();
            let progress = t
                .get("progress")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite())
                .unwrap_or(0.0);
            let duration_sec = t
                .get("duration")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite())
                .unwrap_or(0.0);
            let timestamp_ms = t
                .get("timestamp")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(0);

            out.recent_tracks.push(LegacyRecentlyPlayedTrack {
                reciter_id: reciter_id.to_owned(),
                surah_id,
                rewayat_id,
                progress,
                duration_sec,
                timestamp_ms,
                is_user_upload,
                user_recitation_id: t
                    .get("userRecitationId")
                    .and_then(Value::as_str)
                    .map(str::to_owned),
                upload_title: t
                    .get("uploadTitle")
                    .and_then(Value::as_str)
                    .map(str::to_owned),
                upload_artist: t
                    .get("uploadArtist")
                    .and_then(Value::as_str)
                    .map(str::to_owned),
            });
        }
    }

    out
}

pub(super) fn parse_player_store(state: &Value) -> PlayerStoreData {
    PlayerStoreData {
        settings: state.get("settings").cloned(),
        queue: state.get("queue").cloned(),
        playback: state.get("playback").cloned(),
        raw_state: state.clone(),
    }
}

pub(super) fn parse_adhkar_settings(env: &ZustandEnvelope) -> AdhkarSettingsData {
    const AID_KEYS: [&str; 2] = ["showTranslation", "showTransliteration"];
    let state = &env.state;
    let reading_aids_by_language = extract_reading_aids_by_language(state, &AID_KEYS);

    AdhkarSettingsData {
        version: env.version,
        reading_aids_by_language,
        arabic_font_size: state.get("arabicFontSize").and_then(Value::as_f64),
        translation_font_size: state.get("translationFontSize").and_then(Value::as_f64),
        transliteration_font_size: state.get("transliterationFontSize").and_then(Value::as_f64),
        raw_state: state.clone(),
    }
}

pub(super) fn parse_ambient_store(state: &Value) -> AmbientStoreData {
    AmbientStoreData {
        current_sound: state
            .get("currentSound")
            .and_then(Value::as_str)
            .map(str::to_owned),
        volume: state
            .get("volume")
            .and_then(Value::as_f64)
            .filter(|v| v.is_finite()),
    }
}

pub(super) fn parse_analytics_consent_store(state: &Value) -> AnalyticsConsentData {
    AnalyticsConsentData {
        analytics_enabled: state.get("analyticsEnabled").and_then(Value::as_bool),
    }
}

pub(super) fn parse_dev_settings_store(state: &Value) -> DevSettingsData {
    DevSettingsData {
        show_floating_dev_menu: state.get("showFloatingDevMenu").and_then(Value::as_bool),
        force_network_banner: state.get("forceNetworkBanner").and_then(Value::as_bool),
        random_card_variant_index: state.get("randomCardVariantIndex").and_then(Value::as_i64),
    }
}

/// `migrateSavedRepeatCounts` (`store/mushafPlayerStore.ts`): the `(verse, range)` repeat choice
/// held by a v0 store. "Range: loop" with each verse once or looping is what a verse's one-off
/// Repeat left behind, so it starts over at once / once, as does anything that is not a count.
pub(crate) fn saved_repeat_counts_from_v0(state: &Value) -> (u64, u64) {
    let count = |key: &str| state.get(key).and_then(Value::as_u64);
    match (count("verseRepeatCount"), count("rangeRepeatCount")) {
        (Some(verse), Some(range)) if !(range == 0 && verse <= 1) => (verse, range),
        _ => (1, 1),
    }
}

pub(super) fn parse_mushaf_player_store(env: &ZustandEnvelope) -> MushafPlayerStoreData {
    let state = &env.state;
    let saved = |key: &str| state.get(key).and_then(Value::as_u64);
    let (saved_verse_repeat_count, saved_range_repeat_count) = if env.version == Some(0) {
        let (verse, range) = saved_repeat_counts_from_v0(state);
        (Some(verse), Some(range))
    } else {
        (
            saved("savedVerseRepeatCount"),
            saved("savedRangeRepeatCount"),
        )
    };

    MushafPlayerStoreData {
        version: env.version,
        rewayat_id: state
            .get("rewayatId")
            .and_then(Value::as_str)
            .map(str::to_owned),
        reciter_name: state
            .get("reciterName")
            .and_then(Value::as_str)
            .map(str::to_owned),
        rate: state
            .get("rate")
            .and_then(Value::as_f64)
            .filter(|v| v.is_finite()),
        saved_verse_repeat_count,
        saved_range_repeat_count,
    }
}

pub(super) fn parse_mushaf_settings(env: &ZustandEnvelope) -> MushafSettingsData {
    const AID_KEYS: [&str; 4] = [
        "showTranslation",
        "showTransliteration",
        "wbwShowTranslation",
        "wbwShowTransliteration",
    ];
    let state = &env.state;
    let reading_aids_by_language = extract_reading_aids_by_language(state, &AID_KEYS);

    let view_mode = state.get("viewMode").and_then(Value::as_str).map(|s| {
        if s == "reading" {
            "list".to_owned()
        } else {
            s.to_owned()
        }
    });

    let mut recent_pages = Vec::new();
    if let Some(arr) = state.get("recentPages").and_then(Value::as_array) {
        for item in arr {
            if let Some(page_u64) = item.get("page").and_then(Value::as_u64)
                && (1..=610).contains(&page_u64)
            {
                let timestamp_ms = item
                    .get("timestamp")
                    .and_then(Value::as_i64)
                    .map(normalize_timestamp_ms);
                recent_pages.push(LegacyRecentPage {
                    page: page_u64 as u16,
                    timestamp_ms,
                });
            }
        }
    }

    MushafSettingsData {
        version: env.version,
        reading_aids_by_language,
        arabic_font_family: state
            .get("arabicFontFamily")
            .and_then(Value::as_str)
            .map(str::to_owned),
        uthmani_font: state
            .get("uthmaniFont")
            .and_then(Value::as_str)
            .map(str::to_owned),
        mushaf_renderer: state
            .get("mushafRenderer")
            .and_then(Value::as_str)
            .map(str::to_owned),
        view_mode,
        scroll_direction: state
            .get("scrollDirection")
            .and_then(Value::as_str)
            .map(str::to_owned),
        page_layout: state
            .get("pageLayout")
            .and_then(Value::as_str)
            .map(str::to_owned),
        arabic_font_size: state.get("arabicFontSize").and_then(Value::as_f64),
        translation_font_size: state.get("translationFontSize").and_then(Value::as_f64),
        transliteration_font_size: state.get("transliterationFontSize").and_then(Value::as_f64),
        arabic_text_weight: state
            .get("arabicTextWeight")
            .and_then(Value::as_str)
            .map(str::to_owned),
        show_tajweed: state.get("showTajweed").and_then(Value::as_bool),
        show_themes: state.get("showThemes").and_then(Value::as_bool),
        show_wbw: state.get("showWBW").and_then(Value::as_bool),
        show_allah_name_highlight: state.get("showAllahNameHighlight").and_then(Value::as_bool),
        allah_name_highlight_color: state
            .get("allahNameHighlightColor")
            .and_then(Value::as_str)
            .map(str::to_owned),
        show_community_reflections: state
            .get("showCommunityReflections")
            .and_then(Value::as_bool),
        selected_translation_id: state
            .get("selectedTranslationId")
            .and_then(Value::as_str)
            .map(str::to_owned),
        light_theme_id: state
            .get("lightThemeId")
            .and_then(Value::as_str)
            .map(str::to_owned),
        dark_theme_id: state
            .get("darkThemeId")
            .and_then(Value::as_str)
            .map(str::to_owned),
        rewayah: state
            .get("rewayah")
            .and_then(Value::as_str)
            .map(str::to_owned),
        show_rewayah_diffs: state.get("showRewayahDiffs").and_then(Value::as_bool),
        recitation_hide_text: state.get("recitationHideText").and_then(Value::as_bool),
        recent_pages,
        raw_state: state.clone(),
    }
}

pub(super) fn parse_play_count_store(state: &Value) -> PlayCountStoreData {
    let mut out = PlayCountStoreData::default();
    if let Some(arr) = state.get("playCounts").and_then(Value::as_array) {
        for item in arr {
            let Some(surah_id) = item.get("surahId").and_then(parse_surah_id) else {
                out.skipped_invalid_entries += 1;
                continue;
            };
            let count = item.get("count").and_then(Value::as_u64).unwrap_or(0);
            let last_played_ms = item
                .get("lastPlayed")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(0);
            out.play_counts.push(LegacyPlayCount {
                surah_id,
                count,
                last_played_ms,
            });
        }
    }
    out
}

pub(super) fn parse_reciter_storage(env: &ZustandEnvelope) -> ReciterStorageData {
    let state = &env.state;
    // v1 stores `defaultReciterId`, v0 stored `defaultReciter: { id: "..." }`.
    let default_reciter_id = state
        .get("defaultReciterId")
        .and_then(Value::as_str)
        .filter(|s| !s.trim().is_empty())
        .or_else(|| {
            state
                .get("defaultReciter")
                .and_then(|r| r.get("id"))
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
        })
        .map(str::to_owned);

    ReciterStorageData {
        version: env.version,
        default_reciter_id,
    }
}

pub(super) fn parse_tafseer_store(env: &ZustandEnvelope) -> TafseerStoreData {
    let saved = env
        .state
        .get("selectedTafseerId")
        .and_then(Value::as_str)
        .filter(|s| !s.trim().is_empty())
        .map(str::to_owned);

    // Matches `store/tafseerStore.ts:117-123`: version < 3 backfills null/empty to Ibn Kathir '169'.
    let selected_tafseer_id = match (saved, env.version) {
        (Some(id), _) => Some(id),
        (None, Some(v)) if v < 3 => Some(DEFAULT_BUNDLED_TAFSEER_ID.to_owned()),
        (None, _) => None,
    };

    TafseerStoreData {
        version: env.version,
        selected_tafseer_id,
    }
}

pub(super) fn parse_theme_storage(state: &Value) -> ThemeStorageData {
    ThemeStorageData {
        theme_mode: state
            .get("themeMode")
            .and_then(Value::as_str)
            .map(str::to_owned),
        primary_color: state
            .get("primaryColor")
            .and_then(Value::as_str)
            .map(str::to_owned),
    }
}

pub(super) fn parse_follow_along_store(state: &Value) -> FollowAlongStoreData {
    FollowAlongStoreData {
        follow_along_enabled: state.get("followAlongEnabled").and_then(Value::as_bool),
    }
}

/// The reminder choices in the state of `reminders-store`, or in a flat object with the same
/// field names. `isMinuteOfDay`: a whole number of minutes within one day.
pub fn parse_reminders_store(state: &Value) -> RemindersStoreData {
    let enabled = |name: &str| state.get(name).and_then(Value::as_bool);
    let minutes = |name: &str| {
        state
            .get(name)
            .and_then(Value::as_f64)
            .filter(|m| m.fract() == 0.0 && (0.0..1440.0).contains(m))
            .map(|m| m as u16)
    };
    RemindersStoreData {
        daily_enabled: enabled("dailyEnabled"),
        daily_minutes: minutes("dailyMinutes"),
        kahf_enabled: enabled("kahfEnabled"),
        kahf_minutes: minutes("kahfMinutes"),
    }
}
