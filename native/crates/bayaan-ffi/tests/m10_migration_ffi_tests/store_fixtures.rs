// @ai-generated
//! The key-value stores, the MMKV files and the media files.

use super::*;

/// Builds all 31 AsyncStorage / RKStorage keys (17 persisted Zustand stores incl. all 5 fixed keys
/// and 14 raw/legacy keys). Ensures `mushaf-settings` exceeds 1024 UTF-16 code units so iOS writes
/// it as an MD5 external overflow file (`manifest.json[key] = null`).
pub(super) fn build_all_31_kv_entries() -> BTreeMap<String, String> {
    let mut kv = BTreeMap::new();

    // Generate > 1200 chars inside mushaf-settings so iOS exercises MD5 overflow!
    let mut recent_pages = Vec::new();
    for p in 1..=35 {
        recent_pages.push(json!({
            "page": p,
            "surahName": format!("Surah Sample Entry Number {p:03} For Overflow Padding"),
            "timestamp": 1_730_000_000_000i64 + i64::from(p) * 1000
        }));
    }

    kv.insert(
        KEY_SETTINGS_STORAGE.to_owned(),
        json!({
            "state": {
                "askEveryTime": false,
                "defaultReciterSelection": MERGED_FROM_ID,
                "browseViewMode": "grid"
            },
            "version": 0
        })
        .to_string(),
    );
    kv.insert(
        KEY_DOWNLOADS_STORE.to_owned(),
        json!({
            "state": {
                "downloads": [
                    {
                        "reciterId": MERGED_FROM_ID,
                        "surahId": 1,
                        "rewayatId": "hafs",
                        "filePath": format!("file:///var/mobile/Documents/001_{MERGED_FROM_ID}_hafs.mp3"),
                        "fileSize": 0,
                        "downloadDate": 1_730_008_000_000i64,
                        "status": "completed"
                    },
                    {
                        "reciterId": "rec-alafasy",
                        "surahId": 18,
                        "rewayatId": "rw-alafasy",
                        "filePath": "018_rec-alafasy_rw-alafasy.mp3",
                        "fileSize": 0,
                        "downloadDate": 1_730_008_100_000i64,
                        "status": "completed"
                    }
                ],
                "playlists": []
            },
            "version": 0
        })
        .to_string(),
    );
    // Fixed Key #2: `player-favorite-reciters-storage` (primary)
    kv.insert(
        KEY_PLAYER_FAVORITE_RECITERS.to_owned(),
        json!({
            "state": {
                "favoriteReciterIds": [MERGED_FROM_ID, "rec-alafasy"],
                "favoriteReciters": {
                    MERGED_FROM_ID: { "id": MERGED_FROM_ID, "favoritedAt": 1_730_009_000_000i64 },
                    "rec-alafasy": { "id": "rec-alafasy", "favoritedAt": 1_730_009_100_000i64 }
                }
            },
            "version": 0
        })
        .to_string(),
    );
    kv.insert(
        KEY_LOVED_TRACKS_STORE.to_owned(),
        json!({
            "state": {
                "tracks": [
                    {
                        "reciterId": MERGED_FROM_ID,
                        "surahId": 67,
                        "rewayatId": "hafs",
                        "timestamp": 1_730_009_500_000i64
                    }
                ]
            },
            "version": 0
        })
        .to_string(),
    );
    // Fraction progress in `[0.0..1.0]`: 0.5 of 200.0s = 100,000 ms!
    kv.insert(
        KEY_PLAYER_RECENTLY_PLAYED.to_owned(),
        json!({
            "state": {
                "recentTracks": [
                    {
                        "reciter": { "id": MERGED_FROM_ID, "name": "Yaser Salamah" },
                        "surah": { "id": 18 },
                        "rewayatId": "hafs",
                        "progress": 0.5,
                        "duration": 200.0,
                        "timestamp": 1_730_010_000_000i64
                    }
                ]
            },
            "version": 0
        })
        .to_string(),
    );
    kv.insert(
        KEY_PLAYER_STORE.to_owned(),
        json!({
            "state": {
                "settings": { "sleepTimerInterval": 30 },
                "playback": { "state": "playing", "buffering": true, "rate": 1.25 }
            },
            "version": 0
        })
        .to_string(),
    );
    // Fixed Key #4: `adhkar-settings` (v0 -> v1 readingAidsByLanguage + custom font sizes)
    kv.insert(
        KEY_ADHKAR_SETTINGS.to_owned(),
        json!({
            "state": {
                "showTranslation": true,
                "showTransliteration": false,
                "arabicFontSize": 30,
                "translationFontSize": 22,
                "transliterationFontSize": 18
            },
            "version": 0
        })
        .to_string(),
    );
    // Fixed Key #5: `ambient-store` (authentic `origin/develop` `currentSound`, strips `isEnabled`)
    kv.insert(
        KEY_AMBIENT_STORE.to_owned(),
        json!({
            "state": {
                "isEnabled": true,
                "currentSound": "rain",
                "volume": 0.65
            },
            "version": 0
        })
        .to_string(),
    );
    kv.insert(
        KEY_ANALYTICS_CONSENT_STORE.to_owned(),
        json!({ "state": { "analyticsEnabled": true }, "version": 0 }).to_string(),
    );
    kv.insert(
        KEY_DEV_SETTINGS_STORE.to_owned(),
        json!({ "state": { "debugOverlay": false }, "version": 0 }).to_string(),
    );
    kv.insert(
        KEY_MUSHAF_PLAYER_STORE.to_owned(),
        json!({
            "state": {
                "verseRepeatCount": 3,
                "rangeRepeatCount": 2,
                "reciterId": MERGED_FROM_ID
            },
            "version": 0
        })
        .to_string(),
    );
    // Fixed Key #1: `mushaf-settings` (v22, >1024 UTF-16 code units!)
    kv.insert(
        KEY_MUSHAF_SETTINGS.to_owned(),
        json!({
            "state": {
                "rewayah": "warsh",
                "showTajweed": true,
                "showThemes": true,
                "showWBW": true,
                "mushafRenderer": "dk_v2",
                "arabicFontSize": 34,
                "translationFontSize": 22,
                "transliterationFontSize": 18,
                "viewMode": "reading",
                "scrollDirection": "vertical",
                "pageLayout": "fullscreen",
                "arabicTextWeight": "medium",
                "lightThemeId": "sand",
                "darkThemeId": "dark-amber",
                "selectedTranslationId": "en.pickthall",
                "showAllahNameHighlight": true,
                "allahNameHighlightColor": "emerald",
                "recitationHideText": true,
                "readingAidsByLanguage": {
                    "en": {
                        "showTranslation": true,
                        "showTransliteration": true,
                        "wbwShowTranslation": true,
                        "wbwShowTransliteration": false
                    },
                    "ar": {
                        "showTranslation": false,
                        "showTransliteration": false,
                        "wbwShowTranslation": false,
                        "wbwShowTransliteration": false
                    }
                },
                "recentPages": recent_pages
            },
            "version": 22
        })
        .to_string(),
    );
    kv.insert(
        KEY_PLAY_COUNT_STORAGE.to_owned(),
        json!({ "state": { "counts": { "1": 12 } }, "version": 0 }).to_string(),
    );
    kv.insert(
        KEY_RECITER_STORAGE.to_owned(),
        json!({
            "state": { "defaultReciter": { "id": MERGED_FROM_ID } },
            "version": 0
        })
        .to_string(),
    );
    kv.insert(
        KEY_TAFSEER_STORE.to_owned(),
        json!({ "state": { "selectedTafseerId": null }, "version": 2 }).to_string(),
    );
    kv.insert(
        KEY_THEME_STORAGE.to_owned(),
        json!({ "state": { "themeMode": "dark", "primaryColor": "Teal" }, "version": 0 })
            .to_string(),
    );
    kv.insert(
        "settings-storage".to_owned(),
        json!({
            "state": {
                "askEveryTime": false,
                "defaultReciterSelection": "useDefault",
                "browseViewMode": "list",
                "browseSortOption": "revelation",
                "reciterProfileViewMode": "card",
                "reciterProfileSortOption": "desc",
                "reciterPreferences": {
                    MERGED_FROM_ID: "warsh-rewayat-id"
                },
                "recitersViewOpenCount": 7
            },
            "version": 0
        })
        .to_string(),
    );
    kv.insert(
        KEY_FOLLOW_ALONG_STORE.to_owned(),
        json!({ "state": { "preferredMode": "mushaf" }, "version": 0 }).to_string(),
    );

    // 14 raw / legacy AsyncStorage keys
    kv.insert(
        KEY_MUSHAF_SEARCH_HISTORY.to_owned(),
        json!(["الكرسي", "الرحمن"]).to_string(),
    );
    kv.insert(
        KEY_RECENT_SEARCHES.to_owned(),
        json!([
            {
                "type": "reciter",
                "item": { "id": MERGED_FROM_ID, "name": "Yaser Salamah" },
                "timestamp": 1_730_011_000_000i64
            },
            {
                "type": "verse",
                "verseKey": "2:255",
                "positions": [1, 2],
                "timestamp": 1_730_011_100_000i64
            }
        ])
        .to_string(),
    );
    kv.insert(
        KEY_ADHKAR_SESSION_V1.to_owned(),
        json!({
            "listId": "morning-adhkar",
            "listTitle": "Morning Adhkar",
            "mode": "all",
            "loop": false,
            "dhikrId": "1",
            "positionSec": 3.5,
            "lastActiveAt": 1_730_011_500_000i64
        })
        .to_string(),
    );
    kv.insert(KEY_LAST_SEEN_CATALOG_VERSION.to_owned(), "42".to_owned());
    kv.insert(
        KEY_RECITER_MERGES_APPLIED.to_owned(),
        RECITER_MERGE_SIGNATURE.to_owned(),
    );
    kv.insert(
        KEY_UPLOADS_LAST_ORPHAN_CHECK.to_owned(),
        "1730012000000".to_owned(),
    );
    kv.insert(KEY_HAS_RATED.to_owned(), "true".to_owned());
    kv.insert(KEY_LAST_SEEN_VERSION.to_owned(), "2.3.0".to_owned());
    // Legacy fallback keys (should be overridden by primary `player-favorite-reciters-storage`)
    kv.insert(
        KEY_LEGACY_FAVORITE_RECITERS.to_owned(),
        json!(["legacy-ignored-reciter"]).to_string(),
    );
    kv.insert(
        KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS.to_owned(),
        json!({ "legacy-ignored-reciter": 1_700_000_000_000i64 }).to_string(),
    );
    kv.insert(
        KEY_LEGACY_LAST_TRACK.to_owned(),
        json!({ "reciterId": MERGED_FROM_ID, "surahId": 1 }).to_string(),
    );
    kv.insert(KEY_LEGACY_LAST_POSITION.to_owned(), "42".to_owned());
    // Disposable catalog cache keys (MUST be skipped!)
    kv.insert(
        KEY_CACHE_RECITERS.to_owned(),
        json!([{ "id": "cached-only" }]).to_string(),
    );
    kv.insert(
        KEY_CACHE_RECITER_SERVERS.to_owned(),
        json!({ "cached": "https://example.invalid" }).to_string(),
    );
    // Legacy app-language (MUST lose precedence to MMKV `i18n.language_preference`!)
    kv.insert("app-language".to_owned(), "en".to_owned());

    kv
}

