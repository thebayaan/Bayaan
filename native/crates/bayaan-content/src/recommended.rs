//! Smart 20-language Quran translation & tafseer recommendation engine AND
//! canonical Home 12-Shelf, Hero Cards, Situational Ordering, Continue Reading,
//! Recent Activity, and Pinned Items engine.
//!
//! - Verbatim Rust port of `thebayaan/Bayaan` PR #589 (`i18n/recommendedContent.ts`):
//!   - Arabic (`LanguageCode::Ar`) requires **no translation** (`translation_id: None`)
//!     and recommends Arabic **Tafsir Muyassar** (`"16"`).
//!   - English (`LanguageCode::En`) uses bundled `"saheeh"` and bundled `"169"` (Ibn Kathir Abridged).
//!   - All 18 remaining shipped languages map to verified downloadable translation
//!     editions in `AVAILABLE_TRANSLATIONS` and native hosted tafaseer where available.
//! - Verbatim Rust port of `origin/develop` Home screen contract (`config/branding.js`,
//!   `components/RecitersView.tsx`, `components/hero/*`, `services/car/snapshot/situational.ts`,
//!   `utils/quranPages.ts`, `utils/randomRecitation.ts`, `components/sheets/options/homeCardOptions.tsx`):
//!   - Strictly **12 `branding.js` Home shelves** (NO Khatmah shelf).
//!   - All Hero cards (`BrowseAllHero`, `RandomRecitationHero`, `BrowseAllHeroSection` "All Surahs",
//!     `ContinueReadingHero` / `SurahOfTheDay`, `SavedAdhkarHero`) + 6 shared hero themes + 6 mesh palettes.
//!   - Deterministic LCG session shuffle (`9301 / 49297 / 233280`) with exact per-shelf seed offsets.
//!   - Time-of-day, Friday (Surah Al-Kahf), Bedtime (Surah Al-Mulk), and morning/evening situational ordering.
//!   - Continue Reading, validated Recent Activity, and Pinned items.

use std::collections::HashSet;

use bayaan_db::{ListeningHistoryEntry, ReadingProgress, UserDb, UserPlaylist};
use bayaan_models::{
    AdhkarTimeWindow, BayaanResult, LanguageCode, LocalTimeContext, RevelationPlace, RewayahId,
};
use bayaan_quran::{SURAH_ENTRIES, juz_for_madani_page, surah_entry};
use serde::{Deserialize, Serialize};

use crate::adhkar::{
    AdhkarEngine, AdhkarSuperCategory, SuperCategorySection, widget_adhkar_period,
};
use crate::catalog_data::{
    AVAILABLE_TAFASEER, AVAILABLE_TRANSLATIONS, BUNDLED_TRANSLATIONS, SYSTEM_PLAYLISTS,
    StaticTafseerEdition, StaticTranslationEdition, SystemPlaylistSpec,
};
use crate::reciters::{
    CANONICAL_REWAYAT_REGISTRY, CatalogReciter, ReciterCatalog, ReciterCollectionKind,
    canonical_reciter_id, situational_surah_for_time,
};

/// Bundled English translation active by default for non-Arabic users before any download.
pub const DEFAULT_TRANSLATION_ID: &str = "saheeh";

/// Bundled English tafseer imported offline on first launch (`ibn-kathir-tafseer-compact.json`).
pub const BUNDLED_TAFSEER_ID: &str = "169";

/// Recommended Quran translation & tafseer pair for one UI language.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct RecommendedLanguageContent {
    pub language: LanguageCode,
    /// Recommended translation ID (`"saheeh"` or an ID in `AVAILABLE_TRANSLATIONS`),
    /// or `None` for Arabic (`LanguageCode::Ar`) which needs no translation.
    pub translation_id: Option<&'static str>,
    /// Recommended native tafseer ID in `AVAILABLE_TAFASEER`, or `None` when none is hosted.
    pub tafseer_id: Option<&'static str>,
    /// `false` for Arabic (`ar`), `true` for all other 19 languages.
    pub needs_translation: bool,
}

