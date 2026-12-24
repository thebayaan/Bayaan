//! Pure-Rust helper logic supporting [`crate::engine::BayaanEngine`] without cluttering
//! the UniFFI method surface:
//! - App settings patch validation & clamping
//! - Categorized filesystem storage breakdown (`storage_usage_breakdown`)
//! - 3-way Surah sorting with Juz sections (`list_surahs_sorted`)
//! - Deterministic 12-shelf Home feed builder (NO Khatmah shelf — ADR-001)
//! - Deterministic CarPlay snapshot builder
//! - Pending Widget Tasbeeh JSON decoder
//! - iOS RN v2 AsyncStorage / SQLite discovery bundle builder
//! - Compact & Quran.com v4 Tafseer chapter JSON parser

use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::path::Path;
use std::sync::OnceLock;

use bayaan_audio::UnifiedAudioTransition;
use bayaan_content::downloads::{
    StorageBreakdownPaths, compute_storage_breakdown as content_compute_storage_breakdown,
};
use bayaan_content::widget_car_planner::{
    CarItem, CarSnapshotDocument, CarSnapshotInput, CompleteWidgetBundleSnapshot,
    DEFAULT_TASBEEH_DHIKR_ID, PlannerDhikrCatalogInput, PlannerDownloadInput,
    PlannerLovedTrackInput, PlannerPlaylistItemInput, PlannerReciterInput, PlannerRewayahInput,
    PlannerSystemPlaylistInput, PlannerTrackInput, PlannerUploadInput, PlannerUserPlaylistInput,
    StaticAyahEntry, WidgetAdhkarPlayback, WidgetBundleInput, WidgetThemeMode,
    build_adhkar_session_activity_state, build_car_snapshot as planner_build_car_snapshot,
    build_complete_widget_bundle,
};
use bayaan_content::{
    AVAILABLE_TAFASEER, AdhkarEngine, ReciterCatalog, ReciterCollectionKind, SYSTEM_PLAYLISTS,
    TafseerEditionMeta, TafseerEngine, TafseerVerseInput, direction_for_language,
    situational_surah_for_time, surah_of_the_day,
};
use bayaan_db::{UserDb, UserUpload, UserUploadType};
use bayaan_i18n::{LanguagePreference, resolve_language_preference, supported_languages};
use bayaan_models::{
    AllahNameHighlightColor, BayaanError, LanguageCode, LocalTimeContext, MushafRenderer,
    MushafScript, PlaybackState, PlaybackStatus, ReadingThemeMode, RewayahId, SurahMeta,
    TextDirection, VerseKey, reading_theme_by_id,
};
use bayaan_quran::{all_surahs, surah as quran_surah, surah_juz_sections};
use serde::Deserialize;
use serde_json::Value;

use crate::content_types::{FfiAdhkarSuperCategory, FfiCatalogReciter, FfiSystemPlaylistSpec};
use crate::types::{
    FfiAppSettingsPatch, FfiAppSettingsSnapshot, FfiCarSnapshot, FfiHomeFeed, FfiHomeShelf,
    FfiHomeShelfKind, FfiLocalTimeContext, FfiMushafSessionState, FfiReadingAidsPatch,
    FfiReadingAidsSettings, FfiSituationalSurahPrompt, FfiStorageBreakdown, FfiStoragePaths,
    FfiSurahListSection, FfiSurahSortMode,
};
use crate::user_v2_types::{
    FfiFavoriteReciter, FfiFavoriteSurah, FfiListeningHistoryEntry, FfiUserPlaylist,
};

pub(crate) const APP_SETTINGS_PREF_KEY: &str = "app:settings:v1";
pub(crate) const MUSHAF_SESSION_PREF_KEY: &str = "mushaf:session:v1";
pub(crate) const READING_AIDS_PREF_KEY: &str = "app:reading_aids:v1";
pub(crate) const LEGACY_APPEARANCE_MODE_PREF_KEY: &str = "ui.themeAppearanceMode";
pub(crate) const WIDGET_LAST_READ_OPENING_TEXT_META_KEY: &str = "widget:last_read_opening_text";
pub(crate) const FEATURE_WIDGET_ADHKAR_PREF_KEY: &str = "feature:widget:adhkar";
pub(crate) const FEATURE_WIDGET_BEDTIME_PREF_KEY: &str = "feature:widget:bedtime";
pub(crate) const SEARCH_HISTORY_MAX_ITEMS: usize = 25;

/// Mishary Alafasi: the default reciter until the user picks one (`store/reciterStore.ts`).
const BUILT_IN_DEFAULT_RECITER_ID: &str = "b3bca7d8-b004-4511-b46e-f3527f6b1f67";

// ── Per-Language Reading Aids (`readingAidsByLanguage.{en,ar}`) ──────────────

#[derive(Debug, Clone, Default, serde::Serialize, serde::Deserialize)]
struct SavedReadingAidsEntry {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    show_translation: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    show_transliteration: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    wbw_show_translation: Option<bool>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    wbw_show_transliteration: Option<bool>,
}

pub(crate) fn default_reading_aids_for_lang(
    lang: bayaan_models::LanguageCode,
) -> FfiReadingAidsSettings {
    let show_en_aids = bayaan_i18n::default_show_english_reading_aids(lang);
    FfiReadingAidsSettings {
        show_translation: show_en_aids,
        show_transliteration: false,
        wbw_show_translation: show_en_aids,
        wbw_show_transliteration: false,
    }
}

pub(crate) fn load_reading_aids_for_lang(
    user_db: &UserDb,
    lang: bayaan_models::LanguageCode,
) -> Result<FfiReadingAidsSettings, BayaanError> {
    let mut resolved = default_reading_aids_for_lang(lang);
    let Some(raw) = user_db.get_preference(READING_AIDS_PREF_KEY)? else {
        return Ok(resolved);
    };
    let map: BTreeMap<String, SavedReadingAidsEntry> =
        serde_json::from_str(&raw).unwrap_or_default();
    if let Some(saved) = map.get(lang.as_bcp47()) {
        if let Some(v) = saved.show_translation {
            resolved.show_translation = v;
        }
        if let Some(v) = saved.show_transliteration {
            resolved.show_transliteration = v;
        }
        if let Some(v) = saved.wbw_show_translation {
            resolved.wbw_show_translation = v;
        }
        if let Some(v) = saved.wbw_show_transliteration {
            resolved.wbw_show_transliteration = v;
        }
    }
    Ok(resolved)
}

pub(crate) fn save_reading_aids_patch_for_lang(
    user_db: &UserDb,
    lang: bayaan_models::LanguageCode,
    patch: FfiReadingAidsPatch,
    now_ms: i64,
) -> Result<FfiReadingAidsSettings, BayaanError> {
    let mut map: BTreeMap<String, SavedReadingAidsEntry> = user_db
        .get_preference(READING_AIDS_PREF_KEY)?
        .and_then(|raw| serde_json::from_str(&raw).ok())
        .unwrap_or_default();
    let entry = map.entry(lang.as_bcp47().to_owned()).or_default();
    if let Some(v) = patch.show_translation {
        entry.show_translation = Some(v);
    }
    if let Some(v) = patch.show_transliteration {
        entry.show_transliteration = Some(v);
    }
    if let Some(v) = patch.wbw_show_translation {
        entry.wbw_show_translation = Some(v);
    }
    if let Some(v) = patch.wbw_show_transliteration {
        entry.wbw_show_transliteration = Some(v);
    }
    let encoded = serde_json::to_string(&map).map_err(|e| BayaanError::SerializationError {
        message: format!("failed to serialize reading aids: {e}"),
    })?;
    user_db.set_preference(READING_AIDS_PREF_KEY, &encoded, now_ms)?;
    load_reading_aids_for_lang(user_db, lang)
}

