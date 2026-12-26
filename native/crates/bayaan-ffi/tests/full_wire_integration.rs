//! Comprehensive integration tests verifying all newly wired FFI engines:
//! - Dynamic asset reloading (`bayaan_data/` and `assets-linked/` layouts)
//! - `bayaan-content`: Adhkar (29 super-categories + Tasbih), Reciters, Translations, Tafseer, Recommended
//! - `bayaan-mushaf` Wave 1: OpenType shaping, Tajweed spans, Decorations, Spreads, VbV, Auto-scroll
//! - `bayaan-db` v2 `UserDb` + `RKStorage` & JSON bundle migration
//! - `bayaan-hifz`: `FfiHifzEngine` + Share Card layout planner

#![deny(clippy::unwrap_used)]

use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, FfiCustomReciter, FfiDownloadPackKind, FfiDownloadPackRecord,
    FfiDownloadStatus, FfiFavoriteReciter, FfiFlatBookmark, FfiHifzEngine, FfiHifzMistakeKind,
    FfiHifzMode, FfiHifzWordStatus, FfiHifzWordVisibility, FfiHighlightColor, FfiKhatmahPlan,
    FfiListeningHistoryEntry, FfiMemoryTier, FfiPlaylistTrack, FfiReciterCollectionKind,
    FfiShareCardAspect, FfiShareCardRequest, FfiShareCardTheme, FfiShareTextMeasure,
    FfiShareThemeMode, FfiUserPlaylist, FfiUserUpload, FfiUserUploadCategory, FfiUserUploadType,
    default_engine_config, list_share_reading_themes, plan_share_card, share_canvas_size,
    share_format_citation, share_resolve_theme, share_starburst_path_data, wrap_share_words,
};
use bayaan_models::{LanguageCode, MushafScript, RecitationStyle, RewayahId, VerseKey, VerseNote};
use rusqlite::Connection;

struct TempDirGuard {
    path: PathBuf,
}

impl TempDirGuard {
    fn new(label: &str) -> Self {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir = std::env::temp_dir().join(format!(
            "bayaan_ffi_wire_{label}_{}_{nanos}",
            std::process::id()
        ));
        fs::create_dir_all(&dir).expect("create temp dir");
        Self { path: dir }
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
            "evening-adhkar": {"d1": "adhkar_evening_override.mp3"}
        },
        "adhkar": [
            {
                "id": "d1",
                "category_id": "27",
                "category_name": "Morning & Evening",
                "arabic": "أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ",
                "translation": "We have reached the morning and at this very time all sovereignty belongs to Allah",
                "transliteration": "Asbahna wa asbahal-mulku lillah",
                "instruction": "Recite once in the morning",
                "repeat_count": 1,
                "audio_file": "adhkar_morning_1.mp3",
                "audio_url": "https://cdn.thebayaan.com/adhkar/1.mp3",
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
                "audio_file": "adhkar_morning_2.mp3",
                "order_index": 2
            },
            {
                "id": "d3",
                "category_id": "99",
                "category_name": "Before Sleeping",
                "arabic": "بِاسْمِكَ اللَّهُمَّ أَمُوتُ وَأَحْيَا",
                "translation": "In Your name O Allah, I die and I live",
                "transliteration": "Bismika Allahumma amutu wa ahya",
                "instruction": "Recite before sleep",
                "repeat_count": 1,
                "order_index": 1
            }
        ]
    }"#
}

fn sample_reciters_json() -> &'static str {
    r#"[
        {
            "id": "alafasy",
            "name": "Mishary Rashid Alafasy",
            "name_ar": "مشاري راشد العفاسي",
            "slug": "mishary-rashid-alafasy",
            "image_url": "https://cdn.thebayaan.com/reciters/alafasy.jpg",
            "rewayat": [
                {
                    "id": "alafasy-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://server8.mp3quran.net/afs",
                    "surah_total": 114,
                    "surah_list": [1, 2, 18, 36, 67, 112, 113, 114]
                }
            ]
        },
        {
            "id": "husary",
            "name": "Mahmoud Khalil Al-Husary",
            "name_ar": "محمود خليل الحصري",
            "slug": "mahmoud-khalil-al-husary",
            "rewayat": [
                {
                    "id": "husary-warsh",
                    "name": "Warsh A'n Nafei",
                    "style": "Murattal",
                    "server": "https://server13.mp3quran.net/husr/Rewayat-Warsh-A-n-Nafei",
                    "surah_total": 114,
                    "surah_list": [1, 2, 114]
                },
                {
                    "id": "husary-mujawwad",
                    "name": "Hafs A'n Assem",
                    "style": "Mujawwad",
                    "server": "https://server13.mp3quran.net/husr/Almusshaf-Al-Mojawwad",
                    "surah_total": 114,
                    "surah_list": [1, 2]
                }
            ]
        }
    ]"#
}

