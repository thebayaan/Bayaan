//! The 12 `branding.js` Home shelves: limits, shelf kinds, row config, card models
//! and the iPad shelf layout.

use crate::catalog_data::SystemPlaylistSpec;
use bayaan_models::RewayahId;
use serde::{Deserialize, Serialize};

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