// ── Settings Patch Application ──────────────────────────────────────────────

pub(crate) fn apply_settings_patch(
    mut current: FfiAppSettingsSnapshot,
    patch: FfiAppSettingsPatch,
    now_ms: i64,
) -> Result<FfiAppSettingsSnapshot, BayaanError> {
    if let Some(lang) = patch.language {
        current.language = lang;
    }
    if let Some(theme_id) = patch.reading_theme_id {
        let Some(def) = reading_theme_by_id(&theme_id) else {
            return Err(BayaanError::InvalidArgument {
                message: format!("unknown reading_theme_id '{theme_id}'"),
            });
        };
        if def.mode == ReadingThemeMode::Dark {
            current.dark_reading_theme_id = def.id;
        } else {
            current.reading_theme_id = def.id;
        }
    }
    if let Some(dark_id) = patch.dark_reading_theme_id {
        let Some(def) = reading_theme_by_id(&dark_id) else {
            return Err(BayaanError::InvalidArgument {
                message: format!("unknown dark_reading_theme_id '{dark_id}'"),
            });
        };
        current.dark_reading_theme_id = def.id;
    }
    if let Some(script) = patch.mushaf_script {
        current.mushaf_script = script;
    }
    if let Some(rewayah) = patch.rewayah {
        current.rewayah = rewayah;
    }
    if let Some(v) = patch.tajweed_enabled {
        current.tajweed_enabled = v;
    }
    if let Some(v) = patch.rewayah_highlights_enabled {
        current.rewayah_highlights_enabled = v;
    }
    if patch.set_allah_name_highlight {
        current.allah_name_highlight_color = patch.allah_name_highlight_color;
    }
    if let Some(v) = patch.keep_screen_awake {
        current.keep_screen_awake = v;
    }
    if let Some(scale) = patch.arabic_font_scale {
        if !scale.is_finite() {
            return Err(BayaanError::InvalidArgument {
                message: "arabic_font_scale must be finite".to_owned(),
            });
        }
        current.arabic_font_scale = scale.clamp(0.5, 2.5);
    }
    if let Some(scale) = patch.translation_font_scale {
        if !scale.is_finite() {
            return Err(BayaanError::InvalidArgument {
                message: "translation_font_scale must be finite".to_owned(),
            });
        }
        current.translation_font_scale = scale.clamp(0.5, 2.5);
    }
    if let Some(ids) = patch.active_translation_ids {
        current.active_translation_ids = ids;
    }
    if patch.set_active_tafseer {
        current.active_tafseer_id = patch.active_tafseer_id;
    }
    if patch.set_default_reciter {
        current.default_reciter_id = patch.default_reciter_id;
        current.default_rewayat_id = patch.default_rewayat_id;
    }
    if let Some(speed) = patch.playback_speed {
        if !speed.is_finite() {
            return Err(BayaanError::InvalidArgument {
                message: "playback_speed must be finite".to_owned(),
            });
        }
        current.playback_speed = speed.clamp(0.5, 2.5);
    }
    if let Some(v) = patch.recitation_hide_text {
        current.recitation_hide_text = v;
    }
    if let Some(v) = patch.recitation_check_mistakes {
        current.recitation_check_mistakes = v;
    }
    if let Some(v) = patch.recitation_mistake_haptics {
        current.recitation_mistake_haptics = v;
    }
    if let Some(v) = patch.haptics_enabled {
        current.haptics_enabled = v;
    }
    if let Some(v) = patch.analytics_consent {
        current.analytics_consent = v;
    }
    if let Some(raw_mode) = patch.appearance_mode {
        let mode = raw_mode.trim().to_ascii_lowercase();
        match mode.as_str() {
            "system" | "light" | "dark" => current.appearance_mode = mode,
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "invalid appearance_mode '{raw_mode}' (expected system|light|dark)"
                    ),
                });
            }
        }
    }
    if let Some(raw_design) = patch.page_design {
        let design = raw_design.trim().to_ascii_lowercase();
        match design.as_str() {
            "book" | "fullscreen" => current.page_design = design,
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "invalid page_design '{raw_design}' (expected book|fullscreen)"
                    ),
                });
            }
        }
    }
    if let Some(raw_weight) = patch.arabic_text_weight {
        let weight = raw_weight.trim().to_ascii_lowercase();
        match weight.as_str() {
            "normal" | "medium" | "bold" => current.arabic_text_weight = weight,
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "invalid arabic_text_weight '{raw_weight}' (expected normal|medium|bold)"
                    ),
                });
            }
        }
    }
    if let Some(v) = patch.show_themes {
        current.show_themes = v;
    }
    if let Some(v) = patch.show_wbw {
        current.show_wbw = v;
    }
    if let Some(raw_view) = patch.view_mode {
        let view = raw_view.trim().to_ascii_lowercase();
        match view.as_str() {
            "mushaf" | "list" => current.view_mode = view,
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: format!("invalid view_mode '{raw_view}' (expected mushaf|list)"),
                });
            }
        }
    }
    if let Some(raw_scroll) = patch.scroll_direction {
        let scroll = raw_scroll.trim().to_ascii_lowercase();
        match scroll.as_str() {
            "horizontal" | "vertical" => current.scroll_direction = scroll,
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "invalid scroll_direction '{raw_scroll}' (expected horizontal|vertical)"
                    ),
                });
            }
        }
    }
    if let Some(v) = patch.last_screen_was_mushaf {
        current.last_screen_was_mushaf = v;
    }
    current.updated_at_ms = now_ms;
    Ok(current)
}

// ── Storage Usage Breakdown (`IR-AND-002`) ──────────────────────────────────

pub(crate) fn compute_storage_breakdown(paths: &FfiStoragePaths) -> FfiStorageBreakdown {
    content_compute_storage_breakdown(&StorageBreakdownPaths {
        documents_dir: Path::new(&paths.documents_dir),
        caches_dir: paths.caches_dir.as_deref().map(Path::new),
        sqlite_dir: paths.sqlite_dir.as_deref().map(Path::new),
        bundled_assets_dir: paths.bundled_assets_dir.as_deref().map(Path::new),
    })
    .into()
}

// ── 3-Way Surah Sorting ─────────────────────────────────────────────────────

pub(crate) fn sort_surahs_into_sections(mode: FfiSurahSortMode) -> Vec<FfiSurahListSection> {
    let qmode: bayaan_quran::SurahSortMode = mode.into();
    if qmode.shows_juz_headers() {
        surah_juz_sections(qmode)
            .into_iter()
            .map(|sec| FfiSurahListSection {
                section_title: sec.label_en,
                juz_number: Some(sec.juz),
                surahs: sec
                    .surah_ids
                    .into_iter()
                    .filter_map(|id| quran_surah(id).ok().cloned())
                    .collect(),
            })
            .collect()
    } else {
        let mut surahs: Vec<SurahMeta> = all_surahs().to_vec();
        surahs.sort_by_key(|s| (s.revelation_order, s.id));
        vec![FfiSurahListSection {
            section_title: "Revelation Order".to_owned(),
            juz_number: None,
            surahs,
        }]
    }
}

// ── Deterministic 12-Shelf Home Feed & CarPlay Snapshots ────────────────────