#[test]
fn synthetic_reload_assets_dir_and_content_engines() {
    let tmp = TempDirGuard::new("content_reload");
    let data_root = tmp.path().join("bayaan_data");
    let locales_en = data_root.join("locales").join("en");
    let data_dir = data_root.join("data");
    fs::create_dir_all(&locales_en).expect("locales en");
    fs::create_dir_all(&data_dir).expect("data dir");
    fs::create_dir_all(data_root.join("databases")).expect("databases dir");
    fs::create_dir_all(data_root.join("fonts")).expect("fonts dir");

    fs::write(locales_en.join("common.json"), r#"{"ok":"Reloaded OK"}"#).expect("write locale");
    fs::write(data_dir.join("adhkar.json"), sample_adhkar_json()).expect("write adhkar");
    fs::write(
        data_dir.join("reciters-fallback.json"),
        sample_reciters_json(),
    )
    .expect("write reciters");
    fs::write(
        data_dir.join("saheeh.json"),
        r#"{"1:1":{"t":"In the name of Allāh,<sup foot_note=\"1\">1</sup> the Merciful.","f":{"1":"Footnote one"}}}"#,
    )
    .expect("write saheeh");
    fs::write(
        data_dir.join("ibn-kathir-tafseer-compact.json"),
        r#"[{"s":1,"f":1,"t":1,"text":"<p>In the name of Allah commentary.</p>"}]"#,
    )
    .expect("write ibn kathir");

    let user_db_path = tmp.path().join("bayaan_user.db");
    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(user_db_path.to_string_lossy().into_owned()),
        ..default_engine_config()
    })
    .expect("boot empty engine");

    // Hot-reload full bayaan_data/ layout without restarting
    let report = engine
        .reload_assets_dir(data_root.to_string_lossy().into_owned(), None)
        .expect("reload bayaan_data");
    assert!(report.locales_loaded);
    assert!(report.adhkar_loaded);
    assert_eq!(report.adhkar_count, 3);
    assert!(report.reciters_loaded);
    assert_eq!(report.reciters_count, 2);
    // @ai-start
    assert_eq!(report.bundled_translations_imported, 0);
    assert_eq!(engine.import_bundled_editions(None).expect("editions"), 2);
    let report = engine.asset_status().expect("status");
    // @ai-end
    assert_eq!(report.bundled_translations_imported, 1);
    assert_eq!(report.bundled_tafaseer_imported, 1);
    assert_eq!(engine.translate("common:ok".into()), "Reloaded OK");

    // 1. Adhkar 29 super-categories + audio override + Tasbih
    let supers = engine
        .list_adhkar_super_categories()
        .expect("super categories");
    assert_eq!(supers.len(), 29);

    let morning = engine
        .get_adhkar_for_super_category("morning-adhkar".into())
        .expect("morning adhkar");
    assert_eq!(morning.total_items, 2);

    let evening_audio = engine
        .resolve_adhkar_audio(Some("evening-adhkar".into()), "d1".into())
        .expect("resolve audio")
        .expect("audio ref");
    assert_eq!(
        evening_audio.audio_file.as_deref(),
        Some("adhkar_evening_override.mp3")
    );

    let search = engine.search_adhkar("سُبْحَانَ".into()).expect("search adhkar");
    assert!(!search.adhkar.is_empty());

    let t1 = engine
        .increment_tasbih(
            "d2".into(),
            Some("morning-adhkar".into()),
            "2026-12-06".into(),
            1000,
        )
        .expect("tap 1");
    assert_eq!(t1.count, 1);
    assert!(!t1.completed);
    let _ = engine
        .increment_tasbih(
            "d2".into(),
            Some("morning-adhkar".into()),
            "2026-12-06".into(),
            2000,
        )
        .expect("tap 2");
    let t3 = engine
        .increment_tasbih(
            "d2".into(),
            Some("morning-adhkar".into()),
            "2026-12-06".into(),
            3000,
        )
        .expect("tap 3");
    assert!(t3.completed);

    let daily = engine
        .get_tasbih_daily_progress("morning-adhkar".into(), "2026-12-06".into())
        .expect("daily progress");
    assert_eq!(daily.completed_items, 1);
    assert_eq!(daily.total_taps, 3);
    assert_eq!(
        engine
            .get_tasbih_stats("2026-12-06".into())
            .expect("stats")
            .today_total_taps,
        3
    );
    engine
        .reset_tasbih(
            "d2".into(),
            Some("morning-adhkar".into()),
            "2026-12-06".into(),
            4000,
        )
        .expect("reset");

    // 2. Reciters Catalog + hot-merge + URL builders + System Playlists
    let merged = engine
        .load_reciters_json(
            r#"{"data":[{"id":"minshawi","name":"Mohamed Siddiq Al-Minshawi","rewayat":[{"id":"minshawi-murattal","name":"Hafs","style":"Murattal","server":"https://server10.mp3quran.net/minsh","surah_total":114,"surah_list":[1,2]}]},{"id":"bandar","name":"Bandar Balilah","rewayat":[{"id":"bandar-hafs","name":"Hafs","style":"Murattal","server":"https://server6.mp3quran.net/balilah","surah_total":114,"surah_list":[1,2]}]}]}"#.into(),
        )
        .expect("hot merge live reciters JSON");
    assert_eq!(merged, 4);
    assert!(
        engine
            .get_reciter("minshawi".into())
            .expect("get_reciter")
            .is_some()
    );

    engine
        .add_favorite_reciter(FfiFavoriteReciter {
            reciter_id: "husary".into(),
            rewayat_id: Some("husary-warsh".into()),
            created_at_ms: 5000,
        })
        .expect("fav reciter");
    let warsh_favs = engine
        .search_reciters(
            None,
            Some("warsh".into()),
            Some(RecitationStyle::Murattal),
            true,
        )
        .expect("search reciters");
    assert_eq!(warsh_favs.len(), 1);
    assert_eq!(warsh_favs[0].id, "husary");

    let featured = engine
        .get_reciter_collections(FfiReciterCollectionKind::Featured, Some(2))
        .expect("featured collection");
    assert!(!featured.is_empty());

    let surah_url = engine
        .build_surah_audio_url("alafasy".into(), Some("alafasy-hafs".into()), 1)
        .expect("surah url");
    assert_eq!(surah_url, "https://server8.mp3quran.net/afs/001.mp3");
    assert_eq!(
        engine
            .build_wbw_audio_url(2, 255, 1)
            .expect("wbw audio url"),
        "https://audio.qurancdn.com/wbw/002_255_001.mp3"
    );
    assert_eq!(
        engine
            .build_timestamps_cdn_url("11".into(), 1)
            .expect("timestamps url"),
        "https://cdn.thebayaan.com/timestamps/11/001.json?v=2"
    );
    assert_eq!(engine.list_system_playlists().len(), 12);

    // 3. Multi-Translation + FTS5 + AlQuran.cloud live JSON import
    let trans_cat = engine
        .list_translation_catalog(Some(LanguageCode::En))
        .expect("trans catalog");
    assert!(trans_cat.len() >= 119);
    let alquran_fr = r#"{"code":200,"status":"OK","data":{"edition":{"identifier":"fr.hamidullah","language":"fr","name":"Hamidullah","englishName":"Muhammad Hamidullah"},"surahs":[{"number":1,"ayahs":[{"number":1,"numberInSurah":1,"text":"Au nom d'Allah, le Tout Miséricordieux"}]}]}}"#;
    assert_eq!(
        engine
            .import_translation_json("fr.hamidullah".into(), alquran_fr.into())
            .expect("import fr translation"),
        1
    );
    let verse_trans = engine
        .get_verse_translations(1, 1, vec!["saheeh".into(), "fr.hamidullah".into()])
        .expect("verse translations");
    assert_eq!(verse_trans.len(), 2);
    assert_eq!(
        verse_trans[0].footnotes.get("1").map(String::as_str),
        Some("Footnote one")
    );
    let hits = engine
        .search_translations(
            "Miséricordieux".into(),
            vec!["fr.hamidullah".into()],
            10,
            None,
        )
        .expect("fts5 search");
    assert_eq!(hits.len(), 1);

    // 4. Multi-Tafseer chapter-by-chapter merge (ch 1 preserved when ch 2 imported!)
    let tf_ch1 = r#"{"tafsirs":[{"verse_key":"1:1","text":"<p>Surah 1 verse 1 tafsir</p>"}]}"#;
    let tf_ch2 = r#"{"tafsirs":[{"verse_key":"2:1","text":"<p>Alif Lam Meem</p>"}]}"#;
    assert_eq!(
        engine
            .import_tafseer_chapter_json("16".into(), 1, tf_ch1.into())
            .expect("import ch1"),
        1
    );
    assert_eq!(
        engine
            .import_tafseer_chapter_json("16".into(), 2, tf_ch2.into())
            .expect("import ch2"),
        1
    );
    let tf1 = engine
        .get_verse_tafaseer(1, 1, vec!["16".into(), "169".into()])
        .expect("get 1:1 tafaseer");
    assert_eq!(tf1.len(), 2);
    let tf2 = engine
        .get_verse_tafaseer(2, 1, vec!["16".into()])
        .expect("get 2:1 tafseer");
    assert_eq!(tf2.len(), 1);
    assert!(
        !engine
            .list_tafseer_catalog(Some(LanguageCode::Ar))
            .expect("tf cat")
            .is_empty()
    );

    // 5. Recommended content (Arabic needs_translation=false)
    // @ai-start
    // An edition counts as installed once all 114 surahs are saved.
    for surah in 3..=114u16 {
        engine
            .import_tafseer_chapter_json("16".into(), surah, r#"{"tafsirs":[]}"#.into())
            .expect("import rest");
    }
    // @ai-end
    let rec_ar = engine
        .get_recommended_content(LanguageCode::Ar)
        .expect("rec ar");
    assert!(!rec_ar.needs_translation);
    assert!(rec_ar.default_active_translations.is_empty());
    assert_eq!(rec_ar.default_active_tafseer.as_deref(), Some("16"));
}

