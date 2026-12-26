//! Builds the home feed and the surah sections.

use std::collections::{BTreeMap, HashSet};
use std::path::Path;

use bayaan_content::downloads::{
    StorageBreakdownPaths, compute_storage_breakdown as content_compute_storage_breakdown,
};
use bayaan_content::widget_car_planner::DEFAULT_TASBEEH_DHIKR_ID;
use bayaan_content::{
    AdhkarEngine, CatalogReciter, ReciterCatalog, ReciterCollectionKind, SYSTEM_PLAYLISTS,
    canonical_reciter_id, situational_surah_for_time, surah_of_the_day,
};
use bayaan_db::UserDb;
use bayaan_models::{BayaanError, LocalTimeContext, SurahMeta};
use bayaan_quran::{all_surahs, surah as quran_surah, surah_juz_sections};

use crate::content_types::{FfiAdhkarSuperCategory, FfiCatalogReciter, FfiSystemPlaylistSpec};
use crate::types::{
    FfiHomeFeed, FfiHomeShelf, FfiHomeShelfKind, FfiLocalTimeContext, FfiSituationalSurahPrompt,
    FfiStorageBreakdown, FfiStoragePaths, FfiSurahListSection, FfiSurahSortMode,
};
use crate::user_v2_types::FfiListeningHistoryEntry;

pub(crate) const SEARCH_HISTORY_MAX_ITEMS: usize = 25;

pub(crate) fn compute_storage_breakdown(paths: &FfiStoragePaths) -> FfiStorageBreakdown {
    content_compute_storage_breakdown(&StorageBreakdownPaths {
        documents_dir: Path::new(&paths.documents_dir),
        caches_dir: paths.caches_dir.as_deref().map(Path::new),
        sqlite_dir: paths.sqlite_dir.as_deref().map(Path::new),
        bundled_assets_dir: paths.bundled_assets_dir.as_deref().map(Path::new),
    })
    .into()
}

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
    shipped_reciters: Option<&ReciterCatalog>,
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
        .list_recent_listening_cards(10)?
        .into_iter()
        .map(Into::into)
        .collect();

    // In the order they were added.
    let mut seen = HashSet::new();
    let fav_reciter_ids: Vec<String> = user_db
        .list_favorite_reciters()?
        .into_iter()
        .map(|f| canonical_reciter_id(&f.reciter_id).to_owned())
        .filter(|id| seen.insert(id.clone()))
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

    // A favourite who has left the catalogue stays, after the listed ones and with nothing to play,
    // as RN shows the copy it saved (`useFavoriteReciters.ts`).
    let favorite_reciters: Vec<FfiCatalogReciter> = reciters
        .map(|cat| {
            let listed = cat
                .all()
                .iter()
                .filter(|r| fav_reciter_ids.contains(&r.id))
                .cloned();
            let departed = fav_reciter_ids
                .iter()
                .filter(|id| cat.get(id).is_none())
                .map(|id| {
                    CatalogReciter::departed(id, shipped_reciters.and_then(|list| list.get(id)))
                });
            listed.chain(departed).map(Into::into).collect()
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
