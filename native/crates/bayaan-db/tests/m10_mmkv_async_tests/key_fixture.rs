// @ai-generated
//! One value for each saved key.

use super::*;

// ── Full 32-Key Contract Parity Across iOS & Android ─────────────────────────

pub(super) fn build_full_32_key_fixture() -> BTreeMap<String, String> {
    let mut kv = BTreeMap::new();

    // 1. settings-storage
    kv.insert(
        KEY_SETTINGS_STORAGE.to_owned(),
        json!({
            "state": {
                "askEveryTime": false,
                "defaultReciterSelection": "b5312425-cc6b-4e53-b862-5b389c5dea94",
                "reciterPreferences": {"rec-1": "rew-1"},
                "browseViewMode": "list",
                "browseSortOption": "revelation",
                "reciterProfileViewMode": "card",
                "reciterProfileSortOption": "desc",
                "recitersViewOpenCount": 7
            },
            "version": 0
        })
        .to_string(),
    );

    // 2. downloads-store (padded > 1024 chars so iOS writes an MD5 overflow file!)
    let mut downloads = vec![
        json!({
            "reciterId": "37761060-bd83-4b46-8fec-e71627eb0531",
            "surahId": "1",
            "rewayatId": "123",
            "filePath": "file:///var/mobile/Containers/Data/Application/UUID/Documents/001_37761060-bd83-4b46-8fec-e71627eb0531_123.mp3",
            "fileSize": 0,
            "downloadDate": 1_730_000_000_000i64,
            "status": "completed"
        }),
        json!({
            "reciterId": "rec-2",
            "surahId": 114,
            "rewayatId": "",
            "filePath": "114_rec-2.mp3",
            "fileSize": 524_288,
            "downloadDate": 1_730_000_100i64, // seconds -> normalized to ms
            "status": "completed"
        }),
    ];
    for s in 2..=15 {
        downloads.push(json!({
            "reciterId": "b5312425-cc6b-4e53-b862-5b389c5dea94",
            "surahId": s,
            "rewayatId": "hafs",
            "filePath": format!("/data/user/0/com.bayaan.app/files/{s:03}_b5312425.mp3"),
            "fileSize": 100_000 + s * 1000,
            "downloadDate": 1_730_000_200_000i64,
            "status": "completed"
        }));
    }
    kv.insert(
        KEY_DOWNLOADS_STORE.to_owned(),
        json!({
            "state": {
                "downloads": downloads,
                "playlists": [{
                    "id": "legacy-pl-1",
                    "name": "Morning",
                    "createdAt": 1_730_000_000_000i64,
                    "trackIds": ["rec-2:114:"]
                }]
            },
            "version": 0
        })
        .to_string(),
    );

    // 3. player-favorite-reciters-storage (FIXED stale key #2!)
    kv.insert(
        KEY_PLAYER_FAVORITE_RECITERS.to_owned(),
        json!({
            "state": {
                "favoriteReciterIds": ["rec-a", "rec-b"],
                "favoriteReciters": {
                    "rec-a": {"id": "rec-a", "name": "Reciter A", "favoritedAt": 1_730_001_000_000i64},
                    "rec-b": {"id": "rec-b", "name": "Reciter B", "favoritedAt": 1_730_002_000i64}
                }
            },
            "version": 0
        })
        .to_string(),
    );

    // 4. loved-tracks-store
    kv.insert(
        KEY_LOVED_TRACKS_STORE.to_owned(),
        json!({
            "state": {
                "tracks": [{
                    "reciterId": "rec-a",
                    "surahId": "36",
                    "rewayatId": "hafs",
                    "timestamp": 1_730_003_000_000i64
                }],
                "lastSynced": 1_730_004_000_000i64
            },
            "version": 0
        })
        .to_string(),
    );

    // 5. player-recently-played-storage (progress is [0.0..1.0] fraction, duration in seconds!)
    kv.insert(
        KEY_PLAYER_RECENTLY_PLAYED.to_owned(),
        json!({
            "state": {
                "recentTracks": [{
                    "reciter": {"id": "rec-a", "name": "Reciter A"},
                    "surah": {"id": 18, "name": "Al-Kahf"},
                    "rewayatId": "hafs",
                    "progress": 0.5,
                    "duration": 120.0,
                    "timestamp": 1_730_005_000_000i64
                }],
                "dismissedKey": "rec-z:1"
            },
            "version": 0
        })
        .to_string(),
    );

    // 6. player-store
    kv.insert(
        KEY_PLAYER_STORE.to_owned(),
        json!({
            "state": {
                "settings": {"repeatMode": "track"},
                "queue": {"tracks": [], "currentIndex": 0, "total": 0},
                "playback": {"state": "paused", "position": 33.5, "duration": 180.0, "rate": 1.25}
            },
            "version": 0
        })
        .to_string(),
    );

    // 7. adhkar-settings (FIXED stale key #4!)
    kv.insert(
        KEY_ADHKAR_SETTINGS.to_owned(),
        json!({
            "state": {
                "readingAidsByLanguage": {
                    "en": {"showTranslation": true, "showTransliteration": false},
                    "ar": {"showTranslation": false, "showTransliteration": false}
                },
                "arabicFontSize": 26,
                "translationFontSize": 18,
                "transliterationFontSize": 14
            },
            "version": 1
        })
        .to_string(),
    );

    // 8. ambient-store (FIXED stale key #5!)
    kv.insert(
        KEY_AMBIENT_STORE.to_owned(),
        json!({
            "state": {
                "currentSound": "rain",
                "volume": 0.35
            },
            "version": 0
        })
        .to_string(),
    );

    // 9. analytics-consent-store
    kv.insert(
        KEY_ANALYTICS_CONSENT_STORE.to_owned(),
        json!({"state": {"analyticsEnabled": false}, "version": 0}).to_string(),
    );

    // 10. dev-settings-store
    kv.insert(
        KEY_DEV_SETTINGS_STORE.to_owned(),
        json!({
            "state": {
                "showFloatingDevMenu": true,
                "forceNetworkBanner": false,
                "randomCardVariantIndex": 3
            },
            "version": 0
        })
        .to_string(),
    );

    // 11. mushaf-player-store
    kv.insert(
        KEY_MUSHAF_PLAYER_STORE.to_owned(),
        json!({
            "state": {
                "rewayatId": "rew-hafs",
                "reciterName": "Al-Husary",
                "rate": 1.0,
                "savedVerseRepeatCount": 3,
                "savedRangeRepeatCount": 5
            },
            "version": 1
        })
        .to_string(),
    );

    // 12. mushaf-settings (FIXED stale key #1! v22!)
    kv.insert(
        KEY_MUSHAF_SETTINGS.to_owned(),
        json!({
            "state": {
                "readingAidsByLanguage": {
                    "en": {
                        "showTranslation": true,
                        "showTransliteration": false,
                        "wbwShowTranslation": true,
                        "wbwShowTransliteration": false
                    }
                },
                "arabicFontFamily": "Uthmani",
                "uthmaniFont": "v2",
                "mushafRenderer": "dk_v2",
                "viewMode": "mushaf",
                "scrollDirection": "horizontal",
                "pageLayout": "single",
                "arabicFontSize": 28,
                "translationFontSize": 16,
                "transliterationFontSize": 14,
                "arabicTextWeight": "medium",
                "showTajweed": true,
                "showThemes": true,
                "showWBW": true,
                "showAllahNameHighlight": true,
                "allahNameHighlightColor": "gold",
                "showCommunityReflections": false,
                "selectedTranslationId": "saheeh",
                "lightThemeId": "parchment",
                "darkThemeId": "dark-default",
                "rewayah": "warsh",
                "showRewayahDiffs": true,
                "recitationHideText": false,
                "recentPages": [{"page": 293, "timestamp": 1_730_006_000_000i64}]
            },
            "version": 22
        })
        .to_string(),
    );

    // 13. play-count-storage
    kv.insert(
        KEY_PLAY_COUNT_STORAGE.to_owned(),
        json!({
            "state": {
                "playCounts": [{"surahId": 1, "count": 42, "lastPlayed": 1_730_007_000_000i64}]
            },
            "version": 0
        })
        .to_string(),
    );

    // 14. reciter-storage
    kv.insert(
        KEY_RECITER_STORAGE.to_owned(),
        json!({"state": {"defaultReciterId": "rec-default"}, "version": 1}).to_string(),
    );

    // 15. tafseer-store
    kv.insert(
        KEY_TAFSEER_STORE.to_owned(),
        json!({"state": {"selectedTafseerId": "169"}, "version": 3}).to_string(),
    );

    // 16. theme-storage
    kv.insert(
        KEY_THEME_STORAGE.to_owned(),
        json!({"state": {"themeMode": "dark", "primaryColor": "Emerald"}, "version": 0})
            .to_string(),
    );

    // 17. follow-along-store
    kv.insert(
        KEY_FOLLOW_ALONG_STORE.to_owned(),
        json!({"state": {"followAlongEnabled": false}, "version": 0}).to_string(),
    );

    // 18. reminders-store
    kv.insert(
        KEY_REMINDERS_STORE.to_owned(),
        json!({"state": {"dailyEnabled": true, "dailyMinutes": 390,
                         "kahfEnabled": false, "kahfMinutes": 600}, "version": 1})
        .to_string(),
    );

    // ── All 14 Raw / Legacy AsyncStorage Keys ──
    kv.insert(
        KEY_MUSHAF_SEARCH_HISTORY.to_owned(),
        // @ai-start
        json!([{"type": "surah", "label": "Al-Kahf", "surahId": 18, "timestamp": 1_760_000_000_000_i64}])
            .to_string(),
        // @ai-end
    );
    kv.insert(
        KEY_RECENT_SEARCHES.to_owned(),
        json!([
            "legacy-string-ignored",
            {"type": "verse", "verseKey": "2:255", "positions": [0], "timestamp": 1_730_008_000_000i64}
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
            "dhikrId": "dhikr-1",
            "positionSec": 12.5,
            "durationSec": 45.0,
            "lastActiveAt": 1_730_009_000_000i64
        })
        .to_string(),
    );
    kv.insert(KEY_LAST_SEEN_CATALOG_VERSION.to_owned(), "42".to_owned());
    kv.insert(
        KEY_RECITER_MERGES_APPLIED.to_owned(),
        "37761060-bd83-4b46-8fec-e71627eb0531>b5312425-cc6b-4e53-b862-5b389c5dea94".to_owned(),
    );
    kv.insert(
        KEY_UPLOADS_LAST_ORPHAN_CHECK.to_owned(),
        "1730010000000".to_owned(),
    );
    kv.insert(KEY_HAS_RATED.to_owned(), "true".to_owned());
    kv.insert(KEY_LAST_SEEN_VERSION.to_owned(), "2.3.0".to_owned());
    kv.insert(
        KEY_LEGACY_FAVORITE_RECITERS.to_owned(),
        json!(["legacy-only-rec"]).to_string(),
    );
    kv.insert(
        KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS.to_owned(),
        json!({"legacy-only-rec": 1_700_000_000_000i64}).to_string(),
    );
    kv.insert(
        KEY_LEGACY_LAST_TRACK.to_owned(),
        json!({"surahId": "2", "reciterId": "rec-a"}).to_string(),
    );
    kv.insert(KEY_LEGACY_LAST_POSITION.to_owned(), "91.25".to_owned());
    kv.insert(
        KEY_CACHE_RECITERS.to_owned(),
        json!({"version": "4", "data": []}).to_string(),
    );
    kv.insert(
        KEY_CACHE_RECITER_SERVERS.to_owned(),
        json!({"version": "4", "data": {}}).to_string(),
    );

    assert_eq!(ALL_PERSISTED_ZUSTAND_KEYS.len(), 18);
    assert_eq!(ALL_RAW_ASYNC_STORAGE_KEYS.len(), 14);
    assert_eq!(kv.len(), 32);
    kv
}
