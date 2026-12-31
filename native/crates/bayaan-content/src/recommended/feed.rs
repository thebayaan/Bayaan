//! The Home feed models and the builder that hydrates all 12 shelves.

use super::{
    ActiveAdhkarSessionSummary, ContinueReadingState, DEFAULT_HOME_ROW_CONFIG, HomeHeroBundle,
    HomePinnedItem, HomePinnedKind, HomeRecentActivityItem, HomeRewayahCard, HomeRowConfigEntry,
    HomeShelfAction, HomeShelfCardMetrics, HomeShelfKind, HomeShelfVariant, HomeSituationalContext,
    HomeSituationalSurah, LastCompletedRecitation, LocalDayPart, MAX_CONTINUE_LISTENING_CARDS,
    NEW_TO_QURAN_MAX_OPENS, bayaan_now_mode_for_time, build_hero_bundle, build_situational_picks,
    format_remaining_time, is_valid_recent_track, last_read_surah_for_page, seeded_shuffle,
    situational_adhkar_order_for_time, situational_system_playlist_order,
    surah_of_the_day_for_time,
};
use crate::adhkar::{
    AdhkarEngine, AdhkarSuperCategory, SuperCategorySection, widget_adhkar_period,
};
use crate::reciters::{
    CANONICAL_REWAYAT_REGISTRY, CatalogReciter, ReciterCatalog, ReciterCollectionKind,
    canonical_reciter_id, situational_surah_for_time,
};
use bayaan_db::{ListeningHistoryEntry, ReadingProgress, UserDb, UserPlaylist};
use bayaan_models::{BayaanResult, LocalTimeContext};
use bayaan_quran::{juz_for_madani_page, surah_entry};
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

/// Options controlling deterministic Home feed hydration (`build_home_feed`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HomeFeedOptions {
    pub session_seed: i64,
    pub reciters_view_open_count: u32,
    pub timestamps_registry_loaded: bool,
    pub active_adhkar_session: Option<ActiveAdhkarSessionSummary>,
    pub is_audio_playing: bool,
    pub row_config: Option<Vec<HomeRowConfigEntry>>,
    pub reading_progress_override: Option<ReadingProgress>,
    pub last_completed_recitation: Option<LastCompletedRecitation>,
    pub custom_pinned_items: Vec<HomePinnedItem>,
    /// Continue Listening cards to show, at most [`MAX_CONTINUE_LISTENING_CARDS`].
    pub recent_limit: u32,
}

impl Default for HomeFeedOptions {
    fn default() -> Self {
        Self {
            session_seed: 0,
            reciters_view_open_count: 0,
            timestamps_registry_loaded: true,
            active_adhkar_session: None,
            is_audio_playing: false,
            row_config: None,
            reading_progress_override: None,
            last_completed_recitation: None,
            custom_pinned_items: Vec::new(),
            recent_limit: MAX_CONTINUE_LISTENING_CARDS,
        }
    }
}

impl HomeFeedOptions {
    /// Deterministic default options seeded from `time.local_epoch_day()`.
    pub fn for_time(time: &LocalTimeContext) -> Self {
        Self {
            session_seed: time.local_epoch_day(),
            ..Self::default()
        }
    }
}

/// One resolved shelf inside [`HomeFeed`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HomeShelf {
    pub order: u8,
    pub id: String,
    pub kind: HomeShelfKind,
    pub title_i18n_key: String,
    pub title_en: String,
    pub variant: HomeShelfVariant,
    pub enabled: bool,
    pub is_visible: bool,
    pub header_action: Option<HomeShelfAction>,
    pub card_metrics_phone: HomeShelfCardMetrics,
    pub show_adhkar_session_tile: bool,
    pub reciters: Vec<CatalogReciter>,
    pub user_playlists: Vec<UserPlaylist>,
    pub adhkar_categories: Vec<AdhkarSuperCategory>,
    pub rewayat: Vec<HomeRewayahCard>,
    pub listening_history: Vec<ListeningHistoryEntry>,
}

