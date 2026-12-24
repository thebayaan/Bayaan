//! End-to-end Rust FFI integration tests for Milestones 5, 6, and 7 + Share Card Studio.
//!
//! Exercises the exact `BayaanEngine` and stateless `#[uniffi::export]` APIs consumed by
//! Swift (`BayaanRustBridge`) and Kotlin (`bayaan_ffi.kt`):
//! - **M5**: 30 Juz sections, 28 Asc/Desc Juz breakpoints (`Juz 'Amma`), `build_surah_list_items`,
//!   fuzzy Surah/Reciter/Universal search, cooperative `FfiCancellationToken` cancellation,
//!   12 localized System Playlists + reciter resolution, Arabic reciter names, RECITER_MERGES,
//!   and typed Search History / Recent Search Items.
//! - **M6**: Rich 12-shelf Home Feed (strictly zero Khatmah shelf, Friday Al-Kahf & Bedtime
//!   Al-Mulk situational ordering, Hero bundle, Continue Reading, Recent Activity, iPad layout,
//!   `HomeCardOptionsSheet`), and Adhkar v9 (58 illustrations, Play-All queues, pure reducer,
//!   evening overrides, Arabic segment parser, copy/preview text, session expiry, and v9 SHA-256
//!   verification when production `adhkar.json` is present).
//! - **M7**: Strict flat Bookmarks (zero folders), 5-color Highlights, Multi-Verse Notes, atomic
//!   batch annotations, 7-category Collection counts, upload-isolated Loved recitations, Playlist
//!   dedup/color/validation, Downloads grouping/queues/deletion/storage bar, Uploads organize/
//!   cascade/orphan/ShareExtension handoff, and Share Card Studio (2-theme `#f4f3ec`/`#050b10`,
//!   1080px dynamic height, Surah 1/9 basmallah exclusion, marker dedup, ayah space widening,
//!   rewayah-aware planner, and app-wide `https://app.thebayaan.com` URL & text citation builders).

#![deny(clippy::unwrap_used)]

use std::error::Error;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use bayaan_ffi::{
    BayaanEngine, FfiAdhkarPlaybackMode, FfiAdhkarPlaybackStatus, FfiAdhkarSessionEvent,
    FfiAdhkarTranslationSegmentKind, FfiAnnotatedHighlight, FfiAnnotationBatchBookmark,
    FfiAnnotationBatchChanges, FfiAnnotationBatchHighlight, FfiBrowseRecitersFilter,
    FfiCancellationToken, FfiDownloadedSurah, FfiDownloadsListRow, FfiFlatBookmark,
    FfiHighlightColor, FfiHomeCardActionId, FfiHomeCardOptionsInput, FfiHomeCardVariant,
    FfiHomeFeedOptions, FfiHomeShelfKind, FfiListeningHistoryEntry, FfiLocalTimeContext,
    FfiMemoryTier, FfiMultiVerseNote, FfiPlayAllButtonState, FfiPlaylistTrack,
    FfiQuranSearchOutcome, FfiRecentSearchItem, FfiRecentSearchItemKind, FfiReciterBrowseSortMode,
    FfiShareExtensionPostImportAction, FfiShareUrlContentType, FfiStorageUsageBreakdownInput,
    FfiStringPatch, FfiStudioHostMetrics, FfiStudioShareCardRequest, FfiStudioVerseEntry,
    FfiSuperCategorySection, FfiSurahListRow, FfiSurahSortMode, FfiU16Patch, FfiUnifiedCatalogHit,
    FfiUploadCategoryPatch, FfiUploadTypePatch, FfiUserPlaylist, FfiUserUpload,
    FfiUserUploadCategory, FfiUserUploadOrganizeUpdate, FfiUserUploadType, plan_studio_share_card,
    share_adhkar_url, share_anchor_url, share_dhikr_url, share_extract_surah_id_from_url,
    share_format_as_text_message, share_format_quran_text_citation, share_infer_content_type,
    share_mushaf_url, share_recitation_url, share_reciter_url, share_surah_url, share_verse_url,
    studio_add_verse_marker, studio_qcf_surah_name_char, studio_share_card_colors,
};
use bayaan_models::{
    AdhkarTimeWindow, BayaanError, LanguageCode, MushafScript, RewayahId, VerseKey,
};

type TestResult = Result<(), Box<dyn Error>>;

struct TempDirGuard {
    path: PathBuf,
}

impl TempDirGuard {
    fn new(label: &str) -> Result<Self, Box<dyn Error>> {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir = std::env::temp_dir().join(format!(
            "bayaan_m5_m6_m7_ffi_{label}_{}_{nanos}",
            std::process::id()
        ));
        fs::create_dir_all(&dir)?;
        Ok(Self { path: dir })
    }

    fn path(&self) -> &Path {
        &self.path
    }
}

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

fn sample_reciters_json() -> &'static str {
    r#"[
        {
            "id": "mishary-rashid-alafasy",
            "name": "Mishary Rashid Alafasy",
            "name_arabic": "مشاري راشد العفاسي",
            "slug": "mishary-rashid-alafasy",
            "rewayat": [
                {
                    "id": "hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://server8.mp3quran.net/afs",
                    "surah_list": [1, 2, 18, 32, 36, 55, 56, 62, 67, 76, 78, 112, 113, 114],
                    "surah_total": 114
                }
            ]
        },
        {
            "id": "abdul-basit",
            "name": "Abdul Basit Abdul Samad",
            "name_arabic": "عبد الباسط عبد الصمد",
            "slug": "abdul-basit",
            "rewayat": [
                {
                    "id": "warsh",
                    "name": "Warsh A'n Nafi'",
                    "style": "Murattal",
                    "server": "https://server7.mp3quran.net/basit/warsh",
                    "surah_list": [1, 2, 18],
                    "surah_total": 3
                },
                {
                    "id": "hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://server7.mp3quran.net/basit",
                    "surah_list": [1, 2, 18, 36, 67, 112, 113, 114],
                    "surah_total": 114
                }
            ]
        }
    ]"#
}

fn sample_adhkar_json() -> &'static str {
    r#"{
        "meta": {"total_categories": 2, "total_duas": 3, "source_book": "Hisnul Muslim"},
        "categories": [
            {"id": "27", "title": "Words of remembrance for morning and evening", "broad_tags": ["daily", "protection"], "dhikr_count": 2},
            {"id": "99", "title": "Supplications before sleeping", "broad_tags": ["daily"], "dhikr_count": 1}
        ],
        "super_category_dhikr_ids": {
            "morning-adhkar": ["d1", "d2"],
            "evening-adhkar": ["d1"]
        },
        "super_category_audio_overrides": {
            "evening-adhkar": {"d1": "adhkar_evening_d1.mp3"}
        },
        "adhkar": [
            {
                "id": "d1",
                "category_id": "27",
                "category_name": "Morning & Evening",
                "arabic": "«أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ» (ثَلاَثَ مَرَّاتٍ)",
                "translation": "We have reached the morning and all sovereignty belongs to Allah",
                "transliteration": "Asbahna wa asbahal-mulku lillah",
                "instruction": "Recite once",
                "repeat_count": 1,
                "audio_file": "adhkar_75.mp3",
                "audio_url": "https://cdn.thebayaan.com/adhkar/75.mp3",
                "order_index": 1
            },
            {
                "id": "d2",
                "category_id": "27",
                "category_name": "Morning & Evening",
                "arabic": "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ",
                "translation": "Glory be to Allah and praise Him",
                "transliteration": "SubhanAllahi wa bihamdihi",
                "instruction": "Recite 3 times",
                "repeat_count": 3,
                "audio_file": "adhkar_76.mp3",
                "order_index": 2
            },
            {
                "id": "d3",
                "category_id": "99",
                "category_name": "Before Sleeping",
                "arabic": "بِاسْمِكَ اللَّهُمَّ أَمُوتُ وَأَحْيَا",
                "translation": "In Your name O Allah I die and I live",
                "transliteration": "Bismika Allahumma amutu wa ahya",
                "repeat_count": 1,
                "audio_file": "adhkar_99.mp3",
                "order_index": 1
            }
        ]
    }"#
}

