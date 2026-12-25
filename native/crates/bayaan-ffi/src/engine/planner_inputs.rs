//! Gathers user data and catalogs for the car and widget planners.

use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::sync::OnceLock;

use bayaan_audio::UnifiedAudioTransition;
use bayaan_content::widget_car_planner::{
    CarSnapshotDocument, CarSnapshotInput, CompleteWidgetBundleSnapshot, DEFAULT_TASBEEH_DHIKR_ID,
    PlannerDhikrCatalogInput, PlannerDownloadInput, PlannerLovedTrackInput,
    PlannerPlaylistItemInput, PlannerReciterInput, PlannerRewayahInput, PlannerSurahPlayCount,
    PlannerSystemPlaylistInput, PlannerTrackInput, PlannerUploadInput, PlannerUserPlaylistInput,
    StaticAyahEntry, WidgetAdhkarPlayback, WidgetBundleInput, WidgetThemeMode,
    build_adhkar_session_activity_state, build_car_snapshot as planner_build_car_snapshot,
    build_complete_widget_bundle,
};
use bayaan_content::{
    AdhkarEngine, ReciterCatalog, SYSTEM_PLAYLISTS, situational_surah_for_time, surah_of_the_day,
    system_playlist_arabic_meta,
};
use bayaan_db::UserDb;
use bayaan_models::{BayaanError, LanguageCode, LocalTimeContext, PlaybackState, PlaybackStatus};
use bayaan_quran::surah as quran_surah;

use crate::content_types::{FfiCatalogReciter, FfiSystemPlaylistSpec};
use crate::types::{FfiCarSnapshot, FfiLocalTimeContext, FfiSituationalSurahPrompt};
use crate::user_v2_types::{
    FfiFavoriteReciter, FfiFavoriteSurah, FfiListeningHistoryEntry, FfiUserPlaylist,
};

pub(crate) const WIDGET_LAST_READ_OPENING_TEXT_META_KEY: &str = "widget:last_read_opening_text";

pub(crate) const FEATURE_WIDGET_ADHKAR_PREF_KEY: &str = "feature:widget:adhkar";

pub(crate) const FEATURE_WIDGET_BEDTIME_PREF_KEY: &str = "feature:widget:bedtime";

/// How far back "On repeat" looks, today included (`CarSnapshotService.ts`).
const ON_REPEAT_WINDOW_DAYS: u32 = 30;

fn map_catalog_reciters_for_planner(
    reciters: Option<&ReciterCatalog>,
    fav_reciter_ids: &HashSet<String>,
) -> Vec<PlannerReciterInput> {
    let Some(cat) = reciters else {
        return Vec::new();
    };
    cat.all()
        .iter()
        .map(|r| PlannerReciterInput {
            id: r.id.clone(),
            name: r.name.clone(),
            image_url: r.image_url.clone(),
            is_favorite: fav_reciter_ids.contains(&r.id),
            // Only the widgets have a spotlight: `extract_planner_reciters` picks the candidates.
            is_spotlight_candidate: false,
            rewayat: r
                .rewayat
                .iter()
                .map(|rw| PlannerRewayahInput {
                    id: rw.id.clone(),
                    name: rw.display_name.clone(),
                    style: rw.raw_style.clone(),
                    surah_ids: rw.surah_list.clone(),
                })
                .collect(),
        })
        .collect()
}

/// The ID of the default reciter for a picked one (`ReciterCatalog::resolve_default_reciter`).
/// `None` without a catalog.
pub(crate) fn resolve_default_reciter_id(
    reciters: Option<&ReciterCatalog>,
    picked_id: Option<&str>,
) -> Option<String> {
    reciters?
        .resolve_default_reciter(picked_id)
        .map(|r| r.id.clone())
}

