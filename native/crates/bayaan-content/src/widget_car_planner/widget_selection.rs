//! Deterministic situational selection: items of the day, relevance, context
//! boundaries, and the pinned reciter and shelf widgets.

use super::*;

/// Deterministic Surah of the Day (`1..=114`) matching `utils/quranPages.ts`.
pub fn widget_surah_of_the_day(time: &LocalTimeContext) -> u16 {
    let jan1 = LocalTimeContext {
        year: time.year,
        month: 1,
        day: 1,
        weekday: 1,
        hour: 0,
        minute: 0,
        tz_offset_seconds: 0,
    };
    let doy = time
        .local_epoch_day()
        .saturating_sub(jan1.local_epoch_day())
        .saturating_add(1)
        .max(1);
    ((doy.rem_euclid(i64::from(TOTAL_SURAHS))) as u16) + 1
}

/// Deterministic daily rotation index matching `WidgetLogic.ayahIndex` (Euclidean mod `count`).
pub fn ayah_of_the_day_index(time: &LocalTimeContext, count: usize) -> Option<usize> {
    if count == 0 {
        return None;
    }
    let idx = time.local_epoch_day().rem_euclid(count as i64);
    usize::try_from(idx).ok()
}

/// Selects today's deterministic Ayah of the Day from `ayat` using `time`.
pub fn select_ayah_of_the_day<'a>(
    ayat: &'a [StaticAyahEntry],
    time: &LocalTimeContext,
) -> Option<&'a StaticAyahEntry> {
    let idx = ayah_of_the_day_index(time, ayat.len())?;
    ayat.get(idx)
}

/// Selects today's deterministic Spotlight Reciter from `spotlight` using `time`
/// (`ContentResolvers.spotlight`).
pub fn select_spotlight_reciter<'a>(
    spotlight: &'a [WidgetSpotlightReciter],
    time: &LocalTimeContext,
) -> Option<&'a WidgetSpotlightReciter> {
    let idx = ayah_of_the_day_index(time, spotlight.len())?;
    spotlight.get(idx)
}

/// Computes the widget Adhkar period (`ContentLogic.adhkarPeriod`: `04..12` Morning else Evening).
pub const fn widget_adhkar_period_for_hour(hour: u8) -> WidgetAdhkarPeriodKind {
    if hour >= 4 && hour < 12 {
        WidgetAdhkarPeriodKind::Morning
    } else {
        WidgetAdhkarPeriodKind::Evening
    }
}

/// Computes the `-4h` shifted session day key (`AdhkarSessionLogic.sessionDay`) so the evening
/// adhkar session (`12:00..=03:59`) stays one continuous session across midnight.
pub fn adhkar_session_day(time: &LocalTimeContext) -> String {
    let shifted_ms = time.to_unix_ms().saturating_sub(4 * 3_600 * 1_000);
    LocalTimeContext::from_unix_ms_with_offset(shifted_ms, time.tz_offset_seconds).date_ymd()
}

/// Selects `BayaanNowWidget` active mode (`ContentLogic.swift:mode`).
pub const fn select_widget_bayaan_now_mode(
    time: &LocalTimeContext,
    is_playing: bool,
    adhkar_enabled: bool,
    bedtime_enabled: bool,
) -> WidgetBayaanNowMode {
    if is_playing {
        return WidgetBayaanNowMode::Listening;
    }
    if adhkar_enabled && time.hour >= 4 && time.hour < 11 {
        return WidgetBayaanNowMode::MorningAdhkar;
    }
    if adhkar_enabled && time.hour >= 15 && time.hour < 20 {
        return WidgetBayaanNowMode::EveningAdhkar;
    }
    if bedtime_enabled && (time.hour >= 21 || time.hour < 4) {
        return WidgetBayaanNowMode::Bedtime;
    }
    WidgetBayaanNowMode::Listening
}

/// Relevance score for `BayaanNowWidget` (`ContentLogic.swift:relevance`).
pub const fn widget_bayaan_now_relevance(mode: WidgetBayaanNowMode, is_playing: bool) -> f32 {
    match mode {
        WidgetBayaanNowMode::Listening => {
            if is_playing {
                1.0
            } else {
                0.2
            }
        }
        WidgetBayaanNowMode::MorningAdhkar | WidgetBayaanNowMode::EveningAdhkar => 0.7,
        WidgetBayaanNowMode::Bedtime => 0.6,
    }
}

/// Relevance score for `AdhkarWidget` (`ContentLogic.swift:adhkarRelevance`).
pub const fn widget_adhkar_relevance(hour: u8) -> f32 {
    if (hour >= 4 && hour < 11) || (hour >= 15 && hour < 20) {
        0.7
    } else {
        0.2
    }
}

/// Relevance score for `BedtimeWidget` (`ContentLogic.swift:bedtimeRelevance`).
pub const fn widget_bedtime_relevance(hour: u8) -> f32 {
    if hour >= 21 || hour < 4 { 0.6 } else { 0.1 }
}