fn default_home_options(seed: i64) -> FfiHomeFeedOptions {
    FfiHomeFeedOptions {
        session_seed: seed,
        reciters_view_open_count: 1,
        timestamps_registry_loaded: true,
        active_adhkar_session: None,
        is_audio_playing: false,
        row_config: None,
        last_completed_recitation: None,
        custom_pinned_items: Vec::new(),
        recent_limit: 12,
    }
}

#[test]
fn m5_surahs_juz_universal_search_cancellation_playlists_and_history() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    engine.load_reciters_json(sample_reciters_json().to_owned())?;

    // 1. 30 Juz sections + 28 Asc/Desc Juz breakpoints + Juz 30 "Juz 'Amma".
    let all30 = engine.all_juz_sections();
    assert_eq!(all30.len(), 30);
    assert_eq!(all30[0].juz, 1);
    assert_eq!(all30[0].start_page, 1);
    assert_eq!(all30[29].juz, 30);
    assert_eq!(all30[29].start_page, 582);
    assert_eq!(all30[29].label_en, "Juz 'Amma");
    assert_eq!(engine.juz_display_name(30, false), "Juz 'Amma");
    assert_eq!(engine.juz_display_name(30, true), "جزء عمّ");

    let asc_sections = engine.surah_juz_sections(FfiSurahSortMode::Asc);
    let desc_sections = engine.surah_juz_sections(FfiSurahSortMode::Desc);
    let rev_sections = engine.surah_juz_sections(FfiSurahSortMode::Revelation);
    assert_eq!(asc_sections.len(), 28);
    assert_eq!(desc_sections.len(), 28);
    assert!(rev_sections.is_empty());

    let built = engine.build_surah_list_items(FfiSurahSortMode::Asc, None, true, 1, true);
    assert_eq!(built.sticky_indices.len(), 28);
    assert_eq!(built.items.len(), 28 + 114);
    assert!(matches!(
        built.items.first(),
        Some(FfiSurahListRow::JuzHeader { juz: 1, .. })
    ));

    // 2. Fuzzy Surah search, Reciter rank, Universal search + cooperative cancellation.
    let surah_hits = engine.search_surahs("fatiha".to_owned(), Some(5), None)?;
    assert!(!surah_hits.is_empty());
    assert_eq!(surah_hits[0].surah_id, 1);

    let reciter_hits = engine.rank_reciters("mishary".to_owned(), Some(5), None)?;
    assert!(!reciter_hits.is_empty());
    assert_eq!(reciter_hits[0].reciter_id, "mishary-rashid-alafasy");

    let catalog_hits = engine.search_universal_catalog("kahf".to_owned(), None)?;
    assert!(
        catalog_hits
            .iter()
            .any(|h| matches!(h, FfiUnifiedCatalogHit::Surah { surah_id: 18, .. }))
    );

    let universal = engine.search_universal("mishary".to_owned(), None)?;
    assert!(!universal.is_quran_query);
    assert!(matches!(
        universal.quran_outcome,
        FfiQuranSearchOutcome::None
    ));
    assert!(universal.catalog_hits.iter().any(|h| matches!(
        h,
        FfiUnifiedCatalogHit::Reciter { reciter_id, .. } if reciter_id == "mishary-rashid-alafasy"
    )));

    // Pre-cancelled FfiCancellationToken returns BayaanError::Cancelled across all search APIs.
    let cancel = FfiCancellationToken::new();
    cancel.cancel();
    assert!(cancel.is_cancelled());
    assert!(matches!(
        engine.search_surahs("fatiha".to_owned(), None, Some(cancel.clone())),
        Err(BayaanError::Cancelled)
    ));
    assert!(matches!(
        engine.rank_reciters("mishary".to_owned(), None, Some(cancel.clone())),
        Err(BayaanError::Cancelled)
    ));
    assert!(matches!(
        engine.search_universal("fatiha".to_owned(), Some(cancel.clone())),
        Err(BayaanError::Cancelled)
    ));

    // Query classification & keyboard-layout swap helpers.
    assert!(engine.is_quran_query("الرحمن الرحيم".to_owned()));
    assert!(engine.may_be_root_query("ر ح م".to_owned()));
    let swapped = engine.swapped_quran_query("hgvplk".to_owned(), 0);
    assert!(swapped.is_some());

    // 3. Reciters localized display name, profile rewayat sort (Hafs first), 12 System Playlists.
    assert_eq!(
        engine.reciter_display_name("mishary-rashid-alafasy".to_owned(), true)?,
        Some("مشاري راشد العفاسي".to_owned())
    );
    let sorted_en = engine.list_reciters_sorted_by_name(false)?;
    assert_eq!(sorted_en.len(), 2);
    assert_eq!(sorted_en[0].id, "abdul-basit");

    let profile_rewayat = engine.sort_reciter_rewayat_for_profile("abdul-basit".to_owned())?;
    assert_eq!(profile_rewayat[0].id, "hafs");

    let playlists = engine.list_system_playlists_localized();
    assert_eq!(playlists.len(), 12);
    assert!(playlists.iter().all(|p| !p.title_ar.is_empty()));
    assert!(playlists.iter().all(|p| p.estimated_duration_secs > 0));
    let friday = engine.get_system_playlist("friday-essentials".to_owned());
    assert!(friday.is_some());

    let resolved = engine.resolve_reciter_for_system_playlist("friday-essentials".to_owned())?;
    assert!(resolved.is_some());

    // 4. Search history & typed recent search items (capped at 10, deduplicated).
    engine.search_history_push("universal".to_owned(), "Al-Kahf".to_owned())?;
    engine.search_history_push("universal".to_owned(), "Mishary".to_owned())?;
    let entries = engine.search_history_entries("universal".to_owned())?;
    assert_eq!(entries.len(), 2);
    assert_eq!(entries[0].query, "Mishary");
    assert!(engine.search_history_remove("universal".to_owned(), "al-kahf".to_owned())?);
    assert_eq!(
        engine.search_history_entries("universal".to_owned())?.len(),
        1
    );

    for i in 0..12 {
        let _ = engine.recent_search_items_push(FfiRecentSearchItem {
            kind: FfiRecentSearchItemKind::Surah,
            target_id: format!("{}", i + 1),
            positions: Vec::new(),
            display_label: Some(format!("Surah {}", i + 1)),
            payload_json: None,
            timestamp_ms: 1_000 + i64::from(i),
        })?;
    }
    let recents = engine.recent_search_items_list()?;
    assert_eq!(recents.len(), 10);
    assert_eq!(recents[0].target_id, "12");
    assert!(engine.recent_search_items_remove(FfiRecentSearchItemKind::Surah, "12".to_owned())?);
    assert_eq!(engine.recent_search_items_clear()?, 9);

    Ok(())
}