/// Complete PR #589 recommendation registry covering all 20 shipped UI languages.
pub const RECOMMENDED_CONTENT_BY_LANGUAGE: [RecommendedLanguageContent; 20] = [
    RecommendedLanguageContent {
        language: LanguageCode::En,
        translation_id: Some("saheeh"),
        tafseer_id: Some("169"),
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ar,
        translation_id: None,
        tafseer_id: Some("16"),
        needs_translation: false,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Id,
        translation_id: Some("id.indonesian"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ur,
        translation_id: Some("ur.jalandhry"),
        tafseer_id: Some("160"),
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Tr,
        translation_id: Some("tr.diyanet"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Fr,
        translation_id: Some("fr.hamidullah"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Bn,
        translation_id: Some("bn.bengali"),
        tafseer_id: Some("164"),
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ms,
        translation_id: Some("ms.basmeih"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Fa,
        translation_id: Some("fa.fooladvand"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Es,
        translation_id: Some("es.garcia"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::De,
        translation_id: Some("de.bubenheim"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ru,
        translation_id: Some("ru.kuliev"),
        tafseer_id: Some("170"),
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Hi,
        translation_id: Some("hi.hindi"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Sw,
        translation_id: Some("sw.barwani"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ha,
        translation_id: Some("ha.gumi"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Uz,
        translation_id: Some("uz.sodik"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Bs,
        translation_id: Some("bs.korkut"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Nl,
        translation_id: Some("nl.siregar"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ml,
        translation_id: Some("ml.abdulhameed"),
        tafseer_id: None,
        needs_translation: true,
    },
    RecommendedLanguageContent {
        language: LanguageCode::Ta,
        translation_id: Some("ta.tamil"),
        tafseer_id: None,
        needs_translation: true,
    },
];

/// Recommended offline downloads still pending for a given UI language.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PendingRecommendedDownloads {
    pub language: LanguageCode,
    pub translation: Option<StaticTranslationEdition>,
    pub tafseer: Option<StaticTafseerEdition>,
    pub has_pending_downloads: bool,
}

/// Returns the curated [`RecommendedLanguageContent`] for `lang` in O(1) time.
pub const fn recommended_content_for_language(lang: LanguageCode) -> RecommendedLanguageContent {
    match lang {
        LanguageCode::En => RECOMMENDED_CONTENT_BY_LANGUAGE[0],
        LanguageCode::Ar => RECOMMENDED_CONTENT_BY_LANGUAGE[1],
        LanguageCode::Id => RECOMMENDED_CONTENT_BY_LANGUAGE[2],
        LanguageCode::Ur => RECOMMENDED_CONTENT_BY_LANGUAGE[3],
        LanguageCode::Tr => RECOMMENDED_CONTENT_BY_LANGUAGE[4],
        LanguageCode::Fr => RECOMMENDED_CONTENT_BY_LANGUAGE[5],
        LanguageCode::Bn => RECOMMENDED_CONTENT_BY_LANGUAGE[6],
        LanguageCode::Ms => RECOMMENDED_CONTENT_BY_LANGUAGE[7],
        LanguageCode::Fa => RECOMMENDED_CONTENT_BY_LANGUAGE[8],
        LanguageCode::Es => RECOMMENDED_CONTENT_BY_LANGUAGE[9],
        LanguageCode::De => RECOMMENDED_CONTENT_BY_LANGUAGE[10],
        LanguageCode::Ru => RECOMMENDED_CONTENT_BY_LANGUAGE[11],
        LanguageCode::Hi => RECOMMENDED_CONTENT_BY_LANGUAGE[12],
        LanguageCode::Sw => RECOMMENDED_CONTENT_BY_LANGUAGE[13],
        LanguageCode::Ha => RECOMMENDED_CONTENT_BY_LANGUAGE[14],
        LanguageCode::Uz => RECOMMENDED_CONTENT_BY_LANGUAGE[15],
        LanguageCode::Bs => RECOMMENDED_CONTENT_BY_LANGUAGE[16],
        LanguageCode::Nl => RECOMMENDED_CONTENT_BY_LANGUAGE[17],
        LanguageCode::Ml => RECOMMENDED_CONTENT_BY_LANGUAGE[18],
        LanguageCode::Ta => RECOMMENDED_CONTENT_BY_LANGUAGE[19],
    }
}

/// Returns `true` if `edition_id` is one of the bundled English translations (`saheeh` / `clear-quran`).
pub fn is_bundled_translation(edition_id: &str) -> bool {
    BUNDLED_TRANSLATIONS
        .iter()
        .any(|e| e.identifier == edition_id)
}

/// Returns `true` if `edition_id` is the top recommended translation for `lang`.
pub fn is_recommended_translation(edition_id: &str, lang: LanguageCode) -> bool {
    recommended_content_for_language(lang).translation_id == Some(edition_id)
}

/// Returns `true` if `edition_id` is the top recommended tafseer for `lang`.
pub fn is_recommended_tafseer(edition_id: &str, lang: LanguageCode) -> bool {
    recommended_content_for_language(lang).tafseer_id == Some(edition_id)
}

/// Computes smart default active translation IDs for `lang` given currently installed editions.
///
/// - For Arabic (`LanguageCode::Ar`), returns an **empty** `Vec` (no translation shown by default).
/// - For all other languages, activates the recommended edition if installed (or bundled),
///   otherwise falls back to `"saheeh"` when installed.
pub fn default_active_translations(
    lang: LanguageCode,
    installed_ids: &HashSet<String>,
) -> Vec<String> {
    let rec = recommended_content_for_language(lang);
    if !rec.needs_translation {
        return Vec::new();
    }
    if let Some(tid) = rec.translation_id
        && (installed_ids.contains(tid) || is_bundled_translation(tid))
    {
        return vec![tid.to_owned()];
    }
    if installed_ids.contains(DEFAULT_TRANSLATION_ID) {
        return vec![DEFAULT_TRANSLATION_ID.to_owned()];
    }
    Vec::new()
}

/// Computes smart default active tafseer ID for `lang` given currently installed tafaseer.
pub fn default_active_tafseer(
    lang: LanguageCode,
    installed_ids: &HashSet<String>,
) -> Option<String> {
    let rec = recommended_content_for_language(lang);
    if let Some(id) = rec.tafseer_id
        && installed_ids.contains(id)
    {
        return Some(id.to_owned());
    }
    if installed_ids.contains(BUNDLED_TAFSEER_ID) {
        return Some(BUNDLED_TAFSEER_ID.to_owned());
    }
    installed_ids.iter().next().cloned()
}

/// Returns recommended remote translation and/or tafseer editions not yet installed offline
/// for `lang` (used by onboarding and Settings language switch prompts).
pub fn pending_recommended_downloads(
    lang: LanguageCode,
    installed_translations: &HashSet<String>,
    installed_tafaseer: &HashSet<String>,
) -> PendingRecommendedDownloads {
    let rec = recommended_content_for_language(lang);

    let translation = rec
        .translation_id
        .filter(|id| !is_bundled_translation(id) && !installed_translations.contains(*id))
        .and_then(|id| {
            AVAILABLE_TRANSLATIONS
                .iter()
                .find(|e| e.identifier == id)
                .copied()
        });

    let tafseer = rec
        .tafseer_id
        .filter(|id| *id != BUNDLED_TAFSEER_ID && !installed_tafaseer.contains(*id))
        .and_then(|id| {
            AVAILABLE_TAFASEER
                .iter()
                .find(|e| e.identifier == id)
                .copied()
        });

    PendingRecommendedDownloads {
        language: lang,
        has_pending_downloads: translation.is_some() || tafseer.is_some(),
        translation,
        tafseer,
    }
}

// ============================================================================
// M6 Home 12-Shelf, Hero Cards, Situational Ordering & Activity Engine
// ============================================================================

/// Exact number of Home shelves in `config/branding.js` `homeRowConfig` (NO Khatmah shelf).
pub const HOME_SHELF_COUNT: usize = 12;

/// Number of RecitersView opens during which `"new-to-quran"` remains visible (`< 5`).
pub const NEW_TO_QURAN_MAX_OPENS: u32 = 5;

/// Maximum Continue Listening cards (`recentlyPlayedStore.ts`: `slice(0, 10)`).
pub const MAX_CONTINUE_LISTENING_CARDS: u32 = 10;

/// Default number of picks queued when tapping `RandomRecitationHero`.
pub const RANDOM_RECITATION_DEFAULT_PICKS: usize = 15;

/// Maximum number of deduplicated situational picks (`services/car/snapshot/situational.ts`).
pub const MAX_SITUATIONAL_PICKS: usize = 4;

/// Default gradient seed ID for `BrowseAllHeroSection` ("All Surahs").
pub const ALL_SURAHS_HERO_DEFAULT_SEED_ID: u32 = 999;

/// All 12 `BrowseAllHero` animated background tile hex colors (`components/hero/BrowseAllHero.tsx`).
pub const BROWSE_ALL_HERO_TILE_COLORS: [&str; 12] = [
    "#fbbf24", "#ef4444", "#8b5cf6", "#34d399", "#38bdf8", "#ec4899", "#f97316", "#06b6d4",
    "#a78bfa", "#fb923c", "#4ade80", "#f472b6",
];

/// All 10 gradient pool hex colors for `BrowseAllHeroSection` (`utils/gradientColors.ts`).
pub const ALL_SURAHS_GRADIENT_PALETTE: [&str; 10] = [
    "#7C3AED", "#2563EB", "#059669", "#DC2626", "#EA580C", "#0891B2", "#BE185D", "#4F46E5",
    "#B45309", "#047857",
];

/// Canonical 12 Home shelves matching `config/branding.js` `homeRowConfig` (NO Khatmah shelf).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum HomeShelfKind {
    ContinueListening,
    NewToQuran,
    Favorites,
    Featured,
    Adhkar,
    FollowAlong,
    Playlists,
    Exclusives,
    Tajweed,
    Memorization,
    Rewayat,
    Collection,
}

impl HomeShelfKind {
    /// All 12 canonical shelves in exact `config/branding.js` order (1..=12).
    pub const ALL: [Self; HOME_SHELF_COUNT] = [
        Self::ContinueListening,
        Self::NewToQuran,
        Self::Favorites,
        Self::Featured,
        Self::Adhkar,
        Self::FollowAlong,
        Self::Playlists,
        Self::Exclusives,
        Self::Tajweed,
        Self::Memorization,
        Self::Rewayat,
        Self::Collection,
    ];

    /// Canonical kebab-case `config/branding.js` row ID.
    pub const fn id(self) -> &'static str {
        match self {
            Self::ContinueListening => "continue-listening",
            Self::NewToQuran => "new-to-quran",
            Self::Favorites => "favorites",
            Self::Featured => "featured",
            Self::Adhkar => "adhkar",
            Self::FollowAlong => "follow-along",
            Self::Playlists => "playlists",
            Self::Exclusives => "exclusives",
            Self::Tajweed => "tajweed",
            Self::Memorization => "memorization",
            Self::Rewayat => "rewayat",
            Self::Collection => "collection",
        }
    }

    /// 1-based canonical order in `config/branding.js` (1..=12).
    pub const fn default_order(self) -> u8 {
        match self {
            Self::ContinueListening => 1,
            Self::NewToQuran => 2,
            Self::Favorites => 3,
            Self::Featured => 4,
            Self::Adhkar => 5,
            Self::FollowAlong => 6,
            Self::Playlists => 7,
            Self::Exclusives => 8,
            Self::Tajweed => 9,
            Self::Memorization => 10,
            Self::Rewayat => 11,
            Self::Collection => 12,
        }
    }

    /// Canonical i18n title key (`home_adhkar_contract_reference.json`).
    pub const fn title_i18n_key(self) -> &'static str {
        match self {
            Self::ContinueListening => "home:home.continueListening",
            Self::NewToQuran => "home:home.newToQuran",
            Self::Favorites => "home:home.yourFavorites",
            Self::Featured => "home:home.featuredReciters",
            Self::Adhkar => "common:terms.adhkar",
            Self::FollowAlong => "home:home.followAlong",
            Self::Playlists => "home:home.yourPlaylists",
            Self::Exclusives => "home:home.exclusives",
            Self::Tajweed => "home:home.bestForTajweed",
            Self::Memorization => "home:home.bestForMemorization",
            Self::Rewayat => "home:home.exploreByRewayah",
            Self::Collection => "home:home.fromYourCollection",
        }
    }

    /// Canonical English section title (`home_adhkar_contract_reference.json`).
    pub const fn title_en(self) -> &'static str {
        match self {
            Self::ContinueListening => "Continue Listening",
            Self::NewToQuran => "New to Quran? Start Here",
            Self::Favorites => "Your Favorites",
            Self::Featured => "Featured Reciters",
            Self::Adhkar => "Adhkar",
            Self::FollowAlong => "Follow Along",
            Self::Playlists => "Your Playlists",
            Self::Exclusives => "Exclusives",
            Self::Tajweed => "Best for Tajweed",
            Self::Memorization => "Best for Memorization",
            Self::Rewayat => "Explore by Rewayah",
            Self::Collection => "From your Collection",
        }
    }

    /// Card presentation variant matching `RecitersView.tsx`.
    pub const fn variant(self) -> HomeShelfVariant {
        match self {
            Self::ContinueListening => HomeShelfVariant::Recent,
            Self::Favorites => HomeShelfVariant::Circular,
            Self::Adhkar => HomeShelfVariant::AdhkarHorizontal,
            Self::Playlists => HomeShelfVariant::Playlist,
            Self::Exclusives => HomeShelfVariant::Featured,
            Self::Rewayat => HomeShelfVariant::Rewayat,
            Self::NewToQuran
            | Self::Featured
            | Self::FollowAlong
            | Self::Tajweed
            | Self::Memorization
            | Self::Collection => HomeShelfVariant::Default,
        }
    }

    /// Exact phone card geometry from `home_adhkar_contract_reference.json`.
    pub const fn phone_card_metrics(self) -> HomeShelfCardMetrics {
        match self {
            Self::ContinueListening => HomeShelfCardMetrics {
                width_pt: 120,
                height_pt: None,
                border_radius_pt: 14,
            },
            Self::Favorites => HomeShelfCardMetrics {
                width_pt: 70,
                height_pt: Some(64),
                border_radius_pt: 32,
            },
            Self::Adhkar => HomeShelfCardMetrics {
                width_pt: 140,
                height_pt: Some(100),
                border_radius_pt: 5,
            },
            Self::Playlists => HomeShelfCardMetrics {
                width_pt: 110,
                height_pt: Some(110),
                border_radius_pt: 14,
            },
            Self::Exclusives => HomeShelfCardMetrics {
                width_pt: 140,
                height_pt: Some(160),
                border_radius_pt: 14,
            },
            Self::Rewayat => HomeShelfCardMetrics {
                width_pt: 130,
                height_pt: Some(110),
                border_radius_pt: 14,
            },
            Self::NewToQuran
            | Self::Featured
            | Self::FollowAlong
            | Self::Tajweed
            | Self::Memorization
            | Self::Collection => HomeShelfCardMetrics {
                width_pt: 120,
                height_pt: Some(140),
                border_radius_pt: 14,
            },
        }
    }

    /// Exact session-shuffle seed offset from `RecitersView.tsx:546-605` (None for unshuffled shelves).
    pub const fn shuffle_seed_offset(self) -> Option<i64> {
        match self {
            Self::Favorites => Some(0),
            Self::Collection => Some(1),
            Self::Featured => Some(2),
            Self::Exclusives => Some(3),
            Self::NewToQuran => Some(4),
            Self::Tajweed => Some(5),
            Self::Memorization => Some(6),
            Self::Playlists => Some(8),
            Self::FollowAlong => Some(9),
            Self::ContinueListening | Self::Adhkar | Self::Rewayat => None,
        }
    }

    /// Parses a `branding.js` kebab-case or legacy snake_case shelf ID.
    pub fn parse_id(raw: &str) -> Option<Self> {
        match raw.trim() {
            "continue-listening" | "continue_listening" => Some(Self::ContinueListening),
            "new-to-quran" | "new_to_quran" => Some(Self::NewToQuran),
            "favorites" => Some(Self::Favorites),
            "featured" => Some(Self::Featured),
            "adhkar" => Some(Self::Adhkar),
            "follow-along" | "follow_along" => Some(Self::FollowAlong),
            "playlists" => Some(Self::Playlists),
            "exclusives" => Some(Self::Exclusives),
            "tajweed" => Some(Self::Tajweed),
            "memorization" => Some(Self::Memorization),
            "rewayat" => Some(Self::Rewayat),
            "collection" => Some(Self::Collection),
            _ => None,
        }
    }
}

/// One row entry in `config/branding.js` `homeRowConfig`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeRowConfigEntry {
    pub kind: HomeShelfKind,
    pub enabled: bool,
}

/// Default 12-row `config/branding.js` `homeRowConfig` (all enabled, canonical order).
pub const DEFAULT_HOME_ROW_CONFIG: [HomeRowConfigEntry; HOME_SHELF_COUNT] = [
    HomeRowConfigEntry {
        kind: HomeShelfKind::ContinueListening,
        enabled: true,
    },
    HomeRowConfigEntry {
        kind: HomeShelfKind::NewToQuran,
        enabled: true,
    },
    HomeRowConfigEntry {
        kind: HomeShelfKind::Favorites,
        enabled: true,
    },
    HomeRowConfigEntry {
        kind: HomeShelfKind::Featured,
        enabled: true,
    },
    HomeRowConfigEntry {
        kind: HomeShelfKind::Adhkar,
        enabled: true,
    },
    HomeRowConfigEntry {
        kind: HomeShelfKind::FollowAlong,
        enabled: true,
    },
    HomeRowConfigEntry {
        kind: HomeShelfKind::Playlists,
        enabled: true,
    },
    HomeRowConfigEntry {
        kind: HomeShelfKind::Exclusives,
        enabled: true,
    },
    HomeRowConfigEntry {
        kind: HomeShelfKind::Tajweed,
        enabled: true,
    },
    HomeRowConfigEntry {
        kind: HomeShelfKind::Memorization,
        enabled: true,
    },
    HomeRowConfigEntry {
        kind: HomeShelfKind::Rewayat,
        enabled: true,
    },
    HomeRowConfigEntry {
        kind: HomeShelfKind::Collection,
        enabled: true,
    },
];

/// Card layout variant for a Home shelf (`RecitersView.tsx`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum HomeShelfVariant {
    Recent,
    Default,
    Circular,
    AdhkarHorizontal,
    Playlist,
    Featured,
    Rewayat,
}

/// Phone card dimensions for a Home shelf (`home_adhkar_contract_reference.json`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeShelfCardMetrics {
    pub width_pt: u16,
    pub height_pt: Option<u16>,
    pub border_radius_pt: u16,
}

/// Trailing header button metadata on a Home shelf (e.g. `"Clear"` or `"See More"`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeShelfAction {
    pub label_i18n_key: String,
    pub label_en: String,
    pub route: Option<String>,
}

/// Rewayah card entry rendered in the `"rewayat"` Home shelf (`data/rewayat.ts` `getAllRewayatTypes()`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeRewayahCard {
    pub slug: String,
    pub display_name: String,
    pub canonical_name: String,
    pub teacher: String,
    pub student: String,
    pub mushaf_rewayah: Option<RewayahId>,
    pub reciter_count: u32,
}

/// Serializable owned summary of a curated Bayaan system playlist (`SYSTEM_PLAYLISTS`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeSystemPlaylist {
    pub id: String,
    pub title: String,
    pub subtitle: Option<String>,
    pub description: String,
    pub background_color: String,
    pub surah_ids: Vec<u16>,
}

impl From<&SystemPlaylistSpec> for HomeSystemPlaylist {
    fn from(spec: &SystemPlaylistSpec) -> Self {
        Self {
            id: spec.id.to_owned(),
            title: spec.title.to_owned(),
            subtitle: spec.subtitle.map(str::to_owned),
            description: spec.description.to_owned(),
            background_color: spec.background_color.to_owned(),
            surah_ids: spec.surah_ids.to_vec(),
        }
    }
}

/// Responsive iPad shelf layout metrics (`utils/gridLayout.ts:58-72`).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct IpadShelfLayout {
    pub num_columns: u32,
    pub card_width: f64,
    pub avatar_width: f64,
    pub leading_padding: f64,
    pub gap: f64,
}

/// Computes exact iPad horizontal shelf dimensions (`home_adhkar_contract_reference.json:69-78`).
pub fn compute_ipad_shelf_layout(pane_width: f64) -> IpadShelfLayout {
    const LEADING_PADDING: f64 = 16.0;
    const GAP: f64 = 12.0;
    const PEEK: f64 = 0.3;
    const MIN_COLUMNS: f64 = 2.0;
    const MIN_CARD_WIDTH: f64 = 150.0;
    const MIN_AVATAR_WIDTH: f64 = 96.0;

    let visible_width = (pane_width - LEADING_PADDING).max(0.0);
    let fit_cards = ((visible_width - PEEK * MIN_CARD_WIDTH) / (MIN_CARD_WIDTH + GAP)).floor();
    let num_columns_f = fit_cards.max(MIN_COLUMNS).max(1.0);
    let card_width = ((visible_width - GAP * num_columns_f) / (num_columns_f + PEEK)).max(0.0);

    let fit_avatars =
        ((visible_width - PEEK * MIN_AVATAR_WIDTH) / (MIN_AVATAR_WIDTH + GAP)).floor();
    let avatar_cols = fit_avatars.max(MIN_COLUMNS).max(1.0);
    let avatar_width = ((visible_width - GAP * avatar_cols) / (avatar_cols + PEEK)).max(0.0);

    IpadShelfLayout {
        num_columns: num_columns_f as u32,
        card_width,
        avatar_width,
        leading_padding: LEADING_PADDING,
        gap: GAP,
    }
}

// ── Shared Hero Themes & Surah Gradient Meshes ──────────────────────────────

/// Zero-allocation static hero color theme (`components/hero/heroThemes.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct StaticHeroColorTheme {
    pub key: &'static str,
    pub bg: [&'static str; 2],
    pub bg_light: [&'static str; 2],
    pub accent: &'static str,
    pub accent_light: &'static str,
    pub accent_dim: &'static str,
    pub accent_dark: &'static str,
}

/// Owned, serde-roundtrippable hero color theme (`components/hero/heroThemes.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HeroColorTheme {
    pub key: String,
    pub bg: [String; 2],
    pub bg_light: [String; 2],
    pub accent: String,
    pub accent_light: String,
    pub accent_dim: String,
    pub accent_dark: String,
}

impl From<StaticHeroColorTheme> for HeroColorTheme {
    fn from(t: StaticHeroColorTheme) -> Self {
        Self {
            key: t.key.to_owned(),
            bg: [t.bg[0].to_owned(), t.bg[1].to_owned()],
            bg_light: [t.bg_light[0].to_owned(), t.bg_light[1].to_owned()],
            accent: t.accent.to_owned(),
            accent_light: t.accent_light.to_owned(),
            accent_dim: t.accent_dim.to_owned(),
            accent_dark: t.accent_dark.to_owned(),
        }
    }
}

/// Exact 6 shared hero color themes (`components/hero/heroThemes.ts:25-80`).
pub const HERO_THEMES: [StaticHeroColorTheme; 6] = [
    StaticHeroColorTheme {
        key: "purple",
        bg: ["#1a1520", "#2a1f35"],
        bg_light: ["#f5f0ff", "#ede5ff"],
        accent: "#a78bfa",
        accent_light: "#c4b5fd",
        accent_dim: "#8b5cf6",
        accent_dark: "#6d28d9",
    },
    StaticHeroColorTheme {
        key: "gold",
        bg: ["#1a1510", "#2a2018"],
        bg_light: ["#fdf8f0", "#faf0e0"],
        accent: "#d4a574",
        accent_light: "#e8c49a",
        accent_dim: "#c09060",
        accent_dark: "#92400e",
    },
    StaticHeroColorTheme {
        key: "teal",
        bg: ["#0a1a1a", "#0f2b2b"],
        bg_light: ["#f0fdfa", "#e6faf5"],
        accent: "#5eead4",
        accent_light: "#99f6e4",
        accent_dim: "#2dd4bf",
        accent_dark: "#0f766e",
    },
    StaticHeroColorTheme {
        key: "rose",
        bg: ["#1c1015", "#2e1a25"],
        bg_light: ["#fff1f2", "#ffe4e6"],
        accent: "#fda4af",
        accent_light: "#fecdd3",
        accent_dim: "#fb7185",
        accent_dark: "#be123c",
    },
    StaticHeroColorTheme {
        key: "indigo",
        bg: ["#0f172a", "#1e293b"],
        bg_light: ["#eef2ff", "#e0e7ff"],
        accent: "#a5b4fc",
        accent_light: "#c7d2fe",
        accent_dim: "#818cf8",
        accent_dark: "#4338ca",
    },
    StaticHeroColorTheme {
        key: "emerald",
        bg: ["#0a1f15", "#14532d"],
        bg_light: ["#f0fdf4", "#dcfce7"],
        accent: "#86efac",
        accent_light: "#bbf7d0",
        accent_dim: "#4ade80",
        accent_dark: "#15803d",
    },
];

/// Deterministically selects one of the 6 static [`HERO_THEMES`] from `session_seed`.
pub const fn static_hero_theme(session_seed: i64) -> StaticHeroColorTheme {
    HERO_THEMES[(session_seed.unsigned_abs() % 6) as usize]
}

/// Deterministically selects one of the 6 [`HERO_THEMES`] as an owned [`HeroColorTheme`]
/// (`components/hero/heroThemes.ts:83-86`).
pub fn pick_hero_theme(session_seed: i64) -> HeroColorTheme {
    HeroColorTheme::from(static_hero_theme(session_seed))
}

/// Zero-allocation static Surah gradient mesh palette (`components/hero/SurahGradientMesh.tsx`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct StaticSurahMeshPalette {
    pub index: u8,
    pub name: &'static str,
    pub colors: [&'static str; 4],
}

/// Owned, serde-roundtrippable Surah gradient mesh 4-blob color palette.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SurahMeshPalette {
    pub index: u8,
    pub name: String,
    pub colors: [String; 4],
}