fn map_history_tracks_for_planner(
    history: &[bayaan_db::ListeningHistoryEntry],
    reciter_names: &HashMap<String, String>,
) -> Vec<PlannerTrackInput> {
    history
        .iter()
        .map(|entry| {
            let surah_id = entry.surah_number.unwrap_or(0);
            let surah_name = entry
                .title_override
                .clone()
                .or_else(|| quran_surah(surah_id).ok().map(|s| s.name.clone()));
            // A reciter who has left the catalogue keeps the name saved with the recent, as in RN.
            // An id is no name: without either, there is none.
            let saved = entry
                .artist_override
                .clone()
                .filter(|name| !name.trim().is_empty());
            let listed = reciter_names.get(&entry.reciter_id).cloned();
            let reciter_name = if entry.is_user_upload {
                saved.or(listed)
            } else {
                listed.or(saved)
            }
            .unwrap_or_default();
            let duration_sec = (entry.duration_ms as f64) / 1_000.0;
            let progress = if entry.duration_ms > 0 {
                ((entry.position_ms as f64) / (entry.duration_ms as f64)).clamp(0.0, 1.0)
            } else {
                0.0
            };
            PlannerTrackInput {
                surah_id,
                surah_name,
                reciter_id: entry.reciter_id.clone(),
                reciter_name,
                rewayat_id: entry.rewayat_id.clone(),
                is_user_upload: entry.is_user_upload,
                user_recitation_id: entry.user_recitation_id.clone(),
                progress,
                duration_sec,
                timestamp_ms: entry.updated_at_ms,
            }
        })
        .collect()
}

fn map_downloads_for_planner(
    downloads: &[bayaan_db::DownloadedSurah],
) -> Vec<PlannerDownloadInput> {
    downloads
        .iter()
        .map(|d| PlannerDownloadInput {
            reciter_id: d.reciter_id.clone(),
            rewayat_id: d.rewayat_id.clone(),
            surah_id: d.surah_number,
            completed: true,
            download_date_ms: d.downloaded_at_ms,
        })
        .collect()
}

fn map_user_playlists_for_planner(
    user_db: &UserDb,
    playlists: &[bayaan_db::UserPlaylist],
) -> Result<Vec<PlannerUserPlaylistInput>, BayaanError> {
    let mut out = Vec::with_capacity(playlists.len());
    for pl in playlists {
        let tracks = user_db.list_playlist_tracks(&pl.id)?;
        out.push(PlannerUserPlaylistInput {
            id: pl.id.clone(),
            name: pl.name.clone(),
            color: pl.color.clone(),
            updated_at_ms: pl.updated_at_ms,
            items: tracks
                .into_iter()
                .map(|t| PlannerPlaylistItemInput {
                    id: t.id,
                    surah_id: t.surah_number,
                    reciter_id: t.reciter_id,
                    rewayat_id: t.rewayat_id,
                    order_index: i64::from(t.order_index),
                    user_recitation_id: t.user_recitation_id,
                })
                .collect(),
        });
    }
    Ok(out)
}