#[test]
fn synthetic_user_db_v2_and_rk_storage_migration() {
    let tmp = TempDirGuard::new("user_v2");
    let rk_path = tmp.path().join("RKStorage");
    {
        let conn = Connection::open(&rk_path).expect("create RKStorage");
        conn.execute_batch(
            "CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT);
             INSERT INTO catalystLocalStorage VALUES ('favoriteReciters', '[\"alafasy\"]');
             INSERT INTO catalystLocalStorage VALUES ('bayaan_khatmah_active', '{\"id\":\"rk-plan\",\"title\":\"RK Plan\",\"totalPages\":604,\"targetDays\":30,\"startDate\":\"2026-12-01\"}');",
        )
        .expect("seed RKStorage");
    }

    let engine = BayaanEngine::in_memory().expect("in-memory engine");

    // Strict flat bookmarks (zero bookmark folders in M7)
    let vk = VerseKey {
        surah: 2,
        ayah: 255,
    };
    assert!(
        engine
            .add_flat_bookmark(FfiFlatBookmark {
                id: "bm-1".into(),
                verse_key: "2:255".into(),
                surah_number: 2,
                ayah_number: 255,
                page_number: Some(42),
                label: Some("Ayat al-Kursi".into()),
                rewayah_id: RewayahId::Hafs,
                created_at_ms: 100,
                updated_at_ms: 100,
            })
            .expect("add flat bookmark")
    );
    assert!(engine.is_flat_bookmarked("2:255".into()).expect("check"));
    assert_eq!(
        engine.list_flat_bookmarks().expect("flat bookmarks").len(),
        1
    );
    assert!(
        engine.list_bookmarks().expect("bookmarks")[0]
            .folder_id
            .is_none()
    );

    // 5-color highlights + Notes search
    let _ = engine
        .set_verse_highlight_color("hl-1".into(), vk, FfiHighlightColor::Green, Some(42), 300)
        .expect("set highlight");
    assert_eq!(
        engine
            .highlights_by_color(FfiHighlightColor::Green)
            .expect("by color")
            .len(),
        1
    );
    assert_eq!(engine.highlights_for_page(42).expect("for page").len(), 1);

    engine
        .upsert_note(VerseNote {
            id: "n-1".into(),
            verse_key: vk,
            body: "Greatest ayah in the Book of Allah".into(),
            tags: vec!["tawheed".into()],
            created_at_ms: 300,
            updated_at_ms: 300,
        })
        .expect("upsert note");
    assert_eq!(
        engine
            .search_notes("Greatest".into())
            .expect("search")
            .len(),
        1
    );
    assert_eq!(engine.notes_for_surah(2).expect("notes surah").len(), 1);
    assert_eq!(engine.notes_count_for_verse(vk).expect("count"), 1);

    // Playlists + reorder
    engine
        .create_playlist(FfiUserPlaylist {
            id: "pl-1".into(),
            name: "Nightly".into(),
            description: None,
            color: "#10B981".into(),
            created_at_ms: 100,
            updated_at_ms: 100,
            item_count: 0,
        })
        .expect("create playlist");
    engine
        .add_playlist_track(FfiPlaylistTrack {
            id: "tr-1".into(),
            playlist_id: "pl-1".into(),
            surah_number: 67,
            reciter_id: "alafasy".into(),
            rewayat_id: Some("hafs".into()),
            user_recitation_id: None,
            order_index: 0,
            added_at_ms: 100,
        })
        .expect("tr 1");
    engine
        .add_playlist_track(FfiPlaylistTrack {
            id: "tr-2".into(),
            playlist_id: "pl-1".into(),
            surah_number: 18,
            reciter_id: "alafasy".into(),
            rewayat_id: Some("hafs".into()),
            user_recitation_id: None,
            order_index: 1,
            added_at_ms: 101,
        })
        .expect("tr 2");
    engine
        .reorder_playlist_items("pl-1".into(), vec!["tr-2".into(), "tr-1".into()], 500)
        .expect("reorder");
    let tracks = engine.list_playlist_tracks("pl-1".into()).expect("tracks");
    assert_eq!(tracks[0].id, "tr-2");

    // Favorites, Listening History, Khatmah, Uploads, Downloads, Preferences
    assert!(
        engine
            .toggle_favorite_surah(67, Some("alafasy".into()), None, None, 100)
            .expect("fav surah")
    );
    assert!(
        engine
            .toggle_favorite_dhikr("d1".into(), 100)
            .expect("fav dhikr")
    );

    engine
        .record_listening_history(
            FfiListeningHistoryEntry {
                id: "lh-1".into(),
                reciter_id: "alafasy".into(),
                rewayat_id: Some("hafs".into()),
                surah_number: Some(67),
                position_ms: 15_000,
                duration_ms: 180_000,
                is_user_upload: false,
                user_recitation_id: None,
                title_override: None,
                artist_override: None,
                play_count: 1,
                updated_at_ms: 500,
            },
            true,
        )
        .expect("record history");
    assert_eq!(
        engine
            .last_listened()
            .expect("last")
            .expect("some")
            .surah_number,
        Some(67)
    );

    engine
        .upsert_khatmah_plan(FfiKhatmahPlan {
            id: "kh-1".into(),
            title: "Ramadan Khatmah".into(),
            start_page: 1,
            end_page: 604,
            current_page: 0,
            target_days: 30,
            start_date_ymd: "2026-12-01".into(),
            completed_at_ms: None,
            is_active: true,
            rewayah: RewayahId::Hafs,
            reminder_time: Some("06:00".into()),
            created_at_ms: 100,
            updated_at_ms: 100,
        })
        .expect("khatmah plan");
    let summary = engine
        .log_khatmah_reading(
            "log-1".into(),
            "kh-1".into(),
            "2026-12-06".into(),
            1,
            20,
            900_000,
            1000,
        )
        .expect("log reading");
    assert_eq!(summary.pages_completed, 20);
    assert_eq!(
        engine
            .reading_stats("2026-12-06".into())
            .expect("reading stats")
            .total_pages_read,
        20
    );

    engine
        .upsert_custom_reciter(FfiCustomReciter {
            id: "cr-1".into(),
            name: "Local Sheikh".into(),
            image_uri: None,
            created_at_ms: 100,
        })
        .expect("custom reciter");
    engine
        .upsert_user_upload(FfiUserUpload {
            id: "up-1".into(),
            local_path: "/data/up.m4a".into(),
            original_filename: "up.m4a".into(),
            title: Some("Fajr Recitation".into()),
            reciter_id: None,
            custom_reciter_id: Some("cr-1".into()),
            surah_number: Some(1),
            start_verse: None,
            end_verse: None,
            duration_ms: Some(45_000),
            upload_type: Some(FfiUserUploadType::Surah),
            category: Some(FfiUserUploadCategory::Other),
            rewayah: None,
            style: None,
            recording_type: None,
            is_personal: true,
            created_at_ms: 100,
            updated_at_ms: 100,
        })
        .expect("upload");
    assert_eq!(
        engine
            .list_user_uploads_by_surah(1)
            .expect("by surah")
            .len(),
        1
    );

    engine
        .upsert_download_pack(FfiDownloadPackRecord {
            pack_id: "pack-ar".into(),
            kind: FfiDownloadPackKind::Tafseer,
            status: FfiDownloadStatus::Downloading,
            bytes_downloaded: 100,
            total_bytes: 1000,
            local_path: None,
            sha256: None,
            metadata_json: "{}".into(),
            error_message: None,
            created_at_ms: 100,
            updated_at_ms: 100,
        })
        .expect("upsert pack");
    assert!(
        engine
            .mark_download_completed("pack-ar".into(), "/data/16.json".into(), 1000, None, 200)
            .expect("complete")
    );
    assert_eq!(
        engine
            .download_storage_summary()
            .expect("storage summary")
            .tafseer_bytes,
        1000
    );

    engine
        .set_preference("theme".into(), "\"dark\"".into(), 100)
        .expect("pref");
    assert_eq!(
        engine
            .get_preference("theme".into())
            .expect("get pref")
            .as_deref(),
        Some("\"dark\"")
    );

    // Migrate RKStorage + JSON bundle
    let rk_report = engine
        .migrate_from_android_rk_storage(rk_path.to_string_lossy().into_owned(), 999)
        .expect("rk migration");
    assert_eq!(rk_report.favorite_reciters_imported, 1);

    // @ai-start
    // In a database of its own: a finished import does not take in key-value data again, which
    // would bring back what the user has removed since.
    let json_engine = BayaanEngine::in_memory().expect("in-memory engine");
    // @ai-end
    let json_report = json_engine
        .migrate_rn_v2_json(
            r#"{"extra_preferences":{"migratedKey":"true"},"migrated_at_ms":1000}"#.into(),
        )
        .expect("json migration");
    assert_eq!(json_report.preferences_imported, 1);
}

