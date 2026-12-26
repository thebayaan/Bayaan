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

mod collection;
mod invariants;
mod search_and_home;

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
