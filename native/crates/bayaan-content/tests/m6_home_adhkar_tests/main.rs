//! Milestone 6 (Home 12 Shelves & Adhkar Engine) authoritative contract & fixture tests.
//!
//! Verifies 1:1 parity against optional migration fixtures (`BAYAAN_MIGRATION_DIR`):
//! - `m0_baseline/m6_fixtures/adhkar-data-fingerprints.json`
//! - `m0_baseline/m6_fixtures/adhkar_catalog_reference.json`
//! - `m0_baseline/m6_fixtures/home_adhkar_contract_reference.json`
//! - Production v9 `data/adhkar.json` and `reciters-fallback.json`.

mod adhkar;
mod home_cards;
mod home_shelves;

use std::collections::{BTreeMap, HashMap, HashSet};
use std::error::Error;
use std::path::PathBuf;

use bayaan_content::adhkar::{
    ADHKAR_DATA_FINGERPRINTS, ADHKAR_DATA_SHA256_V9, ADHKAR_DATA_VERSION,
    ADHKAR_QURAN_MAPPED_ROW_COUNT, ADHKAR_SESSION_MAX_AGE_MS, AdhkarEngine,
    AdhkarIllustrationTheme, AdhkarPlaybackMode, AdhkarPlaybackStatus, AdhkarSessionEvent,
    BUNDLED_ADHKAR_AUDIO_COUNT, BUNDLED_ADHKAR_EVENING_AUDIO_COUNT,
    BUNDLED_ADHKAR_ILLUSTRATION_COUNT, BUNDLED_ADHKAR_REGULAR_AUDIO_COUNT,
    BUNDLED_EVENING_AUDIO_FILES, BentoColumn, EVENING_AUDIO_OVERRIDE_COUNT,
    EVENING_AUDIO_OVERRIDES, EVENING_VARIANT_ROW_AUDIO_COUNT, EVENING_VARIANT_ROW_AUDIO_FILES,
    PlayAllButtonState, SuperCategorySection, adhkar_copy_text, adhkar_data_sha256,
    adhkar_data_version_for_sha256, adhkar_period_spec, all_adhkar_illustration_keys,
    all_adhkar_illustration_sets, all_bundled_adhkar_audio_files, all_quran_mapped_dhikr_ids,
    has_bundled_adhkar_audio, illustration_key_for_super_category, is_adhkar_session_expired,
    join_quran_span_text, next_adhkar_window_boundary_ms, play_all_button_state,
    reduce_adhkar_session, verify_adhkar_v9_fingerprint, widget_adhkar_period,
};
use bayaan_content::reciters::ReciterCatalog;
use bayaan_content::recommended::{
    ALL_SURAHS_GRADIENT_PALETTE, ALL_SURAHS_HERO_DEFAULT_SEED_ID, ActiveAdhkarSessionSummary,
    BROWSE_ALL_HERO_TILE_COLORS, BayaanNowMode, DEFAULT_HOME_ROW_CONFIG, HERO_THEMES,
    HOME_SHELF_COUNT, HomeCardActionId, HomeCardOptionsInput, HomeCardVariant, HomeFeed,
    HomeFeedOptions, HomePinnedItem, HomePinnedKind, HomeRowConfigEntry, HomeShelfKind,
    LastCompletedRecitation, LocalDayPart, MAX_SITUATIONAL_PICKS, NEW_TO_QURAN_MAX_OPENS,
    RANDOM_RECITATION_DEFAULT_PICKS, SURAH_MESH_PALETTES, bayaan_now_mode_for_time,
    build_home_feed, build_situational_picks, compute_ipad_shelf_layout, format_remaining_time,
    get_home_feed, is_valid_recent_track, last_read_surah_for_page, mesh_palette_for_key,
    mesh_palette_for_surah, mesh_palette_for_surah_hero, pick_hero_theme, pick_random_recitations,
    resolve_home_card_options, seeded_shuffle, surah_of_the_day_for_time,
};
use bayaan_db::{
    DownloadedSurah, FavoriteReciter, FavoriteSurah, ListeningHistoryEntry, ReadingProgress,
    UserDb, UserPlaylist,
};
use bayaan_models::{AdhkarTimeWindow, Bookmark, LocalTimeContext, RewayahId, VerseKey};
use serde_json::Value;

type TestResult = Result<(), Box<dyn Error>>;

fn migration_root() -> Option<PathBuf> {
    if let Ok(override_dir) = std::env::var("BAYAAN_MIGRATION_DIR") {
        if override_dir.is_empty() || override_dir == "__MISSING__" {
            return None;
        }
        let path = PathBuf::from(override_dir);
        return path.is_dir().then_some(path);
    }
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    if let Some(root) = manifest
        .parent()
        .and_then(|p| p.parent())
        .and_then(|p| p.parent())
    {
        let relative = root.join(".bayaan-migration");
        if relative.is_dir() {
            return Some(relative);
        }
    }
    None
}