pub(crate) fn extract_home_adhkar_categories(
    time: &LocalTimeContext,
    adhkar: Option<&AdhkarEngine>,
) -> Vec<FfiAdhkarSuperCategory> {
    adhkar
        .map(|eng| {
            let mut ordered: Vec<FfiAdhkarSuperCategory> = Vec::new();
            if let Some(featured) = eng.featured_super_category_for_time(time) {
                ordered.push(featured.clone().into());
            }
            for sc in eng.super_categories() {
                if ordered.iter().all(|existing| existing.id != sc.id) {
                    ordered.push(sc.clone().into());
                }
                if ordered.len() >= 8 {
                    break;
                }
            }
            ordered
        })
        .unwrap_or_default()
}

pub(crate) fn build_home_feed(
    time_ffi: &FfiLocalTimeContext,
    time: &LocalTimeContext,
    user_db: &UserDb,
    reciters: Option<&ReciterCatalog>,
    adhkar_categories: Vec<FfiAdhkarSuperCategory>,
) -> Result<FfiHomeFeed, BayaanError> {
    let sotd = surah_of_the_day(time);
    let situational_surah = situational_surah_for_time(time).map(|p| FfiSituationalSurahPrompt {
        surah: p.surah,
        reason_key: p.reason_key.to_owned(),
    });
    let adhkar_window = AdhkarEngine::active_time_window(time);
    let situational_adhkar_super_id =
        AdhkarEngine::situational_super_category_id(time).map(str::to_owned);

    let recents: Vec<FfiListeningHistoryEntry> = user_db
        .list_listening_history(10)?
        .into_iter()
        .map(Into::into)
        .collect();

    let fav_reciter_ids: HashSet<String> = user_db
        .list_favorite_reciters()?
        .into_iter()
        .map(|f| f.reciter_id)
        .collect();

    let map_collection =
        |kind: ReciterCollectionKind, limit: Option<usize>| -> Vec<FfiCatalogReciter> {
            reciters
                .map(|cat| {
                    cat.collection(kind, limit)
                        .into_iter()
                        .cloned()
                        .map(Into::into)
                        .collect()
                })
                .unwrap_or_default()
        };

    let favorite_reciters: Vec<FfiCatalogReciter> = reciters
        .map(|cat| {
            cat.all()
                .iter()
                .filter(|r| fav_reciter_ids.contains(&r.id))
                .cloned()
                .map(Into::into)
                .collect()
        })
        .unwrap_or_default();

    let featured_reciters: Vec<FfiCatalogReciter> = reciters
        .map(|cat| {
            cat.situational_reciters_for_time(time, 10)
                .into_iter()
                .cloned()
                .map(Into::into)
                .collect()
        })
        .unwrap_or_default();

    let follow_along_reciters: Vec<FfiCatalogReciter> = reciters
        .map(|cat| {
            cat.all()
                .iter()
                .filter(|r| r.rewayat.iter().any(|rw| rw.has_timestamps))
                .take(12)
                .cloned()
                .map(Into::into)
                .collect()
        })
        .unwrap_or_default();

    let playlists: Vec<FfiSystemPlaylistSpec> = SYSTEM_PLAYLISTS.iter().map(Into::into).collect();

    let mut hero_cards = Vec::new();
    if let Some(ref prompt) = situational_surah {
        hero_cards.push(format!(
            "situational:{}:{}",
            prompt.reason_key, prompt.surah
        ));
    }
    hero_cards.push(format!("surah_of_the_day:{sotd}"));
    hero_cards.push(format!(
        "adhkar_window:{}",
        adhkar_window.super_category_id()
    ));

    // Canonical 12 `origin/develop` `branding.js` shelves (strictly NO Khatmah shelf — ADR-001).
    let shelves = vec![
        FfiHomeShelf {
            id: "continue_listening".to_owned(),
            kind: FfiHomeShelfKind::ContinueListening,
            title_key: "home:home.continueListening".to_owned(),
            reciters: Vec::new(),
            playlists: Vec::new(),
            adhkar_categories: Vec::new(),
            listening_history: recents,
        },
        FfiHomeShelf {
            id: "new_to_quran".to_owned(),
            kind: FfiHomeShelfKind::NewToQuran,
            title_key: "home:home.newToQuran".to_owned(),
            reciters: map_collection(ReciterCollectionKind::BeginnerFriendly, Some(10)),
            playlists: Vec::new(),
            adhkar_categories: Vec::new(),
            listening_history: Vec::new(),
        },
        FfiHomeShelf {
            id: "favorites".to_owned(),
            kind: FfiHomeShelfKind::Favorites,
            title_key: "home:home.yourFavorites".to_owned(),
            reciters: favorite_reciters,
            playlists: Vec::new(),
            adhkar_categories: Vec::new(),
            listening_history: Vec::new(),
        },
        FfiHomeShelf {
            id: "featured".to_owned(),
            kind: FfiHomeShelfKind::Featured,
            title_key: "home:home.featuredReciters".to_owned(),
            reciters: featured_reciters,
            playlists: Vec::new(),
            adhkar_categories: Vec::new(),
            listening_history: Vec::new(),
        },
        FfiHomeShelf {
            id: "adhkar".to_owned(),
            kind: FfiHomeShelfKind::Adhkar,
            title_key: "common:terms.adhkar".to_owned(),
            reciters: Vec::new(),
            playlists: Vec::new(),
            adhkar_categories,
            listening_history: Vec::new(),
        },
        FfiHomeShelf {
            id: "follow_along".to_owned(),
            kind: FfiHomeShelfKind::FollowAlong,
            title_key: "home:home.followAlong".to_owned(),
            reciters: follow_along_reciters,
            playlists: Vec::new(),
            adhkar_categories: Vec::new(),
            listening_history: Vec::new(),
        },
        FfiHomeShelf {
            id: "playlists".to_owned(),
            kind: FfiHomeShelfKind::Playlists,
            title_key: "home:home.yourPlaylists".to_owned(),
            reciters: Vec::new(),
            playlists,
            adhkar_categories: Vec::new(),
            listening_history: Vec::new(),
        },
        FfiHomeShelf {
            id: "exclusives".to_owned(),
            kind: FfiHomeShelfKind::Exclusives,
            title_key: "home:home.exclusives".to_owned(),
            reciters: map_collection(ReciterCollectionKind::BayaanOriginals, Some(10)),
            playlists: Vec::new(),
            adhkar_categories: Vec::new(),
            listening_history: Vec::new(),
        },
        FfiHomeShelf {
            id: "tajweed".to_owned(),
            kind: FfiHomeShelfKind::Tajweed,
            title_key: "home:home.bestForTajweed".to_owned(),
            reciters: map_collection(ReciterCollectionKind::Tajweed, Some(10)),
            playlists: Vec::new(),
            adhkar_categories: Vec::new(),
            listening_history: Vec::new(),
        },
        FfiHomeShelf {
            id: "memorization".to_owned(),
            kind: FfiHomeShelfKind::Memorization,
            title_key: "home:home.bestForMemorization".to_owned(),
            reciters: map_collection(ReciterCollectionKind::Memorization, Some(10)),
            playlists: Vec::new(),
            adhkar_categories: Vec::new(),
            listening_history: Vec::new(),
        },
        FfiHomeShelf {
            id: "rewayat".to_owned(),
            kind: FfiHomeShelfKind::Rewayat,
            title_key: "home:home.exploreByRewayah".to_owned(),
            reciters: map_collection(ReciterCollectionKind::DiverseRewayat, Some(10)),
            playlists: Vec::new(),
            adhkar_categories: Vec::new(),
            listening_history: Vec::new(),
        },
        FfiHomeShelf {
            id: "collection".to_owned(),
            kind: FfiHomeShelfKind::Collection,
            title_key: "home:home.fromYourCollection".to_owned(),
            reciters: map_collection(ReciterCollectionKind::Trending, Some(10)),
            playlists: Vec::new(),
            adhkar_categories: Vec::new(),
            listening_history: Vec::new(),
        },
    ];

    Ok(FfiHomeFeed {
        generated_at_ms: time_ffi.now_unix_ms,
        local_ymd: time.date_ymd(),
        surah_of_the_day: sotd,
        situational_surah,
        adhkar_time_window: adhkar_window,
        situational_adhkar_super_id,
        hero_cards,
        shelves,
    })
}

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