#[test]
fn m6_rich_home_feed_shelves_heroes_and_adhkar_v9_ffi() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    engine.load_reciters_json(sample_reciters_json().to_owned())?;
    engine.load_adhkar_json(sample_adhkar_json().to_owned())?;

    // Friday morning local context: 2026-04-10 08:30 UTC (1=Sun .. 7=Sat -> Friday = 6).
    let friday_morning = FfiLocalTimeContext {
        now_unix_ms: 1_775_809_800_000,
        local_ymd: "2026-04-10".to_owned(),
        local_hour: 8,
        local_weekday: 6,
        tz_offset_minutes: 0,
    };

    let feed = engine.build_rich_home_feed(friday_morning.clone(), default_home_options(42))?;
    // Strictly 12 branding.js shelves (NO Khatmah shelf!).
    assert_eq!(feed.shelves.len(), 12);
    assert!(feed.shelves.iter().all(|s| s.id != "khatmah"));
    assert_eq!(feed.shelves[0].kind, FfiHomeShelfKind::ContinueListening);
    assert_eq!(feed.shelves[11].kind, FfiHomeShelfKind::Collection);
    assert!(feed.situational.is_friday_kahf_window);
    assert!(!feed.situational.is_bedtime_mulk_window);
    assert_eq!(
        feed.situational.adhkar_clock_window,
        AdhkarTimeWindow::Morning
    );
    assert!(!feed.hero_cards.browse_all_hero.title_en.is_empty());

    // Bedtime window: 22:30 Tuesday -> Bedtime Al-Mulk (Tuesday = 3).
    let bedtime = FfiLocalTimeContext {
        now_unix_ms: 1_775_601_000_000,
        local_ymd: "2026-04-07".to_owned(),
        local_hour: 22,
        local_weekday: 3,
        tz_offset_minutes: 0,
    };
    let night_feed = engine.build_rich_home_feed(bedtime, default_home_options(42))?;
    assert!(night_feed.situational.is_bedtime_mulk_window);
    assert!(!night_feed.situational.is_friday_kahf_window);

    // Random recitation picks, iPad layout, Hero theme, Mesh palettes, HomeCardOptionsSheet.
    let picks = engine.pick_random_recitations(5, 77)?;
    assert_eq!(picks.len(), 5);
    let ipad = engine.compute_ipad_shelf_layout(1024.0);
    assert!(ipad.num_columns >= 4);
    assert!(ipad.card_width > 120.0);
    let theme = engine.pick_hero_theme(42);
    assert!(!theme.key.is_empty());
    let mesh = engine.mesh_palette_for_surah(18);
    assert_eq!(mesh.colors.len(), 4);
    assert_eq!(
        engine
            .mesh_palette_for_key("friday-sunnah".to_owned())
            .colors
            .len(),
        4
    );
    assert!(!engine.format_remaining_time(125.0, 300.0).is_empty());

    let card_plan = engine.resolve_home_card_options(FfiHomeCardOptionsInput {
        reciter_id: "mishary-rashid-alafasy".to_owned(),
        reciter_name: "Mishary Rashid Alafasy".to_owned(),
        surah_id: Some(18),
        surah_name: Some("Al-Kahf".to_owned()),
        rewayat_id: Some("hafs".to_owned()),
        user_recitation_id: None,
        upload_resolved: false,
        upload_reciter_id: None,
        upload_surah_id: None,
        is_favorite_reciter: false,
        is_loved: false,
        variant: FfiHomeCardVariant::Recent,
    });
    assert!(card_plan.can_share);
    assert!(
        card_plan
            .actions
            .iter()
            .any(|a| a.id == FfiHomeCardActionId::Continue)
    );

    // Adhkar v9: 29 illustration sets (58 illustrations), evening override, segments, Play-All & reducer.
    let all_illus = engine.adhkar_all_illustrations();
    assert_eq!(all_illus.len(), 29);
    assert!(
        engine
            .adhkar_illustration_for_super_category("morning-adhkar".to_owned())
            .is_some()
    );

    let main_bento = engine.adhkar_bento_interleaved(FfiSuperCategorySection::Main)?;
    let other_bento = engine.adhkar_bento_interleaved(FfiSuperCategorySection::Other)?;
    assert_eq!(main_bento.len(), 13);
    assert_eq!(other_bento.len(), 16);

    let evening_audio =
        engine.resolve_adhkar_audio_detailed(Some("evening-adhkar".to_owned()), "d1".to_owned())?;
    let evening_audio = evening_audio.ok_or("expected evening audio")?;
    assert!(evening_audio.is_override);
    assert_eq!(
        evening_audio.audio_file.as_deref(),
        Some("adhkar_evening_d1.mp3")
    );

    let segments = engine.adhkar_parse_arabic_segments(
        "يقول: ((أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ)) [ثلاثاً]".to_owned(),
        Vec::new(),
    );
    assert!(segments.len() >= 2);
    let copy = engine.adhkar_copy_text("يقول: ((أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ))".to_owned());
    assert!(!copy.contains("(("));
    assert!(copy.contains("أَصْبَحْنَا"));
    assert!(
        !engine
            .adhkar_preview_text("سُبْحَانَ اللَّهِ".to_owned())
            .is_empty()
    );

    let queue =
        engine.adhkar_build_play_all_queue_for_super_category("morning-adhkar".to_owned())?;
    assert_eq!(queue.items.len(), 2);
    assert_eq!(queue.playable_count, 2);

    let time_queue = engine.adhkar_build_play_all_queue_for_time_window(friday_morning.clone())?;
    assert_eq!(time_queue.list_id, "morning-adhkar");

    let widget_period = engine.adhkar_widget_period(friday_morning.clone())?;
    assert_eq!(widget_period, AdhkarTimeWindow::Morning);
    let period_spec = engine.adhkar_period_spec(widget_period);
    assert_eq!(period_spec.super_category_id, "morning-adhkar");
    assert!(
        engine.adhkar_next_window_boundary_ms(friday_morning.clone())? > friday_morning.now_unix_ms
    );

    let session = engine.adhkar_reduce_session(
        None,
        FfiAdhkarSessionEvent::PressPlayAll {
            queue: queue.clone(),
        },
        10_000,
    );
    let session = session.ok_or("expected active session")?;
    assert_eq!(session.mode, FfiAdhkarPlaybackMode::All);
    assert_eq!(session.status, FfiAdhkarPlaybackStatus::Loading);
    let playing = engine
        .adhkar_reduce_session(
            Some(session.clone()),
            FfiAdhkarSessionEvent::PlayStarted {
                token: session.track_token,
            },
            11_000,
        )
        .ok_or("expected playing session")?;
    assert_eq!(playing.status, FfiAdhkarPlaybackStatus::Playing);
    assert_eq!(
        engine.adhkar_play_all_button_state(Some(playing.clone()), "morning-adhkar".to_owned()),
        FfiPlayAllButtonState::Playing
    );
    let paused = engine
        .adhkar_reduce_session(Some(playing), FfiAdhkarSessionEvent::PlayerPaused, 12_000)
        .ok_or("expected paused session")?;
    assert_eq!(paused.status, FfiAdhkarPlaybackStatus::Paused);
    assert_eq!(
        engine.adhkar_play_all_button_state(Some(paused), "morning-adhkar".to_owned()),
        FfiPlayAllButtonState::Paused
    );
    assert!(!engine.adhkar_is_session_expired("sleep".to_owned(), 10_000, 0, 10_000 + 60_000));
    assert!(engine.adhkar_is_session_expired(
        "sleep".to_owned(),
        10_000,
        0,
        10_000 + 25 * 3_600_000
    ));

    // Verify the staged production v9 adhkar.json (SHA-256 + 425-MP3 + 55 Quran rows) when present.
    let prod_adhkar = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../ios/BayaanApp/Resources/bayaan_data/data/adhkar.json");
    if prod_adhkar.is_file() {
        let raw = fs::read_to_string(&prod_adhkar)?;
        let loaded = engine.load_adhkar_json_verified_v9(raw)?;
        assert_eq!(loaded, 412);
        assert!(engine.adhkar_is_verified_v9()?);
        let audit = engine.audit_adhkar_bundled_audio()?;
        assert_eq!(audit.total_bundled_mp3s, 425);
        assert_eq!(audit.regular_mp3s, 406);
        assert_eq!(audit.evening_mp3s, 19);
        assert_eq!(audit.active_evening_overrides, 13);
        let quran_passages = engine
            .adhkar_quran_passages_for_dhikr("75".to_owned())?
            .ok_or("expected Ayat al-Kursi passage for dhikr 75")?;
        assert_eq!(quran_passages.spans[0].surah, 2);
        assert_eq!(quran_passages.spans[0].ayah_from, 255);
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): ios/BayaanApp/Resources/bayaan_data/data/adhkar.json"
        );
    }

    Ok(())
}