impl From<StaticSurahMeshPalette> for SurahMeshPalette {
    fn from(p: StaticSurahMeshPalette) -> Self {
        Self {
            index: p.index,
            name: p.name.to_owned(),
            colors: [
                p.colors[0].to_owned(),
                p.colors[1].to_owned(),
                p.colors[2].to_owned(),
                p.colors[3].to_owned(),
            ],
        }
    }
}

/// Exact 6 mesh palettes (`components/hero/SurahGradientMesh.tsx:12-25`).
pub const SURAH_MESH_PALETTES: [StaticSurahMeshPalette; 6] = [
    StaticSurahMeshPalette {
        index: 0,
        name: "Purple dream",
        colors: ["#e879f9", "#a78bfa", "#38bdf8", "#34d399"],
    },
    StaticSurahMeshPalette {
        index: 1,
        name: "Ocean depths",
        colors: ["#38bdf8", "#818cf8", "#5eead4", "#a78bfa"],
    },
    StaticSurahMeshPalette {
        index: 2,
        name: "Golden hour",
        colors: ["#fbbf24", "#fb923c", "#f87171", "#e879f9"],
    },
    StaticSurahMeshPalette {
        index: 3,
        name: "Rose garden",
        colors: ["#f9a8d4", "#fb7185", "#a78bfa", "#38bdf8"],
    },
    StaticSurahMeshPalette {
        index: 4,
        name: "Emerald forest",
        colors: ["#34d399", "#86efac", "#38bdf8", "#a78bfa"],
    },
    StaticSurahMeshPalette {
        index: 5,
        name: "Twilight",
        colors: ["#a5b4fc", "#c4b5fd", "#f9a8d4", "#5eead4"],
    },
];