/// The default reciter for a picked ID, read from the catalog (RN `resolveDefaultReciter`): the
/// picked reciter when it is listed, else the built-in default, else any Hafs reciter. `None`
/// without a catalog.
pub(crate) fn resolve_default_reciter_id(
    reciters: Option<&ReciterCatalog>,
    picked_id: Option<&str>,
) -> Option<String> {
    let cat = reciters?;
    picked_id
        .and_then(|id| cat.get(id))
        .or_else(|| cat.get(BUILT_IN_DEFAULT_RECITER_ID))
        .or_else(|| {
            cat.all().iter().find(|r| {
                r.rewayat
                    .iter()
                    .any(|rw| rw.mushaf_rewayah == Some(RewayahId::Hafs))
            })
        })
        .or_else(|| cat.all().first())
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
            let reciter_name = entry
                .artist_override
                .clone()
                .or_else(|| reciter_names.get(&entry.reciter_id).cloned())
                .unwrap_or_else(|| entry.reciter_id.clone());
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

fn strip_file_extension(filename: &str) -> &str {
    match filename.rsplit_once('.') {
        Some((stem, extension)) if !extension.is_empty() && !extension.contains('/') => stem,
        _ => filename,
    }
}

/// The car row for an upload, labelled like RN's `uploadTitle` and `uploadSubtitle`.
fn map_upload_for_planner(
    upload: &UserUpload,
    reciter_names: &HashMap<String, String>,
    custom_reciter_names: &HashMap<String, String>,
) -> PlannerUploadInput {
    let filename = strip_file_extension(&upload.original_filename);
    let surah = match upload.upload_type {
        Some(UserUploadType::Surah) => upload.surah_number.and_then(|id| quran_surah(id).ok()),
        Some(UserUploadType::Other) | None => None,
    };
    let title = match (surah, upload.upload_type, upload.title.as_deref()) {
        (Some(surah), _, _) => surah.name.as_str(),
        (None, Some(UserUploadType::Other), Some(title)) if !title.is_empty() => title,
        _ => filename,
    };

    let mut labels: Vec<&str> = Vec::new();
    if let Some(id) = upload.reciter_id.as_deref().filter(|id| !id.is_empty()) {
        labels.extend(reciter_names.get(id).map(String::as_str));
    } else if let Some(id) = upload.custom_reciter_id.as_deref() {
        labels.extend(custom_reciter_names.get(id).map(String::as_str));
    }
    if upload.upload_type.is_none() {
        labels.push("Untagged");
    }
    let subtitle = if labels.is_empty() {
        filename.to_owned()
    } else {
        labels.join(" · ")
    };

    PlannerUploadInput {
        id: upload.id.clone(),
        title: title.to_owned(),
        subtitle,
        surah_id: surah.map(|s| s.id),
        playable: !upload.local_path.trim().is_empty(),
    }
}

/// `"Mar 18, 2025"` in the device's time zone.
fn format_upload_date(timestamp_ms: i64, tz_offset_seconds: i32) -> String {
    const MONTHS: [&str; 12] = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ];
    let date = LocalTimeContext::from_unix_ms_with_offset(timestamp_ms, tz_offset_seconds);
    let month = MONTHS[usize::from(date.month - 1)];
    format!("{month} {}, {}", date.day, date.year)
}

/// Adds the upload date to rows of the Uploads list that would otherwise look the same, so the
/// driver can tell them apart (RN `withDuplicateUploadDates`).
fn date_duplicate_upload_rows(
    items: &mut [CarItem],
    uploads: &[UserUpload],
    tz_offset_seconds: i32,
) {
    let mut row_counts: HashMap<(String, Option<String>), usize> = HashMap::new();
    for item in items.iter() {
        *row_counts
            .entry((item.title.clone(), item.subtitle.clone()))
            .or_default() += 1;
    }
    for item in items {
        let row = (item.title.clone(), item.subtitle.clone());
        if row_counts.get(&row).is_none_or(|&count| count < 2) {
            continue;
        }
        let Some(upload) = item
            .id
            .strip_prefix("upload:")
            .and_then(|id| uploads.iter().find(|u| u.id == id))
        else {
            continue;
        };
        let date = format_upload_date(upload.created_at_ms, tz_offset_seconds);
        item.subtitle = Some(match item.subtitle.take() {
            Some(subtitle) if !subtitle.is_empty() => format!("{subtitle} · {date}"),
            _ => date,
        });
    }
}

pub(crate) fn build_car_snapshot_document(
    time_ffi: &FfiLocalTimeContext,
    time: &LocalTimeContext,
    user_db: &UserDb,
    reciters: Option<&ReciterCatalog>,
    default_reciter_id: Option<String>,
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

    let history = user_db.list_listening_history(50)?;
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

    let system_playlists: Vec<PlannerSystemPlaylistInput> = SYSTEM_PLAYLISTS
        .iter()
        .map(|sp| PlannerSystemPlaylistInput {
            id: sp.id.to_owned(),
            title: sp.title.to_owned(),
            subtitle: sp.subtitle.unwrap_or(sp.description).to_owned(),
            background_color: sp.background_color.to_owned(),
            order: u32::from(sp.order),
            items: sp.surah_ids.iter().map(|&id| (id, None)).collect(),
        })
        .collect();

    let custom_reciter_names: HashMap<String, String> = user_db
        .list_custom_reciters()?
        .into_iter()
        .map(|r| (r.id, r.name))
        .collect();
    let user_uploads = user_db.list_user_uploads()?;
    let uploads: Vec<PlannerUploadInput> = user_uploads
        .iter()
        .map(|u| map_upload_for_planner(u, &reciter_names, &custom_reciter_names))
        .collect();

    let input = CarSnapshotInput {
        now_unix_ms: time_ffi.now_unix_ms,
        reciters: planner_reciters,
        default_reciter_id: resolve_default_reciter_id(reciters, default_reciter_id.as_deref()),
        recent_tracks,
        loved_tracks,
        downloads,
        user_playlists,
        system_playlists,
        uploads_enabled: !uploads.is_empty(),
        uploads,
        surah_artwork_base: None,
    };

    let mut doc = planner_build_car_snapshot(&input, time)?;
    if let Some(list) = doc.lists.get_mut("uploads") {
        date_duplicate_upload_rows(&mut list.items, &user_uploads, time.tz_offset_seconds);
    }
    Ok(doc)
}