pub(crate) fn build_car_snapshot_document(
    time_ffi: &FfiLocalTimeContext,
    time: &LocalTimeContext,
    user_db: &UserDb,
    reciters: Option<&ReciterCatalog>,
    default_reciter_id: Option<String>,
    language: LanguageCode,
) -> Result<CarSnapshotDocument, BayaanError> {
    let fav_reciter_ids: HashSet<String> = user_db
        .list_favorite_reciters()?
        .into_iter()
        .map(|f| f.reciter_id)
        .collect();
    let planner_reciters = map_catalog_reciters_for_planner(reciters, &fav_reciter_ids);
    let reciter_names: HashMap<String, String> = planner_reciters
        .iter()
        .map(|r| (r.id.clone(), r.name.clone()))
        .collect();

    // Raw rows, not cards: the planner makes one card per reciter and per upload. One reciter can
    // fill many rows in a sitting. The car players read as many rows to find a card again.
    let history = user_db.list_listening_history(500)?;
    let recent_tracks = map_history_tracks_for_planner(&history, &reciter_names);
    let downloads = map_downloads_for_planner(&user_db.list_downloaded_surahs()?);
    let playlists = user_db.list_playlists()?;
    let user_playlists = map_user_playlists_for_planner(user_db, &playlists)?;

    let loved_tracks: Vec<PlannerLovedTrackInput> = user_db
        .list_favorite_surahs()?
        .into_iter()
        .filter_map(|fav| {
            let reciter_id = fav.reciter_id?;
            Some(PlannerLovedTrackInput {
                reciter_id,
                rewayat_id: fav.rewayat_id.unwrap_or_default(),
                surah_id: fav.surah_number,
                timestamp_ms: fav.created_at_ms,
                is_user_upload: fav.user_recitation_id.is_some(),
            })
        })
        .collect();

    // RN names the curated playlists in the app language (`data/systemPlaylists.ts`), which has
    // English and Arabic strings, and shows only their subtitle, never the description.
    let system_playlists: Vec<PlannerSystemPlaylistInput> = SYSTEM_PLAYLISTS
        .iter()
        .map(|sp| {
            let arabic =
                system_playlist_arabic_meta(sp.id).filter(|_| language == LanguageCode::Ar);
            PlannerSystemPlaylistInput {
                id: sp.id.to_owned(),
                title: arabic.map_or(sp.title, |ar| ar.title_ar).to_owned(),
                subtitle: arabic
                    .map_or(sp.subtitle, |ar| ar.subtitle_ar)
                    .unwrap_or_default()
                    .to_owned(),
                background_color: sp.background_color.to_owned(),
                order: u32::from(sp.order),
                items: sp.surah_ids.iter().map(|&id| (id, None)).collect(),
            }
        })
        .collect();

    let custom_reciter_names: HashMap<String, String> = user_db
        .list_custom_reciters()?
        .into_iter()
        .map(|c| (c.id, c.name))
        .collect();
    let uploads: Vec<PlannerUploadInput> = user_db
        .list_user_uploads()?
        .into_iter()
        .map(|u| PlannerUploadInput {
            custom_reciter_name: u
                .custom_reciter_id
                .and_then(|id| custom_reciter_names.get(&id).cloned()),
            id: u.id,
            original_filename: u.original_filename,
            title: u.title,
            upload_type: u.upload_type,
            surah_id: u.surah_number,
            reciter_id: u.reciter_id,
            created_at_ms: u.created_at_ms,
            playable: !u.local_path.trim().is_empty(),
        })
        .collect();

    let play_counts: Vec<PlannerSurahPlayCount> = user_db
        .surah_play_days(&time.date_ymd(), ON_REPEAT_WINDOW_DAYS)?
        .into_iter()
        .map(|s| PlannerSurahPlayCount {
            surah_id: s.surah_number,
            days: s.days,
            last_played_ms: s.last_day_ms,
        })
        .collect();

    let input = CarSnapshotInput {
        now_unix_ms: time_ffi.now_unix_ms,
        reciters: planner_reciters,
        default_reciter_id: resolve_default_reciter_id(reciters, default_reciter_id.as_deref()),
        recent_tracks,
        play_counts,
        loved_tracks,
        downloads,
        user_playlists,
        system_playlists,
        uploads_enabled: !uploads.is_empty(),
        uploads,
        surah_artwork_base: None,
    };

    planner_build_car_snapshot(&input, time)
}