/// Returns `MESH_PALETTES[(surah_id - 1) % 6]` (`SurahGradientMesh.tsx:29-31`).
pub fn mesh_palette_for_surah(surah_id: u16) -> SurahMeshPalette {
    SurahMeshPalette::from(SURAH_MESH_PALETTES[(surah_id.saturating_sub(1) as usize) % 6])
}

/// Returns `MESH_PALETTES[Math.abs(djb2_xor(key)) % 6]` (`SurahGradientMesh.tsx:43-50`).
pub fn mesh_palette_for_key(key: &str) -> SurahMeshPalette {
    let mut hash: i32 = 5381;
    for unit in key.encode_utf16() {
        hash = hash.wrapping_mul(33) ^ i32::from(unit);
    }
    SurahMeshPalette::from(SURAH_MESH_PALETTES[(hash.unsigned_abs() % 6) as usize])
}

/// Returns `MESH_PALETTES[Math.abs(session_seed + 2) % 6]` (`SurahsHero.tsx:66-69`).
pub fn mesh_palette_for_surah_hero(session_seed: i64) -> SurahMeshPalette {
    SurahMeshPalette::from(
        SURAH_MESH_PALETTES[(session_seed.wrapping_add(2).unsigned_abs() % 6) as usize],
    )
}

// ── Hero Card Models ────────────────────────────────────────────────────────

const BROWSE_ALL_HERO_VARIANTS: [(&str, &str, &str, &str); 6] = [
    (
        "browseAllHero.titles.fullCollection",
        "Browse the Full Collection",
        "browseAllHero.labels.allReciters",
        "All Reciters",
    ),
    (
        "browseAllHero.titles.everyReciter",
        "Explore Every Reciter",
        "browseAllHero.labels.browseVoices",
        "Browse Voices",
    ),
    (
        "browseAllHero.titles.everyVoice",
        "Every Voice, One Place",
        "browseAllHero.labels.discover",
        "Discover",
    ),
    (
        "browseAllHero.titles.worldOfRecitations",
        "A World of Recitations",
        "browseAllHero.labels.fullLibrary",
        "Full Library",
    ),
    (
        "browseAllHero.titles.allRecitersAwait",
        "All Reciters Await",
        "browseAllHero.labels.explore",
        "Explore",
    ),
    (
        "browseAllHero.titles.oneTap",
        "Every Reciter, One Tap",
        "browseAllHero.labels.browse",
        "Browse",
    ),
];