/// Complete deterministic Home feed covering all 12 `branding.js` shelves, Hero cards,
/// situational ordering, Continue Reading, Recent Activity, and Pinned items.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HomeFeed {
    pub local_ymd: String,
    pub generated_at_ms: i64,
    pub session_seed: i64,
    pub hero_cards: HomeHeroBundle,
    pub situational: HomeSituationalContext,
    pub continue_reading: Option<ContinueReadingState>,
    pub recent_activity: Vec<HomeRecentActivityItem>,
    pub pinned_items: Vec<HomePinnedItem>,
    pub shelves: Vec<HomeShelf>,
}

impl HomeFeed {
    /// Returns only currently visible shelves in exact configured order.
    pub fn visible_shelves(&self) -> Vec<&HomeShelf> {
        self.shelves.iter().filter(|s| s.is_visible).collect()
    }

    /// Looks up a shelf by its canonical [`HomeShelfKind`].
    pub fn shelf(&self, kind: HomeShelfKind) -> Option<&HomeShelf> {
        self.shelves.iter().find(|s| s.kind == kind)
    }

    /// The reciters of the Favorites shelf.
    pub fn favorites_mut(&mut self) -> impl Iterator<Item = &mut CatalogReciter> {
        self.shelves
            .iter_mut()
            .filter(|s| s.kind == HomeShelfKind::Favorites)
            .flat_map(|s| s.reciters.iter_mut())
    }

    /// Structural invariant verifier (`no_khatmah_shelf_invariant`): always `false`.
    pub fn has_khatmah_shelf(&self) -> bool {
        self.shelves
            .iter()
            .any(|s| s.id.to_ascii_lowercase().contains("khatmah"))
    }
}

/// Builds the complete deterministic 12-shelf Home feed with Hero cards, situational ordering,
/// Continue Reading, Recent Activity, and Pinned items for `local_time_context`.
///
/// For full runtime hydration with `UserDb`, `ReciterCatalog`, `AdhkarEngine`, and
/// [`HomeFeedOptions`], call [`build_home_feed`].
pub fn get_home_feed(local_time_context: &LocalTimeContext) -> BayaanResult<HomeFeed> {
    let options = HomeFeedOptions::for_time(local_time_context);
    build_home_feed(local_time_context, None, None, None, &options)
}