/// Writes authentic MMKVCore 2.4.0 Meta v4 stores (`.crc[28..32]`, tombstones, truncated tail
/// recovery, plus disposable cache stores `mushaf-layouts` & `mushaf-line-fits`).
pub(super) fn write_authentic_mmkv_v4_stores(
    primary_dir: &Path,
    fallback_dir: Option<&Path>,
) -> Result<(), String> {
    // 1. i18n (authoritative language_preference = "ar", with tombstone for deleted key)
    let mut i18n = MmkvV4Builder::new().with_page_padding(4096);
    i18n.put_string("language_preference", "en")
        .put_string("obsolete_key", "delete_me")
        .put_tombstone("obsolete_key")
        .put_string("language_preference", "ar");
    must_ok(
        i18n.write_to_dir(primary_dir, MMKV_STORE_I18N),
        "write i18n",
    )?;

    // 2. tablet-sidebar (placed in fallback dir on iOS when provided, else primary dir)
    let sidebar_dir = fallback_dir.unwrap_or(primary_dir);
    let mut sidebar = MmkvV4Builder::new().with_page_padding(4096);
    sidebar.put_bool("collapsed", true);
    must_ok(
        sidebar.write_to_dir(sidebar_dir, MMKV_STORE_TABLET_SIDEBAR),
        "write tablet-sidebar",
    )?;

    // 3. analytics (device_id + truncated corrupt tail after valid record -> recovers cleanly!)
    let mut analytics = MmkvV4Builder::new();
    analytics
        .put_string("device_id", "dev-uuid-m10-9999")
        .mark_last_confirmed_checkpoint()
        .append_raw_tail(&[0x05, b'b', b'a', b'd']); // truncated partial record
    must_ok(
        analytics.write_to_dir(primary_dir, MMKV_STORE_ANALYTICS),
        "write analytics",
    )?;

    // 4. analytics-aggregation (daily reciters w/ merged ID + khatmah + goal)
    let mut agg = MmkvV4Builder::new().with_page_padding(4096);
    agg.put_string(
        "analytics:daily:2026-11-10",
        &json!({
            "listeningMs": 90_000,
            "reciters": {
                MERGED_FROM_ID: 30_000,
                MERGED_TO_ID: 40_000
            }
        })
        .to_string(),
    )
    .put_string(
        "analytics:khatmah:current",
        &json!({
            "id": "khatmah-mmkv-1",
            "startedAt": "2026-11-01T00:00:00Z",
            "surahsCompleted": [1, 2, 3, 4, 5]
        })
        .to_string(),
    )
    .put_string("analytics:goal", "45");
    must_ok(
        agg.write_to_dir(primary_dir, MMKV_STORE_ANALYTICS_AGGREGATION),
        "write analytics-aggregation",
    )?;

    // 5. mushaf-session (authoritative lastReadPage = 293, lastScreenWasMushaf = true)
    let mut session = MmkvV4Builder::new().with_page_padding(4096);
    session
        .put_bool("lastScreenWasMushaf", true)
        .put_f64("lastReadPage", 293.0)
        .put_f64("lastReadSurahId", 18.0)
        .put_f64("lastReadSurahPage", 293.0)
        .put_f64("lastOpeningPage", 293.0)
        .put_string("lastOpeningText", "الْحَمْدُ لِلَّهِ الَّذِي أَنزَلَ عَلَىٰ عَبْدِهِ الْكِتَابَ");
    must_ok(
        session.write_to_dir(primary_dir, MMKV_STORE_MUSHAF_SESSION),
        "write mushaf-session",
    )?;

    // 6. timing-set-rewayah (legacy 'shouba' -> canonical 'shubah')
    let mut timing = MmkvV4Builder::new();
    timing.put_string("rw-shubah-reciter", "shouba");
    must_ok(
        timing.write_to_dir(primary_dir, MMKV_STORE_TIMING_SET_REWAYAH),
        "write timing-set-rewayah",
    )?;

    // 7 & 8. Disposable caches (MUST be skipped!)
    let mut cache = MmkvV4Builder::new();
    cache.put_string("cached_layout_p1", "{\"disposable\":true}");
    must_ok(
        cache.write_to_dir(primary_dir, MMKV_STORE_MUSHAF_LAYOUTS),
        "write mushaf-layouts",
    )?;
    must_ok(
        cache.write_to_dir(primary_dir, MMKV_STORE_MUSHAF_LINE_FITS),
        "write mushaf-line-fits",
    )?;

    Ok(())
}

