//! Hero cards: shared color themes, mesh palettes, card models, Surah of the Day
//! and the hero bundle builder.

use super::{
    ALL_SURAHS_GRADIENT_PALETTE, ALL_SURAHS_HERO_DEFAULT_SEED_ID, ContinueReadingState,
    RANDOM_RECITATION_DEFAULT_PICKS,
};
use bayaan_models::{LocalTimeContext, RevelationPlace};
use bayaan_quran::{SURAH_ENTRIES, surah_entry};
use serde::{Deserialize, Serialize};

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

/// Exact Surah of the Day formula matching `utils/quranPages.ts:17-23`:
/// `dayOfYear = floor((Date.UTC(y, m, d) - Date.UTC(y, 0, 0)) / 86400000); SURAHS[dayOfYear % 114]`.
pub fn surah_of_the_day_for_time(time: &LocalTimeContext) -> u16 {
    let doy = local_day_of_year(time.year, time.month, time.day);
    ((doy % 114) as u16) + 1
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