/// Full deterministic Home feed builder hydrating all 12 `branding.js` shelves, Hero cards,
/// situational ordering, Continue Reading, Recent Activity, and Pinned items from Rust
/// domain stores and catalogs (strictly NO Khatmah shelf).
pub fn build_home_feed(
    time: &LocalTimeContext,
    user_db: Option<&UserDb>,
    reciters: Option<&ReciterCatalog>,
    adhkar: Option<&AdhkarEngine>,
    options: &HomeFeedOptions,
) -> BayaanResult<HomeFeed> {
    time.validate()?;

    let session_seed = options.session_seed;
    let sotd = surah_of_the_day_for_time(time);
    let day_part = LocalDayPart::from_hour(time.hour);
    let adhkar_clock_window = AdhkarEngine::active_time_window(time);
    let adhkar_widget_period = widget_adhkar_period(time);
    let situational_surah = situational_surah_for_time(time).map(|p| HomeSituationalSurah {
        surah: p.surah,
        reason_key: p.reason_key.to_owned(),
    });
    let situational_adhkar_super_id =
        AdhkarEngine::situational_super_category_id(time).map(str::to_owned);
    let (bayaan_now_mode, bayaan_now_relevance) =
        bayaan_now_mode_for_time(time, options.is_audio_playing);

    // ── UserDb reads (when provided) ────────────────────────────────────────
    let raw_recents: Vec<ListeningHistoryEntry> = match user_db {
        Some(db) => db.list_recent_listening_cards(
            options.recent_limit.clamp(1, MAX_CONTINUE_LISTENING_CARDS),
        )?,
        None => Vec::new(),
    };
    let valid_recents: Vec<ListeningHistoryEntry> = raw_recents
        .into_iter()
        .filter(is_valid_recent_track)
        .collect();

    let recent_activity: Vec<HomeRecentActivityItem> = valid_recents
        .iter()
        .cloned()
        .map(|entry| {
            let duration_sec = entry.duration_ms as f64 / 1_000.0;
            let position_sec = entry.position_ms as f64 / 1_000.0;
            let remaining_sec = (duration_sec - position_sec).max(0.0);
            let progress_fraction = if duration_sec > 0.0 {
                (position_sec / duration_sec).clamp(0.0, 1.0)
            } else {
                0.0
            };
            HomeRecentActivityItem {
                entry,
                remaining_label: format_remaining_time(remaining_sec, duration_sec),
                progress_fraction,
            }
        })
        .collect();

    let reading_progress: Option<ReadingProgress> = match &options.reading_progress_override {
        Some(rp) => Some(rp.clone()),
        None => match user_db {
            Some(db) => db.get_reading_progress("default")?,
            None => None,
        },
    };
    let continue_reading = reading_progress.as_ref().map(|rp| {
        let surah_id = last_read_surah_for_page(rp.last_page, rp.last_verse_key.map(|vk| vk.surah));
        let (surah_name, surah_name_arabic) = surah_entry(surah_id)
            .map(|e| (e.name.to_owned(), e.name_arabic.to_owned()))
            .unwrap_or_else(|_| (format!("Surah {surah_id}"), String::new()));
        ContinueReadingState {
            surah_id,
            surah_name,
            surah_name_arabic,
            ayah: rp.last_verse_key.map(|vk| vk.ayah),
            page: rp.last_page,
            juz: juz_for_madani_page(rp.last_page.clamp(1, 604)).unwrap_or(1),
            updated_at_ms: rp.updated_at_ms,
        }
    });

    let fav_reciter_rows = match user_db {
        Some(db) => db.list_favorite_reciters()?,
        None => Vec::new(),
    };
    let loved_surah_rows = match user_db {
        Some(db) => db.list_favorite_surahs()?,
        None => Vec::new(),
    };
    let downloaded_surah_rows = match user_db {
        Some(db) => db.list_downloaded_surahs()?,
        None => Vec::new(),
    };
    let raw_user_playlists = match user_db {
        Some(db) => db.list_playlists()?,
        None => Vec::new(),
    };
    let saved_adhkar_rows = match user_db {
        Some(db) => db.list_favorite_adhkar()?,
        None => Vec::new(),
    };
    let bookmark_rows = match user_db {
        Some(db) => db.list_bookmarks()?,
        None => Vec::new(),
    };

    // ── Resolve reciter sets deterministically ──────────────────────────────
    // A favourite who has left the catalogue stays, with nothing to play, as RN shows the copy it
    // saved (`useFavoriteReciters.ts`).
    let favorite_reciters: Vec<CatalogReciter> = match reciters {
        Some(cat) => {
            let mut seen = HashSet::new();
            let mut list = Vec::new();
            for fav in &fav_reciter_rows {
                let cid = canonical_reciter_id(&fav.reciter_id);
                if seen.insert(cid.to_owned()) {
                    list.push(
                        cat.get(cid)
                            .cloned()
                            .unwrap_or_else(|| CatalogReciter::departed(cid, None)),
                    );
                }
            }
            let mut shuffled = seeded_shuffle(&list, session_seed);
            shuffled.truncate(10);
            shuffled
        }
        None => Vec::new(),
    };

    let collection_reciters: Vec<CatalogReciter> = match reciters {
        Some(cat) => {
            let mut seen = HashSet::new();
            let mut list = Vec::new();
            let mut push_reciter_id = |raw_id: &str| {
                let cid = canonical_reciter_id(raw_id);
                if seen.insert(cid.to_owned())
                    && let Some(rec) = cat.get(cid)
                {
                    list.push(rec.clone());
                }
            };
            for fav in &fav_reciter_rows {
                push_reciter_id(&fav.reciter_id);
            }
            for loved in &loved_surah_rows {
                if let Some(ref rid) = loved.reciter_id {
                    push_reciter_id(rid);
                }
            }
            for dl in &downloaded_surah_rows {
                push_reciter_id(&dl.reciter_id);
            }
            let mut shuffled = seeded_shuffle(&list, session_seed.wrapping_add(1));
            shuffled.truncate(10);
            shuffled
        }
        None => Vec::new(),
    };

    let shuffled_collection =
        |kind: ReciterCollectionKind, limit: usize, offset: i64| -> Vec<CatalogReciter> {
            match reciters {
                Some(cat) => {
                    let base: Vec<CatalogReciter> = cat
                        .collection(kind, Some(limit))
                        .into_iter()
                        .cloned()
                        .collect();
                    seeded_shuffle(&base, session_seed.wrapping_add(offset))
                }
                None => Vec::new(),
            }
        };

    let featured_reciters = shuffled_collection(ReciterCollectionKind::Featured, 8, 2);
    let exclusives_reciters = shuffled_collection(ReciterCollectionKind::BayaanOriginals, 10, 3);
    let new_to_quran_reciters = shuffled_collection(ReciterCollectionKind::BeginnerFriendly, 10, 4);
    let tajweed_reciters = shuffled_collection(ReciterCollectionKind::Tajweed, 10, 5);
    let memorization_reciters = shuffled_collection(ReciterCollectionKind::Memorization, 10, 6);

    let follow_along_reciters: Vec<CatalogReciter> = if options.timestamps_registry_loaded {
        match reciters {
            Some(cat) => {
                let base: Vec<CatalogReciter> = cat
                    .all()
                    .iter()
                    .filter(|r| r.has_timestamps())
                    .cloned()
                    .collect();
                seeded_shuffle(&base, session_seed.wrapping_add(9))
            }
            None => Vec::new(),
        }
    } else {
        Vec::new()
    };

    let shuffled_user_playlists: Vec<UserPlaylist> = {
        let mut s = seeded_shuffle(&raw_user_playlists, session_seed.wrapping_add(8));
        s.truncate(10);
        s
    };

    // Home "rewayat" shelf: all REWAYAT_REGISTRY entries excluding Hafs with reciter_count > 0,
    // in registry order (grouped by teacher), as RN `getAllRewayatTypes`.
    let mut rewayat_cards: Vec<HomeRewayahCard> = match reciters {
        Some(cat) => cat
            .available_rewayat_summary()
            .into_iter()
            .filter(|rw| rw.slug != "hafs" && rw.reciter_count > 0)
            .map(|rw| {
                let canonical = CANONICAL_REWAYAT_REGISTRY
                    .iter()
                    .find(|info| info.slug == rw.slug);
                HomeRewayahCard {
                    slug: rw.slug,
                    display_name: rw.display_name.clone(),
                    canonical_name: canonical
                        .map(|c| c.canonical_api_name.to_owned())
                        .unwrap_or(rw.display_name),
                    teacher: rw.teacher,
                    student: canonical.map(|c| c.student.to_owned()).unwrap_or_default(),
                    mushaf_rewayah: rw.mushaf_rewayah,
                    reciter_count: rw.reciter_count,
                }
            })
            .collect(),
        None => Vec::new(),
    };
    rewayat_cards.sort_by_key(|card| {
        CANONICAL_REWAYAT_REGISTRY
            .iter()
            .position(|info| info.slug == card.slug)
            .unwrap_or(usize::MAX)
    });

    // Home "adhkar" shelf: all 13 main super-categories in interleaved left/right row-major order
    let main_adhkar_interleaved: Vec<AdhkarSuperCategory> = match adhkar {
        Some(engine) => engine
            .bento_interleaved(SuperCategorySection::Main)
            .into_iter()
            .cloned()
            .collect(),
        None => Vec::new(),
    };

    // ── Situational context ─────────────────────────────────────────────────
    let top_reciter: Option<&CatalogReciter> = reciters.and_then(|cat| {
        favorite_reciters
            .iter()
            .find_map(|r| cat.get(&r.id))
            .or_else(|| {
                cat.collection(ReciterCollectionKind::Featured, Some(1))
                    .into_iter()
                    .next()
            })
            .or_else(|| cat.all().first())
    });
    let situational_picks = build_situational_picks(
        time,
        top_reciter,
        options.last_completed_recitation.as_ref(),
    );
    let situational_adhkar_order = situational_adhkar_order_for_time(time, adhkar);
    let situational_playlist_order = situational_system_playlist_order(time);
    let situational_reciters: Vec<CatalogReciter> = reciters
        .map(|cat| {
            cat.situational_reciters_for_time(time, 8)
                .into_iter()
                .cloned()
                .collect()
        })
        .unwrap_or_default();

    let situational = HomeSituationalContext {
        day_part,
        is_friday_kahf_window: time.is_friday_kahf_window(),
        is_bedtime_mulk_window: time.is_bedtime_mulk_window(),
        surah_of_the_day: sotd,
        situational_surah,
        adhkar_clock_window,
        adhkar_widget_period,
        situational_adhkar_super_id,
        bayaan_now_mode,
        bayaan_now_relevance,
        situational_picks,
        situational_adhkar_order,
        situational_playlist_order,
        situational_reciters,
    };

    // ── Hero cards bundle ───────────────────────────────────────────────────
    let hero_cards = build_hero_bundle(
        session_seed,
        sotd,
        continue_reading.as_ref(),
        saved_adhkar_rows.len() as u32,
    );

    // ── Pinned items ────────────────────────────────────────────────────────
    let mut pinned_items: Vec<HomePinnedItem> = Vec::new();
    if let Some(ref session) = options.active_adhkar_session {
        pinned_items.push(HomePinnedItem {
            id: format!("adhkar-session:{}", session.list_id),
            kind: HomePinnedKind::ActiveAdhkarSession,
            title: session.list_title.clone(),
            subtitle: Some(format!(
                "Dhikr {} of {}",
                session.current_index.saturating_add(1),
                session.total_items
            )),
            route: format!(
                "/(tabs)/(a.home)/adhkar/{}/{}",
                session.list_id, session.dhikr_id
            ),
        });
    }
    if !saved_adhkar_rows.is_empty() {
        pinned_items.push(HomePinnedItem {
            id: "saved-adhkar".to_owned(),
            kind: HomePinnedKind::SavedAdhkarCollection,
            title: "Saved Adhkar".to_owned(),
            subtitle: Some(format!("{} saved", saved_adhkar_rows.len())),
            route: "/(tabs)/(a.home)/adhkar/saved".to_owned(),
        });
    }
    for bm in bookmark_rows.iter().take(3) {
        let surah_name = surah_entry(bm.verse_key.surah)
            .map(|e| e.name.to_owned())
            .unwrap_or_else(|_| format!("Surah {}", bm.verse_key.surah));
        pinned_items.push(HomePinnedItem {
            id: format!("bookmark:{}", bm.id),
            kind: HomePinnedKind::ReadingBookmark,
            title: bm
                .label
                .clone()
                .filter(|s| !s.trim().is_empty())
                .unwrap_or_else(|| format!("{surah_name} {}", bm.verse_key.as_key_string())),
            subtitle: bm.page_number.map(|p| format!("Page {p}")),
            route: "/mushaf".to_owned(),
        });
    }
    pinned_items.extend(options.custom_pinned_items.iter().cloned());

    // ── Assemble all 12 `branding.js` shelves in configured order ───────────
    let row_config: &[HomeRowConfigEntry] = options
        .row_config
        .as_deref()
        .unwrap_or(&DEFAULT_HOME_ROW_CONFIG);

    let show_adhkar_tile = options.active_adhkar_session.is_some();
    let show_new_to_quran = options.reciters_view_open_count < NEW_TO_QURAN_MAX_OPENS;

    let mut shelves = Vec::with_capacity(row_config.len());
    for (idx, cfg) in row_config.iter().enumerate() {
        let order = (idx + 1) as u8;
        let kind = cfg.kind;
        let mut shelf = HomeShelf {
            order,
            id: kind.id().to_owned(),
            kind,
            title_i18n_key: kind.title_i18n_key().to_owned(),
            title_en: kind.title_en().to_owned(),
            variant: kind.variant(),
            enabled: cfg.enabled,
            is_visible: false,
            header_action: None,
            card_metrics_phone: kind.phone_card_metrics(),
            show_adhkar_session_tile: false,
            reciters: Vec::new(),
            user_playlists: Vec::new(),
            adhkar_categories: Vec::new(),
            rewayat: Vec::new(),
            listening_history: Vec::new(),
        };

        match kind {
            HomeShelfKind::ContinueListening => {
                shelf.show_adhkar_session_tile = show_adhkar_tile;
                if !valid_recents.is_empty() {
                    shelf.header_action = Some(HomeShelfAction {
                        label_i18n_key: "common:actions.clear".to_owned(),
                        label_en: "Clear".to_owned(),
                        route: None,
                    });
                }
                shelf.listening_history = valid_recents.clone();
                shelf.is_visible = cfg.enabled && (!valid_recents.is_empty() || show_adhkar_tile);
            }
            HomeShelfKind::NewToQuran => {
                shelf.reciters = new_to_quran_reciters.clone();
                shelf.is_visible = cfg.enabled && show_new_to_quran && !shelf.reciters.is_empty();
            }
            HomeShelfKind::Favorites => {
                shelf.reciters = favorite_reciters.clone();
                shelf.is_visible = cfg.enabled && !shelf.reciters.is_empty();
            }
            HomeShelfKind::Featured => {
                shelf.reciters = featured_reciters.clone();
                shelf.is_visible = cfg.enabled && !shelf.reciters.is_empty();
            }
            HomeShelfKind::Adhkar => {
                shelf.header_action = Some(HomeShelfAction {
                    label_i18n_key: "home:home.seeMore".to_owned(),
                    label_en: "See More".to_owned(),
                    route: Some("/(tabs)/(a.home)/adhkar".to_owned()),
                });
                shelf.adhkar_categories = main_adhkar_interleaved.clone();
                shelf.is_visible = cfg.enabled && !shelf.adhkar_categories.is_empty();
            }
            HomeShelfKind::FollowAlong => {
                shelf.reciters = follow_along_reciters.clone();
                shelf.is_visible =
                    cfg.enabled && options.timestamps_registry_loaded && !shelf.reciters.is_empty();
            }
            HomeShelfKind::Playlists => {
                shelf.user_playlists = shuffled_user_playlists.clone();
                shelf.is_visible = cfg.enabled && !shelf.user_playlists.is_empty();
            }
            HomeShelfKind::Exclusives => {
                shelf.reciters = exclusives_reciters.clone();
                shelf.is_visible = cfg.enabled && !shelf.reciters.is_empty();
            }
            HomeShelfKind::Tajweed => {
                shelf.reciters = tajweed_reciters.clone();
                shelf.is_visible = cfg.enabled && !shelf.reciters.is_empty();
            }
            HomeShelfKind::Memorization => {
                shelf.reciters = memorization_reciters.clone();
                shelf.is_visible = cfg.enabled && !shelf.reciters.is_empty();
            }
            HomeShelfKind::Rewayat => {
                shelf.rewayat = rewayat_cards.clone();
                shelf.is_visible = cfg.enabled && !shelf.rewayat.is_empty();
            }
            HomeShelfKind::Collection => {
                shelf.reciters = collection_reciters.clone();
                shelf.is_visible = cfg.enabled && !shelf.reciters.is_empty();
            }
        }

        shelves.push(shelf);
    }

    Ok(HomeFeed {
        local_ymd: time.date_ymd(),
        generated_at_ms: time.to_unix_ms(),
        session_seed,
        hero_cards,
        situational,
        continue_reading,
        recent_activity,
        pinned_items,
        shelves,
    })
}