pub(crate) fn build_car_snapshot(
    time_ffi: &FfiLocalTimeContext,
    time: &LocalTimeContext,
    user_db: &UserDb,
    reciters: Option<&ReciterCatalog>,
    default_reciter_id: Option<String>,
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
        .list_listening_history(6)?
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
    let system_playlists: Vec<FfiSystemPlaylistSpec> =
        SYSTEM_PLAYLISTS.iter().map(Into::into).collect();
    let featured_reciters: Vec<FfiCatalogReciter> = reciters
        .map(|cat| {
            cat.situational_reciters_for_time(time, 12)
                .into_iter()
                .cloned()
                .map(Into::into)
                .collect()
        })
        .unwrap_or_default();

    let doc = build_car_snapshot_document(time_ffi, time, user_db, reciters, default_reciter_id)?;
    let snapshot_json = serde_json::to_string(&doc).unwrap_or_default();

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
        .map(|cat| {
            [
                ReciterCollectionKind::Featured,
                ReciterCollectionKind::BayaanOriginals,
                ReciterCollectionKind::Trending,
            ]
            .into_iter()
            .flat_map(|kind| cat.collection(kind, None))
            .map(|r| r.id.as_str())
            .collect()
        })
        .unwrap_or_default();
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
        serde_json::from_str(include_str!("../../../ios/BayaanWidgets/ayat.json"))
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

    let history = user_db.list_listening_history(50)?;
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
            let reciter_name = if !t.artist.trim().is_empty() {
                t.artist.clone()
            } else {
                reciter_names
                    .get(&reciter_id)
                    .cloned()
                    .unwrap_or_else(|| reciter_id.clone())
            };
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

pub(crate) fn adhkar_default_tasbeeh_targets(
    adhkar: Option<&AdhkarEngine>,
) -> BTreeMap<String, u32> {
    let mut map = BTreeMap::new();
    map.insert(DEFAULT_TASBEEH_DHIKR_ID.to_owned(), 100);
    if let Some(eng) = adhkar {
        for d in eng.all_adhkar() {
            map.insert(d.id.clone(), u32::from(d.repeat_count.max(1)));
        }
    }
    map
}

// ── Post-Migration Canonical Settings & Session Hydration ───────────────────

fn parse_pref_json(user_db: &UserDb, key: &str) -> Result<Option<Value>, BayaanError> {
    let Some(raw) = user_db.get_preference(key)? else {
        return Ok(None);
    };
    Ok(serde_json::from_str::<Value>(&raw).ok())
}

fn parse_pref_str(user_db: &UserDb, key: &str) -> Result<Option<String>, BayaanError> {
    let Some(raw) = user_db.get_preference(key)? else {
        return Ok(None);
    };
    match serde_json::from_str::<Value>(&raw) {
        Ok(Value::String(s)) => Ok((!s.trim().is_empty()).then_some(s)),
        Ok(
            Value::Null | Value::Bool(_) | Value::Number(_) | Value::Array(_) | Value::Object(_),
        ) => Ok(None),
        Err(_) => {
            let trimmed = raw.trim().trim_matches('"');
            Ok(
                (!trimmed.is_empty() && !trimmed.eq_ignore_ascii_case("null"))
                    .then(|| trimmed.to_owned()),
            )
        }
    }
}

fn parse_pref_bool(user_db: &UserDb, key: &str) -> Result<Option<bool>, BayaanError> {
    Ok(parse_pref_json(user_db, key)?.and_then(|v| v.as_bool()))
}

fn parse_pref_f64(user_db: &UserDb, key: &str) -> Result<Option<f64>, BayaanError> {
    Ok(parse_pref_json(user_db, key)?
        .and_then(|v| v.as_f64())
        .filter(|f| f.is_finite()))
}

fn set_pref_if_absent(
    user_db: &UserDb,
    key: &str,
    value: &str,
    now_ms: i64,
) -> Result<(), BayaanError> {
    if user_db.get_preference(key)?.is_none() {
        user_db.set_preference(key, value, now_ms)?;
    }
    Ok(())
}

fn mushaf_font_points_to_display_level(actual_pt: f64) -> i32 {
    ((((actual_pt - 10.0) / 4.0).round() as i32) + 1).clamp(1, 10)
}

fn mushaf_display_level_to_arabic_scale(level: i32) -> f32 {
    let clamped = level.clamp(1, 10);
    let scale = if clamped <= 5 {
        0.75 + (f64::from(clamped - 1) / 4.0) * 0.25
    } else {
        1.0 + (f64::from(clamped - 5) / 5.0) * 0.80
    };
    scale as f32
}

fn canonical_accent_color_name(raw: &str) -> Option<&'static str> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "blue" | "#2196f3" => Some("Blue"),
        "green" | "#4caf50" | "#2e7d32" => Some("Green"),
        "red" | "#f44336" => Some("Red"),
        "orange" | "#ff9800" => Some("Orange"),
        "purple" | "#673ab7" => Some("Purple"),
        "deepblue" | "deep_blue" | "deep-blue" | "#1565c0" => Some("DeepBlue"),
        "teal" | "#009688" => Some("Teal"),
        "cyan" | "#00bcd4" => Some("Cyan"),
        "indigo" | "#3f51b5" => Some("Indigo"),
        "deeporange" | "deep_orange" | "deep-orange" | "#ff5722" => Some("DeepOrange"),
        "rose" | "#e91e63" => Some("Rose"),
        "amber" | "#ffc107" => Some("Amber"),
        "brown" | "#795548" => Some("Brown"),
        "pink" | "#ff4081" => Some("Pink"),
        "lime" | "#cddc39" => Some("Lime"),
        "deeppurple" | "deep_purple" | "deep-purple" | "#7e57c2" => Some("DeepPurple"),
        "slate" | "#607d8b" => Some("Slate"),
        "steel" | "#455a64" => Some("Steel"),
        _ => None,
    }
}

fn adhkar_default_reading_aids_for_lang(lang: &str) -> (bool, bool) {
    match lang.trim().to_ascii_lowercase().as_str() {
        "ar" => (false, false),
        "ur" | "fa" => (true, false),
        _ => (true, true),
    }
}

fn parse_allah_highlight_color(raw: &str) -> Option<AllahNameHighlightColor> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "gold" | "amber" | "yellow" => Some(AllahNameHighlightColor::Gold),
        "emerald" | "green" | "teal" => Some(AllahNameHighlightColor::Emerald),
        "blue" | "indigo" | "sky" => Some(AllahNameHighlightColor::Blue),
        "rose" | "pink" | "red" | "crimson" | "purple" => Some(AllahNameHighlightColor::Rose),
        _ => None,
    }
}