pub(crate) fn build_car_snapshot(
    time_ffi: &FfiLocalTimeContext,
    time: &LocalTimeContext,
    user_db: &UserDb,
    reciters: Option<&ReciterCatalog>,
    default_reciter_id: Option<String>,
    language: LanguageCode,
) -> Result<FfiCarSnapshot, BayaanError> {
    let sotd = surah_of_the_day(time);
    let situational_surah = situational_surah_for_time(time).map(|p| FfiSituationalSurahPrompt {
        surah: p.surah,
        reason_key: p.reason_key.to_owned(),
    });
    let adhkar_window = AdhkarEngine::active_time_window(time);
    let situational_adhkar_super_id =
        AdhkarEngine::situational_super_category_id(time).map(str::to_owned);

    let recents: Vec<FfiListeningHistoryEntry> = user_db
        .list_recent_listening_cards(6)?
        .into_iter()
        .map(Into::into)
        .collect();
    let favorite_reciters: Vec<FfiFavoriteReciter> = user_db
        .list_favorite_reciters()?
        .into_iter()
        .map(Into::into)
        .collect();
    let favorite_surahs: Vec<FfiFavoriteSurah> = user_db
        .list_favorite_surahs()?
        .into_iter()
        .map(Into::into)
        .collect();
    let user_playlists: Vec<FfiUserPlaylist> = user_db
        .list_playlists()?
        .into_iter()
        .map(Into::into)
        .collect();
    let featured_reciters: Vec<FfiCatalogReciter> = reciters
        .map(|cat| {
            cat.situational_reciters_for_time(time, 12)
                .into_iter()
                .cloned()
                .map(Into::into)
                .collect()
        })
        .unwrap_or_default();

    let doc = build_car_snapshot_document(
        time_ffi,
        time,
        user_db,
        reciters,
        default_reciter_id,
        language,
    )?;
    let snapshot_json = serde_json::to_string(&doc).unwrap_or_default();

    // The players queue these ids and start at a row's index, and the rows leave out surahs that the
    // top reciter's rewayah lacks. An empty surah list means the rewayah has all of them.
    let top_surah_list: &[u16] = reciters
        .and_then(|cat| cat.get(doc.top_reciter_id.as_deref()?))
        .and_then(|r| {
            let id = doc.top_rewayat_id.as_deref()?;
            r.rewayat.iter().find(|rw| rw.id == id)
        })
        .map_or(&[], |rw| rw.surah_list.as_slice());
    let system_playlists: Vec<FfiSystemPlaylistSpec> = SYSTEM_PLAYLISTS
        .iter()
        .map(|sp| {
            let mut spec = FfiSystemPlaylistSpec::from(sp);
            spec.surah_ids
                .retain(|id| top_surah_list.is_empty() || top_surah_list.contains(id));
            spec
        })
        .collect();

    Ok(FfiCarSnapshot {
        generated_at_ms: time_ffi.now_unix_ms,
        local_ymd: time.date_ymd(),
        tabs: doc.tabs.into_iter().map(Into::into).collect(),
        search_tab_enabled: true,
        surah_of_the_day: sotd,
        situational_surah,
        adhkar_time_window: adhkar_window,
        situational_adhkar_super_id,
        recents,
        favorite_reciters,
        favorite_surahs,
        user_playlists,
        system_playlists,
        featured_reciters,
        surahs_count: bayaan_models::TOTAL_SURAHS,
        surah_artwork_base: doc.surah_artwork_base,
        top_reciter_id: doc.top_reciter_id,
        top_rewayat_id: doc.top_rewayat_id,
        home_sections: doc.home.sections.into_iter().map(Into::into).collect(),
        library_items: doc.library.into_iter().map(Into::into).collect(),
        lists: doc.lists.into_values().map(Into::into).collect(),
        reciters: doc.reciters.into_iter().map(Into::into).collect(),
        total_reciters_before_cap: doc.total_reciters_before_cap.min(u32::MAX as usize) as u32,
        surahs: doc.surahs.into_iter().map(Into::into).collect(),
        juz_groups: doc.juz.into_iter().map(Into::into).collect(),
        juz_30_groups: doc.juz_30.into_iter().map(Into::into).collect(),
        downloaded_keys: doc.downloaded_keys,
        search_recents: doc.search_recents.into_iter().map(Into::into).collect(),
        voice_search: Some(doc.voice_search.into()),
        snapshot_json,
    })
}

/// Catalog reciters for the widgets. The planner lists spotlight candidates in the order it gets
/// them, so they come first, in the order of RN's `spotlightReciters`. When the catalog has none of
/// them, every reciter is a candidate.
pub(crate) fn extract_planner_reciters(
    reciters: Option<&ReciterCatalog>,
    fav_reciter_ids: &HashSet<String>,
) -> Vec<PlannerReciterInput> {
    let mut planner_reciters = map_catalog_reciters_for_planner(reciters, fav_reciter_ids);
    let spotlight_ids: Vec<&str> = reciters
        .map(|cat| cat.spotlight_reciters())
        .unwrap_or_default()
        .into_iter()
        .map(|r| r.id.as_str())
        .collect();
    for r in &mut planner_reciters {
        r.is_spotlight_candidate =
            spotlight_ids.is_empty() || spotlight_ids.contains(&r.id.as_str());
    }
    planner_reciters.sort_by_key(|r| {
        spotlight_ids
            .iter()
            .position(|id| *id == r.id)
            .unwrap_or(spotlight_ids.len())
    });
    planner_reciters
}