const RANDOM_RECITATION_HERO_VARIANTS: [(&str, &str); 6] = [
    ("Shuffle & Listen", "Let the Quran surprise you"),
    ("Discover", "Hear something new"),
    ("Explore", "Discover a new voice"),
    ("Random Recitation", "Surprise me"),
    ("Shuffle & Listen", "Explore the unexpected"),
    ("Random Mix", "A recitation chosen just for this moment"),
];

/// `BrowseAllHero` card descriptor (`components/hero/BrowseAllHero.tsx`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BrowseAllHeroCard {
    pub route: String,
    pub height_pt: u16,
    pub border_radius_pt: u16,
    pub variant_index: usize,
    pub title_i18n_key: String,
    pub title_en: String,
    pub label_i18n_key: String,
    pub label_en: String,
    pub theme: HeroColorTheme,
    pub animated_column_count: u8,
}

/// `RandomRecitationHero` card descriptor (`components/hero/RandomRecitationHero.tsx`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RandomRecitationHeroCard {
    pub height_pt: u16,
    pub border_radius_pt: u16,
    pub padding_pt: u16,
    pub background_design: String,
    pub dark_base_hex: String,
    pub light_base_hex: String,
    pub variant_index: usize,
    pub label_en: String,
    pub subtitle_en: String,
    pub picks_count: usize,
}

/// `BrowseAllHeroSection` ("All Surahs") card descriptor (`components/hero/BrowseAllReciters.tsx`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AllSurahsHeroCard {
    pub route: String,
    pub border_radius_pt: u16,
    pub padding_pt: u16,
    pub default_seed_id: u32,
    pub title_i18n_key: String,
    pub title_en: String,
    pub subtitle_i18n_key: String,
    pub subtitle_en: String,
    pub gradient_colors: Vec<String>,
}

/// `SurahsHero` / `ContinueReadingHero` / `SurahOfTheDay` card descriptor.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ContinueReadingHeroCard {
    pub is_continue_reading: bool,
    pub header_label: String,
    pub surah_id: u16,
    pub surah_name: String,
    pub surah_name_arabic: String,
    pub translated_name_english: String,
    pub verses_count: u16,
    pub revelation_place: RevelationPlace,
    pub resume_page: Option<u16>,
    pub route: String,
    pub height_pt: u16,
    pub border_radius_pt: u16,
    pub theme: HeroColorTheme,
    pub mesh_palette: SurahMeshPalette,
}

/// `SavedAdhkarHero` card descriptor (`components/hero/SavedAdhkarHero.tsx`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SavedAdhkarHeroCard {
    pub saved_count: u32,
    pub title_en: String,
    pub subtitle_en: String,
    pub route: String,
    pub height_pt: u16,
    pub border_radius_pt: u16,
    pub theme: HeroColorTheme,
}

/// All Home / Surahs / Adhkar Hero cards built deterministically for a session & local time.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeHeroBundle {
    pub session_seed: i64,
    pub shared_theme: HeroColorTheme,
    pub browse_all_hero: BrowseAllHeroCard,
    pub random_recitation_hero: RandomRecitationHeroCard,
    pub all_surahs_hero: AllSurahsHeroCard,
    pub continue_reading_hero: ContinueReadingHeroCard,
    pub saved_adhkar_hero: Option<SavedAdhkarHeroCard>,
}

/// One weighted random recitation pick (`utils/randomRecitation.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RandomRecitationPick {
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: String,
    pub surah_id: u16,
}

// ── Situational Time-of-Day & Friday Context ────────────────────────────────

/// Local day part governing situational picks (`services/car/snapshot/situational.ts:47-65`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum LocalDayPart {
    /// `04:00..=10:59` local
    Morning,
    /// `11:00..=16:59` local
    Afternoon,
    /// `17:00..=20:59` local
    Evening,
    /// `21:00..=03:59` local
    Night,
}

impl LocalDayPart {
    pub const fn from_hour(hour: u8) -> Self {
        if hour >= 4 && hour < 11 {
            Self::Morning
        } else if hour >= 11 && hour < 17 {
            Self::Afternoon
        } else if hour >= 17 && hour < 21 {
            Self::Evening
        } else {
            Self::Night
        }
    }
}

/// Widget / Smart Stack `BayaanNow` mode (`home_adhkar_contract_reference.json:802-808`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum BayaanNowMode {
    Listening,
    MorningAdhkar,
    EveningAdhkar,
    Bedtime,
}

/// Action target for one situational pick (`services/car/snapshot/situational.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum SituationalPickTarget {
    Surah {
        surah_id: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
    },
    SystemPlaylist {
        playlist_id: String,
        surah_ids: Vec<u16>,
        color: String,
    },
}

/// One deduplicated situational pick ordered by contract priority 1..6 (`situational.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SituationalPick {
    pub id: String,
    pub title: String,
    pub subtitle: String,
    pub priority: u8,
    pub target: SituationalPickTarget,
}

/// Owned situational surah prompt (`"friday_kahf"` = 18 or `"bedtime_mulk"` = 67).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeSituationalSurah {
    pub surah: u16,
    pub reason_key: String,
}

/// Complete deterministic situational state for Home, CarPlay, and Widgets at `LocalTimeContext`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HomeSituationalContext {
    pub day_part: LocalDayPart,
    pub is_friday_kahf_window: bool,
    pub is_bedtime_mulk_window: bool,
    pub surah_of_the_day: u16,
    pub situational_surah: Option<HomeSituationalSurah>,
    pub adhkar_clock_window: AdhkarTimeWindow,
    pub adhkar_widget_period: AdhkarTimeWindow,
    pub situational_adhkar_super_id: Option<String>,
    pub bayaan_now_mode: BayaanNowMode,
    pub bayaan_now_relevance: f64,
    pub situational_picks: Vec<SituationalPick>,
    /// Main 13 Adhkar super-category IDs ordered with the active time-of-day super-category first.
    pub situational_adhkar_order: Vec<String>,
    /// All 12 system playlists ordered with Friday Essentials / active time-of-day playlist first.
    pub situational_playlist_order: Vec<HomeSystemPlaylist>,
    /// Up to 8 Featured reciters prioritized to have the active situational surah (Al-Kahf / Al-Mulk).
    pub situational_reciters: Vec<CatalogReciter>,
}

// ── Continue Reading, Recent Activity & Pinned Items ────────────────────────

/// Resolved Continue Reading state for Home / Surahs hero (`utils/quranPages.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ContinueReadingState {
    pub surah_id: u16,
    pub surah_name: String,
    pub surah_name_arabic: String,
    pub ayah: Option<u16>,
    pub page: u16,
    pub juz: u8,
    pub updated_at_ms: i64,
}

/// Active Adhkar playback session summary surfaced as the leading tile of `"continue-listening"`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ActiveAdhkarSessionSummary {
    pub list_id: String,
    pub list_title: String,
    pub dhikr_id: String,
    pub current_index: usize,
    pub total_items: usize,
    pub is_playing: bool,
}

impl ActiveAdhkarSessionSummary {
    /// Progress fraction `(current_index + 1) / total_items` matching `AdhkarSessionCard.tsx`.
    pub fn progress_fraction(&self) -> f64 {
        if self.total_items == 0 {
            0.0
        } else {
            ((self.current_index + 1) as f64 / self.total_items as f64).clamp(0.0, 1.0)
        }
    }

    /// Remaining dhikr count `total_items - current_index - 1` matching `AdhkarSessionCard.tsx`.
    pub fn remaining_items(&self) -> usize {
        self.total_items
            .saturating_sub(self.current_index.saturating_add(1))
    }
}

/// Enriched recent-listening card item (`RecentReciterCard.tsx`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct HomeRecentActivityItem {
    pub entry: ListeningHistoryEntry,
    pub remaining_label: String,
    pub progress_fraction: f64,
}

/// Kind of pinned quick-access item surfaced on Home.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum HomePinnedKind {
    ActiveAdhkarSession,
    ReadingBookmark,
    SavedAdhkarCollection,
    Custom,
}

/// Pinned / quick-resume item surfaced on Home.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomePinnedItem {
    pub id: String,
    pub kind: HomePinnedKind,
    pub title: String,
    pub subtitle: Option<String>,
    pub route: String,
}

/// Completed-surah listening context used for situational `"now:upnext"` pick generation.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LastCompletedRecitation {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_id: u16,
    pub available_surah_ids: Vec<u16>,
}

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

    /// Structural invariant verifier (`no_khatmah_shelf_invariant`): always `false`.
    pub fn has_khatmah_shelf(&self) -> bool {
        self.shelves
            .iter()
            .any(|s| s.id.to_ascii_lowercase().contains("khatmah"))
    }
}

// ── Home Card Options Sheet Capability Resolver ─────────────────────────────

/// Variant of `HomeCardOptionsSheet` (`components/sheets/options/homeCardOptions.tsx`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum HomeCardVariant {
    Recent,
    Reciter,
}