/// Non-destructively projects migrated RN v2 `user_preferences` into Bayaan 4.0's canonical
/// `app:settings:v1`, `app:reading_aids:v1`, `mushaf:session:v1`, and live native UI preference
/// slots (`adhkar-settings-v1`, `settings.*`, `browseViewMode`, `browseSortOption`,
/// `reciterProfileViewMode`, `reciterProfileSortOption`, `reciterPreferences:<id>`,
/// `home.reciters_view_open_count`, `lastReadSurahId`, `ui.accentColor`,
/// `ui.mushafTranslationFontSize`, `ui.mushafTransliterationFontSize`) ONLY when each destination
/// key does not already exist (guaranteeing post-upgrade user edits are never overwritten).
///
/// Returns `Some(resolved_language)` if a migrated language preference was hydrated.
pub(crate) fn hydrate_canonical_settings_from_migrated_prefs(
    user_db: &UserDb,
    current_locales: &[String],
    now_ms: i64,
) -> Result<Option<LanguageCode>, BayaanError> {
    let mut hydrated_lang: Option<LanguageCode> = None;

    // 1. Hydrate `app:reading_aids:v1` if absent and `mushaf.readingAidsByLanguage` was migrated.
    if user_db.get_preference(READING_AIDS_PREF_KEY)?.is_none()
        && let Some(Value::Object(by_lang)) =
            parse_pref_json(user_db, "mushaf.readingAidsByLanguage")?
    {
        let mut map: BTreeMap<String, SavedReadingAidsEntry> = BTreeMap::new();
        for (lang_key, val) in by_lang {
            let Some(obj) = val.as_object() else {
                continue;
            };
            let entry = SavedReadingAidsEntry {
                show_translation: obj.get("showTranslation").and_then(Value::as_bool),
                show_transliteration: obj.get("showTransliteration").and_then(Value::as_bool),
                wbw_show_translation: obj.get("wbwShowTranslation").and_then(Value::as_bool),
                wbw_show_transliteration: obj
                    .get("wbwShowTransliteration")
                    .and_then(Value::as_bool),
            };
            if entry.show_translation.is_some()
                || entry.show_transliteration.is_some()
                || entry.wbw_show_translation.is_some()
                || entry.wbw_show_transliteration.is_some()
            {
                map.insert(lang_key, entry);
            }
        }
        if !map.is_empty()
            && let Ok(encoded) = serde_json::to_string(&map)
        {
            user_db.set_preference(READING_AIDS_PREF_KEY, &encoded, now_ms)?;
        }
    }

    // 2. Hydrate `app:settings:v1` if absent and at least one migrated preference is present.
    let mut resolved_script = MushafScript::Madani1405;
    let mut resolved_rewayah = RewayahId::Hafs;
    let mut resolved_view_mode = "mushaf".to_owned();

    if let Some(existing_raw) = user_db.get_preference(APP_SETTINGS_PREF_KEY)? {
        if let Ok(existing) = serde_json::from_str::<FfiAppSettingsSnapshot>(&existing_raw) {
            resolved_script = existing.mushaf_script;
            resolved_rewayah = existing.rewayah;
            resolved_view_mode = existing.view_mode;
        }
    } else {
        // Match `origin/develop` default renderer `'dk_v1'` (`MushafScript::Madani1405`) whenever
        // `mushafRenderer` was not explicitly overridden by the user.
        let mut settings = FfiAppSettingsSnapshot {
            mushaf_script: MushafScript::Madani1405,
            ..Default::default()
        };
        let mut any_migrated = false;

        if let Some(raw_lang) = parse_pref_str(user_db, "i18n.language_preference")? {
            let tags: Vec<&str> = current_locales.iter().map(String::as_str).collect();
            let supported = supported_languages();
            let pref = LanguagePreference::parse(&raw_lang);
            let resolved = resolve_language_preference(pref, &tags, &supported);
            settings.language = resolved;
            hydrated_lang = Some(resolved);
            any_migrated = true;
        }

        if let Some(light_id) = parse_pref_str(user_db, "mushaf.lightThemeId")?
            && let Some(def) = reading_theme_by_id(&light_id)
            && def.mode == ReadingThemeMode::Light
        {
            settings.reading_theme_id = def.id;
            any_migrated = true;
        }
        if let Some(dark_id) = parse_pref_str(user_db, "mushaf.darkThemeId")?
            && let Some(def) = reading_theme_by_id(&dark_id)
            && def.mode == ReadingThemeMode::Dark
        {
            settings.dark_reading_theme_id = def.id;
            any_migrated = true;
        }
        if let Some(rew_slug) = parse_pref_str(user_db, "mushaf.rewayah")?
            && let Ok(rew) = RewayahId::parse(&rew_slug)
        {
            settings.rewayah = rew;
            any_migrated = true;
        }
        if let Some(renderer) = parse_pref_str(user_db, "mushaf.mushafRenderer")?
            && let Some(parsed) = MushafRenderer::parse(&renderer)
        {
            settings.mushaf_script = match parsed {
                MushafRenderer::DkV1 => MushafScript::Madani1405,
                MushafRenderer::DkV2 => MushafScript::Madani1421,
                MushafRenderer::DkIndopak => MushafScript::IndoPak,
                MushafRenderer::QcfV2 => MushafScript::QcfV2,
            };
            any_migrated = true;
        }
        if let Some(pt) = parse_pref_f64(user_db, "mushaf.arabicFontSize")?.filter(|&p| p >= 10.0) {
            let level = mushaf_font_points_to_display_level(pt);
            settings.arabic_font_scale = mushaf_display_level_to_arabic_scale(level);
            any_migrated = true;
        }
        if let Some(pt) =
            parse_pref_f64(user_db, "mushaf.translationFontSize")?.filter(|&p| p >= 10.0)
        {
            settings.translation_font_scale = ((pt / 18.0) as f32).clamp(0.5, 2.6);
            any_migrated = true;
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.showTajweed")? {
            settings.tajweed_enabled = v;
            any_migrated = true;
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.showRewayahDiffs")? {
            settings.rewayah_highlights_enabled = v;
            any_migrated = true;
        }
        let show_allah = parse_pref_bool(user_db, "mushaf.showAllahNameHighlight")?;
        if let Some(show) = show_allah {
            any_migrated = true;
            if show {
                let color = parse_pref_str(user_db, "mushaf.allahNameHighlightColor")?
                    .as_deref()
                    .and_then(parse_allah_highlight_color)
                    .unwrap_or(AllahNameHighlightColor::Gold);
                settings.allah_name_highlight_color = Some(color);
            } else {
                settings.allah_name_highlight_color = None;
            }
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.showThemes")? {
            settings.show_themes = v;
            any_migrated = true;
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.showWBW")? {
            settings.show_wbw = v;
            any_migrated = true;
        }
        if let Some(vm) = parse_pref_str(user_db, "mushaf.viewMode")? {
            let norm = vm.trim().to_ascii_lowercase();
            if matches!(norm.as_str(), "mushaf" | "list") {
                settings.view_mode = norm;
                any_migrated = true;
            }
        }
        if let Some(sd) = parse_pref_str(user_db, "mushaf.scrollDirection")? {
            let norm = sd.trim().to_ascii_lowercase();
            if matches!(norm.as_str(), "horizontal" | "vertical") {
                settings.scroll_direction = norm;
                any_migrated = true;
            }
        }
        if let Some(pl) = parse_pref_str(user_db, "mushaf.pageLayout")? {
            let norm = pl.trim().to_ascii_lowercase();
            if matches!(norm.as_str(), "book" | "fullscreen") {
                settings.page_design = norm;
                any_migrated = true;
            }
        }
        if let Some(aw) = parse_pref_str(user_db, "mushaf.arabicTextWeight")? {
            let norm = aw.trim().to_ascii_lowercase();
            if matches!(norm.as_str(), "normal" | "medium" | "bold") {
                settings.arabic_text_weight = norm;
                any_migrated = true;
            }
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.recitationHideText")? {
            settings.recitation_hide_text = v;
            any_migrated = true;
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.recitationCheckMistakes")? {
            settings.recitation_check_mistakes = v;
            any_migrated = true;
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf.recitationMistakeHaptics")? {
            settings.recitation_mistake_haptics = v;
            any_migrated = true;
        }
        if let Some(tr_id) = parse_pref_str(user_db, "mushaf.selectedTranslationId")? {
            settings.active_translation_ids = vec![tr_id];
            any_migrated = true;
        }
        if let Some(raw_taf) = user_db.get_preference("tafseer.selectedTafseerId")? {
            match serde_json::from_str::<Value>(&raw_taf) {
                Ok(Value::Null) => {
                    settings.active_tafseer_id = None;
                    any_migrated = true;
                    set_pref_if_absent(user_db, "settings.activeTafseerCleared", "1", now_ms)?;
                }
                Ok(Value::String(taf_id)) if !taf_id.trim().is_empty() => {
                    settings.active_tafseer_id = Some(taf_id);
                    any_migrated = true;
                }
                Ok(Value::Number(num)) => {
                    settings.active_tafseer_id = Some(num.to_string());
                    any_migrated = true;
                }
                Err(_) => {
                    let trimmed = raw_taf.trim().trim_matches('"');
                    if !trimmed.is_empty() && !trimmed.eq_ignore_ascii_case("null") {
                        settings.active_tafseer_id = Some(trimmed.to_owned());
                        any_migrated = true;
                    }
                }
                _ => {}
            }
        }
        if let Some(theme_val) = parse_pref_json(user_db, "theme-storage")? {
            let state = theme_val.get("state").unwrap_or(&theme_val);
            if let Some(mode) = state
                .get("themeMode")
                .or_else(|| state.get("mode"))
                .and_then(Value::as_str)
            {
                let norm = mode.trim().to_ascii_lowercase();
                if matches!(norm.as_str(), "system" | "light" | "dark") {
                    settings.appearance_mode = norm;
                    any_migrated = true;
                }
            }
        }
        if let Some(rec_val) = parse_pref_json(user_db, "reciter-storage")? {
            let state = rec_val.get("state").unwrap_or(&rec_val);
            if let Some(rid) = state
                .get("defaultReciterId")
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty())
            {
                settings.default_reciter_id = Some(rid.to_owned());
                any_migrated = true;
            }
        }
        if let Some(player_val) = parse_pref_json(user_db, "player-store")? {
            let state = player_val.get("state").unwrap_or(&player_val);
            if let Some(rate) = state
                .get("playback")
                .and_then(|p| p.get("rate"))
                .or_else(|| state.get("settings").and_then(|s| s.get("playbackRate")))
                .and_then(Value::as_f64)
                .filter(|r| r.is_finite() && *r > 0.0)
            {
                settings.playback_speed = (rate as f32).clamp(0.5, 2.5);
                any_migrated = true;
            }
        }
        if let Some(v) = parse_pref_bool(user_db, "mushaf_session.lastScreenWasMushaf")? {
            settings.last_screen_was_mushaf = v;
            any_migrated = true;
        }
        if user_db.get_preference("analytics-consent-store")?.is_some() {
            settings.analytics_consent = user_db.analytics_get_consent()?;
            any_migrated = true;
        }

        resolved_script = settings.mushaf_script;
        resolved_rewayah = settings.rewayah;
        resolved_view_mode = settings.view_mode.clone();

        if any_migrated {
            settings.updated_at_ms = now_ms;
            if let Ok(encoded) = serde_json::to_string(&settings) {
                user_db.set_preference(APP_SETTINGS_PREF_KEY, &encoded, now_ms)?;
            }
        }
    }

    // 3. Hydrate `mushaf:session:v1` if absent and a migrated last-read page exists.
    if user_db.get_preference(MUSHAF_SESSION_PREF_KEY)?.is_none() {
        let session_page = parse_pref_json(user_db, "mushaf_session.lastReadPage")?
            .and_then(|v| v.as_u64().or_else(|| v.as_f64().map(|f| f.round() as u64)))
            .filter(|&p| (1..=604).contains(&p))
            .map(|p| p as u16)
            .or_else(|| {
                user_db
                    .get_reading_progress("default")
                    .ok()
                    .flatten()
                    .map(|rp| rp.last_page)
                    .filter(|&p| (1..=604).contains(&p))
            });
        if let Some(page) = session_page
            && resolved_script.validate_page(page).is_ok()
        {
            let state = FfiMushafSessionState {
                script: resolved_script,
                rewayah: resolved_rewayah,
                page,
                view_mode: resolved_view_mode,
                last_verse_key: None,
                updated_at_ms: now_ms,
            };
            if let Ok(encoded) = serde_json::to_string(&state) {
                user_db.set_preference(MUSHAF_SESSION_PREF_KEY, &encoded, now_ms)?;
            }
        }
    }

    // 4. Project Mushaf list-view font levels into `ui.mushafTranslationFontSize` &
    //    `ui.mushafTransliterationFontSize` (if absent).
    if let Some(pt) = parse_pref_f64(user_db, "mushaf.translationFontSize")?.filter(|&p| p >= 10.0)
    {
        let level = mushaf_font_points_to_display_level(pt);
        set_pref_if_absent(
            user_db,
            "ui.mushafTranslationFontSize",
            &level.to_string(),
            now_ms,
        )?;
    }
    if let Some(pt) =
        parse_pref_f64(user_db, "mushaf.transliterationFontSize")?.filter(|&p| p >= 10.0)
    {
        let level = mushaf_font_points_to_display_level(pt);
        set_pref_if_absent(
            user_db,
            "ui.mushafTransliterationFontSize",
            &level.to_string(),
            now_ms,
        )?;
    }

    // 5. Project `theme-storage.primaryColor` -> `ui.accentColor` (if absent).
    if let Some(theme_val) = parse_pref_json(user_db, "theme-storage")? {
        let state = theme_val.get("state").unwrap_or(&theme_val);
        if let Some(raw_color) = state.get("primaryColor").and_then(Value::as_str)
            && let Some(canonical_name) = canonical_accent_color_name(raw_color)
        {
            set_pref_if_absent(user_db, "ui.accentColor", canonical_name, now_ms)?;
        }
    }

    // 6. Project Fixed Key #4 `adhkar-settings` (Zustand envelope) -> flat `adhkar-settings-v1`
    //    matching `AdhkarLayoutSettingsStore.PersistedPayload` (if absent).
    if user_db.get_preference("adhkar-settings-v1")?.is_none()
        && let Some(adhkar_val) = parse_pref_json(user_db, "adhkar-settings")?
    {
        let state = adhkar_val.get("state").unwrap_or(&adhkar_val);
        if let Some(obj) = state.as_object() {
            let arabic_font = obj
                .get("arabicFontSize")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite() && *v >= 10.0)
                .unwrap_or(26.0);
            let translation_font = obj
                .get("translationFontSize")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite() && *v >= 10.0)
                .unwrap_or(18.0);
            let transliteration_font = obj
                .get("transliterationFontSize")
                .and_then(Value::as_f64)
                .filter(|v| v.is_finite() && *v >= 10.0)
                .unwrap_or(14.0);

            let mut by_lang_out = serde_json::Map::new();
            if let Some(by_lang) = obj.get("readingAidsByLanguage").and_then(Value::as_object) {
                for (lang_key, entry_val) in by_lang {
                    let Some(entry_obj) = entry_val.as_object() else {
                        continue;
                    };
                    let (def_tr, def_tl) = adhkar_default_reading_aids_for_lang(lang_key);
                    let show_tr = entry_obj
                        .get("showTranslation")
                        .and_then(Value::as_bool)
                        .unwrap_or(def_tr);
                    let show_tl = entry_obj
                        .get("showTransliteration")
                        .and_then(Value::as_bool)
                        .unwrap_or(def_tl);
                    by_lang_out.insert(
                        lang_key.clone(),
                        serde_json::json!({
                            "showTranslation": show_tr,
                            "showTransliteration": show_tl,
                        }),
                    );
                }
            } else if obj.contains_key("showTranslation") || obj.contains_key("showTransliteration")
            {
                let show_tr = obj
                    .get("showTranslation")
                    .and_then(Value::as_bool)
                    .unwrap_or(true);
                let show_tl = obj
                    .get("showTransliteration")
                    .and_then(Value::as_bool)
                    .unwrap_or(true);
                by_lang_out.insert(
                    "en".to_owned(),
                    serde_json::json!({
                        "showTranslation": show_tr,
                        "showTransliteration": show_tl,
                    }),
                );
            }

            let mut flat = serde_json::Map::new();
            if !by_lang_out.is_empty() {
                flat.insert(
                    "readingAidsByLanguage".to_owned(),
                    Value::Object(by_lang_out),
                );
            }
            flat.insert("arabicFontSize".to_owned(), serde_json::json!(arabic_font));
            flat.insert(
                "translationFontSize".to_owned(),
                serde_json::json!(translation_font),
            );
            flat.insert(
                "transliterationFontSize".to_owned(),
                serde_json::json!(transliteration_font),
            );
            user_db.set_preference(
                "adhkar-settings-v1",
                &Value::Object(flat).to_string(),
                now_ms,
            )?;
        }
    }

    // 7. Project `settings-storage` (`hooks/useSettings.ts`) -> live BayaanUI preference keys (if absent).
    if let Some(settings_val) = parse_pref_json(user_db, "settings-storage")? {
        let state = settings_val.get("state").unwrap_or(&settings_val);
        if let Some(obj) = state.as_object() {
            if let Some(ask) = obj.get("askEveryTime").and_then(Value::as_bool) {
                set_pref_if_absent(
                    user_db,
                    "settings.askEveryTime",
                    if ask { "1" } else { "0" },
                    now_ms,
                )?;
            }
            if let Some(sel) = obj.get("defaultReciterSelection").and_then(Value::as_str) {
                let trimmed = sel.trim();
                if matches!(trimmed, "browseAll" | "useDefault" | "randomReciter") {
                    set_pref_if_absent(
                        user_db,
                        "settings.defaultReciterSelection",
                        trimmed,
                        now_ms,
                    )?;
                }
            }
            if let Some(mode) = obj.get("browseViewMode").and_then(Value::as_str) {
                let norm = mode.trim().to_ascii_lowercase();
                if matches!(norm.as_str(), "card" | "list") {
                    set_pref_if_absent(user_db, "browseViewMode", &norm, now_ms)?;
                }
            }
            if let Some(sort) = obj.get("browseSortOption").and_then(Value::as_str) {
                let norm = sort.trim().to_ascii_lowercase();
                if matches!(norm.as_str(), "asc" | "desc" | "revelation") {
                    set_pref_if_absent(user_db, "browseSortOption", &norm, now_ms)?;
                }
            }
            if let Some(mode) = obj.get("reciterProfileViewMode").and_then(Value::as_str) {
                let norm = mode.trim().to_ascii_lowercase();
                if matches!(norm.as_str(), "card" | "list") {
                    set_pref_if_absent(user_db, "reciterProfileViewMode", &norm, now_ms)?;
                }
            }
            if let Some(sort) = obj.get("reciterProfileSortOption").and_then(Value::as_str) {
                let norm = sort.trim().to_ascii_lowercase();
                if matches!(norm.as_str(), "asc" | "desc" | "revelation") {
                    set_pref_if_absent(user_db, "reciterProfileSortOption", &norm, now_ms)?;
                }
            }
            if let Some(rec_prefs) = obj.get("reciterPreferences").and_then(Value::as_object) {
                for (reciter_id, rewayat_val) in rec_prefs {
                    let rid = reciter_id.trim();
                    if rid.is_empty() {
                        continue;
                    }
                    if let Some(rewayat_id) = rewayat_val
                        .as_str()
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                    {
                        set_pref_if_absent(
                            user_db,
                            &format!("reciterPreferences:{rid}"),
                            rewayat_id,
                            now_ms,
                        )?;
                    }
                }
            }
            if let Some(open_count) = obj.get("recitersViewOpenCount").and_then(|v| {
                v.as_u64().or_else(|| {
                    v.as_f64()
                        .filter(|f| f.is_finite() && *f >= 0.0)
                        .map(|f| f.round() as u64)
                })
            }) {
                set_pref_if_absent(
                    user_db,
                    "home.reciters_view_open_count",
                    &open_count.to_string(),
                    now_ms,
                )?;
            }
        }
    }

    // 8. Project `mushaf_session.lastReadSurahId` -> `"lastReadSurahId"` (read by `SurahsListView.swift`).
    if user_db.get_preference("lastReadSurahId")?.is_none()
        && let Some(raw_surah) = parse_pref_json(user_db, "mushaf_session.lastReadSurahId")?
        && let Some(surah_id) = raw_surah
            .as_u64()
            .or_else(|| {
                raw_surah
                    .as_f64()
                    .filter(|f| f.is_finite() && *f >= 1.0)
                    .map(|f| f.round() as u64)
            })
            .or_else(|| {
                raw_surah
                    .as_str()
                    .and_then(|s| s.trim().parse::<u64>().ok())
            })
            .filter(|&s| (1..=114).contains(&s))
    {
        user_db.set_preference("lastReadSurahId", &surah_id.to_string(), now_ms)?;
    }

    Ok(hydrated_lang)
}