pub(crate) fn extract_catalog_adhkar(
    adhkar: Option<&AdhkarEngine>,
) -> Vec<PlannerDhikrCatalogInput> {
    let mut catalog_adhkar: Vec<PlannerDhikrCatalogInput> = adhkar
        .map(|eng| {
            eng.all_adhkar()
                .iter()
                .map(|d| PlannerDhikrCatalogInput {
                    id: d.id.clone(),
                    arabic: d.arabic.clone(),
                    translation: (!d.translation.trim().is_empty()).then(|| d.translation.clone()),
                    repeat_count: u32::from(d.repeat_count.max(1)),
                })
                .collect()
        })
        .unwrap_or_default();
    if catalog_adhkar.is_empty() {
        catalog_adhkar.push(PlannerDhikrCatalogInput {
            id: DEFAULT_TASBEEH_DHIKR_ID.to_owned(),
            arabic: "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ".to_owned(),
            translation: Some("Glory be to Allah and praise Him.".to_owned()),
            repeat_count: 100,
        });
    }
    catalog_adhkar
}

/// Extra context resolved sequentially by [`crate::engine::BayaanEngine`] before calling
/// [`build_widget_bundle_snapshot`].
pub(crate) struct WidgetSnapshotResolvedContext {
    pub theme: WidgetThemeMode,
    pub last_read_page: Option<u16>,
    pub last_read_surah_id: Option<u16>,
    pub last_read_opening_text: String,
    pub cached_surah_artwork_ids: BTreeSet<u16>,
    pub cached_reciter_artwork_ids: BTreeSet<String>,
    pub configured_play_surah_control_id: Option<u16>,
    pub adhkar_feature_enabled: bool,
    pub bedtime_feature_enabled: bool,
}

/// The upload a queue track plays. Its track ID is `upload-<id>`, or `upload:<id>` from some
/// Android screens, also when it is tagged with a surah.
fn upload_id_of_track(track_id: &str) -> Option<&str> {
    track_id
        .strip_prefix("upload-")
        .or_else(|| track_id.strip_prefix("upload:"))
}

/// The 390 verses the Ayah of the Day rotates through, the same file the iOS widgets bundle.
fn ayat_of_the_day() -> &'static [StaticAyahEntry] {
    static AYAT: OnceLock<Vec<StaticAyahEntry>> = OnceLock::new();
    AYAT.get_or_init(|| {
        serde_json::from_str(include_str!("../../../../ios/BayaanWidgets/ayat.json"))
            .unwrap_or_default()
    })
}