/// Action identifier inside `HomeCardOptionsSheet` in canonical display order.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum HomeCardActionId {
    Continue,
    Queue,
    Reciter,
    Favorite,
    Love,
    Collection,
    Share,
    Remove,
}

/// Input payload for [`resolve_home_card_options`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeCardOptionsInput {
    pub reciter_id: String,
    pub reciter_name: String,
    pub surah_id: Option<u16>,
    pub surah_name: Option<String>,
    pub rewayat_id: Option<String>,
    pub user_recitation_id: Option<String>,
    pub upload_resolved: bool,
    pub upload_reciter_id: Option<String>,
    pub upload_surah_id: Option<u16>,
    pub is_favorite_reciter: bool,
    pub is_loved: bool,
    pub variant: HomeCardVariant,
}

/// One resolved action row in `HomeCardOptionsSheet`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeCardAction {
    pub id: HomeCardActionId,
    pub label_en: String,
    pub sf_symbol: String,
    pub destructive: bool,
}

/// Resolved sheet header, capability flags, and ordered actions (`homeCardOptions.tsx`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HomeCardOptionsPlan {
    pub title: String,
    pub subtitle: Option<String>,
    pub is_upload: bool,
    pub can_add_to_queue: bool,
    pub can_use_reciter: bool,
    pub can_use_recitation: bool,
    pub can_share: bool,
    pub actions: Vec<HomeCardAction>,
}

/// Resolves exact `HomeCardOptionsSheet` capability flags and ordered actions
/// (`home_adhkar_contract_reference.json:646-729`).
pub fn resolve_home_card_options(input: &HomeCardOptionsInput) -> HomeCardOptionsPlan {
    let is_upload = input.user_recitation_id.is_some();
    let action_reciter_id = if is_upload {
        input.upload_reciter_id.as_deref()
    } else if input.reciter_id.is_empty() {
        None
    } else {
        Some(input.reciter_id.as_str())
    };
    let action_surah_id = if is_upload {
        input.upload_surah_id
    } else {
        input.surah_id
    };

    let can_add_to_queue = !is_upload || input.upload_resolved;
    let can_use_reciter = action_reciter_id.is_some();
    let can_use_recitation =
        !is_upload || (action_reciter_id.is_some() && action_surah_id.is_some());
    let can_share = !is_upload;

    let (title, subtitle) = match input.variant {
        HomeCardVariant::Recent => (
            input
                .surah_name
                .clone()
                .unwrap_or_else(|| input.reciter_name.clone()),
            Some(input.reciter_name.clone()),
        ),
        HomeCardVariant::Reciter => (input.reciter_name.clone(), None),
    };

    let is_recent = input.variant == HomeCardVariant::Recent;
    let mut actions = Vec::with_capacity(8);

    if is_recent {
        actions.push(HomeCardAction {
            id: HomeCardActionId::Continue,
            label_en: "Continue playing".to_owned(),
            sf_symbol: "play".to_owned(),
            destructive: false,
        });
    }
    if is_recent && can_add_to_queue {
        actions.push(HomeCardAction {
            id: HomeCardActionId::Queue,
            label_en: "Add to queue".to_owned(),
            sf_symbol: "text.badge.plus".to_owned(),
            destructive: false,
        });
    }
    if can_use_reciter {
        actions.push(HomeCardAction {
            id: HomeCardActionId::Reciter,
            label_en: "Go to reciter".to_owned(),
            sf_symbol: "person".to_owned(),
            destructive: false,
        });
        actions.push(HomeCardAction {
            id: HomeCardActionId::Favorite,
            label_en: if input.is_favorite_reciter {
                "Remove reciter from favorites".to_owned()
            } else {
                "Add reciter to favorites".to_owned()
            },
            sf_symbol: if input.is_favorite_reciter {
                "star.fill".to_owned()
            } else {
                "star".to_owned()
            },
            destructive: false,
        });
    }
    if is_recent && can_use_recitation {
        actions.push(HomeCardAction {
            id: HomeCardActionId::Love,
            label_en: if input.is_loved {
                "Remove from loved".to_owned()
            } else {
                "Add to loved".to_owned()
            },
            sf_symbol: if input.is_loved {
                "heart.fill".to_owned()
            } else {
                "heart".to_owned()
            },
            destructive: false,
        });
        actions.push(HomeCardAction {
            id: HomeCardActionId::Collection,
            label_en: "Add to collection".to_owned(),
            sf_symbol: "plus.circle".to_owned(),
            destructive: false,
        });
    }
    if can_share {
        actions.push(HomeCardAction {
            id: HomeCardActionId::Share,
            label_en: "Share".to_owned(),
            sf_symbol: "square.and.arrow.up".to_owned(),
            destructive: false,
        });
    }
    if is_recent {
        actions.push(HomeCardAction {
            id: HomeCardActionId::Remove,
            label_en: "Remove from recents".to_owned(),
            sf_symbol: "minus.circle".to_owned(),
            destructive: true,
        });
    }

    HomeCardOptionsPlan {
        title,
        subtitle,
        is_upload,
        can_add_to_queue,
        can_use_reciter,
        can_use_recitation,
        can_share,
        actions,
    }
}

// ── Public Algorithms & Entrypoints ─────────────────────────────────────────

/// Deterministic LCG + Fisher-Yates session shuffle matching `components/RecitersView.tsx:467-482`:
/// `currentSeed = (currentSeed * 9301 + 49297) % 233280; random = currentSeed / 233280`.
pub fn seeded_shuffle<T: Clone>(items: &[T], seed: i64) -> Vec<T> {
    let mut shuffled = items.to_vec();
    let len = shuffled.len();
    if len <= 1 {
        return shuffled;
    }

    let mut current_seed = seed.rem_euclid(233_280);
    let mut next_random = || -> f64 {
        current_seed = (current_seed * 9301 + 49_297).rem_euclid(233_280);
        current_seed as f64 / 233_280.0
    };

    for i in (1..len).rev() {
        let j = ((next_random() * (i + 1) as f64).floor() as usize).min(i);
        shuffled.swap(i, j);
    }
    shuffled
}

/// Exact Surah of the Day formula matching `utils/quranPages.ts:17-23`:
/// `dayOfYear = floor((Date.UTC(y, m, d) - Date.UTC(y, 0, 0)) / 86400000); SURAHS[dayOfYear % 114]`.
pub fn surah_of_the_day_for_time(time: &LocalTimeContext) -> u16 {
    let doy = local_day_of_year(time.year, time.month, time.day);
    ((doy % 114) as u16) + 1
}

/// Exact Continue Reading surah resolution matching `utils/quranPages.ts:46-60` (`getLastReadSurah`):
/// prefers `saved_surah_id` (when valid `1..=114`), otherwise returns the last surah whose
/// `start_page <= page` (fixes mid-page surah starts like Ya-Sin).
pub fn last_read_surah_for_page(page: u16, saved_surah_id: Option<u16>) -> u16 {
    if let Some(id) = saved_surah_id
        && (1..=114).contains(&id)
    {
        return id;
    }
    let clamped = page.clamp(1, 604);
    let mut last_started = 1u16;
    for entry in &SURAH_ENTRIES {
        if entry.start_page <= clamped {
            last_started = entry.id;
        }
    }
    last_started
}

/// Validates a listening history entry against corruption (`components/RecitersView.tsx:527-538`).
pub fn is_valid_recent_track(entry: &ListeningHistoryEntry) -> bool {
    if entry.is_user_upload {
        entry
            .user_recitation_id
            .as_deref()
            .is_some_and(|id| !id.trim().is_empty())
    } else {
        !entry.reciter_id.trim().is_empty()
            && entry.surah_number.is_some_and(|s| (1..=114).contains(&s))
    }
}

/// Formats remaining playback duration matching `components/cards/RecentReciterCard.tsx:146-177`.
pub fn format_remaining_time(remaining_seconds: f64, effective_duration_seconds: f64) -> String {
    if !effective_duration_seconds.is_finite() || effective_duration_seconds <= 0.0 {
        return "—".to_owned();
    }
    if !remaining_seconds.is_finite() || remaining_seconds <= 0.0 {
        return "0s".to_owned();
    }
    if remaining_seconds < 60.0 {
        let secs = remaining_seconds.ceil().max(1.0) as u64;
        return format!("{secs}s");
    }
    let total_minutes = (remaining_seconds / 60.0).round() as u64;
    if total_minutes < 60 {
        format!("{total_minutes}m")
    } else {
        let hours = ((total_minutes as f64) / 60.0).round().max(1.0) as u64;
        format!("{hours}h")
    }
}