/// Seeds on-disk media artifacts (MP3s, QCF v4 + legacy v2 fonts, user upload file, ONNX model).
pub(super) fn seed_on_disk_media(docs_dir: &Path) -> Result<(PathBuf, u64), String> {
    must_ok(std::fs::create_dir_all(docs_dir), "mkdir docs_dir")?;
    let merged_mp3 = docs_dir.join(format!("001_{MERGED_FROM_ID}_hafs.mp3"));
    let mp3_bytes = vec![0xAAu8; 4096];
    must_ok(std::fs::write(&merged_mp3, &mp3_bytes), "write merged mp3")?;
    let other_mp3 = docs_dir.join("018_rec-alafasy_rw-alafasy.mp3");
    must_ok(
        std::fs::write(&other_mp3, vec![0xBBu8; 8192]),
        "write alafasy mp3",
    )?;

    let qcf_dir = docs_dir.join("qcf-fonts");
    must_ok(std::fs::create_dir_all(&qcf_dir), "mkdir qcf-fonts")?;
    must_ok(
        std::fs::write(qcf_dir.join("p1-v4.ttf"), b"qcf-v4-font-1"),
        "write p1-v4",
    )?;
    must_ok(
        std::fs::write(qcf_dir.join("p2-v4.ttf"), b"qcf-v4-font-2"),
        "write p2-v4",
    )?;
    must_ok(
        std::fs::write(qcf_dir.join("QCF2001.ttf"), b"legacy-v2"),
        "write QCF2001",
    )?;

    let uploads_dir = docs_dir.join("user-recitations");
    must_ok(
        std::fs::create_dir_all(&uploads_dir),
        "mkdir user-recitations",
    )?;
    must_ok(
        std::fs::write(uploads_dir.join("taraweeh_01.m4a"), b"audio-upload-bytes"),
        "write taraweeh_01.m4a",
    )?;

    let models_dir = docs_dir.join("models");
    must_ok(std::fs::create_dir_all(&models_dir), "mkdir models")?;
    must_ok(
        std::fs::write(models_dir.join("tilawa_v1.onnx"), b"onnx-model"),
        "write tilawa_v1.onnx",
    )?;

    Ok((merged_mp3, mp3_bytes.len() as u64))
}