#[test]
fn m7_collection_annotations_loved_playlists_downloads_uploads_and_studio_share() -> TestResult {
    let temp = TempDirGuard::new("m7")?;
    let docs_dir = temp.path().join("Documents");
    let caches_dir = temp.path().join("Caches");
    let uploads_dir = docs_dir.join("user-recitations");
    fs::create_dir_all(&uploads_dir)?;
    fs::create_dir_all(&caches_dir)?;

    let engine = BayaanEngine::in_memory()?;

    // 1. Strict Flat Bookmarks (zero folders), 5-color Highlights, Multi-Verse Notes, Batch Apply.
    let bm = FfiFlatBookmark {
        id: "bm_1".to_owned(),
        verse_key: "2:255".to_owned(),
        surah_number: 2,
        ayah_number: 255,
        page_number: Some(42),
        label: Some("Ayat al-Kursi".to_owned()),
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1000,
        updated_at_ms: 1000,
    };
    assert!(engine.add_flat_bookmark(bm)?);
    assert!(engine.is_flat_bookmarked("2:255".to_owned())?);
    assert_eq!(engine.list_flat_bookmarks()?.len(), 1);
    assert_eq!(engine.flat_bookmarks_for_surah(2)?.len(), 1);

    let hl = engine.upsert_annotated_highlight(FfiAnnotatedHighlight {
        id: "hl_1".to_owned(),
        verse_key: "2:255".to_owned(),
        surah_number: 2,
        ayah_number: 255,
        color: FfiHighlightColor::Yellow,
        page_number: Some(42),
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1100,
        updated_at_ms: 1100,
    })?;
    assert_eq!(hl.color, FfiHighlightColor::Yellow);
    assert_eq!(engine.annotated_highlights_for_surah(2)?.len(), 1);

    // Atomic batch annotation changes.
    engine.apply_annotation_changes(
        FfiAnnotationBatchChanges {
            remove_bookmarks: Vec::new(),
            add_bookmarks: vec![FfiAnnotationBatchBookmark {
                verse_key: "2:256".to_owned(),
                page_number: Some(42),
                label: None,
                rewayah_id: RewayahId::Hafs,
            }],
            remove_highlights: Vec::new(),
            upsert_highlights: vec![FfiAnnotationBatchHighlight {
                verse_key: "2:256".to_owned(),
                color: FfiHighlightColor::Green,
                page_number: Some(42),
                rewayah_id: RewayahId::Hafs,
                created_at_of: None,
            }],
        },
        1200,
    )?;
    assert!(engine.is_flat_bookmarked("2:256".to_owned())?);
    assert_eq!(engine.list_annotated_highlights()?.len(), 2);

    // Multi-verse note covering 2:255 and 2:256.
    engine.add_multi_verse_note(FfiMultiVerseNote {
        id: "note_1".to_owned(),
        verse_key: "2:255".to_owned(),
        surah_number: 2,
        ayah_number: 255,
        content: "Greatest verse and no compulsion in religion".to_owned(),
        verse_keys: vec!["2:255".to_owned(), "2:256".to_owned()],
        tags: vec!["aqidah".to_owned()],
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1300,
        updated_at_ms: 1300,
    })?;
    assert_eq!(
        engine.multi_verse_notes_count_for_verse("2:256".to_owned())?,
        1
    );
    assert!(engine.update_note_content(
        "note_1".to_owned(),
        "Updated reflection".to_owned(),
        1400
    )?);
    let note = engine
        .get_multi_verse_note("note_1".to_owned())?
        .ok_or("expected note")?;
    assert_eq!(note.content, "Updated reflection");
    assert_eq!(
        engine
            .multi_verse_notes_for_verse("2:256".to_owned())?
            .len(),
        1
    );
    assert_eq!(engine.multi_verse_notes_for_surah(2)?.len(), 1);

    let bundle = engine.annotations_for_surah(2)?;
    assert_eq!(bundle.bookmarks.len(), 2);
    assert_eq!(bundle.highlights.len(), 2);
    assert_eq!(bundle.notes.len(), 1);

    // 2. Favorite reciters batch + Loved upload isolation + Playlists dedup/color/validation.
    engine
        .set_favorite_reciters_batch(vec!["reciter_a".to_owned(), "reciter_b".to_owned()], 2000)?;
    assert!(engine.toggle_loved_recitation(
        18,
        Some("reciter_a".to_owned()),
        Some("hafs".to_owned()),
        None,
        2100
    )?);
    assert!(engine.is_loved_recitation(
        18,
        Some("reciter_a".to_owned()),
        Some("hafs".to_owned()),
        None
    )?);
    // Upload for the same surah+reciter is strictly isolated from catalog Loved state!
    assert!(!engine.is_loved_recitation(
        18,
        Some("reciter_a".to_owned()),
        Some("hafs".to_owned()),
        Some("upload_1".to_owned())
    )?);
    assert!(engine.toggle_loved_recitation(
        18,
        Some("reciter_a".to_owned()),
        Some("hafs".to_owned()),
        Some("upload_1".to_owned()),
        2200
    )?);

    let next_color = engine.pick_next_playlist_color(Vec::new());
    assert!(next_color.starts_with('#'));
    assert_eq!(
        engine.validate_playlist_name("  Friday Mix  ".to_owned())?,
        "Friday Mix"
    );
    assert!(engine.validate_playlist_name("   ".to_owned()).is_err());

    engine.create_playlist(FfiUserPlaylist {
        id: "pl_1".to_owned(),
        name: "Friday Mix".to_owned(),
        description: None,
        color: next_color,
        created_at_ms: 2300,
        updated_at_ms: 2300,
        item_count: 0,
    })?;
    let pl_track = FfiPlaylistTrack {
        id: "pt_1".to_owned(),
        playlist_id: "pl_1".to_owned(),
        surah_number: 18,
        reciter_id: "reciter_a".to_owned(),
        rewayat_id: Some("hafs".to_owned()),
        user_recitation_id: Some("upload_1".to_owned()),
        order_index: 0,
        added_at_ms: 2400,
    };
    assert!(engine.add_playlist_track_dedup(pl_track.clone(), 2400)?);
    assert!(!engine.add_playlist_track_dedup(
        FfiPlaylistTrack {
            id: "pt_2".to_owned(),
            ..pl_track
        },
        2500
    )?);

    // 3. Downloads grouping (1 -> SingleTrack, >=2 -> ReciterGroup), queues, deletion & storage bar.
    let dl_dir = docs_dir.join("downloads");
    fs::create_dir_all(&dl_dir)?;
    let f1 = dl_dir.join("reciter_a_hafs_001.mp3");
    let f2 = dl_dir.join("reciter_a_hafs_018.mp3");
    let f3 = dl_dir.join("reciter_b_hafs_067.mp3");
    fs::write(&f1, vec![0u8; 4096])?;
    fs::write(&f2, vec![0u8; 8192])?;
    fs::write(&f3, vec![0u8; 2048])?;

    engine.upsert_downloaded_surah(FfiDownloadedSurah {
        reciter_id: "reciter_a".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 18,
        local_path: "downloads/reciter_a_hafs_018.mp3".to_owned(),
        file_size_bytes: 8192,
        downloaded_at_ms: 3000,
    })?;
    engine.upsert_downloaded_surah(FfiDownloadedSurah {
        reciter_id: "reciter_a".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 1,
        local_path: "downloads/reciter_a_hafs_001.mp3".to_owned(),
        file_size_bytes: 4096,
        downloaded_at_ms: 3100,
    })?;
    engine.upsert_downloaded_surah(FfiDownloadedSurah {
        reciter_id: "reciter_b".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 67,
        local_path: "downloads/reciter_b_hafs_067.mp3".to_owned(),
        file_size_bytes: 2048,
        downloaded_at_ms: 3200,
    })?;

    let rows = engine.group_downloads_for_view()?;
    assert_eq!(rows.len(), 2);
    assert!(rows.iter().any(|r| matches!(
        r,
        FfiDownloadsListRow::ReciterGroup { group }
            if group.reciter_id == "reciter_a" && group.download_count == 2
    )));
    assert!(rows.iter().any(|r| matches!(
        r,
        FfiDownloadsListRow::SingleTrack { reciter_id, .. } if reciter_id == "reciter_b"
    )));

    let sorted_a = engine.downloads_for_reciter_sorted("reciter_a".to_owned())?;
    assert_eq!(
        sorted_a.iter().map(|d| d.surah_number).collect::<Vec<_>>(),
        vec![1, 18]
    );

    let docs_str = docs_dir.to_string_lossy().into_owned();
    let rotated = engine.build_reciter_downloads_queue_from_track(
        "reciter_a".to_owned(),
        18,
        "hafs".to_owned(),
        docs_str.clone(),
    )?;
    assert_eq!(
        rotated.iter().map(|q| q.surah_number).collect::<Vec<_>>(),
        vec![18, 1]
    );

    let shuffled = engine.build_downloads_shuffle_queue(None, docs_str.clone(), 99)?;
    assert_eq!(shuffled.len(), 3);
    assert_eq!(
        engine.compute_downloads_storage_bytes(docs_str.clone())?,
        14336
    );

    // Cache safe clear preserves protected entries (`bayaan-car`, `io.sentry`, `sentry`, `com.apple.nsurlsessiond`).
    fs::create_dir_all(caches_dir.join("bayaan-car"))?;
    fs::write(caches_dir.join("bayaan-car/cover.png"), vec![1u8; 512])?;
    fs::write(caches_dir.join("temp_thumb.jpg"), vec![2u8; 1024])?;
    let caches_str = caches_dir.to_string_lossy().into_owned();
    assert_eq!(engine.compute_cache_storage_bytes(caches_str.clone()), 1024);
    assert_eq!(engine.clear_cache_directory_safe(caches_str)?, 1024);
    assert!(caches_dir.join("bayaan-car/cover.png").exists());

    let bar = engine.compute_storage_bar_segments(FfiStorageUsageBreakdownInput {
        downloads_bytes: 1_000,
        uploads_bytes: 500,
        cache_bytes: 500,
        device_total_bytes: 100_000_000,
        device_free_bytes: 50_000_000,
        other_apps_bytes: 49_998_000,
    });
    assert!(bar.downloads_pct >= 2.0);
    let total_pct =
        bar.other_apps_pct + bar.downloads_pct + bar.uploads_pct + bar.cache_pct + bar.free_pct;
    assert!((total_pct - 100.0).abs() < 0.01);

    // 4. Uploads organize, orphan detection, ShareExtension handoff, cascade deletion & 7-category counts.
    let up_file = uploads_dir.join("rec_1.mp3");
    let orphan_file = uploads_dir.join("orphan.mp3");
    fs::write(&up_file, vec![3u8; 3000])?;
    fs::write(&orphan_file, vec![4u8; 700])?;
    engine.upsert_user_upload(FfiUserUpload {
        id: "upload_1".to_owned(),
        local_path: "user-recitations/rec_1.mp3".to_owned(),
        original_filename: "rec_1.mp3".to_owned(),
        title: Some("Original".to_owned()),
        reciter_id: Some("reciter_a".to_owned()),
        custom_reciter_id: None,
        surah_number: Some(18),
        start_verse: None,
        end_verse: None,
        duration_ms: Some(45_000),
        rewayah: Some("hafs".to_owned()),
        style: None,
        is_personal: true,
        upload_type: Some(FfiUserUploadType::Surah),
        category: None,
        recording_type: None,
        created_at_ms: 4000,
        updated_at_ms: 4000,
    })?;
    engine.record_listening_history(
        FfiListeningHistoryEntry {
            id: "lh_upload_1".to_owned(),
            reciter_id: "reciter_a".to_owned(),
            rewayat_id: Some("hafs".to_owned()),
            surah_number: Some(18),
            position_ms: 10_000,
            duration_ms: 45_000,
            is_user_upload: true,
            user_recitation_id: Some("upload_1".to_owned()),
            title_override: None,
            artist_override: None,
            play_count: 1,
            updated_at_ms: 4100,
        },
        // @ai-start
        // The upload's own play makes its row; a position report alone does not, as in RN.
        true,
        // @ai-end
    )?;

    // Exact 7-category Collection counts (zero Highlights category).
    let counts = engine.collection_counts()?;
    assert_eq!(counts.playlists, 1);
    assert_eq!(counts.favorite_reciters, 2);
    assert_eq!(counts.downloads, 3);
    assert_eq!(counts.loved_surahs, 2);
    assert_eq!(counts.bookmarks, 2);
    assert_eq!(counts.notes, 1);
    assert_eq!(counts.uploads, 1);

    let organized = engine
        .organize_user_upload(
            "upload_1".to_owned(),
            FfiUserUploadOrganizeUpdate {
                upload_type: FfiUploadTypePatch::Set {
                    value: FfiUserUploadType::Other,
                },
                title: FfiStringPatch::Set {
                    value: "Jumuah Khutbah".to_owned(),
                },
                category: FfiUploadCategoryPatch::Set {
                    value: FfiUserUploadCategory::Lecture,
                },
                surah_number: FfiU16Patch::Clear,
                ..FfiUserUploadOrganizeUpdate::default()
            },
            4200,
        )?
        .ok_or("expected organized upload")?;
    assert_eq!(organized.upload_type, Some(FfiUserUploadType::Other));
    assert_eq!(organized.title.as_deref(), Some("Jumuah Khutbah"));
    assert_eq!(engine.list_other_user_uploads()?.len(), 1);

    let orphan_report = engine.detect_orphan_upload_files(docs_str.clone())?;
    assert_eq!(orphan_report.orphan_paths.len(), 1);
    assert_eq!(orphan_report.orphan_bytes, 700);
    assert_eq!(orphan_report.tracked_file_count, 1);
    assert!(engine.upload_requires_large_file_warning(101 * 1024 * 1024));
    assert!(!engine.upload_requires_large_file_warning(10 * 1024 * 1024));

    // ShareExtension handoff parsing + nonce dedup + post-import routing.
    let handoff = engine.parse_share_extension_handoff(
        Some("bayaan://dataUrl=bayaanShareKey?nonce=abc-123".to_owned()),
        r#"[{"path":"/tmp/clip.mp3","mimeType":"audio/mpeg","fileName":"clip.mp3","fileSize":1234},{"path":"/tmp/pic.png","mimeType":"image/png"}]"#.to_owned(),
    )?;
    assert_eq!(handoff.audio_files.len(), 1);
    assert_eq!(handoff.skipped_non_audio_count, 1);
    assert!(engine.record_share_extension_handoff("h1".to_owned(), handoff.clone(), 5000)?);
    assert!(!engine.record_share_extension_handoff("h2".to_owned(), handoff, 5001)?);
    assert_eq!(engine.list_pending_share_extension_handoffs()?.len(), 1);
    assert!(engine.mark_share_extension_handoff_processed("h1".to_owned(), 5002)?);
    assert!(engine.list_pending_share_extension_handoffs()?.is_empty());
    assert_eq!(
        engine.share_extension_post_import_action(vec!["upload_1".to_owned()]),
        FfiShareExtensionPostImportAction::OpenOrganizeSheet {
            upload_id: "upload_1".to_owned(),
        }
    );

    // Cascade deletion cleans up Loved, Playlist tracks, and Listening History!
    let cascade = engine.delete_user_uploads_cascade(vec!["upload_1".to_owned()])?;
    assert_eq!(cascade.uploads_deleted, 1);
    assert_eq!(cascade.loved_removed, 1);
    assert_eq!(cascade.playlist_items_removed, 1);
    assert_eq!(cascade.listening_history_removed, 1);

    // Delete reciter downloads & files.
    let del_report = engine.delete_reciter_downloads_and_files("reciter_a".to_owned(), docs_str)?;
    assert_eq!(del_report.deleted_files, 2);
    assert!(!f1.exists() && !f2.exists());
    assert!(f3.exists());

    // 5. Share Card Studio (2 themes #f4f3ec/#050b10, dynamic-height 1080px, URLs & citations).
    let light_colors = studio_share_card_colors(false);
    let dark_colors = studio_share_card_colors(true);
    assert_eq!(light_colors.background_hex, "#f4f3ec");
    assert_eq!(dark_colors.background_hex, "#050b10");
    assert_eq!(studio_qcf_surah_name_char(1).as_deref(), Some("\u{FC45}"));
    assert_eq!(
        studio_add_verse_marker("قل هو الله أحد ١".to_owned()),
        "قل هو الله أحد \u{06DD}١"
    );
    assert_eq!(
        studio_add_verse_marker("قل هو الله أحد \u{06DD}١".to_owned()),
        "قل هو الله أحد \u{06DD}١"
    );

    let studio_plan = plan_studio_share_card(FfiStudioShareCardRequest {
        verses: vec![
            FfiStudioVerseEntry {
                surah_number: 1,
                verse_key: "1:1".to_owned(),
                text: "بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ ١".to_owned(),
                basmallah_text: Some("بِسۡمِ ٱللَّهِ".to_owned()),
            },
            FfiStudioVerseEntry {
                surah_number: 2,
                verse_key: "2:255".to_owned(),
                text: "ٱللَّهُ لَا إِلَٰهَ إِلَّا هُوَ ٱلۡحَيُّ ٱلۡقَيُّومُ ٢٥٥".to_owned(),
                basmallah_text: Some("بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ".to_owned()),
            },
        ],
        canvas_width: 1080.0,
        is_dark_mode: false,
        show_watermark: true,
        show_basmallah: true,
        rewayah_slug: "warsh".to_owned(),
        rewayah_short_label: Some("Warsh".to_owned()),
        watermark_text: "Bayaan".to_owned(),
        metrics: FfiStudioHostMetrics::default(),
    });
    assert!((studio_plan.width - 1080.0).abs() < 0.01);
    assert!((studio_plan.content_width - 960.0).abs() < 0.01);
    assert_eq!(studio_plan.colors.background_hex, "#f4f3ec");
    assert_eq!(studio_plan.sections.len(), 2);
    // Surah 1 excludes Basmallah; Surah 2 includes Basmallah with OpenType basm=1!
    assert!(studio_plan.sections[0].basmallah.is_none());
    let basm = studio_plan.sections[1]
        .basmallah
        .as_ref()
        .ok_or("expected basmallah on surah 2")?;
    assert!(basm.opentype_basm_feature);
    assert!(studio_plan.sections[1].name_recolor_src_in);
    assert!(
        studio_plan.sections[1]
            .verse_runs
            .iter()
            .any(|r| r.is_ayah_space)
    );
    // Non-Hafs Warsh label rendered above centered watermark.
    assert_eq!(
        studio_plan.rewayah_label.as_ref().map(|r| r.text.as_str()),
        Some("Warsh")
    );
    assert!(studio_plan.watermark.is_some());

    // Rewayah-aware engine helper populates short label & canonical slug automatically.
    let warsh_plan = engine.plan_studio_share_card_for_rewayah(
        RewayahId::Warsh,
        FfiStudioShareCardRequest {
            verses: vec![FfiStudioVerseEntry {
                surah_number: 112,
                verse_key: "112:1".to_owned(),
                text: "قُلۡ هُوَ ٱللَّهُ أَحَدٌ ١".to_owned(),
                basmallah_text: None,
            }],
            canvas_width: 1080.0,
            is_dark_mode: true,
            show_watermark: true,
            show_basmallah: true,
            rewayah_slug: String::new(),
            rewayah_short_label: None,
            watermark_text: "Bayaan".to_owned(),
            metrics: FfiStudioHostMetrics::default(),
        },
    );
    assert_eq!(warsh_plan.colors.background_hex, "#050b10");
    assert!(warsh_plan.rewayah_label.is_some());

    // App-wide URL & Share-as-Text builders.
    assert_eq!(
        share_reciter_url("alafasy".to_owned()),
        "https://app.thebayaan.com/reciter/alafasy"
    );
    assert_eq!(
        share_recitation_url("alafasy".to_owned(), 18, Some("warsh".to_owned()), Some(42)),
        "https://app.thebayaan.com/reciter/alafasy/18?rewayah=warsh&t=42"
    );
    assert_eq!(
        share_surah_url(18, Some(10)),
        "https://app.thebayaan.com/quran/18?v=10"
    );
    let verse_url = share_verse_url(2, 255, true, Some("warsh".to_owned()));
    assert_eq!(
        verse_url,
        "https://app.thebayaan.com/quran/2/255?theme=light&rewayah=warsh"
    );
    assert_eq!(
        share_anchor_url("2:255:3".to_owned(), false, Some("warsh".to_owned())).as_deref(),
        Some("https://app.thebayaan.com/quran/2/255?rewayah=warsh&word=3")
    );
    assert_eq!(
        share_mushaf_url(42, true),
        "https://app.thebayaan.com/mushaf/42?theme=light"
    );
    assert_eq!(
        share_adhkar_url("morning-adhkar".to_owned()),
        "https://app.thebayaan.com/adhkar/morning-adhkar"
    );
    assert_eq!(
        share_dhikr_url("morning-adhkar".to_owned(), "d1".to_owned()),
        "https://app.thebayaan.com/adhkar/morning-adhkar/d1"
    );
    assert_eq!(
        share_infer_content_type(verse_url.clone()),
        FfiShareUrlContentType::Verse
    );
    assert_eq!(share_extract_surah_id_from_url(verse_url), Some(2));
    assert_eq!(
        share_format_quran_text_citation(
            "2:255".to_owned(),
            Some("warsh".to_owned()),
            Some("Warsh".to_owned())
        ),
        "Quran 2:255 \u{00B7} Warsh"
    );
    let share_msg = share_format_as_text_message(
        vec!["ٱللَّهُ لَا إِلَٰهَ إِلَّا هُوَ".to_owned()],
        Some("Allah - there is no deity except Him.".to_owned()),
        "2:255".to_owned(),
        Some("hafs".to_owned()),
        None,
    );
    assert!(share_msg.ends_with("-- Quran 2:255"));

    Ok(())
}