/// Computes `BayaanNowMode` and relevance score matching `home_adhkar_contract_reference.json:802-808`.
pub const fn bayaan_now_mode_for_time(
    time: &LocalTimeContext,
    is_audio_playing: bool,
) -> (BayaanNowMode, f64) {
    if is_audio_playing {
        return (BayaanNowMode::Listening, 1.0);
    }
    if time.hour >= 4 && time.hour < 11 {
        (BayaanNowMode::MorningAdhkar, 0.7)
    } else if time.hour >= 15 && time.hour < 20 {
        (BayaanNowMode::EveningAdhkar, 0.7)
    } else if time.hour >= 21 || time.hour < 4 {
        (BayaanNowMode::Bedtime, 0.6)
    } else {
        (BayaanNowMode::Listening, 0.2)
    }
}

/// Deterministic weighted random recitation picker matching `utils/randomRecitation.ts:20-145`.
///
/// Surah weighting is `1 / sqrt(surah_id)` favoring longer surahs, with Al-Fatihah (`id == 1`)
/// de-weighted to `1 / sqrt(50)`.
pub fn pick_random_recitations(
    catalog: &ReciterCatalog,
    count: usize,
    seed: i64,
) -> Vec<RandomRecitationPick> {
    let reciters = catalog.all();
    if reciters.is_empty() || count == 0 {
        return Vec::new();
    }

    let mut current_seed = seed.rem_euclid(233_280);
    let mut next_random = || -> f64 {
        current_seed = (current_seed * 9301 + 49_297).rem_euclid(233_280);
        current_seed as f64 / 233_280.0
    };

    let mid_surah_weight = 1.0 / 50.0_f64.sqrt();
    let mut picks = Vec::with_capacity(count);

    for _ in 0..count {
        let r_idx = ((next_random() * reciters.len() as f64).floor() as usize)
            .min(reciters.len().saturating_sub(1));
        let reciter = &reciters[r_idx];
        let Some(primary_rw) = reciter
            .rewayat
            .iter()
            .rev() // the first of equals, as RN; max_by_key keeps the last
            .max_by_key(|rw| rw.surah_total.max(rw.surah_list.len() as u16))
        else {
            continue;
        };

        let available_surahs: Vec<u16> = if primary_rw.surah_list.is_empty() {
            (1..=114).collect()
        } else {
            primary_rw.surah_list.clone()
        };

        let surah_id = if available_surahs.is_empty() {
            1
        } else {
            let mut total_weight = 0.0;
            let weights: Vec<f64> = available_surahs
                .iter()
                .map(|&s| {
                    let w = if s == 1 {
                        mid_surah_weight
                    } else {
                        1.0 / f64::from(s).sqrt()
                    };
                    total_weight += w;
                    w
                })
                .collect();
            let mut roll = next_random() * total_weight;
            let mut chosen = available_surahs[available_surahs.len().saturating_sub(1)];
            for (i, &w) in weights.iter().enumerate() {
                roll -= w;
                if roll <= 0.0 {
                    chosen = available_surahs[i];
                    break;
                }
            }
            chosen
        };

        let matching_rw: Vec<&str> = reciter
            .rewayat
            .iter()
            .filter(|rw| rw.has_surah(surah_id))
            .map(|rw| rw.id.as_str())
            .collect();
        let rewayat_id = if !matching_rw.is_empty() {
            let rw_idx = ((next_random() * matching_rw.len() as f64).floor() as usize)
                .min(matching_rw.len().saturating_sub(1));
            matching_rw[rw_idx].to_owned()
        } else {
            primary_rw.id.clone()
        };

        picks.push(RandomRecitationPick {
            reciter_id: reciter.id.clone(),
            reciter_name: reciter.name.clone(),
            rewayat_id,
            surah_id,
        });
    }

    picks
}

/// Returns the 13 main Adhkar super-category IDs ordered situationally for `time`:
/// - `04:00..=10:59`: `"morning-adhkar"` first
/// - `11:00..=14:59`: `"morning-adhkar"` first (clock window is Morning)
/// - `15:00..=20:59`: `"evening-adhkar"` first
/// - `21:00..=03:59`: `"before-sleep"` first, followed by `"evening-adhkar"`
pub fn situational_adhkar_order_for_time(
    time: &LocalTimeContext,
    adhkar: Option<&AdhkarEngine>,
) -> Vec<String> {
    const CANONICAL_MAIN_INTERLEAVED: [&str; 13] = [
        "morning-adhkar",
        "evening-adhkar",
        "salah",
        "before-sleep",
        "after-salah",
        "waking-up",
        "salawat",
        "praises-of-allah",
        "istighfar",
        "nightmares",
        "protection-of-iman",
        "difficulties-happiness",
        "quranic-duas",
    ];

    let base_ids: Vec<String> = match adhkar {
        Some(engine) => engine
            .bento_interleaved(SuperCategorySection::Main)
            .into_iter()
            .map(|sc| sc.id.clone())
            .collect(),
        None => CANONICAL_MAIN_INTERLEAVED
            .iter()
            .map(|s| (*s).to_owned())
            .collect(),
    };

    let mut preferred: Vec<&str> = Vec::with_capacity(2);
    if let Some(sit_id) = AdhkarEngine::situational_super_category_id(time) {
        preferred.push(sit_id);
    }
    let clock_id = AdhkarEngine::active_time_window(time).super_category_id();
    if !preferred.contains(&clock_id) {
        preferred.push(clock_id);
    }

    let mut out = Vec::with_capacity(base_ids.len());
    let mut seen = HashSet::with_capacity(base_ids.len());
    for pref in preferred {
        if base_ids.iter().any(|id| id == pref) && seen.insert(pref.to_owned()) {
            out.push(pref.to_owned());
        }
    }
    for id in base_ids {
        if seen.insert(id.clone()) {
            out.push(id);
        }
    }
    out
}

/// Returns all 12 curated [`SYSTEM_PLAYLISTS`] ordered situationally for `time`:
/// - During Friday window (`Thu 18:00..Fri 18:59`): `"friday-essentials"` comes first!
/// - Active day-part playlist (`"morning-reflections"` 04..10, `"quick-listen"` 11..16,
///   `"evening-serenity"` 17..03) comes next (or first outside Friday window).
/// - Remaining playlists follow in canonical `SYSTEM_PLAYLISTS` order.
pub fn situational_system_playlist_order(time: &LocalTimeContext) -> Vec<HomeSystemPlaylist> {
    let mut priority_ids: Vec<&str> = Vec::with_capacity(2);
    if time.is_friday_kahf_window() {
        priority_ids.push("friday-essentials");
    }
    match LocalDayPart::from_hour(time.hour) {
        LocalDayPart::Morning => priority_ids.push("morning-reflections"),
        LocalDayPart::Afternoon => priority_ids.push("quick-listen"),
        LocalDayPart::Evening | LocalDayPart::Night => priority_ids.push("evening-serenity"),
    }

    let mut out = Vec::with_capacity(SYSTEM_PLAYLISTS.len());
    let mut seen = HashSet::with_capacity(SYSTEM_PLAYLISTS.len());
    for pid in priority_ids {
        if let Some(spec) = SYSTEM_PLAYLISTS.iter().find(|p| p.id == pid)
            && seen.insert(spec.id)
        {
            out.push(HomeSystemPlaylist::from(spec));
        }
    }
    for spec in &SYSTEM_PLAYLISTS {
        if seen.insert(spec.id) {
            out.push(HomeSystemPlaylist::from(spec));
        }
    }
    out
}