/// Builds the widget bundle. `main_queue` and `main_playback` are the Main player's, whichever
/// channel is active: like RN's player store, they are all that "now playing" and "up next" show.
#[allow(clippy::too_many_arguments)]
pub(crate) fn build_widget_bundle_snapshot(
    time_ffi: &FfiLocalTimeContext,
    time: &LocalTimeContext,
    user_db: &UserDb,
    planner_reciters: Vec<PlannerReciterInput>,
    catalog_adhkar: Vec<PlannerDhikrCatalogInput>,
    audio_snapshot: &UnifiedAudioTransition,
    main_queue: &[bayaan_models::AudioTrack],
    main_playback: &PlaybackState,
    default_reciter_id: Option<String>,
    resolved: WidgetSnapshotResolvedContext,
) -> Result<CompleteWidgetBundleSnapshot, BayaanError> {
    let reciter_names: HashMap<String, String> = planner_reciters
        .iter()
        .map(|r| (r.id.clone(), r.name.clone()))
        .collect();

    let history = user_db.list_recent_listening_cards(50)?;
    let recent_tracks = map_history_tracks_for_planner(&history, &reciter_names);
    let downloads = map_downloads_for_planner(&user_db.list_downloaded_surahs()?);
    let playlists = user_db.list_playlists()?;
    let planner_playlists = map_user_playlists_for_planner(user_db, &playlists)?;

    let queue_tracks: Vec<PlannerTrackInput> = main_queue
        .iter()
        .map(|t| {
            let surah_id = t.surah.unwrap_or(0);
            let upload_id = upload_id_of_track(&t.id);
            let reciter_id = t.reciter_id.clone().unwrap_or_default();
            // The queue keeps the names of the language it was built in; the widgets use the
            // catalogue's, as for the recents.
            let saved = Some(t.artist.clone()).filter(|name| !name.trim().is_empty());
            let listed = reciter_names.get(&reciter_id).cloned();
            let reciter_name = if upload_id.is_some() {
                saved.or(listed)
            } else {
                listed.or(saved)
            }
            .unwrap_or_default();
            PlannerTrackInput {
                surah_id,
                surah_name: Some(t.title.clone()),
                reciter_id,
                reciter_name,
                rewayat_id: t.rewayah_id.clone(),
                is_user_upload: upload_id.is_some() || surah_id == 0,
                user_recitation_id: upload_id.map(str::to_owned),
                progress: 0.0,
                duration_sec: (t.duration_ms.unwrap_or(0) as f64) / 1_000.0,
                timestamp_ms: time_ffi.now_unix_ms,
            }
        })
        .collect();
    let sleep_timer_ends_at_ms = audio_snapshot
        .sleep_timer
        .and_then(|st| st.remaining_ms)
        .map(|rem| {
            time_ffi
                .now_unix_ms
                .saturating_add(i64::try_from(rem).unwrap_or(i64::MAX))
        });

    let adhkar_is_playing = audio_snapshot.active_channel == bayaan_audio::AudioChannel::Adhkar
        && audio_snapshot.playback_state.status == PlaybackStatus::Playing;
    let adhkar_playback = audio_snapshot.adhkar_session.as_ref().map(|sess| {
        let dhikr_id = sess
            .current_track()
            .map(|t| t.id.strip_prefix("adhkar:").unwrap_or(&t.id).to_owned())
            .unwrap_or_else(|| sess.current_index.to_string());
        WidgetAdhkarPlayback {
            super_id: sess.category_id.clone(),
            dhikr_id,
            is_playing: adhkar_is_playing,
        }
    });
    let adhkar_live_activity = audio_snapshot.adhkar_session.as_ref().map(|sess| {
        // The readers title every track with the list name and put the dhikr in the subtitle. The
        // Android widget command does the opposite.
        let preview = match sess.current_track() {
            Some(t) if t.title == sess.category_title && !t.subtitle.trim().is_empty() => {
                &t.subtitle
            }
            Some(t) => &t.title,
            None => &sess.category_title,
        };
        build_adhkar_session_activity_state(
            &sess.category_title,
            preview,
            (sess.current_index.saturating_add(1)).min(u32::MAX as usize) as u32,
            sess.total_items.min(u32::MAX as usize) as u32,
            adhkar_is_playing,
        )
    });

    let today_ymd = time.date_ymd();
    let tasbeeh_entries = user_db.list_tasbih_for_date(&today_ymd)?;
    let mut tasbeeh_counts: BTreeMap<String, u32> = BTreeMap::new();
    for entry in tasbeeh_entries {
        tasbeeh_counts.insert(entry.dhikr_key, entry.count);
    }

    let input = WidgetBundleInput {
        now_unix_ms: time_ffi.now_unix_ms,
        theme: resolved.theme,
        queue_tracks,
        current_index: main_playback.queue_index as usize,
        is_playing: main_playback.status == PlaybackStatus::Playing,
        position_sec: (main_playback.position_ms as f64) / 1_000.0,
        duration_sec: (main_playback.duration_ms as f64) / 1_000.0,
        rate: f64::from(main_playback.playback_rate),
        active_ayah: None,
        recent_tracks,
        default_reciter_id,
        reciters: planner_reciters,
        last_read_page: resolved.last_read_page,
        last_read_surah_id: resolved.last_read_surah_id,
        last_read_opening_text: resolved.last_read_opening_text,
        tasbeeh_counts,
        tasbeeh_counts_day: Some(today_ymd),
        catalog_adhkar,
        adhkar_playback,
        adhkar_live_activity,
        downloads,
        playlists: planner_playlists,
        sleep_timer_ends_at_ms,
        ayat_of_the_day_pool: ayat_of_the_day().to_vec(),
        cached_surah_artwork_ids: resolved.cached_surah_artwork_ids,
        cached_reciter_artwork_ids: resolved.cached_reciter_artwork_ids,
        configured_play_surah_control_id: resolved.configured_play_surah_control_id,
        adhkar_feature_enabled: resolved.adhkar_feature_enabled,
        bedtime_feature_enabled: resolved.bedtime_feature_enabled,
    };

    build_complete_widget_bundle(&input, time)
}