#[test]
fn m5_m6_m7_repair_r1_end_to_end_remediation_invariants() -> TestResult {
    let temp = TempDirGuard::new("r1_invariants")?;
    let docs_dir = temp.path().join("Documents");
    fs::create_dir_all(&docs_dir)?;
    let user_db_path = temp.path().join("user.db");

    let bayaan_data =
        PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../ios/BayaanApp/Resources/bayaan_data");
    if !bayaan_data.is_dir() {
        eprintln!(
            "skipping external fixture test (path not present in CI): ios/BayaanApp/Resources/bayaan_data"
        );
        return Ok(());
    }

    let engine = BayaanEngine::open_fast(
        bayaan_data.to_string_lossy().into_owned(),
        Some(user_db_path.to_string_lossy().into_owned()),
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )?;

    // ── M5-B1: build_surah_list_items sorts surah_ids_override for Asc/Desc/Revelation ──
    let subset = vec![1, 2, 18, 96, 114];
    let desc_built =
        engine.build_surah_list_items(FfiSurahSortMode::Desc, Some(subset.clone()), true, 1, false);
    let desc_ids: Vec<u16> = desc_built
        .items
        .iter()
        .flat_map(|row| match row {
            FfiSurahListRow::SurahRow { surah_ids, .. } => surah_ids.clone(),
            FfiSurahListRow::JuzHeader { .. } => Vec::new(),
        })
        .collect();
    assert_eq!(desc_ids, vec![114, 96, 18, 2, 1]);

    let rev_built = engine.build_surah_list_items(
        FfiSurahSortMode::Revelation,
        Some(subset.clone()),
        true,
        1,
        true,
    );
    let rev_ids: Vec<u16> = rev_built
        .items
        .iter()
        .flat_map(|row| match row {
            FfiSurahListRow::SurahRow { surah_ids, .. } => surah_ids.clone(),
            FfiSurahListRow::JuzHeader { .. } => Vec::new(),
        })
        .collect();
    assert_eq!(rev_ids.first().copied(), Some(96)); // Al-'Alaq revealed first
    assert!(rev_built.sticky_indices.is_empty());

    let relevance_built =
        engine.build_surah_list_items_preserving_order(vec![18, 1, 114], true, 1, false);
    let rel_ids: Vec<u16> = relevance_built
        .items
        .iter()
        .flat_map(|row| match row {
            FfiSurahListRow::SurahRow { surah_ids, .. } => surah_ids.clone(),
            FfiSurahListRow::JuzHeader { .. } => Vec::new(),
        })
        .collect();
    assert_eq!(rel_ids, vec![18, 1, 114]);

    // ── M5-B2: get_reciter_by_slug resolves RECITER_MERGES (`yaser-salamah` -> `yasser-salamah`) ──
    let merged = engine
        .get_reciter_by_slug("yaser-salamah".to_owned())?
        .ok_or("expected yaser-salamah to resolve via RECITER_MERGES")?;
    assert_eq!(merged.slug, "yasser-salamah");
    assert!(!merged.rewayat.is_empty());

    // ── M5-B3 & M5-M4: Canonical Qira'at registry & exact filtering across all 224 reciters ──
    let teachers = engine.qiraat_teachers();
    assert_eq!(teachers.len(), 10);
    assert_eq!(teachers[0].key, "Nafi'");
    assert_eq!(teachers[4].key, "Asim");
    assert_eq!(teachers[9].key, "Khalaf al-Bazzar");

    let yaqub_students = engine.qiraat_students_for_teacher("Ya'qub".to_owned())?;
    assert!(yaqub_students.iter().any(|s| s == "Ruwais and Rawh"));
    let yaqub_reciters = engine.browse_reciters(
        FfiBrowseRecitersFilter {
            teacher: Some("Ya'qub".to_owned()),
            student: Some("Ruwais and Rawh".to_owned()),
            ..FfiBrowseRecitersFilter::default()
        },
        false,
        None,
    )?;
    assert_eq!(yaqub_reciters.len(), 2);

    let abu_amr_duri = engine.browse_reciters(
        FfiBrowseRecitersFilter {
            teacher: Some("Abu Amr".to_owned()),
            student: Some("Al-Duri".to_owned()),
            ..FfiBrowseRecitersFilter::default()
        },
        false,
        None,
    )?;
    assert_eq!(abu_amr_duri.len(), 5);
    assert!(
        abu_amr_duri
            .iter()
            .all(|r| !r.name.contains("Abdulrasheed Soufi")),
        "Abdulrasheed Soufi only recites Assosi and must NOT match Abu Amr / Al-Duri"
    );

    let ibn_kathir_qunbul = engine.browse_reciters(
        FfiBrowseRecitersFilter {
            teacher: Some("Ibn Kathir".to_owned()),
            student: Some("Qunbul".to_owned()),
            ..FfiBrowseRecitersFilter::default()
        },
        false,
        None,
    )?;
    assert_eq!(ibn_kathir_qunbul.len(), 1);
    assert!(
        ibn_kathir_qunbul
            .iter()
            .all(|r| !r.name.contains("Mohammad Al-Abdullah")),
        "Albizi and Qunbol alias maps to Al-Bazzi, not Qunbul"
    );

    let chips = engine.available_rewayat_chips()?;
    assert!(!chips.is_empty());
    assert!(chips.iter().all(|c| c.reciter_count > 0));

    // Verify BrowseReciters sort modes (`Featured` / `Alphabetical` / `Favorites`)
    engine.set_favorite_reciters_batch(vec![merged.id.clone()], 1_000)?;
    let fav_sorted = engine.browse_reciters(
        FfiBrowseRecitersFilter {
            sort_by: FfiReciterBrowseSortMode::Favorites,
            ..FfiBrowseRecitersFilter::default()
        },
        false,
        None,
    )?;
    assert_eq!(
        fav_sorted.first().map(|r| r.id.as_str()),
        Some(merged.id.as_str())
    );

    // ── M5-M1, M5-M2, M5-B4: root_query_string, root hides catalog_hits, Surah of the Day & last_read ──
    assert_eq!(
        engine.root_query_string("ر ح م".to_owned(), Some("root".to_owned())),
        "root:ر ح م"
    );
    assert_eq!(
        engine.root_query_string("ر   ح   م".to_owned(), Some("جذر".to_owned())),
        "جذر:ر ح م"
    );
    let root_univ = engine.search_universal("root:ر ح م".to_owned(), None)?;
    assert!(
        matches!(root_univ.quran_outcome, FfiQuranSearchOutcome::Root { .. }),
        "expected root outcome for explicit root:ر ح م"
    );
    assert!(
        root_univ.catalog_hits.is_empty(),
        "root search outcomes MUST hide catalog hits"
    );
    if let FfiQuranSearchOutcome::Root {
        result: Some(root_res),
        ..
    } = root_univ.quran_outcome
    {
        assert!(!root_res.hits.is_empty());
        assert!(root_res.hits.iter().all(|h| !h.matches.is_empty()));
        let lemma_id = root_res.lemmas.first().map(|l| l.id);
        let narrowed = engine.search_root_by_id(root_res.root.id, lemma_id)?;
        assert!(!narrowed.hits.is_empty());
        assert!(narrowed.hits.iter().all(|h| !h.matches.is_empty()));
    }

    let jan1 = FfiLocalTimeContext {
        now_unix_ms: 1_767_225_600_000,
        local_ymd: "2026-01-01".to_owned(),
        local_hour: 9,
        local_weekday: 5,
        tz_offset_minutes: 0,
    };
    assert_eq!(engine.surah_of_the_day(jan1.clone())?, 2);
    assert_eq!(engine.last_read_surah_for_page(440, None), 36);
    assert_eq!(engine.last_read_surah_for_page(440, Some(35)), 35);

    // ── M6-MAJOR-4: Production startup adhkar.json verifies v9 SHA-256 automatically ──
    assert!(engine.adhkar_is_verified_v9()?);

    // ── M6-BLOCKER-1: Restored session strictly coerces status = Paused + re-hydrates items ──
    let queue =
        engine.adhkar_build_play_all_queue_for_super_category("morning-adhkar".to_owned())?;
    let started = engine
        .adhkar_reduce_session(None, FfiAdhkarSessionEvent::PressPlayAll { queue }, 10_000)
        .ok_or("expected started session")?;
    let mut playing = engine
        .adhkar_reduce_session(
            Some(started.clone()),
            FfiAdhkarSessionEvent::PlayStarted {
                token: started.track_token,
            },
            11_000,
        )
        .ok_or("expected playing session")?;
    playing.position_sec = 12.5;
    assert_eq!(playing.status, FfiAdhkarPlaybackStatus::Playing);

    let reduced_restored = engine
        .adhkar_reduce_session(
            None,
            FfiAdhkarSessionEvent::Restored {
                session: Some(playing.clone()),
            },
            12_000,
        )
        .ok_or("expected restored session")?;
    assert_eq!(reduced_restored.status, FfiAdhkarPlaybackStatus::Paused);

    let hydrated = engine
        .adhkar_restore_session(playing, 0, 15_000)?
        .ok_or("expected hydrated restored session")?;
    assert_eq!(hydrated.status, FfiAdhkarPlaybackStatus::Paused);
    assert!((hydrated.position_sec - 12.5).abs() < 0.01);

    // ── M6-BLOCKER-3: Tasbeeh single-item reset preserves target_count & never increments 0 -> 1 ──
    let inc1 = engine.increment_adhkar_progress(
        "morning-adhkar:76".to_owned(),
        jan1.clone(),
        33,
        false,
    )?;
    assert_eq!(inc1.count, 1);
    assert_eq!(inc1.target_count, 33);
    engine.reset_adhkar_progress("morning-adhkar:76".to_owned(), jan1.clone())?;
    let after_reset = engine.increment_adhkar_progress(
        "morning-adhkar:76".to_owned(),
        jan1.clone(),
        33,
        false,
    )?;
    assert_eq!(after_reset.count, 1);
    assert_eq!(after_reset.target_count, 33);
    // Resetting an untouched key stays at 0 (does not create a completed count=1 row)
    engine.reset_adhkar_progress("untouched:999".to_owned(), jan1.clone())?;
    let summary = engine.get_adhkar_daily_summary(jan1)?;
    assert!(
        !summary
            .entries
            .iter()
            .any(|e| e.dhikr_key == "untouched:999")
    );

    // ── M6-BLOCKER-4: All 55 Quran-mapped Adhkar rows resolve exact Hafs Digital Khatt words ──
    for mapped_id in bayaan_content::all_quran_mapped_dhikr_ids() {
        let resolved = engine
            .adhkar_resolved_quran_passages(mapped_id.to_owned())?
            .ok_or_else(|| {
                format!("expected resolved Quran passages for mapped dhikr '{mapped_id}'")
            })?;
        assert_eq!(resolved.spans.len(), resolved.resolved_texts.len());
        assert!(
            resolved.resolved_texts.iter().all(|t| !t.trim().is_empty()),
            "mapped dhikr '{mapped_id}' resolved empty Digital Khatt text"
        );
    }
    let kursi = engine
        .adhkar_resolved_quran_passages("75".to_owned())?
        .ok_or("expected resolved passage for 75")?;
    assert_eq!(kursi.resolved_texts.len(), 1);
    assert!(kursi.resolved_texts[0].contains('\u{06DD}'));
    let quls = engine
        .adhkar_resolved_quran_passages("76".to_owned())?
        .ok_or("expected resolved passages for 76")?;
    assert_eq!(quls.resolved_texts.len(), 3);
    assert!(quls.resolved_texts.iter().all(|t| t.contains('\u{06DD}')));
    let partial_safa = engine
        .adhkar_resolved_quran_passages("236".to_owned())?
        .ok_or("expected resolved partial passage for 236")?;
    assert!(!partial_safa.resolved_texts[0].is_empty());
    assert!(!partial_safa.resolved_texts[0].contains('\u{06DD}'));

    // ── M6-MAJOR-3 & M6-MINOR-1: get_adhkar_by_ids + translation segmentation & copy text ──
    let fetched = engine.get_adhkar_by_ids(vec!["76".to_owned(), "75".to_owned()])?;
    assert_eq!(
        fetched.iter().map(|d| d.id.as_str()).collect::<Vec<_>>(),
        vec!["76", "75"]
    );
    let trans_segs = engine.adhkar_segment_translation(
        "([Soorah al-Ikhlaas (112)] Say: He is Allah, the One ( 1 )) (Three times)".to_owned(),
    );
    assert!(
        trans_segs
            .iter()
            .any(|s| s.kind == FfiAdhkarTranslationSegmentKind::Reference)
    );
    assert!(
        trans_segs
            .iter()
            .any(|s| s.kind == FfiAdhkarTranslationSegmentKind::Dhikr)
    );
    let trans_copy = engine.adhkar_translation_copy_text(
        "([Soorah al-Ikhlaas (112)] Say: He is Allah, the One ( 1 )) (Three times)".to_owned(),
    );
    assert!(trans_copy.contains("Say: He is Allah, the One"));
    assert!(!trans_copy.contains("Three times"));
    assert!(!trans_copy.contains("112"));

    // ── M7-B1: download_on_completed automatically persists SurahAudio into UserDb.downloaded_surahs ──
    let dl_plan = engine.download_plan_surah_with_server(
        "https://server8.mp3quran.net/afs".to_owned(),
        "mishary-rashid-alafasy".to_owned(),
        Some("hafs".to_owned()),
        1,
        docs_dir.to_string_lossy().into_owned(),
    )?;
    let spec = dl_plan
        .specs
        .first()
        .ok_or("expected surah download spec")?;
    let _ = engine.download_enqueue_plan(dl_plan.clone())?;
    let _ = engine.download_mark_started(spec.task_id.clone())?;
    fs::write(&spec.part_path, vec![0xFFu8; 2048])?;
    let _ = engine.download_on_completed(spec.task_id.clone(), Some(2048))?;
    let dls = engine.list_downloaded_surahs()?;
    assert_eq!(dls.len(), 1);
    assert_eq!(dls[0].reciter_id, "mishary-rashid-alafasy");
    assert_eq!(dls[0].rewayat_id, "hafs");
    assert_eq!(dls[0].surah_number, 1);
    assert_eq!(dls[0].file_size_bytes, 2048);
    assert_eq!(engine.collection_counts()?.downloads, 1);

    // ── M7-B5: Share Card Studio preserves rewayah-accurate ayah-end markers & font selection ──
    let hafs_share = engine.get_verse_share_text(RewayahId::Hafs, VerseKey::new(2, 3)?)?;
    assert!(
        hafs_share.ends_with("\u{06DD}٣"),
        "Hafs 2:3 share text must end with ayah rosette 3, got: {hafs_share}"
    );
    let warsh_share = engine.get_verse_share_text(RewayahId::Warsh, VerseKey::new(2, 3)?)?;
    assert!(
        warsh_share.ends_with("\u{06DD}٢"),
        "Warsh 2:3 share text must end with Warsh ayah rosette 2, got: {warsh_share}"
    );

    // Even when a caller passes stripped verse text (without trailing digits),
    // plan_studio_share_card_for_rewayah restores the rewayah-accurate ayah-end marker!
    let stripped_hafs = engine.get_verse_arabic_text(RewayahId::Hafs, VerseKey::new(2, 3)?)?;
    let auto_plan = engine.plan_studio_share_card_for_rewayah(
        RewayahId::Hafs,
        FfiStudioShareCardRequest {
            verses: vec![FfiStudioVerseEntry {
                surah_number: 2,
                verse_key: "2:3".to_owned(),
                text: stripped_hafs,
                basmallah_text: None,
            }],
            canvas_width: 1080.0,
            is_dark_mode: false,
            show_watermark: true,
            show_basmallah: true,
            rewayah_slug: String::new(),
            rewayah_short_label: None,
            watermark_text: "made with Bayaan".to_owned(),
            metrics: FfiStudioHostMetrics::default(),
        },
    );
    assert!(
        auto_plan.sections[0].verse_text.contains("\u{06DD}٣"),
        "Studio plan must contain ayah-end rosette 3 even when given stripped text"
    );
    assert!(
        auto_plan.sections[0]
            .verse_runs
            .iter()
            .any(|r| r.is_ayah_space)
    );
    // @ai-start
    // Warsh reads Hafs 4:44 on into 4:45 as its verse 44, so 4:44 ends without a number.
    let mut verses = Vec::new();
    for ayah in [44, 45] {
        verses.push(FfiStudioVerseEntry {
            surah_number: 4,
            verse_key: format!("4:{ayah}"),
            text: engine.get_verse_arabic_text(RewayahId::Warsh, VerseKey::new(4, ayah)?)?,
            basmallah_text: None,
        });
    }
    let merged_plan = engine.plan_studio_share_card_for_rewayah(
        RewayahId::Warsh,
        FfiStudioShareCardRequest {
            verses,
            canvas_width: 1080.0,
            is_dark_mode: false,
            show_watermark: true,
            show_basmallah: true,
            rewayah_slug: String::new(),
            rewayah_short_label: None,
            watermark_text: "made with Bayaan".to_owned(),
            metrics: FfiStudioHostMetrics::default(),
        },
    );
    let merged_text = &merged_plan.sections[0].verse_text;
    assert_eq!(merged_text.matches('\u{06DD}').count(), 1, "{merged_text}");
    assert!(merged_text.ends_with("\u{06DD}٤٤"), "{merged_text}");
    // @ai-end
    assert_eq!(
        engine.studio_font_filename_for_rewayah(RewayahId::Hafs, Some(MushafScript::Madani1405)),
        "DigitalKhattQuranicV1.otf"
    );
    assert_eq!(
        engine.studio_font_filename_for_rewayah(RewayahId::Hafs, Some(MushafScript::IndoPak)),
        "DigitalKhattIndoPak.otf"
    );
    assert_eq!(
        engine.studio_font_filename_for_rewayah(RewayahId::Warsh, Some(MushafScript::IndoPak)),
        "DigitalKhattFont.otf"
    );

    Ok(())
}