/// Builds deduplicated situational picks (max 4) following exact priority 1..6 rules
/// from `services/car/snapshot/situational.ts:35-189`.
pub fn build_situational_picks(
    time: &LocalTimeContext,
    top_reciter: Option<&CatalogReciter>,
    last_completed: Option<&LastCompletedRecitation>,
) -> Vec<SituationalPick> {
    const KAHF: u16 = 18;
    const MULK: u16 = 67;

    let mut candidates: Vec<SituationalPick> = Vec::with_capacity(6);

    let make_surah_pick =
        |id: &str, surah_id: u16, subtitle: &str, priority: u8| -> Option<SituationalPick> {
            let title = surah_entry(surah_id)
                .map(|s| s.name.to_owned())
                .unwrap_or_else(|_| format!("Surah {surah_id}"));
            match top_reciter {
                Some(rec) => {
                    let rw = rec.rewayat.iter().find(|r| r.has_surah(surah_id))?;
                    Some(SituationalPick {
                        id: id.to_owned(),
                        title,
                        subtitle: subtitle.to_owned(),
                        priority,
                        target: SituationalPickTarget::Surah {
                            surah_id,
                            reciter_id: Some(rec.id.clone()),
                            rewayat_id: Some(rw.id.clone()),
                        },
                    })
                }
                None => Some(SituationalPick {
                    id: id.to_owned(),
                    title,
                    subtitle: subtitle.to_owned(),
                    priority,
                    target: SituationalPickTarget::Surah {
                        surah_id,
                        reciter_id: None,
                        rewayat_id: None,
                    },
                }),
            }
        };

    let make_playlist_pick =
        |id: &str, playlist_id: &str, priority: u8| -> Option<SituationalPick> {
            let spec = SYSTEM_PLAYLISTS.iter().find(|p| p.id == playlist_id)?;
            let count = spec.surah_ids.len();
            let subtitle = if count == 0 {
                "None yet".to_owned()
            } else if count == 1 {
                "1 surah".to_owned()
            } else {
                format!("{count} surahs")
            };
            Some(SituationalPick {
                id: id.to_owned(),
                title: spec.title.to_owned(),
                subtitle,
                priority,
                target: SituationalPickTarget::SystemPlaylist {
                    playlist_id: spec.id.to_owned(),
                    surah_ids: spec.surah_ids.to_vec(),
                    color: spec.background_color.to_owned(),
                },
            })
        };

    // Priority 1: Friday Al-Kahf window (Thu 18:00..Fri 18:59 local)
    if time.is_friday_kahf_window()
        && let Some(pick) = make_surah_pick("now:kahf", KAHF, "Friday", 1)
    {
        candidates.push(pick);
    }

    // Priority 2..5: Time-of-day window
    match LocalDayPart::from_hour(time.hour) {
        LocalDayPart::Morning => {
            if let Some(pick) = make_playlist_pick("now:morning", "morning-reflections", 2) {
                candidates.push(pick);
            }
        }
        LocalDayPart::Afternoon => {
            if let Some(pick) = make_playlist_pick("now:afternoon", "quick-listen", 3) {
                candidates.push(pick);
            }
        }
        LocalDayPart::Evening => {
            if let Some(pick) = make_playlist_pick("now:evening", "evening-serenity", 4) {
                candidates.push(pick);
            }
        }
        LocalDayPart::Night => {
            if let Some(pick) = make_surah_pick("now:mulk", MULK, "Bedtime", 5) {
                candidates.push(pick);
            }
            if let Some(pick) = make_playlist_pick("now:evening", "evening-serenity", 5) {
                candidates.push(pick);
            }
        }
    }

    // Priority 6: Up Next after completed surah
    if let Some(last) = last_completed {
        let mut sorted = last.available_surah_ids.clone();
        sorted.sort_unstable();
        if let Some(&next_surah) = sorted.iter().find(|&&id| id > last.surah_id) {
            let title = surah_entry(next_surah)
                .map(|s| s.name.to_owned())
                .unwrap_or_else(|_| format!("Surah {next_surah}"));
            candidates.push(SituationalPick {
                id: "now:upnext".to_owned(),
                title,
                subtitle: "Up next".to_owned(),
                priority: 6,
                target: SituationalPickTarget::Surah {
                    surah_id: next_surah,
                    reciter_id: Some(last.reciter_id.clone()),
                    rewayat_id: Some(last.rewayat_id.clone()),
                },
            });
        }
    }

    // Deduplicate by id (first occurrence wins), cap at MAX_SITUATIONAL_PICKS (4)
    let mut seen = HashSet::with_capacity(MAX_SITUATIONAL_PICKS);
    let mut picks = Vec::with_capacity(MAX_SITUATIONAL_PICKS);
    for candidate in candidates {
        if seen.insert(candidate.id.clone()) {
            picks.push(candidate);
            if picks.len() >= MAX_SITUATIONAL_PICKS {
                break;
            }
        }
    }
    picks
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
    let favorite_reciters: Vec<CatalogReciter> = match reciters {
        Some(cat) => {
            let mut seen = HashSet::new();
            let mut list = Vec::new();
            for fav in &fav_reciter_rows {
                let cid = canonical_reciter_id(&fav.reciter_id);
                if seen.insert(cid.to_owned())
                    && let Some(rec) = cat.get(cid)
                {
                    list.push(rec.clone());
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
            .first()
            .and_then(|r| cat.get(&r.id))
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

/// Builds the complete [`HomeHeroBundle`] deterministically for a session seed,
/// Surah of the Day, optional Continue Reading state, and Saved Adhkar count.
pub fn build_hero_bundle(
    session_seed: i64,
    surah_of_the_day: u16,
    continue_reading: Option<&ContinueReadingState>,
    saved_adhkar_count: u32,
) -> HomeHeroBundle {
    let shared_theme = pick_hero_theme(session_seed);
    let variant_index = (session_seed.unsigned_abs() % 6) as usize;
    let (title_key, title_en, label_key, label_en) = BROWSE_ALL_HERO_VARIANTS[variant_index];
    let (rand_label, rand_subtitle) = RANDOM_RECITATION_HERO_VARIANTS[variant_index];

    let browse_all_hero = BrowseAllHeroCard {
        route: "/(tabs)/(a.home)/browse-all".to_owned(),
        height_pt: 150,
        border_radius_pt: 20,
        variant_index,
        title_i18n_key: title_key.to_owned(),
        title_en: title_en.to_owned(),
        label_i18n_key: label_key.to_owned(),
        label_en: label_en.to_owned(),
        theme: shared_theme.clone(),
        animated_column_count: 20,
    };

    let random_recitation_hero = RandomRecitationHeroCard {
        height_pt: 75,
        border_radius_pt: 20,
        padding_pt: 14,
        background_design: "fw-ribbon".to_owned(),
        dark_base_hex: "#111118".to_owned(),
        light_base_hex: "#f0eff5".to_owned(),
        variant_index,
        label_en: rand_label.to_owned(),
        subtitle_en: rand_subtitle.to_owned(),
        picks_count: RANDOM_RECITATION_DEFAULT_PICKS,
    };

    let all_surahs_hero = AllSurahsHeroCard {
        route: "/(tabs)/(a.home)/browse-all-surahs".to_owned(),
        border_radius_pt: 20,
        padding_pt: 10,
        default_seed_id: ALL_SURAHS_HERO_DEFAULT_SEED_ID,
        title_i18n_key: "home:browse.allSurahs".to_owned(),
        title_en: "All Surahs".to_owned(),
        subtitle_i18n_key: "home:hero.browseAllSurahs".to_owned(),
        subtitle_en: "Browse all 114 surahs".to_owned(),
        gradient_colors: ALL_SURAHS_GRADIENT_PALETTE
            .iter()
            .map(|c| (*c).to_owned())
            .collect(),
    };

    let (is_continue_reading, target_surah_id, resume_page) = match continue_reading {
        Some(cr) => (true, cr.surah_id, Some(cr.page)),
        None => (false, surah_of_the_day.clamp(1, 114), None),
    };
    let surah_meta = surah_entry(target_surah_id).unwrap_or(&SURAH_ENTRIES[0]);
    let continue_reading_hero = ContinueReadingHeroCard {
        is_continue_reading,
        header_label: if is_continue_reading {
            "CONTINUE READING".to_owned()
        } else {
            "SURAH OF THE DAY".to_owned()
        },
        surah_id: surah_meta.id,
        surah_name: surah_meta.name.to_owned(),
        surah_name_arabic: surah_meta.name_arabic.to_owned(),
        translated_name_english: surah_meta.translated_name_english.to_owned(),
        verses_count: surah_meta.verses_count,
        revelation_place: surah_meta.revelation_place,
        resume_page,
        route: "/mushaf".to_owned(),
        height_pt: 150,
        border_radius_pt: 20,
        theme: shared_theme.clone(),
        mesh_palette: mesh_palette_for_surah_hero(session_seed),
    };

    let saved_adhkar_hero = if saved_adhkar_count > 0 {
        Some(SavedAdhkarHeroCard {
            saved_count: saved_adhkar_count,
            title_en: "Saved".to_owned(),
            subtitle_en: "Your collection".to_owned(),
            route: "/(tabs)/(a.home)/adhkar/saved".to_owned(),
            height_pt: 150,
            border_radius_pt: 20,
            theme: shared_theme.clone(),
        })
    } else {
        None
    };

    HomeHeroBundle {
        session_seed,
        shared_theme,
        browse_all_hero,
        random_recitation_hero,
        all_surahs_hero,
        continue_reading_hero,
        saved_adhkar_hero,
    }
}

fn local_day_of_year(year: i32, month: u8, day: u8) -> u32 {
    const CUMULATIVE_DAYS: [u32; 12] = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
    let is_leap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);
    let m_idx = usize::from(month.clamp(1, 12) - 1);
    let leap_extra = u32::from(is_leap && month > 2);
    CUMULATIVE_DAYS[m_idx] + leap_extra + u32::from(day.max(1))
}