// ── Tafseer Chapter Parsing & Metadata Resolution ───────────────────────────

#[derive(Deserialize)]
struct CompactTafseerEntry {
    s: u16,
    f: u16,
    t: u16,
    text: String,
}

pub(crate) fn resolve_tafseer_meta(edition_id: &str) -> TafseerEditionMeta {
    if let Some(static_ed) = AVAILABLE_TAFASEER
        .iter()
        .find(|e| e.identifier == edition_id)
    {
        return TafseerEditionMeta {
            identifier: static_ed.identifier.to_owned(),
            name: static_ed.name.to_owned(),
            english_name: static_ed.english_name.to_owned(),
            author_name: Some(static_ed.author_name.to_owned()),
            language: static_ed.language.to_owned(),
            direction: direction_for_language(static_ed.language),
        };
    }

    TafseerEditionMeta {
        identifier: edition_id.to_owned(),
        name: edition_id.to_owned(),
        english_name: edition_id.to_owned(),
        author_name: None,
        language: "English".to_owned(),
        direction: TextDirection::Ltr,
    }
}

pub(crate) fn parse_tafseer_chapter_or_compact(
    json: &str,
) -> Result<Vec<TafseerVerseInput>, BayaanError> {
    if let Ok(verses) = TafseerEngine::parse_quran_com_chapter_json(json) {
        return Ok(verses);
    }

    let compact: Vec<CompactTafseerEntry> =
        serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
            message: format!("failed to parse tafseer chapter JSON: {e}"),
        })?;
    let mut verses = Vec::new();
    for entry in compact {
        let group_key = format!("{}:{}", entry.s, entry.f);
        for ayah in entry.f..=entry.t {
            if let Ok(vk) = VerseKey::new(entry.s, ayah) {
                verses.push(TafseerVerseInput {
                    verse_key: vk,
                    text_html: entry.text.clone(),
                    group_verse_key: Some(group_key.clone()),
                    from_ayah: Some(entry.f),
                    to_ayah: Some(entry.t),
                });
            }
        }
    }
    Ok(verses)
}

pub(crate) fn parse_tafseer_chapter_pages_or_compact(
    pages_json: &[String],
) -> Result<Vec<TafseerVerseInput>, BayaanError> {
    if pages_json.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "tafseer chapter pages_json must be non-empty".to_owned(),
        });
    }
    let refs: Vec<&str> = pages_json.iter().map(String::as_str).collect();
    if let Ok(verses) = TafseerEngine::parse_quran_com_chapter_pages_json(&refs) {
        return Ok(verses);
    }
    if pages_json.len() == 1 {
        return parse_tafseer_chapter_or_compact(&pages_json[0]);
    }
    Err(BayaanError::SerializationError {
        message: "failed to parse paginated tafseer chapter JSON".to_owned(),
    })
}