fn develop_ref_root() -> Option<PathBuf> {
    if let Ok(override_dir) = std::env::var("BAYAAN_DEVELOP_REF_DIR") {
        if override_dir.is_empty() || override_dir == "__MISSING__" {
            return None;
        }
        let path = PathBuf::from(override_dir);
        return path.is_dir().then_some(path);
    }
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    if let Some(parent) = manifest
        .parent()
        .and_then(|p| p.parent())
        .and_then(|p| p.parent())
    {
        if parent.join("package.json").is_file() {
            return Some(parent.to_path_buf());
        }
        let sibling = parent.join("Bayaan");
        if sibling.is_dir() {
            return Some(sibling);
        }
    }
    None
}

fn fixtures_dir() -> Option<PathBuf> {
    migration_root()
        .map(|r| r.join("m0_baseline/m6_fixtures"))
        .filter(|p| p.is_dir())
}

fn real_adhkar_json_path() -> Option<PathBuf> {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let mut candidates = Vec::new();
    if let Some(native_root) = manifest.parent().and_then(|p| p.parent()) {
        candidates.push(native_root.join("assets-linked/catalogs/adhkar.json"));
    }
    if let Some(dev_root) = develop_ref_root() {
        candidates.push(dev_root.join("data/adhkar.json"));
    }
    candidates.into_iter().find(|p| p.is_file())
}

fn real_reciters_json_path() -> Option<PathBuf> {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let native_root = manifest.parent()?.parent()?;
    let candidate = native_root.join("assets-linked/catalogs/reciters-fallback.json");
    candidate.exists().then_some(candidate)
}

fn load_fixture_json(filename: &str) -> Result<Option<Value>, Box<dyn Error>> {
    let Some(path) = fixtures_dir()
        .map(|d| d.join(filename))
        .filter(|p| p.is_file())
    else {
        return Ok(None);
    };
    let raw = std::fs::read_to_string(&path)?;
    Ok(Some(serde_json::from_str(&raw)?))
}

fn make_time(year: i32, month: u8, day: u8, weekday: u8, hour: u8, minute: u8) -> LocalTimeContext {
    LocalTimeContext {
        year,
        month,
        day,
        weekday,
        hour,
        minute,
        tz_offset_seconds: 0,
    }
}

fn synthetic_reciter_catalog() -> Result<ReciterCatalog, Box<dyn Error>> {
    let json = r#"[
        {
            "id": "rec-mishary",
            "name": "Mishary Alafasi",
            "slug": "mishary-alafasi",
            "rewayat": [
                {
                    "id": "rw-mishary-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://cdn.example.com/mishary",
                    "surah_total": 114,
                    "surah_list": [1, 2, 18, 36, 55, 67, 112, 113, 114],
                    "has_timestamps": true
                }
            ]
        },
        {
            "id": "rec-qarafi",
            "name": "Abdullah Qarafi",
            "slug": "abdullah-qarafi",
            "rewayat": [
                {
                    "id": "rw-qarafi-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://cdn.example.com/qarafi",
                    "surah_total": 114,
                    "surah_list": [1, 18, 67]
                }
            ]
        },
        {
            "id": "rec-hussary",
            "name": "Mahmoud Khalil Al-Hussary",
            "slug": "mahmoud-khalil-al-hussary",
            "rewayat": [
                {
                    "id": "rw-hussary-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://cdn.example.com/hussary-hafs",
                    "surah_total": 114,
                    "surah_list": [1, 2, 18, 67],
                    "has_timestamps": true
                },
                {
                    "id": "rw-hussary-warsh",
                    "name": "Warsh A'n Nafi'",
                    "style": "Murattal",
                    "server": "https://cdn.example.com/hussary-warsh",
                    "surah_total": 114,
                    "surah_list": [1, 2, 18, 67]
                }
            ]
        },
        {
            "id": "rec-basfar",
            "name": "Albaraa Basfar",
            "slug": "albaraa-basfar",
            "rewayat": [
                {
                    "id": "rw-basfar-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://cdn.example.com/basfar",
                    "surah_total": 114,
                    "surah_list": [1, 18, 67]
                }
            ]
        },
        {
            "id": "rec-bandar",
            "name": "Bandar Balilah",
            "slug": "bandar-balilah",
            "rewayat": [
                {
                    "id": "rw-bandar-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://cdn.example.com/bandar",
                    "surah_total": 114,
                    "surah_list": [1, 18, 67]
                }
            ]
        }
    ]"#;
    Ok(ReciterCatalog::from_json_str(json, None)?)
}