#[test]
fn synthetic_hifz_engine_and_share_card_layout() {
    let ref_mini = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("bayaan-hifz")
        .join("tests")
        .join("fixtures")
        .join("ref-mini.json");

    let hifz = FfiHifzEngine::new_from_ref_json(ref_mini.to_string_lossy().into_owned())
        .expect("load ref-mini.json");
    assert!(hifz.reference_resident_bytes() > 0);

    let snap = hifz
        .start_session(1, 1, 1, FfiHifzMode::HideAll)
        .expect("start Fatiha 1:1");
    assert_eq!(snap.len(), 4);
    assert_eq!(snap[0].visibility, FfiHifzWordVisibility::Hidden);

    // Silence chunk produces zero windows
    let silent = hifz.feed_pcm_chunk(vec![0i16; 8_000]).expect("silence");
    assert_eq!(silent.window_count, 0);

    // Recognized Arabic text aligns & reveals words
    let _step = hifz
        .feed_recognized_text("بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ".into())
        .expect("feed recognized text");
    let final_diff = hifz.finish_session().expect("finish session");
    assert_eq!(final_diff.summary.total_words, 4);
    assert_eq!(final_diff.summary.correct, 4);
    assert_eq!(final_diff.summary.wrong, 0);
    assert!((final_diff.summary.accuracy_percent - 100.0).abs() < 0.01);

    // Peek + mistake kind check on Surah 112
    let _ = hifz
        .start_session(112, 1, 1, FfiHifzMode::HideAll)
        .expect("start Ikhlas 112:1");
    let peeked = hifz.peek_next_word().expect("peek");
    assert_eq!(peeked.len(), 1);
    assert!(peeked[0].peeked);
    assert_eq!(peeked[0].visibility, FfiHifzWordVisibility::Visible);
    // Reject invalid vocab size cleanly
    assert!(hifz.feed_ctc_logits(vec![0.0; 10], 1, 10).is_err());

    // Share Card Layout
    let themes = list_share_reading_themes();
    assert_eq!(themes.len(), 14);
    assert_eq!(share_canvas_size(FfiShareCardAspect::Square1x1).width, 1080);
    assert_eq!(
        share_format_citation("Al-Baqarah".into(), 2, 255, 255),
        "Al-Baqarah 2:255"
    );
    assert!(share_starburst_path_data().starts_with("M1023"));
    let _resolved = share_resolve_theme(FfiShareCardTheme::Classic {
        mode: FfiShareThemeMode::Dark,
    });
    let wrapped = wrap_share_words(vec![200.0, 200.0, 200.0], 20.0, 450.0);
    assert_eq!(wrapped.len(), 2);

    let plan = plan_share_card(FfiShareCardRequest {
        aspect: FfiShareCardAspect::Story9x16,
        theme: FfiShareCardTheme::Reading {
            theme_id: "dark-default".into(),
        },
        surah_number: 1,
        surah_name: "Al-Fatihah".into(),
        ayah_start: 1,
        ayah_end: 1,
        verse: FfiShareTextMeasure {
            word_widths: vec![120.0, 110.0, 140.0, 130.0],
            space_width: 24.0,
        },
        translations: vec![FfiShareTextMeasure {
            word_widths: vec![60.0, 50.0, 80.0],
            space_width: 14.0,
        }],
        basmallah_width: 0.0,
        surah_name_width: 220.0,
        show_watermark: true,
        watermark_text_width: 180.0,
    });
    assert_eq!(plan.width, 1080);
    assert_eq!(plan.height, 1920);
    assert!(!plan.overflow);
    assert!(plan.watermark.is_some());

    // Silence dead-code lint on imported enum variants
    let _ = (FfiHifzWordStatus::Current, FfiHifzMistakeKind::Wrong);
}