/// Minutes since local midnight of the next widget context boundary (`1440` = next midnight).
pub fn next_widget_context_boundary_minutes(after_minutes: f64) -> u32 {
    for &h in &WIDGET_CONTEXT_BOUNDARY_HOURS {
        let mins = u32::from(h) * 60;
        if f64::from(mins) > after_minutes {
            return mins;
        }
    }
    1_440
}

/// Resolves `PinnedReciterWidget` state (`PinnedReciterResolver.resolve`).
pub fn resolve_pinned_reciter(
    reciter_id: Option<&str>,
    catalog: Option<&WidgetCatalogDocument>,
    snapshot: Option<&WidgetSnapshotDocument>,
) -> PinnedReciterWidgetState {
    let (id, name, artwork_file) = if let Some(rid) = reciter_id {
        let Some(rec) = catalog.and_then(|c| c.reciters.iter().find(|r| r.id == rid)) else {
            return PinnedReciterWidgetState::Unavailable;
        };
        (
            rec.id.clone(),
            rec.name.clone(),
            Some(rec.artwork_file.clone()),
        )
    } else {
        let Some(def) = snapshot.and_then(|s| s.default_reciter.as_ref()) else {
            return PinnedReciterWidgetState::Unset;
        };
        let file = catalog
            .and_then(|c| c.reciters.iter().find(|r| r.id == def.id))
            .map(|r| r.artwork_file.clone())
            .or_else(|| def.artwork_file.clone());
        (def.id.clone(), def.name.clone(), file)
    };

    let recents: Vec<PinnedReciterRow> = snapshot
        .and_then(|s| s.reciter_recents.get(&id))
        .map(|list| {
            list.iter()
                .filter(|t| (1..=TOTAL_SURAHS).contains(&t.surah_id))
                .take(WIDGET_RECITER_RECENT_LIMIT)
                .map(|t| PinnedReciterRow {
                    surah_id: t.surah_id,
                    rewayat_id: t.rewayat_id.clone(),
                })
                .collect()
        })
        .unwrap_or_default();

    let rows = if recents.is_empty() {
        WIDGET_PINNED_RECITER_POPULAR_SURAH_IDS
            .iter()
            .map(|&surah_id| PinnedReciterRow {
                surah_id,
                rewayat_id: None,
            })
            .collect()
    } else {
        recents
    };

    PinnedReciterWidgetState::Ready {
        id,
        name,
        artwork_file,
        rows,
    }
}

/// Resolves `RecentlyPlayedWidget` shelf with popular-surah fallback (`ContentResolvers.recentShelf`).
pub fn resolve_recently_played_shelf(
    snapshot: Option<&WidgetSnapshotDocument>,
    limit: usize,
) -> RecentlyPlayedWidgetShelf {
    let Some(s) = snapshot else {
        return RecentlyPlayedWidgetShelf {
            tracks: Vec::new(),
            is_suggestion: false,
        };
    };
    let real: Vec<WidgetTrack> = s
        .recent
        .iter()
        .filter(|t| !t.is_user_upload && (1..=TOTAL_SURAHS).contains(&t.surah_id))
        .take(limit)
        .cloned()
        .collect();
    if !real.is_empty() {
        return RecentlyPlayedWidgetShelf {
            tracks: real,
            is_suggestion: false,
        };
    }
    let Some(def) = s.default_reciter.as_ref() else {
        return RecentlyPlayedWidgetShelf {
            tracks: Vec::new(),
            is_suggestion: false,
        };
    };
    let tracks = WIDGET_POPULAR_SURAH_IDS
        .iter()
        .take(limit)
        .map(|&surah_id| WidgetTrack {
            surah_id,
            surah_name: surah_name_or_empty(surah_id),
            reciter_id: def.id.clone(),
            reciter_name: def.name.clone(),
            rewayat_id: None,
            artwork_file: None,
            is_user_upload: false,
        })
        .collect();
    RecentlyPlayedWidgetShelf {
        tracks,
        is_suggestion: true,
    }
}

/// Resolves `LibraryShelfWidget` state (`ContentResolvers.library`).
pub fn resolve_library_shelf(
    source_id: Option<&str>,
    content: Option<&WidgetContentDocument>,
) -> LibraryShelfWidgetState {
    let downloads_link = format!("{APP_URL_SCHEME}://collection/downloads");
    let playlists_link = format!("{APP_URL_SCHEME}://collection/playlists");
    let Some(c) = content else {
        return LibraryShelfWidgetState::NoContent {
            deep_link: downloads_link,
        };
    };
    if let Some(pid) = source_id.and_then(|s| s.strip_prefix("playlist:")) {
        return match c.playlists.iter().find(|p| p.id == pid) {
            Some(pl) => LibraryShelfWidgetState::Playlist {
                playlist: pl.clone(),
                deep_link: playlists_link,
            },
            None => LibraryShelfWidgetState::PlaylistUnavailable {
                deep_link: playlists_link,
            },
        };
    }
    LibraryShelfWidgetState::Downloads {
        items: c.downloads.clone(),
        count: c.download_count,
        deep_link: downloads_link,
    }
}