#[test]
fn real_assets_wave1_mushaf_and_content() {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let local_assets = manifest_dir.join("..").join("..").join("assets-linked");
    let main_repo_assets = manifest_dir
        .join("..")
        .join("..")
        .join("..")
        .join("..")
        .join("bayaan-native")
        .join("assets-linked");
    let assets_root = if local_assets.join("mushaf").is_dir() {
        local_assets
    } else {
        main_repo_assets
    };
    if !assets_root.join("mushaf").is_dir() || !assets_root.join("catalogs").is_dir() {
        return;
    }

    let engine = BayaanEngine::open_assets_dir(
        assets_root.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open assets-linked root");

    // 1. Real Adhkar (29 super-categories) + Real Reciters (224+)
    let supers = engine.list_adhkar_super_categories().expect("supers");
    assert_eq!(supers.len(), 29);
    let evening_audio =
        engine.resolve_adhkar_audio(Some("evening-adhkar".into()), "morning-evening-3".into());
    assert!(evening_audio.is_ok());

    let all_reciters = engine
        .search_reciters(None, None, None, false)
        .expect("all reciters");
    assert!(all_reciters.len() >= 200, "got {}", all_reciters.len());

    // 2. Wave 1 Mushaf: OpenType shaping + Tajweed + Decorations + Spread + VbV + Auto-scroll
    let shaped = engine
        .shape_mushaf_page(MushafScript::Madani1421, 3, 390.0, 22.0, true, true)
        .expect("shape page 3");
    assert!(shaped.is_shaped);
    assert_eq!(shaped.lines.len(), 15);
    assert!(shaped.lines.iter().any(|l| !l.tajweed_spans.is_empty()));

    let dec416 = engine
        .get_page_decorations(MushafScript::Madani1421, 416)
        .expect("decorations p.416");
    assert_eq!(dec416.sajdah_markers.len(), 1);

    let spread416 = engine
        .get_page_spread(MushafScript::Madani1421, 416)
        .expect("spread 416");
    assert_eq!(spread416.right_page, 415);
    assert_eq!(spread416.left_page, Some(416));

    let tj_on = engine
        .get_page_tajweed_spans(MushafScript::Madani1421, 1, false)
        .expect("tajweed p.1");
    assert!(tj_on.iter().any(|l| !l.spans.is_empty()));

    let vbv = engine
        .get_verse_by_verse_page(MushafScript::Madani1421, 1, false, true)
        .expect("vbv p.1");
    assert!(!vbv.entries.is_empty());

    let scroll = engine
        .get_auto_scroll_plan(MushafScript::Madani1421, 3, 60.0)
        .expect("auto scroll p.3");
    assert_eq!(scroll.cues.len(), 15);
    assert!(scroll.total_duration_ms > 20_000);
}
